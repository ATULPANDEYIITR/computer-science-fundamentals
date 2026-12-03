"use strict";

/*
 * Time and Ordering in Distributed Systems
 *
 * Implements a discrete-event distributed simulation using:
 * - Physical clocks with offset and drift
 * - Lamport logical clocks
 * - Vector clocks
 * - Asynchronous message delivery
 * - Event queues
 * - Causal ordering
 * - Concurrent event detection
 * - Clock synchronization
 *
 * Runtime: Node.js 18+
 */

const { EventEmitter } = require("node:events");
const fs = require("node:fs/promises");

class ClockError extends Error {}
class MessageError extends Error {}

function validateTimestamp(value) {
    if (!Number.isSafeInteger(value) || value < 0) {
        throw new ClockError("Timestamp must be a non-negative safe integer");
    }
}

class PhysicalClock {
    constructor(nodeId, offset = 0, drift = 0) {
        if (!nodeId) throw new ClockError("Node ID required");

        this.nodeId = nodeId;
        this.offset = offset;
        this.drift = drift;
    }

    read(realTime) {
        if (!Number.isFinite(realTime) || realTime < 0) {
            throw new ClockError("Invalid real time");
        }

        return realTime * (1 + this.drift) + this.offset;
    }

    synchronize(observedOffset) {
        if (!Number.isFinite(observedOffset)) {
            throw new ClockError("Invalid clock offset");
        }

        this.offset -= observedOffset;
    }
}

class LamportClock {
    constructor(nodeId) {
        this.nodeId = nodeId;
        this.counter = 0;
    }

    tick() {
        return ++this.counter;
    }

    send() {
        return this.tick();
    }

    receive(remoteTimestamp) {
        validateTimestamp(remoteTimestamp);

        this.counter = Math.max(
            this.counter,
            remoteTimestamp
        ) + 1;

        return this.counter;
    }
}

class VectorClock {
    constructor(nodeId, members) {
        if (!members.includes(nodeId)) {
            throw new ClockError("Node not in cluster");
        }

        if (new Set(members).size !== members.length) {
            throw new ClockError("Duplicate node IDs");
        }

        this.nodeId = nodeId;
        this.members = Object.freeze([...members]);
        this.values = new Map(
            members.map(id => [id, 0])
        );
    }

    tick() {
        this.values.set(
            this.nodeId,
            this.values.get(this.nodeId) + 1
        );

        return this.snapshot();
    }

    snapshot() {
        return Object.fromEntries(this.values);
    }

    receive(remote) {
        if (!remote || typeof remote !== "object") {
            throw new ClockError("Invalid vector clock");
        }

        for (const node of this.members) {
            if (!Number.isSafeInteger(remote[node]) ||
                remote[node] < 0) {
                throw new ClockError("Invalid vector component");
            }
        }

        if (Object.keys(remote).length !== this.members.length) {
            throw new ClockError("Vector dimension mismatch");
        }

        for (const node of this.members) {
            this.values.set(
                node,
                Math.max(this.values.get(node), remote[node])
            );
        }

        return this.tick();
    }

    compare(other) {
        if (this.members.join("|") !== other.members.join("|")) {
            throw new ClockError("Incompatible vector clocks");
        }

        let less = false;
        let greater = false;

        for (const node of this.members) {
            const a = this.values.get(node);
            const b = other.values.get(node);

            if (a < b) less = true;
            if (a > b) greater = true;
        }

        if (!less && !greater) return "EQUAL";
        if (less && !greater) return "BEFORE";
        if (greater && !less) return "AFTER";

        return "CONCURRENT";
    }
}

class DistributedNode extends EventEmitter {
    constructor(id, members, options = {}) {
        super();

        this.id = id;
        this.physical = new PhysicalClock(
            id,
            options.offset || 0,
            options.drift || 0
        );

        this.lamport = new LamportClock(id);
        this.vector = new VectorClock(id, members);
        this.events = [];
        this.sequence = 0;
    }

    record(type, realTime, messageId = null) {
        const event = Object.freeze({
            id: `${this.id}-${++this.sequence}`,
            nodeId: this.id,
            type,
            physicalTime: this.physical.read(realTime),
            lamportTime: this.lamport.tick(),
            vectorTime: this.vector.tick(),
            messageId
        });

        this.events.push(event);
        this.emit("event", event);

        return event;
    }

    createMessage(messageId, realTime) {
        if (!messageId) {
            throw new MessageError("Message ID required");
        }

        const event = this.record(
            "SEND",
            realTime,
            messageId
        );

        return Object.freeze({
            messageId,
            sender: this.id,
            lamportTime: event.lamportTime,
            vectorTime: event.vectorTime
        });
    }

    receiveMessage(message, realTime) {
        if (!message || !message.messageId ||
            !message.vectorTime) {
            throw new MessageError("Malformed message");
        }

        if (message.sender === this.id) {
            throw new MessageError("Self-delivery is not supported");
        }

        this.lamport.receive(message.lamportTime);
        this.vector.receive(message.vectorTime);

        const event = Object.freeze({
            id: `${this.id}-${++this.sequence}`,
            nodeId: this.id,
            type: "RECEIVE",
            physicalTime: this.physical.read(realTime),
            lamportTime: this.lamport.tick(),
            vectorTime: this.vector.tick(),
            messageId: message.messageId
        });

        this.events.push(event);
        this.emit("event", event);

        return event;
    }
}

class MessageBroker extends EventEmitter {
    constructor() {
        super();
        this.queue = [];
        this.delivered = new Set();
    }

    enqueue(message, receiver, deliveryTime) {
        if (!Number.isFinite(deliveryTime) || deliveryTime < 0) {
            throw new MessageError("Invalid delivery time");
        }

        this.queue.push({
            message,
            receiver,
            deliveryTime
        });

        this.queue.sort(
            (a, b) => a.deliveryTime - b.deliveryTime
        );
    }

    async deliverAll() {
        while (this.queue.length > 0) {
            const item = this.queue.shift();
            const key = `${item.message.messageId}:${item.receiver.id}`;

            if (this.delivered.has(key)) {
                continue;
            }

            // Simulate asynchronous transport.
            await new Promise(resolve => setImmediate(resolve));

            try {
                const event = item.receiver.receiveMessage(
                    item.message,
                    item.deliveryTime
                );

                this.delivered.add(key);
                this.emit("delivered", event);
            } catch (error) {
                this.emit("deliveryError", {
                    message: item.message.messageId,
                    error: error.message
                });
            }
        }
    }
}

class DistributedCluster {
    constructor(nodes) {
        this.nodes = new Map(
            nodes.map(node => [node.id, node])
        );

        this.broker = new MessageBroker();

        this.broker.on("delivered", event => {
            console.log("Delivered:", event.id);
        });

        this.broker.on("deliveryError", error => {
            console.error("Delivery failure:", error);
        });
    }

    allEvents() {
        return [...this.nodes.values()]
            .flatMap(node => node.events);
    }

    orderedEvents() {
        return this.allEvents().sort((a, b) =>
            a.lamportTime - b.lamportTime ||
            a.nodeId.localeCompare(b.nodeId) ||
            a.id.localeCompare(b.id)
        );
    }

    async save(filename) {
        const data = JSON.stringify(
            this.allEvents(),
            null,
            2
        );

        await fs.writeFile(filename, data, {
            encoding: "utf8",
            mode: 0o600
        });
    }
}

async function main() {
    const members = ["A", "B", "C"];

    const a = new DistributedNode("A", members, {
        offset: 2.5,
        drift: 0.0001
    });

    const b = new DistributedNode("B", members, {
        offset: -1.5,
        drift: -0.00005
    });

    const c = new DistributedNode("C", members);

    const cluster = new DistributedCluster([a, b, c]);

    a.record("LOCAL", 10);

    const message = a.createMessage("MSG-001", 11);

    b.record("LOCAL", 11.5);

    cluster.broker.enqueue(message, b, 12);

    c.record("LOCAL", 13);

    await cluster.broker.deliverAll();

    console.log("\nLAMPORT ORDER");

    for (const event of cluster.orderedEvents()) {
        console.log(
            event.id,
            event.type,
            event.lamportTime,
            event.vectorTime
        );
    }

    const independentA = new VectorClock("A", members);
    const independentB = new VectorClock("B", members);

    independentA.tick();
    independentB.tick();

    console.log(
        "\nConcurrent:",
        independentA.compare(independentB)
    );

    console.log(
        "\nPhysical clock:",
        a.physical.read(100)
    );

    await cluster.save("distributed-events.json");
}

main().catch(error => {
    console.error("Simulation failed:", error.message);
    process.exitCode = 1;
});
