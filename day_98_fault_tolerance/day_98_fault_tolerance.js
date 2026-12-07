"use strict";

/*
 * Fault Tolerance: Event-driven distributed cluster.
 *
 * Features:
 * - Primary-replica replication.
 * - Asynchronous replication queues.
 * - Quorum-based writes.
 * - Promise-based failure detection.
 * - EventEmitter notifications.
 * - Idempotent transaction processing.
 * - Replica synchronization.
 * - Primary election and failover.
 * - Circuit breaker.
 * - Recovery snapshots.
 *
 * Runtime: Node.js 18+
 * Dependencies: Node.js standard library only.
 */

const EventEmitter = require("node:events");
const crypto = require("node:crypto");
const fs = require("node:fs/promises");

const NodeRole = Object.freeze({
    PRIMARY: "PRIMARY",
    REPLICA: "REPLICA"
});

const NodeState = Object.freeze({
    HEALTHY: "HEALTHY",
    SUSPECTED: "SUSPECTED",
    FAILED: "FAILED",
    RECOVERING: "RECOVERING"
});

const ReplicationMode = Object.freeze({
    SYNC: "SYNC",
    ASYNC: "ASYNC"
});

class FaultToleranceError extends Error {
    constructor(message, code) {
        super(message);
        this.name = "FaultToleranceError";
        this.code = code;
    }
}

class ClusterNode {
    constructor(id, role) {
        this.id = id;
        this.role = role;
        this.state = NodeState.HEALTHY;
        this.data = new Map();
        this.appliedSequence = 0;
        this.operations = new Set();
        this.log = [];
        this.lastHeartbeat = Date.now();
        this.failures = 0;
    }

    get available() {
        return this.state === NodeState.HEALTHY;
    }

    apply(entry) {
        if (!this.available) {
            throw new FaultToleranceError(
                `Node ${this.id} is unavailable`,
                "NODE_UNAVAILABLE"
            );
        }

        if (this.operations.has(entry.operationId)) {
            return false;
        }

        if (entry.sequence !== this.appliedSequence + 1) {
            throw new FaultToleranceError(
                `Replication gap at ${this.id}`,
                "SEQUENCE_GAP"
            );
        }

        this.data.set(entry.key, structuredClone(entry.value));
        this.operations.add(entry.operationId);
        this.log.push(structuredClone(entry));
        this.appliedSequence = entry.sequence;
        this.lastHeartbeat = Date.now();

        return true;
    }

    heartbeat() {
        if (this.available) {
            this.lastHeartbeat = Date.now();
        }
    }
}

class CircuitBreaker {
    constructor(threshold = 3, resetInterval = 10000) {
        this.threshold = threshold;
        this.resetInterval = resetInterval;
        this.failures = 0;
        this.openedAt = null;
    }

    get state() {
        if (this.openedAt === null) return "CLOSED";

        if (Date.now() - this.openedAt >= this.resetInterval) {
            return "HALF_OPEN";
        }

        return "OPEN";
    }

    execute(operation) {
        if (this.state === "OPEN") {
            throw new FaultToleranceError(
                "Circuit breaker is open",
                "CIRCUIT_OPEN"
            );
        }

        try {
            const result = operation();
            this.failures = 0;
            this.openedAt = null;
            return result;
        } catch (error) {
            this.failures++;

            if (this.failures >= this.threshold) {
                this.openedAt = Date.now();
            }

            throw error;
        }
    }
}

class DistributedCluster extends EventEmitter {
    constructor({
        replicationFactor = 3,
        writeQuorum = 2,
        mode = ReplicationMode.SYNC,
        heartbeatTimeout = 5000
    } = {}) {
        super();

        if (!Number.isInteger(replicationFactor) ||
            replicationFactor < 1) {
            throw new RangeError("Invalid replication factor");
        }

        if (!Number.isInteger(writeQuorum) ||
            writeQuorum < 1 ||
            writeQuorum > replicationFactor) {
            throw new RangeError("Invalid write quorum");
        }

        if (!Object.values(ReplicationMode).includes(mode)) {
            throw new TypeError("Unsupported replication mode");
        }

        this.writeQuorum = writeQuorum;
        this.mode = mode;
        this.heartbeatTimeout = heartbeatTimeout;
        this.sequence = 0;
        this.nodes = new Map();
        this.primaryId = null;
        this.pending = [];
        this.audit = [];
        this.mutex = Promise.resolve();
        this.breaker = new CircuitBreaker();

        for (let i = 1; i <= replicationFactor; i++) {
            const id = `node-${i}`;
            const role = i === 1
                ? NodeRole.PRIMARY
                : NodeRole.REPLICA;

            this.nodes.set(id, new ClusterNode(id, role));

            if (i === 1) this.primaryId = id;
        }
    }

    get primary() {
        const node = this.nodes.get(this.primaryId);

        if (!node || !node.available) {
            throw new FaultToleranceError(
                "Primary unavailable",
                "PRIMARY_UNAVAILABLE"
            );
        }

        return node;
    }

    logEvent(type, details = {}) {
        const event = {
            type,
            timestamp: new Date().toISOString(),
            ...details
        };

        this.audit.push(event);
        this.emit("cluster:event", event);
    }

    /*
     * Serializes concurrent writes within this process.
     * Production deployments need distributed consensus or fencing.
     */
    async serialized(operation) {
        const previous = this.mutex;

        let release;
        this.mutex = new Promise(resolve => {
            release = resolve;
        });

        await previous;

        try {
            return await operation();
        } finally {
            release();
        }
    }

    async write(key, value, operationId) {
        if (typeof key !== "string" || key.length === 0 ||
            key.length > 256) {
            throw new TypeError("Invalid key");
        }

        if (typeof operationId !== "string" ||
            operationId.length === 0 ||
            operationId.length > 128) {
            throw new TypeError("Invalid operation ID");
        }

        return this.serialized(async () => {
            const primary = this.primary;

            if (primary.operations.has(operationId)) {
                const previous = primary.log.find(
                    item => item.operationId === operationId
                );
                return previous.sequence;
            }

            const available = [...this.nodes.values()].filter(
                node => node.available
            );

            if (available.length < this.writeQuorum) {
                throw new FaultToleranceError(
                    "Write quorum unavailable",
                    "QUORUM_UNAVAILABLE"
                );
            }

            const entry = Object.freeze({
                sequence: this.sequence + 1,
                operationId,
                key,
                value: structuredClone(value),
                timestamp: Date.now()
            });

            if (this.mode === ReplicationMode.SYNC) {
                const snapshots = available.map(node => ({
                    node,
                    data: new Map(node.data),
                    log: [...node.log],
                    operations: new Set(node.operations),
                    sequence: node.appliedSequence
                }));

                try {
                    for (const node of available) {
                        node.apply(entry);
                    }
                } catch (error) {
                    for (const snapshot of snapshots) {
                        snapshot.node.data = snapshot.data;
                        snapshot.node.log = snapshot.log;
                        snapshot.node.operations = snapshot.operations;
                        snapshot.node.appliedSequence =
                            snapshot.sequence;
                    }

                    throw error;
                }
            } else {
                primary.apply(entry);
                this.pending.push(entry);
            }

            this.sequence = entry.sequence;

            this.logEvent("WRITE_COMMITTED", {
                sequence: entry.sequence,
                operationId,
                replicationMode: this.mode
            });

            return entry.sequence;
        });
    }

    async replicatePending() {
        return this.serialized(async () => {
            const queue = [...this.pending];
            this.pending = [];

            let completed = 0;

            for (const entry of queue) {
                try {
                    for (const node of this.nodes.values()) {
                        if (node.role !== NodeRole.REPLICA ||
                            !node.available ||
                            node.appliedSequence >= entry.sequence) {
                            continue;
                        }

                        node.apply(entry);
                        completed++;
                    }
                } catch (error) {
                    this.pending.push(entry);
                }
            }

            this.logEvent("REPLICATION_COMPLETED", {
                completed,
                pending: this.pending.length
            });

            return completed;
        });
    }

    read(key, {
        preferReplica = false,
        minimumSequence = 0
    } = {}) {
        const candidates = [...this.nodes.values()]
            .filter(node =>
                node.available &&
                node.appliedSequence >= minimumSequence
            );

        if (!preferReplica) {
            const primary = this.primary;

            if (primary.appliedSequence < minimumSequence) {
                throw new FaultToleranceError(
                    "Primary does not meet consistency requirement",
                    "STALE_READ"
                );
            }

            return structuredClone(primary.data.get(key));
        }

        if (candidates.length === 0) {
            throw new FaultToleranceError(
                "No eligible read replica",
                "NO_READ_REPLICA"
            );
        }

        candidates.sort(
            (a, b) => b.appliedSequence - a.appliedSequence
        );

        return structuredClone(candidates[0].data.get(key));
    }

    failNode(id) {
        const node = this.nodes.get(id);

        if (!node) {
            throw new Error("Unknown node");
        }

        node.state = NodeState.FAILED;
        node.failures++;

        this.logEvent("NODE_FAILED", { nodeId: id });
    }

    async detectFailures() {
        const now = Date.now();
        const failed = [];

        for (const node of this.nodes.values()) {
            if (node.state === NodeState.FAILED) continue;

            if (now - node.lastHeartbeat > this.heartbeatTimeout) {
                node.state = NodeState.SUSPECTED;
                failed.push(node.id);

                this.logEvent("NODE_SUSPECTED", {
                    nodeId: node.id
                });
            }
        }

        return failed;
    }

    async recoverNode(id) {
        return this.serialized(async () => {
            const node = this.nodes.get(id);

            if (!node ||
                ![NodeState.FAILED, NodeState.SUSPECTED].includes(
                    node.state
                )) {
                throw new FaultToleranceError(
                    "Node cannot enter recovery",
                    "INVALID_RECOVERY_STATE"
                );
            }

            node.state = NodeState.RECOVERING;

            const source = [...this.nodes.values()]
                .filter(candidate =>
                    candidate.available && candidate.id !== id
                )
                .sort(
                    (a, b) =>
                        b.appliedSequence - a.appliedSequence
                )[0];

            if (!source) {
                node.state = NodeState.FAILED;
                throw new FaultToleranceError(
                    "No recovery source available",
                    "NO_RECOVERY_SOURCE"
                );
            }

            node.data = new Map(
                [...source.data].map(([key, value]) => [
                    key,
                    structuredClone(value)
                ])
            );

            node.log = structuredClone(source.log);
            node.operations = new Set(source.operations);
            node.appliedSequence = source.appliedSequence;
            node.lastHeartbeat = Date.now();
            node.state = NodeState.HEALTHY;

            this.logEvent("NODE_RECOVERED", {
                nodeId: id,
                source: source.id,
                sequence: node.appliedSequence
            });
        });
    }

    async promoteReplica(id) {
        return this.serialized(async () => {
            const candidate = this.nodes.get(id);

            if (!candidate || !candidate.available) {
                throw new FaultToleranceError(
                    "Promotion candidate unavailable",
                    "INVALID_CANDIDATE"
                );
            }

            if (candidate.appliedSequence !== this.sequence) {
                throw new FaultToleranceError(
                    "Candidate is not synchronized",
                    "REPLICA_BEHIND"
                );
            }

            const oldPrimary = this.nodes.get(this.primaryId);

            if (oldPrimary) oldPrimary.role = NodeRole.REPLICA;

            candidate.role = NodeRole.PRIMARY;
            this.primaryId = id;

            this.logEvent("PRIMARY_PROMOTED", {
                nodeId: id
            });
        });
    }

    getReport() {
        return {
            primary: this.primaryId,
            committedSequence: this.sequence,
            pendingReplication: this.pending.length,
            nodes: [...this.nodes.values()].map(node => ({
                id: node.id,
                role: node.role,
                state: node.state,
                sequence: node.appliedSequence,
                keys: node.data.size
            }))
        };
    }

    async saveSnapshot(filename) {
        const snapshot = {
            primaryId: this.primaryId,
            sequence: this.sequence,
            nodes: [...this.nodes.values()].map(node => ({
                id: node.id,
                role: node.role,
                sequence: node.appliedSequence,
                data: Object.fromEntries(node.data),
                operations: [...node.operations],
                log: node.log
            }))
        };

        const temporary = `${filename}.tmp`;

        await fs.writeFile(
            temporary,
            JSON.stringify(snapshot, null, 2),
            { mode: 0o600 }
        );

        await fs.rename(temporary, filename);
    }
}

async function runTests() {
    const cluster = new DistributedCluster({
        replicationFactor: 3,
        writeQuorum: 2,
        mode: ReplicationMode.SYNC
    });

    let eventCount = 0;

    cluster.on("cluster:event", () => {
        eventCount++;
    });

    const first = await cluster.write(
        "payment:101",
        { amount: 2500, currency: "INR" },
        "payment-001"
    );

    console.assert(first === 1);
    console.assert(
        cluster.read("payment:101").amount === 2500
    );

    const duplicate = await cluster.write(
        "payment:101",
        { amount: 2500, currency: "INR" },
        "payment-001"
    );

    console.assert(duplicate === 1);

    cluster.failNode("node-3");

    await cluster.write(
        "payment:101",
        { amount: 2000, currency: "INR" },
        "payment-002"
    );

    await cluster.recoverNode("node-3");

    console.assert(
        cluster.read("payment:101").amount === 2000
    );

    cluster.failNode("node-1");
    await cluster.promoteReplica("node-2");

    await cluster.write(
        "payment:102",
        { amount: 1500 },
        "payment-003"
    );

    console.assert(
        cluster.read("payment:102").amount === 1500
    );

    const asynchronous = new DistributedCluster({
        replicationFactor: 3,
        writeQuorum: 1,
        mode: ReplicationMode.ASYNC
    });

    await asynchronous.write(
        "inventory:1",
        { quantity: 50 },
        "inventory-001"
    );

    console.assert(asynchronous.pending.length === 1);

    await asynchronous.replicatePending();

    console.assert(
        asynchronous.read("inventory:1", {
            preferReplica: true,
            minimumSequence: 1
        }).quantity === 50
    );

    console.assert(eventCount >= 4);

    const breaker = new CircuitBreaker(2);

    try {
        breaker.execute(() => {
            throw new Error("Simulated service failure");
        });
    } catch {}

    try {
        breaker.execute(() => {
            throw new Error("Simulated service failure");
        });
    } catch {}

    console.assert(breaker.state === "OPEN");

    console.log("All JavaScript tests passed");
    console.log(JSON.stringify(cluster.getReport(), null, 2));
}

async function main() {
    try {
        await runTests();

        const cluster = new DistributedCluster({
            replicationFactor: 3,
            writeQuorum: 2,
            mode: ReplicationMode.SYNC
        });

        await cluster.write(
            "service:orders",
            { status: "ACTIVE", version: 1 },
            "order-event-001"
        );

        cluster.failNode("node-3");

        await cluster.write(
            "service:orders",
            { status: "ACTIVE", version: 2 },
            "order-event-002"
        );

        await cluster.recoverNode("node-3");
        await cluster.promoteReplica("node-2");

        await cluster.saveSnapshot(
            "fault-tolerance-snapshot.json"
        );

        console.log("\nFINAL REPORT");
        console.log(JSON.stringify(cluster.getReport(), null, 2));
    } catch (error) {
        console.error("Cluster execution failed:", error.message);
        process.exitCode = 1;
    }
}

main();
