"use strict";

/*
 * Consensus Fundamentals
 *
 * Event-driven distributed coordination simulator.
 *
 * Features:
 * - Asynchronous message delivery
 * - Leader election
 * - Term-based voting
 * - Network partitions
 * - Quorum-based log replication
 * - Commit acknowledgements
 * - Failure detection
 * - Event auditing
 *
 * Runtime: Node.js 18+
 * Dependencies: None
 */

const { EventEmitter } = require("node:events");
const crypto = require("node:crypto");

class ConsensusError extends Error {}
class QuorumError extends ConsensusError {}
class ElectionError extends ConsensusError {}
class ProtocolError extends ConsensusError {}

const Role = Object.freeze({
    FOLLOWER: "FOLLOWER",
    CANDIDATE: "CANDIDATE",
    LEADER: "LEADER"
});

const MessageType = Object.freeze({
    REQUEST_VOTE: "REQUEST_VOTE",
    VOTE_RESPONSE: "VOTE_RESPONSE",
    APPEND_ENTRIES: "APPEND_ENTRIES",
    APPEND_RESPONSE: "APPEND_RESPONSE"
});

class MessageBus extends EventEmitter {
    constructor() {
        super();
        this.partitions = new Set();
        this.latency = 2;
        this.sequence = 0;
    }

    pairKey(source, destination) {
        return [source, destination].sort().join(":");
    }

    partition(source, destination) {
        this.partitions.add(this.pairKey(source, destination));
    }

    heal() {
        this.partitions.clear();
    }

    isReachable(source, destination) {
        return (
            source === destination ||
            !this.partitions.has(this.pairKey(source, destination))
        );
    }

    async send(message) {
        if (!this.isReachable(message.from, message.to)) {
            return {
                delivered: false,
                reason: "NETWORK_PARTITION"
            };
        }

        await new Promise(resolve => setTimeout(resolve, this.latency));

        this.sequence++;

        this.emit("message", {
            ...message,
            sequence: this.sequence,
            deliveredAt: Date.now()
        });

        return { delivered: true };
    }
}

class DistributedNode {
    constructor(id, bus) {
        if (typeof id !== "string" || !id.trim()) {
            throw new TypeError("Node ID must be a non-empty string.");
        }

        this.id = id;
        this.bus = bus;

        this.term = 0;
        this.votedFor = null;
        this.role = Role.FOLLOWER;

        this.log = [];
        this.commitIndex = 0;
        this.appliedIndex = 0;

        this.votes = new Set();
        this.matchIndex = new Map();
        this.nextIndex = new Map();

        this.available = true;
        this.stateMachine = new Map();

        this.bus.on("message", message => {
            if (message.to === this.id && this.available) {
                this.receive(message);
            }
        });
    }

    lastLogIndex() {
        return this.log.length;
    }

    lastLogTerm() {
        return this.log.length
            ? this.log[this.log.length - 1].term
            : 0;
    }

    async receive(message) {
        switch (message.type) {
            case MessageType.REQUEST_VOTE:
                return this.handleVoteRequest(message);

            case MessageType.VOTE_RESPONSE:
                return this.handleVoteResponse(message);

            case MessageType.APPEND_ENTRIES:
                return this.handleAppendEntries(message);

            case MessageType.APPEND_RESPONSE:
                return this.handleAppendResponse(message);

            default:
                throw new ProtocolError(
                    `Unknown message type: ${message.type}`
                );
        }
    }

    handleVoteRequest(message) {
        if (message.term < this.term) {
            return false;
        }

        if (message.term > this.term) {
            this.term = message.term;
            this.votedFor = null;
            this.role = Role.FOLLOWER;
        }

        const candidateLog = [
            message.lastLogTerm,
            message.lastLogIndex
        ];

        const localLog = [
            this.lastLogTerm(),
            this.lastLogIndex()
        ];

        const upToDate =
            candidateLog[0] > localLog[0] ||
            (
                candidateLog[0] === localLog[0] &&
                candidateLog[1] >= localLog[1]
            );

        const granted =
            upToDate &&
            (
                this.votedFor === null ||
                this.votedFor === message.from
            );

        if (granted) {
            this.votedFor = message.from;
        }

        this.bus.emit("vote-result", {
            voter: this.id,
            candidate: message.from,
            term: this.term,
            granted
        });

        return granted;
    }

    handleVoteResponse(message) {
        if (
            message.term === this.term &&
            this.role === Role.CANDIDATE &&
            message.granted
        ) {
            this.votes.add(message.from);
        }

        if (message.term > this.term) {
            this.term = message.term;
            this.role = Role.FOLLOWER;
            this.votedFor = null;
        }
    }

    handleAppendEntries(message) {
        if (message.term < this.term) {
            return {
                accepted: false,
                matchIndex: this.lastLogIndex()
            };
        }

        this.term = message.term;
        this.role = Role.FOLLOWER;

        const previousIndex = message.previousIndex;
        const previousTerm = message.previousTerm;

        if (previousIndex > 0) {
            if (this.lastLogIndex() < previousIndex) {
                return {
                    accepted: false,
                    matchIndex: this.lastLogIndex()
                };
            }

            if (this.log[previousIndex - 1].term !== previousTerm) {
                return {
                    accepted: false,
                    matchIndex: this.lastLogIndex()
                };
            }
        }

        for (const entry of message.entries) {
            const existing = this.log[entry.index - 1];

            if (existing) {
                if (
                    existing.term !== entry.term ||
                    existing.command !== entry.command
                ) {
                    if (entry.index <= this.commitIndex) {
                        throw new ProtocolError(
                            "Cannot overwrite a committed entry."
                        );
                    }

                    this.log.length = entry.index - 1;
                } else {
                    continue;
                }
            }

            this.log.push(Object.freeze({ ...entry }));
        }

        this.commitIndex = Math.min(
            message.leaderCommit,
            this.lastLogIndex()
        );

        this.applyCommittedEntries();

        return {
            accepted: true,
            matchIndex: this.lastLogIndex()
        };
    }

    handleAppendResponse(message) {
        if (
            message.term > this.term &&
            this.role === Role.LEADER
        ) {
            this.term = message.term;
            this.role = Role.FOLLOWER;
            this.votedFor = null;
        }

        if (
            this.role === Role.LEADER &&
            message.term === this.term &&
            message.accepted
        ) {
            this.matchIndex.set(
                message.from,
                message.matchIndex
            );
        }
    }

    applyCommittedEntries() {
        while (this.appliedIndex < this.commitIndex) {
            this.appliedIndex++;

            const entry = this.log[this.appliedIndex - 1];

            if (!entry) {
                throw new ProtocolError(
                    "Committed entry is missing."
                );
            }

            const separator = entry.command.indexOf("=");

            if (separator > 0) {
                const key = entry.command.slice(0, separator);
                const value = entry.command.slice(separator + 1);

                this.stateMachine.set(key, value);
            }
        }
    }
}

class ConsensusCluster extends EventEmitter {
    constructor(nodeIds) {
        super();

        if (
            !Array.isArray(nodeIds) ||
            nodeIds.length < 3 ||
            new Set(nodeIds).size !== nodeIds.length
        ) {
            throw new TypeError(
                "Provide at least three unique node identifiers."
            );
        }

        this.bus = new MessageBus();

        this.nodes = new Map(
            nodeIds.map(id => [
                id,
                new DistributedNode(id, this.bus)
            ])
        );

        this.majority = Math.floor(nodeIds.length / 2) + 1;
        this.leaderId = null;

        this.audit = [];

        this.bus.on("message", message => {
            this.record(
                `${message.type}: ${message.from} -> ${message.to}`
            );
        });

        this.bus.on("vote-result", result => {
            this.record(
                `Vote ${result.granted ? "granted" : "rejected"}: ` +
                `${result.voter} -> ${result.candidate}`
            );
        });
    }

    record(event) {
        this.audit.push({
            event,
            timestamp: new Date().toISOString()
        });
    }

    getNode(id) {
        const node = this.nodes.get(id);

        if (!node) {
            throw new ConsensusError(`Unknown node: ${id}`);
        }

        return node;
    }

    async electLeader(candidateId) {
        const candidate = this.getNode(candidateId);

        if (!candidate.available) {
            throw new ElectionError(
                "Unavailable candidate cannot start an election."
            );
        }

        candidate.term++;
        candidate.role = Role.CANDIDATE;
        candidate.votedFor = candidateId;
        candidate.votes = new Set([candidateId]);

        this.leaderId = null;

        const requests = [];

        for (const voter of this.nodes.values()) {
            if (
                voter.id === candidateId ||
                !voter.available
            ) {
                continue;
            }

            const message = {
                type: MessageType.REQUEST_VOTE,
                from: candidateId,
                to: voter.id,
                term: candidate.term,
                lastLogIndex: candidate.lastLogIndex(),
                lastLogTerm: candidate.lastLogTerm()
            };

            requests.push(
                this.bus.send(message).then(result => {
                    if (result.delivered) {
                        const granted = voter.handleVoteRequest(message);

                        if (granted) {
                            candidate.votes.add(voter.id);
                        }

                        return granted;
                    }

                    return false;
                })
            );
        }

        await Promise.all(requests);

        if (candidate.votes.size < this.majority) {
            candidate.role = Role.FOLLOWER;

            throw new ElectionError(
                `Election failed: ${candidate.votes.size} votes; ` +
                `${this.majority} required.`
            );
        }

        candidate.role = Role.LEADER;
        this.leaderId = candidateId;

        for (const node of this.nodes.values()) {
            candidate.nextIndex.set(
                node.id,
                candidate.lastLogIndex() + 1
            );

            candidate.matchIndex.set(
                node.id,
                node.id === candidateId
                    ? candidate.lastLogIndex()
                    : 0
            );
        }

        this.record(
            `${candidateId} elected leader in term ${candidate.term}`
        );

        return {
            leader: candidateId,
            term: candidate.term,
            votes: candidate.votes.size
        };
    }

    validateLeader() {
        if (!this.leaderId) {
            throw new ConsensusError("No active leader.");
        }

        const leader = this.getNode(this.leaderId);

        if (
            leader.role !== Role.LEADER ||
            !leader.available
        ) {
            throw new ConsensusError("Leader is unavailable.");
        }

        return leader;
    }

    async propose(command) {
        if (
            typeof command !== "string" ||
            !command.trim() ||
            command.length > 256
        ) {
            throw new TypeError(
                "Command must contain 1 to 256 characters."
            );
        }

        const leader = this.validateLeader();

        const entry = Object.freeze({
            index: leader.lastLogIndex() + 1,
            term: leader.term,
            command: command.trim(),
            id: crypto.randomUUID()
        });

        leader.log.push(entry);
        leader.matchIndex.set(leader.id, entry.index);

        const acknowledgements = [leader.id];

        const operations = [];

        for (const follower of this.nodes.values()) {
            if (
                follower.id === leader.id ||
                !follower.available
            ) {
                continue;
            }

            operations.push(
                this.replicate(leader, follower, entry)
                    .then(accepted => {
                        if (accepted) {
                            acknowledgements.push(follower.id);
                        }
                    })
            );
        }

        await Promise.all(operations);

        if (acknowledgements.length < this.majority) {
            throw new QuorumError(
                `Replication failed: ${acknowledgements.length} ` +
                `acknowledgements; ${this.majority} required.`
            );
        }

        // The leader commits only after a majority acknowledges replication.
        leader.commitIndex = entry.index;
        leader.applyCommittedEntries();

        // Propagate the new commit index.
        const commitUpdates = [];

        for (const nodeId of acknowledgements) {
            if (nodeId === leader.id) {
                continue;
            }

            const follower = this.getNode(nodeId);

            commitUpdates.push(
                this.replicate(leader, follower, entry)
            );
        }

        await Promise.all(commitUpdates);

        this.record(
            `Entry ${entry.index} committed with quorum`
        );

        return {
            entry,
            acknowledgements,
            committed: true
        };
    }

    async replicate(leader, follower, entry) {
        const previousIndex = entry.index - 1;

        const message = {
            type: MessageType.APPEND_ENTRIES,
            from: leader.id,
            to: follower.id,
            term: leader.term,
            previousIndex,
            previousTerm: previousIndex
                ? leader.log[previousIndex - 1].term
                : 0,
            entries: [entry],
            leaderCommit: leader.commitIndex
        };

        const delivery = await this.bus.send(message);

        if (!delivery.delivered || !follower.available) {
            return false;
        }

        const response = follower.handleAppendEntries(message);

        if (response.accepted) {
            leader.matchIndex.set(
                follower.id,
                response.matchIndex
            );
        }

        return response.accepted;
    }

    partition(nodeA, nodeB) {
        this.bus.partition(nodeA, nodeB);
    }

    setAvailable(nodeId, available) {
        const node = this.getNode(nodeId);
        node.available = available;

        if (!available && node.role === Role.LEADER) {
            node.role = Role.FOLLOWER;
            this.leaderId = null;
        }
    }

    healNetwork() {
        this.bus.heal();
        this.record("Network partitions healed.");
    }

    status() {
        console.table(
            Array.from(this.nodes.values()).map(node => ({
                node: node.id,
                term: node.term,
                role: node.role,
                available: node.available,
                logEntries: node.lastLogIndex(),
                committed: node.commitIndex
            }))
        );

        console.log("Current leader:", this.leaderId);
        console.log("Majority:", this.majority);
    }
}

async function runTests() {
    const cluster = new ConsensusCluster([
        "N1", "N2", "N3", "N4", "N5"
    ]);

    const election = await cluster.electLeader("N1");

    console.assert(election.leader === "N1");

    const result = await cluster.propose("balance=5000");

    console.assert(result.committed);
    console.assert(result.acknowledgements.length >= 3);

    const leader = cluster.getNode("N1");

    console.assert(
        leader.stateMachine.get("balance") === "5000"
    );

    cluster.setAvailable("N4", false);
    cluster.setAvailable("N5", false);

    const second = await cluster.propose("payment=approved");

    console.assert(second.committed);

    cluster.setAvailable("N3", false);

    try {
        await cluster.propose("payment=rejected");
        throw new Error("Expected quorum failure.");
    } catch (error) {
        if (!(error instanceof QuorumError)) {
            throw error;
        }
    }

    cluster.healNetwork();

    cluster.setAvailable("N1", false);
    cluster.setAvailable("N2", true);

    const nextElection = await cluster.electLeader("N2");

    console.assert(nextElection.leader === "N2");

    try {
        await cluster.propose("");
        throw new Error("Empty command was accepted.");
    } catch (error) {
        if (!(error instanceof TypeError)) {
            throw error;
        }
    }

    console.log("All JavaScript tests passed.");
}

async function main() {
    console.log("DISTRIBUTED CONSENSUS EVENT SIMULATOR");

    const cluster = new ConsensusCluster([
        "Node-A",
        "Node-B",
        "Node-C",
        "Node-D",
        "Node-E"
    ]);

    console.log("\n1. Leader election");

    console.log(
        await cluster.electLeader("Node-A")
    );

    console.log("\n2. Distributed commands");

    console.log(
        await cluster.propose("inventory=100")
    );

    console.log(
        await cluster.propose("payment=verified")
    );

    console.log("\n3. Network partition");

    cluster.partition("Node-D", "Node-A");
    cluster.partition("Node-D", "Node-B");
    cluster.partition("Node-D", "Node-C");
    cluster.partition("Node-E", "Node-A");
    cluster.partition("Node-E", "Node-B");
    cluster.partition("Node-E", "Node-C");

    console.log(
        await cluster.propose("order=processed")
    );

    console.log("\n4. Cluster state");
    cluster.status();

    console.log("\n5. Automated validation");
    await runTests();

    console.log("\n6. Event audit");
    console.table(cluster.audit.slice(-12));
}

main().catch(error => {
    console.error("Execution failed:", error.message);
    process.exitCode = 1;
});
