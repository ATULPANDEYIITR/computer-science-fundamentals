"use strict";

/*
 * CAP Theorem: Event-driven distributed database simulation.
 *
 * Demonstrates:
 * - CP and AP operating policies.
 * - Network partitions and replica reachability.
 * - Asynchronous reads and writes.
 * - Quorum-based decisions.
 * - Event-driven monitoring.
 * - Eventual consistency and reconciliation.
 * - Failure handling and automated validation.
 *
 * Runtime: Node.js 18+
 * Execution: node cap_theorem.js
 */

const { EventEmitter } = require("node:events");
const crypto = require("node:crypto");
const fs = require("node:fs/promises");

const Policy = Object.freeze({
    CP: "CP",
    AP: "AP"
});

const Consistency = Object.freeze({
    STRONG: "STRONG",
    EVENTUAL: "EVENTUAL"
});

const Status = Object.freeze({
    SUCCESS: "SUCCESS",
    UNAVAILABLE: "UNAVAILABLE",
    REJECTED: "REJECTED"
});

class ValidationError extends Error {
    constructor(message) {
        super(message);
        this.name = "ValidationError";
    }
}

class Replica {
    constructor(id) {
        this.id = id;
        this.available = true;
        this.records = new Map();
        this.revision = 0;
    }

    set(key, record) {
        this.records.set(key, record);
        this.revision++;
    }

    get(key) {
        return this.records.get(key) ?? null;
    }
}

class Network {
    constructor() {
        this.blockedLinks = new Set();
    }

    linkKey(a, b) {
        return [a, b].sort().join("::");
    }

    disconnect(a, b) {
        this.blockedLinks.add(this.linkKey(a, b));
    }

    connect(a, b) {
        this.blockedLinks.delete(this.linkKey(a, b));
    }

    isConnected(a, b) {
        return a === b ||
            !this.blockedLinks.has(this.linkKey(a, b));
    }

    heal() {
        this.blockedLinks.clear();
    }
}

class DistributedDatabase extends EventEmitter {
    constructor({
        name,
        nodeCount = 3,
        policy = Policy.CP,
        consistency = Consistency.STRONG,
        operationTimeout = 1000
    }) {
        super();

        if (!name || !name.trim()) {
            throw new ValidationError("Database name is required.");
        }

        if (!Number.isInteger(nodeCount) ||
            nodeCount < 3 ||
            nodeCount % 2 === 0) {
            throw new ValidationError(
                "Node count must be an odd integer of at least three."
            );
        }

        if (!Object.values(Policy).includes(policy)) {
            throw new ValidationError("Invalid availability policy.");
        }

        if (!Object.values(Consistency).includes(consistency)) {
            throw new ValidationError("Invalid consistency mode.");
        }

        if (!Number.isFinite(operationTimeout) ||
            operationTimeout <= 0) {
            throw new ValidationError("Invalid operation timeout.");
        }

        this.name = name;
        this.policy = policy;
        this.consistency = consistency;
        this.operationTimeout = operationTimeout;
        this.quorum = Math.floor(nodeCount / 2) + 1;
        this.network = new Network();

        this.replicas = new Map(
            Array.from(
                { length: nodeCount },
                (_, index) => {
                    const id = `replica-${index + 1}`;
                    return [id, new Replica(id)];
                }
            )
        );

        this.events = [];
        this.logicalClock = 0;
    }

    emitEvent(type, details = {}) {
        const event = Object.freeze({
            id: crypto.randomUUID(),
            type,
            database: this.name,
            timestamp: new Date().toISOString(),
            details
        });

        this.events.push(event);
        this.emit(type, event);
        this.emit("audit", event);

        return event;
    }

    validateKey(key) {
        if (typeof key !== "string" ||
            key.length === 0 ||
            key.length > 200) {
            throw new ValidationError("Invalid database key.");
        }
    }

    getReachableNodes(coordinatorId) {
        const coordinator = this.replicas.get(coordinatorId);

        if (!coordinator || !coordinator.available) {
            return [];
        }

        return [...this.replicas.values()].filter(replica =>
            replica.available &&
            this.network.isConnected(
                coordinatorId,
                replica.id
            )
        );
    }

    async write(coordinatorId, key, value) {
        this.validateKey(key);

        // Promise scheduling represents an asynchronous request.
        await new Promise(resolve => setImmediate(resolve));

        const reachable = this.getReachableNodes(coordinatorId);

        if (reachable.length === 0) {
            return {
                status: Status.UNAVAILABLE,
                reason: "Coordinator is unavailable."
            };
        }

        if (this.consistency === Consistency.STRONG &&
            reachable.length < this.quorum) {
            this.emitEvent("write-rejected", {
                key,
                reachable: reachable.length
            });

            return {
                status: Status.UNAVAILABLE,
                reason: "Insufficient write quorum."
            };
        }

        const previousVersions = reachable
            .map(replica => replica.get(key)?.version ?? 0);

        const version = Math.max(...previousVersions) + 1;

        const record = Object.freeze({
            value: structuredClone(value),
            version,
            logicalTime: ++this.logicalClock,
            operationId: crypto.randomUUID(),
            updatedAt: Date.now()
        });

        // In this educational simulator, CP writes use a synchronous
        // quorum commit and AP writes update reachable replicas.
        for (const replica of reachable) {
            replica.set(key, record);
        }

        this.emitEvent("write-committed", {
            key,
            version,
            policy: this.policy,
            acknowledgements: reachable.length
        });

        return {
            status: Status.SUCCESS,
            version,
            acknowledgements: reachable.length,
            operationId: record.operationId
        };
    }

    async read(coordinatorId, key) {
        this.validateKey(key);

        await new Promise(resolve => setImmediate(resolve));

        const reachable = this.getReachableNodes(coordinatorId);

        if (reachable.length === 0) {
            return {
                status: Status.UNAVAILABLE,
                reason: "Coordinator is unavailable."
            };
        }

        if (this.consistency === Consistency.STRONG &&
            reachable.length < this.quorum) {
            return {
                status: Status.UNAVAILABLE,
                reason: "Insufficient read quorum."
            };
        }

        const records = reachable
            .map(replica => replica.get(key))
            .filter(Boolean);

        if (records.length === 0) {
            return {
                status: Status.SUCCESS,
                value: null
            };
        }

        const latest = records.reduce((a, b) => {
            if (a.version !== b.version) {
                return a.version > b.version ? a : b;
            }

            return a.logicalTime >= b.logicalTime ? a : b;
        });

        this.emitEvent("read-completed", {
            key,
            version: latest.version
        });

        return {
            status: Status.SUCCESS,
            value: structuredClone(latest.value),
            version: latest.version
        };
    }

    createPartition(groupA, groupB) {
        const all = new Set(this.replicas.keys());

        if (groupA.length === 0 || groupB.length === 0) {
            throw new ValidationError("Partition groups cannot be empty.");
        }

        const a = new Set(groupA);
        const b = new Set(groupB);

        if (a.size !== groupA.length || b.size !== groupB.length) {
            throw new ValidationError("Duplicate partition members.");
        }

        if ([...a].some(id => b.has(id))) {
            throw new ValidationError("Partition groups overlap.");
        }

        if (a.size + b.size !== all.size ||
            [...a, ...b].some(id => !all.has(id))) {
            throw new ValidationError("Invalid partition membership.");
        }

        for (const left of a) {
            for (const right of b) {
                this.network.disconnect(left, right);
            }
        }

        this.emitEvent("partition-created", {
            groupA,
            groupB
        });
    }

    restoreNetwork() {
        this.network.heal();
        this.emitEvent("network-restored");
    }

    setReplicaAvailability(id, available) {
        const replica = this.replicas.get(id);

        if (!replica) {
            throw new ValidationError("Unknown replica.");
        }

        if (typeof available !== "boolean") {
            throw new ValidationError("Availability must be boolean.");
        }

        replica.available = available;

        this.emitEvent("replica-availability-changed", {
            replica: id,
            available
        });
    }

    async reconcile() {
        if (this.network.blockedLinks.size > 0) {
            throw new Error(
                "Reconciliation requires restored network connectivity."
            );
        }

        await new Promise(resolve => setImmediate(resolve));

        const keys = new Set();

        for (const replica of this.replicas.values()) {
            if (replica.available) {
                for (const key of replica.records.keys()) {
                    keys.add(key);
                }
            }
        }

        let reconciled = 0;

        for (const key of keys) {
            const records = [...this.replicas.values()]
                .filter(replica => replica.available)
                .map(replica => replica.get(key))
                .filter(Boolean);

            if (!records.length) continue;

            // Deterministic last-writer-wins demonstration.
            const winner = records.reduce((a, b) => {
                if (a.version !== b.version) {
                    return a.version > b.version ? a : b;
                }

                return a.logicalTime >= b.logicalTime ? a : b;
            });

            for (const replica of this.replicas.values()) {
                if (replica.available) {
                    replica.set(key, winner);
                }
            }

            reconciled++;
        }

        this.emitEvent("reconciliation-completed", {
            keysReconciled: reconciled
        });

        return reconciled;
    }

    getMetrics() {
        const replicas = [...this.replicas.values()];

        return {
            name: this.name,
            policy: this.policy,
            consistency: this.consistency,
            totalReplicas: replicas.length,
            availableReplicas: replicas.filter(r => r.available).length,
            quorum: this.quorum,
            networkPartitions: this.network.blockedLinks.size,
            totalEvents: this.events.length
        };
    }

    async exportAudit(filePath) {
        if (typeof filePath !== "string" ||
            filePath.trim().length === 0) {
            throw new ValidationError("Invalid audit file path.");
        }

        await fs.writeFile(
            filePath,
            JSON.stringify(this.events, null, 2),
            { encoding: "utf8", mode: 0o600, flag: "w" }
        );
    }
}

async function runDemonstration() {
    const banking = new DistributedDatabase({
        name: "Banking Ledger",
        policy: Policy.CP,
        consistency: Consistency.STRONG
    });

    banking.on("audit", event => {
        console.log("[AUDIT]", event.type, event.details);
    });

    console.log("\n=== CP SCENARIO ===");

    await banking.write("replica-1", "account-100", 5000);

    banking.createPartition(
        ["replica-1"],
        ["replica-2", "replica-3"]
    );

    console.log(
        "Minority write:",
        await banking.write("replica-1", "account-100", 4500)
    );

    console.log(
        "Majority write:",
        await banking.write("replica-2", "account-100", 4700)
    );

    banking.restoreNetwork();
    await banking.reconcile();

    console.log(
        "Bank balance:",
        await banking.read("replica-1", "account-100")
    );

    const shopping = new DistributedDatabase({
        name: "Shopping Cart",
        policy: Policy.AP,
        consistency: Consistency.EVENTUAL
    });

    console.log("\n=== AP SCENARIO ===");

    await shopping.write("replica-1", "cart-1", ["book"]);

    shopping.createPartition(
        ["replica-1"],
        ["replica-2", "replica-3"]
    );

    await shopping.write(
        "replica-1",
        "cart-1",
        ["book", "pen"]
    );

    await shopping.write(
        "replica-2",
        "cart-1",
        ["book", "laptop"]
    );

    console.log(
        "Partition A:",
        await shopping.read("replica-1", "cart-1")
    );

    console.log(
        "Partition B:",
        await shopping.read("replica-2", "cart-1")
    );

    shopping.restoreNetwork();
    await shopping.reconcile();

    console.log(
        "Reconciled:",
        await shopping.read("replica-1", "cart-1")
    );

    console.log("\n=== METRICS ===");
    console.log(JSON.stringify(shopping.getMetrics(), null, 2));
}

async function runTests() {
    const db = new DistributedDatabase({
        name: "Automated Tests",
        policy: Policy.CP,
        consistency: Consistency.STRONG
    });

    let result = await db.write("replica-1", "test", 10);
    console.assert(result.status === Status.SUCCESS);

    db.createPartition(
        ["replica-1"],
        ["replica-2", "replica-3"]
    );

    result = await db.write("replica-1", "test", 20);
    console.assert(result.status === Status.UNAVAILABLE);

    result = await db.write("replica-2", "test", 30);
    console.assert(result.status === Status.SUCCESS);

    db.restoreNetwork();
    await db.reconcile();

    result = await db.read("replica-1", "test");
    console.assert(result.value === 30);

    const ap = new DistributedDatabase({
        name: "AP Tests",
        policy: Policy.AP,
        consistency: Consistency.EVENTUAL
    });

    ap.createPartition(
        ["replica-1"],
        ["replica-2", "replica-3"]
    );

    result = await ap.write("replica-1", "item", "A");
    console.assert(result.status === Status.SUCCESS);

    try {
        new DistributedDatabase({
            name: "Invalid",
            nodeCount: 2
        });
        throw new Error("Invalid configuration was accepted.");
    } catch (error) {
        console.assert(error instanceof ValidationError);
    }

    console.log("All JavaScript tests completed.");
}

async function main() {
    try {
        await runDemonstration();
        await runTests();
    } catch (error) {
        console.error("Simulation failed:", error.message);
        process.exitCode = 1;
    }
}

main();
