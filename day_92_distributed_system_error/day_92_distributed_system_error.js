"use strict";

const crypto = require("node:crypto");
const { EventEmitter } = require("node:events");

const NodeState = Object.freeze({
    ACTIVE: "ACTIVE",
    SUSPECTED: "SUSPECTED",
    FAILED: "FAILED",
    RECOVERING: "RECOVERING"
});

const DeliveryState = Object.freeze({
    PENDING: "PENDING",
    DELIVERED: "DELIVERED",
    DEAD_LETTER: "DEAD_LETTER"
});

class DistributedError extends Error {}

class ValidationError extends DistributedError {}

class NodeUnavailableError extends DistributedError {}

class QuorumError extends DistributedError {}

function validatePayload(payload) {
    if (
        payload === null ||
        typeof payload !== "object" ||
        Array.isArray(payload)
    ) {
        throw new ValidationError("Payload must be an object");
    }

    const serialized = JSON.stringify(payload);

    if (Buffer.byteLength(serialized, "utf8") > 65536) {
        throw new ValidationError("Payload exceeds 64 KB");
    }
}

class DistributedNode extends EventEmitter {
    constructor(id, address) {
        super();

        if (!id || !address) {
            throw new ValidationError("Node ID and address are required");
        }

        this.id = id;
        this.address = address;
        this.state = NodeState.ACTIVE;
        this.lastHeartbeat = Date.now();
        this.inbox = [];
        this.processed = new Map();
    }

    heartbeat() {
        if (
            this.state === NodeState.FAILED ||
            this.state === NodeState.RECOVERING
        ) {
            return;
        }

        this.lastHeartbeat = Date.now();
        this.state = NodeState.ACTIVE;
        this.emit("heartbeat", this.id);
    }

    receive(message) {
        if (this.state !== NodeState.ACTIVE) {
            throw new NodeUnavailableError(
                `Node ${this.id} is unavailable`
            );
        }

        if (this.processed.has(message.id)) {
            this.emit("duplicate", message.id);
            return false;
        }

        this.inbox.push(message);
        this.emit("message", message);
        return true;
    }

    process() {
        if (this.state !== NodeState.ACTIVE) {
            return 0;
        }

        let count = 0;

        while (this.inbox.length > 0) {
            const message = this.inbox.shift();

            if (this.processed.has(message.id)) {
                continue;
            }

            this.processed.set(message.id, {
                payload: message.payload,
                processedAt: Date.now()
            });

            this.emit("processed", message.id);
            count++;
        }

        return count;
    }

    fail() {
        this.state = NodeState.FAILED;
        this.emit("failed", this.id);
    }

    recover() {
        this.state = NodeState.RECOVERING;
        this.lastHeartbeat = Date.now();
        this.state = NodeState.ACTIVE;
        this.emit("recovered", this.id);
    }
}

class AsyncMessageBroker extends EventEmitter {
    constructor({ maxRetries = 3 } = {}) {
        super();

        if (!Number.isInteger(maxRetries) || maxRetries < 0) {
            throw new ValidationError("Invalid retry limit");
        }

        this.maxRetries = maxRetries;
        this.queue = [];
        this.deadLetters = [];
    }

    publish(sender, receiverId, payload) {
        validatePayload(payload);

        if (sender.state !== NodeState.ACTIVE) {
            throw new NodeUnavailableError("Sender is unavailable");
        }

        const message = Object.freeze({
            id: crypto.randomUUID(),
            senderId: sender.id,
            receiverId,
            payload: structuredClone(payload),
            createdAt: Date.now()
        });

        this.queue.push({
            message,
            attempts: 0,
            state: DeliveryState.PENDING
        });

        this.emit("published", message);
        return message.id;
    }

    async flush(nodes) {
        // Process a bounded snapshot to avoid an infinite retry loop.
        const batch = this.queue.splice(0);

        for (const item of batch) {
            const receiver = nodes.get(item.message.receiverId);

            if (!receiver) {
                item.state = DeliveryState.DEAD_LETTER;
                this.deadLetters.push(item);
                this.emit("deadLetter", item);
                continue;
            }

            try {
                item.attempts++;
                receiver.receive(item.message);
                item.state = DeliveryState.DELIVERED;
                this.emit("delivered", item.message.id);

            } catch (error) {
                if (!(error instanceof NodeUnavailableError)) {
                    throw error;
                }

                if (item.attempts <= this.maxRetries) {
                    this.queue.push(item);
                    this.emit("retry", {
                        messageId: item.message.id,
                        attempt: item.attempts
                    });
                } else {
                    item.state = DeliveryState.DEAD_LETTER;
                    this.deadLetters.push(item);
                    this.emit("deadLetter", item);
                }
            }

            // Yield control to the event loop between deliveries.
            await new Promise(resolve => setImmediate(resolve));
        }
    }
}

class FailureDetector {
    constructor(timeoutMs = 10000) {
        if (!Number.isFinite(timeoutMs) || timeoutMs <= 0) {
            throw new ValidationError("Timeout must be positive");
        }

        this.timeoutMs = timeoutMs;
    }

    inspect(nodes, now = Date.now()) {
        const report = new Map();

        for (const node of nodes.values()) {
            if (
                node.state === NodeState.FAILED ||
                node.state === NodeState.RECOVERING
            ) {
                report.set(node.id, node.state);
                continue;
            }

            if (now - node.lastHeartbeat > this.timeoutMs) {
                node.state = NodeState.SUSPECTED;
            }

            report.set(node.id, node.state);
        }

        return report;
    }
}

class ReplicatedStore {
    constructor(nodes, replicationFactor = 3) {
        if (!Number.isInteger(replicationFactor) || replicationFactor < 1) {
            throw new ValidationError("Invalid replication factor");
        }

        this.nodes = nodes;
        this.replicationFactor = replicationFactor;
        this.replicas = new Map();
        this.version = 0;
    }

    getRequired(level, replicaCount) {
        switch (level) {
            case "ONE":
                return 1;
            case "QUORUM":
                return Math.floor(replicaCount / 2) + 1;
            case "ALL":
                return replicaCount;
            default:
                throw new ValidationError("Unknown consistency level");
        }
    }

    placement(key) {
        return [...this.nodes.values()]
            .sort((a, b) => {
                const hashA = crypto
                    .createHash("sha256")
                    .update(`${key}:${a.id}`)
                    .digest("hex");

                const hashB = crypto
                    .createHash("sha256")
                    .update(`${key}:${b.id}`)
                    .digest("hex");

                return hashA.localeCompare(hashB);
            })
            .slice(0, Math.min(this.replicationFactor, this.nodes.size));
    }

    write(key, value, consistency = "QUORUM") {
        if (typeof key !== "string" || !key.trim() || key.length > 256) {
            throw new ValidationError("Invalid key");
        }

        const replicas = this.placement(key);
        const required = this.getRequired(consistency, replicas.length);

        const active = replicas.filter(
            node => node.state === NodeState.ACTIVE
        );

        if (active.length < required) {
            throw new QuorumError(
                `Need ${required} acknowledgements; received ${active.length}`
            );
        }

        const version = ++this.version;
        const record = Object.freeze({
            key,
            value: structuredClone(value),
            version,
            checksum: crypto
                .createHash("sha256")
                .update(JSON.stringify(value))
                .digest("hex")
        });

        for (const node of active) {
            if (!this.replicas.has(node.id)) {
                this.replicas.set(node.id, new Map());
            }

            this.replicas.get(node.id).set(key, record);
        }

        return {
            ...record,
            acknowledgements: active.map(node => node.id),
            required
        };
    }

    read(key) {
        const candidates = [];

        for (const [nodeId, records] of this.replicas) {
            const node = this.nodes.get(nodeId);
            const record = records.get(key);

            if (node?.state === NodeState.ACTIVE && record) {
                candidates.push(record);
            }
        }

        if (candidates.length === 0) {
            return null;
        }

        return candidates.reduce(
            (latest, current) =>
                current.version > latest.version ? current : latest
        );
    }

    repair(key) {
        const latest = this.read(key);

        if (!latest) {
            return 0;
        }

        let count = 0;

        for (const node of this.nodes.values()) {
            if (node.state !== NodeState.ACTIVE) {
                continue;
            }

            if (!this.replicas.has(node.id)) {
                this.replicas.set(node.id, new Map());
            }

            const records = this.replicas.get(node.id);
            const current = records.get(key);

            if (!current || current.version < latest.version) {
                records.set(key, latest);
                count++;
            }
        }

        return count;
    }
}

class DistributedCluster {
    constructor() {
        this.nodes = new Map();
        this.broker = new AsyncMessageBroker({ maxRetries: 3 });
        this.failureDetector = new FailureDetector();
        this.store = null;

        this.broker.on("retry", event => {
            console.warn("Delivery retry:", event);
        });

        this.broker.on("deadLetter", item => {
            console.error("Dead letter:", item.message.id);
        });
    }

    addNode(id, address) {
        if (this.nodes.has(id)) {
            throw new ValidationError(`Duplicate node: ${id}`);
        }

        const node = new DistributedNode(id, address);
        this.nodes.set(id, node);

        this.store = new ReplicatedStore(
            this.nodes,
            Math.min(3, this.nodes.size)
        );

        return node;
    }

    status() {
        const states = Object.fromEntries(
            [...this.nodes.values()].map(node => [node.id, node.state])
        );

        return {
            total: this.nodes.size,
            active: [...this.nodes.values()].filter(
                node => node.state === NodeState.ACTIVE
            ).length,
            states,
            pending: this.broker.queue.length,
            deadLetters: this.broker.deadLetters.length
        };
    }
}

async function runDemo() {
    const cluster = new DistributedCluster();

    for (let i = 1; i <= 4; i++) {
        cluster.addNode(`node-${i}`, `10.0.0.${i}:9000`);
    }

    console.log("Initial cluster:", cluster.status());

    const messageId = cluster.broker.publish(
        cluster.nodes.get("node-1"),
        "node-2",
        { operation: "CREATE", customerId: 101 }
    );

    await cluster.broker.flush(cluster.nodes);

    const receiver = cluster.nodes.get("node-2");
    console.log("Processed:", receiver.process());
    console.log("Duplicate accepted:", receiver.receive({
        id: messageId,
        payload: { operation: "CREATE", customerId: 101 }
    }));

    const result = cluster.store.write(
        "customer-101",
        { name: "Ananya", balance: 5000 },
        "QUORUM"
    );

    console.log("Write result:", result);
    console.log("Read result:", cluster.store.read("customer-101"));

    cluster.nodes.get("node-4").fail();

    try {
        cluster.store.write("customer-102", { name: "Rahul" }, "ALL");
    } catch (error) {
        console.log("Expected quorum failure:", error.message);
    }

    cluster.broker.publish(
        cluster.nodes.get("node-1"),
        "node-4",
        { operation: "UPDATE", customerId: 101 }
    );

    await cluster.broker.flush(cluster.nodes);
    console.log("Messages awaiting retry:", cluster.broker.queue.length);

    cluster.nodes.get("node-4").recover();
    await cluster.broker.flush(cluster.nodes);
    cluster.nodes.get("node-4").process();

    console.log("Replica repairs:", cluster.store.repair("customer-101"));

    console.log(
        "Failure detection:",
        Object.fromEntries(cluster.failureDetector.inspect(cluster.nodes))
    );

    console.log("Final cluster:", cluster.status());
}

async function runTests() {
    const cluster = new DistributedCluster();

    for (let i = 1; i <= 3; i++) {
        cluster.addNode(`test-${i}`, `127.0.0.${i}`);
    }

    const id = cluster.broker.publish(
        cluster.nodes.get("test-1"),
        "test-2",
        { valid: true }
    );

    await cluster.broker.flush(cluster.nodes);

    const node = cluster.nodes.get("test-2");

    if (node.process() !== 1 || node.process() !== 0) {
        throw new Error("Idempotency test failed");
    }

    if (!node.processed.has(id)) {
        throw new Error("Message delivery test failed");
    }

    cluster.store.write("key", "value", "QUORUM");

    if (cluster.store.read("key").value !== "value") {
        throw new Error("Replication test failed");
    }

    cluster.nodes.get("test-3").fail();

    let quorumFailed = false;

    try {
        cluster.store.write("key-2", 10, "ALL");
    } catch (error) {
        quorumFailed = error instanceof QuorumError;
    }

    if (!quorumFailed) {
        throw new Error("Quorum enforcement test failed");
    }

    let validationFailed = false;

    try {
        validatePayload([]);
    } catch (error) {
        validationFailed = true;
    }

    if (!validationFailed) {
        throw new Error("Payload validation test failed");
    }

    console.log("All JavaScript tests passed.");
}

(async () => {
    try {
        await runDemo();
        await runTests();
    } catch (error) {
        console.error("Distributed system failure:", error);
        process.exitCode = 1;
    }
})();
