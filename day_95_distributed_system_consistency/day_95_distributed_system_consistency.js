"use strict";

/*
 * Distributed System Consistency
 * Event-driven replication and consistency-policy evaluation.
 *
 * Runtime: Node.js 18+
 * Dependencies: Node.js standard library only.
 *
 * Run: node distributed_consistency.js
 */

const { EventEmitter } = require("node:events");
const { randomUUID } = require("node:crypto");

const Consistency = Object.freeze({
    STRONG: "strong",
    EVENTUAL: "eventual",
    CAUSAL: "causal",
    READ_YOUR_WRITES: "read-your-writes",
    MONOTONIC_READS: "monotonic-reads"
});

const NodeStatus = Object.freeze({
    ONLINE: "online",
    OFFLINE: "offline",
    RECOVERING: "recovering"
});

class ConsistencyError extends Error {}
class QuorumError extends ConsistencyError {}
class VersionConflictError extends ConsistencyError {}

function validateKey(key) {
    if (typeof key !== "string" || key.trim().length === 0) {
        throw new TypeError("A non-empty string key is required");
    }
}

function validateValue(value) {
    if (value === undefined || typeof value !== "string") {
        throw new TypeError("Values must be defined strings");
    }

    if (Buffer.byteLength(value, "utf8") > 1024 * 1024) {
        throw new RangeError("Value exceeds the 1 MiB limit");
    }
}

class Replica {
    constructor(id) {
        this.id = id;
        this.status = NodeStatus.ONLINE;
        this.records = new Map();
        this.operations = 0;
    }

    write(record) {
        if (this.status !== NodeStatus.ONLINE) {
            throw new Error(`${this.id} is unavailable`);
        }

        const current = this.records.get(record.key);

        if (!current || record.version > current.version) {
            this.records.set(record.key, Object.freeze({ ...record }));
        } else if (
            current.version === record.version &&
            current.value !== record.value
        ) {
            throw new VersionConflictError("Conflicting version detected");
        }

        this.operations++;
    }

    read(key) {
        if (this.status !== NodeStatus.ONLINE) {
            throw new Error(`${this.id} is unavailable`);
        }

        this.operations++;
        return this.records.get(key) ?? null;
    }
}

class ConsistencyPolicy {
    static validate(model, nodeCount, readQuorum, writeQuorum) {
        const supported = Object.values(Consistency);

        if (!supported.includes(model)) {
            throw new TypeError(`Unsupported consistency model: ${model}`);
        }

        if (readQuorum < 1 || readQuorum > nodeCount ||
            writeQuorum < 1 || writeQuorum > nodeCount) {
            throw new RangeError("Quorums must be within replica count");
        }

        return {
            model,
            quorumIntersection: readQuorum + writeQuorum > nodeCount,
            availabilityTradeoff:
                readQuorum === nodeCount || writeQuorum === nodeCount
        };
    }

    static required(model, nodeCount, quorum) {
        return model === Consistency.STRONG ? nodeCount : quorum;
    }
}

class ReplicatedDatabase extends EventEmitter {
    constructor({ nodes = 3, readQuorum = 2, writeQuorum = 2 } = {}) {
        super();

        if (!Number.isInteger(nodes) || nodes < 1) {
            throw new RangeError("Nodes must be a positive integer");
        }

        this.nodes = Array.from(
            { length: nodes },
            (_, index) => new Replica(`replica-${index + 1}`)
        );

        this.readQuorum = readQuorum;
        this.writeQuorum = writeQuorum;
        this.sequence = 0;
        this.pending = [];
        this.clientVersions = new Map();
        this.lastReadVersions = new Map();

        ConsistencyPolicy.validate(
            Consistency.EVENTUAL,
            nodes,
            readQuorum,
            writeQuorum
        );
    }

    availableNodes() {
        return this.nodes.filter(
            node => node.status === NodeStatus.ONLINE
        );
    }

    setNodeStatus(id, status) {
        const node = this.nodes.find(item => item.id === id);

        if (!node) {
            throw new Error(`Unknown replica: ${id}`);
        }

        if (!Object.values(NodeStatus).includes(status)) {
            throw new TypeError("Invalid node status");
        }

        node.status = status;
        this.emit("nodeStatusChanged", { id, status });
    }

    async write(key, value, {
        clientId = "client-1",
        model = Consistency.EVENTUAL
    } = {}) {
        validateKey(key);
        validateValue(value);

        const policy = ConsistencyPolicy.validate(
            model,
            this.nodes.length,
            this.readQuorum,
            this.writeQuorum
        );

        const available = this.availableNodes();
        const required = ConsistencyPolicy.required(
            model,
            this.nodes.length,
            this.writeQuorum
        );

        if (available.length < required) {
            throw new QuorumError(
                `Write needs ${required} replicas; ${available.length} online`
            );
        }

        const version = ++this.sequence;

        const record = Object.freeze({
            id: randomUUID(),
            key,
            value,
            version,
            timestamp: Date.now(),
            writer: clientId
        });

        let acknowledgements = 0;

        // Independent replica writes execute concurrently.
        const results = await Promise.allSettled(
            available.map(async node => node.write(record))
        );

        results.forEach(result => {
            if (result.status === "fulfilled") acknowledgements++;
        });

        if (acknowledgements < required) {
            this.pending.push({ record, missing: [] });
            throw new QuorumError(
                `Only ${acknowledgements} write acknowledgements received`
            );
        }

        this.clientVersions.set(
            `${clientId}:${key}`,
            version
        );

        const online = new Set(available.map(node => node.id));

        for (const node of this.nodes) {
            if (!online.has(node.id)) {
                this.pending.push({ record, target: node.id });
            }
        }

        this.emit("writeCommitted", {
            key,
            version,
            acknowledgements,
            quorum: required,
            intersectionGuaranteed: policy.quorumIntersection
        });

        return record;
    }

    async read(key, {
        clientId = "client-1",
        model = Consistency.EVENTUAL
    } = {}) {
        validateKey(key);

        const available = this.availableNodes();
        const required = ConsistencyPolicy.required(
            model,
            this.nodes.length,
            this.readQuorum
        );

        if (available.length < required) {
            throw new QuorumError("Insufficient read replicas");
        }

        const results = await Promise.allSettled(
            available.map(async node => node.read(key))
        );

        const responses = results
            .filter(result => result.status === "fulfilled")
            .map(result => result.value)
            .filter(Boolean);

        if (results.filter(
            result => result.status === "fulfilled"
        ).length < required) {
            throw new QuorumError("Read acknowledgement threshold not met");
        }

        if (responses.length === 0) return null;

        const latest = responses.reduce(
            (best, item) => item.version > best.version ? item : best
        );

        const clientKey = `${clientId}:${key}`;
        const previousRead = this.lastReadVersions.get(clientKey) ?? 0;
        const written = this.clientVersions.get(clientKey) ?? 0;

        if (
            model === Consistency.READ_YOUR_WRITES &&
            latest.version < written
        ) {
            throw new ConsistencyError("Read-your-writes guarantee violated");
        }

        if (
            model === Consistency.MONOTONIC_READS &&
            latest.version < previousRead
        ) {
            throw new ConsistencyError("Monotonic reads guarantee violated");
        }

        if (latest.version >= previousRead) {
            this.lastReadVersions.set(clientKey, latest.version);
        }

        // Read repair updates replicas that returned stale versions.
        for (const node of available) {
            const current = node.records.get(key);

            if (!current || current.version < latest.version) {
                node.write(latest);
                this.emit("readRepair", {
                    replica: node.id,
                    key,
                    version: latest.version
                });
            }
        }

        return latest;
    }

    async replicatePending() {
        const remaining = [];
        let replicated = 0;

        for (const item of this.pending) {
            if (!item.target) {
                remaining.push(item);
                continue;
            }

            const target = this.nodes.find(
                node => node.id === item.target
            );

            if (!target || target.status !== NodeStatus.ONLINE) {
                remaining.push(item);
                continue;
            }

            try {
                target.write(item.record);
                replicated++;
            } catch {
                remaining.push(item);
            }
        }

        this.pending = remaining;

        this.emit("replicationCompleted", {
            replicated,
            remaining: remaining.length
        });

        return replicated;
    }

    async recover(id) {
        this.setNodeStatus(id, NodeStatus.RECOVERING);

        const node = this.nodes.find(item => item.id === id);

        if (!node) throw new Error("Unknown replica");

        // The node is isolated until recovery completes.
        const healthy = this.availableNodes().filter(
            item => item.id !== id
        );

        const latest = new Map();

        for (const source of healthy) {
            for (const [key, record] of source.records) {
                const current = latest.get(key);

                if (!current || record.version > current.version) {
                    latest.set(key, record);
                }
            }
        }

        for (const [key, record] of latest) {
            node.records.set(key, record);
        }

        node.status = NodeStatus.ONLINE;
        await this.replicatePending();

        this.emit("nodeRecovered", { id, synchronizedKeys: latest.size });
        return latest.size;
    }

    metrics() {
        return {
            totalReplicas: this.nodes.length,
            onlineReplicas: this.availableNodes().length,
            pendingReplications: this.pending.length,
            operations: this.nodes.reduce(
                (total, node) => total + node.operations,
                0
            )
        };
    }
}

class CausalEventProcessor {
    constructor() {
        this.applied = new Set();
        this.waiting = new Map();
    }

    receive(event) {
        if (!event || typeof event.id !== "string" ||
            !Array.isArray(event.dependencies)) {
            throw new TypeError("Invalid causal event");
        }

        if (event.dependencies.includes(event.id)) {
            throw new ConsistencyError("Self-dependency is invalid");
        }

        if (this.applied.has(event.id)) return false;

        this.waiting.set(event.id, {
            ...event,
            dependencies: new Set(event.dependencies)
        });

        this.process();
        return this.applied.has(event.id);
    }

    process() {
        let changed = true;

        while (changed) {
            changed = false;

            for (const [id, event] of this.waiting) {
                if ([...event.dependencies].every(
                    dependency => this.applied.has(dependency)
                )) {
                    this.applied.add(id);
                    this.waiting.delete(id);
                    changed = true;
                }
            }
        }
    }
}

async function main() {
    const database = new ReplicatedDatabase({
        nodes: 3,
        readQuorum: 2,
        writeQuorum: 2
    });

    database.on("writeCommitted", event => {
        console.log("[WRITE]", event);
    });

    database.on("readRepair", event => {
        console.log("[REPAIR]", event);
    });

    database.on("nodeRecovered", event => {
        console.log("[RECOVERY]", event);
    });

    console.log("\nDISTRIBUTED CONSISTENCY DEMONSTRATION");

    await database.write("account:101", "balance=1000");

    database.setNodeStatus("replica-3", NodeStatus.OFFLINE);

    await database.write("account:101", "balance=850");

    console.log(
        "Read:",
        await database.read("account:101")
    );

    await database.recover("replica-3");

    console.log("Metrics:", database.metrics());

    const causal = new CausalEventProcessor();

    causal.receive({
        id: "event-2",
        dependencies: ["event-1"]
    });

    causal.receive({
        id: "event-1",
        dependencies: []
    });

    console.log("Causally applied:", [...causal.applied]);

    // Demonstrate policy failure without terminating the process.
    try {
        database.setNodeStatus("replica-1", NodeStatus.OFFLINE);
        database.setNodeStatus("replica-2", NodeStatus.OFFLINE);

        await database.write("account:101", "balance=500");
    } catch (error) {
        console.log("[EXPECTED FAILURE]", error.message);
    }
}

main().catch(error => {
    console.error("Fatal execution error:", error.message);
    process.exitCode = 1;
});
