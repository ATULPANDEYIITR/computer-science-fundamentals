"use strict";

/**
 * Concurrency Control Analyzer
 * Node.js 18+
 *
 * Features:
 * - Lock compatibility
 * - Two-Phase Locking validation
 * - Conflict serializability
 * - Dirty-read detection
 * - Non-repeatable-read detection
 * - Isolation-level analysis
 * - MVCC version visibility
 */

const IsolationLevel = Object.freeze({
    READ_UNCOMMITTED: "READ_UNCOMMITTED",
    READ_COMMITTED: "READ_COMMITTED",
    REPEATABLE_READ: "REPEATABLE_READ",
    SERIALIZABLE: "SERIALIZABLE"
});

class ConcurrencyAnalyzer {
    constructor(isolation = IsolationLevel.SERIALIZABLE) {
        if (!Object.values(IsolationLevel).includes(isolation)) {
            throw new Error("Invalid isolation level");
        }

        this.isolation = isolation;
        this.history = [];
        this.transactions = new Set();
        this.committed = new Set();
        this.aborted = new Set();
        this.warnings = [];
        this.versions = new Map();
    }

    addOperation(transaction, action, item = null, value = null) {
        if (
            typeof transaction !== "string" ||
            transaction.length === 0 ||
            transaction.length > 100
        ) {
            throw new Error("Invalid transaction identifier");
        }

        action = String(action).toUpperCase();

        if (!["R", "W", "C", "A"].includes(action)) {
            throw new Error("Invalid operation");
        }

        if (
            ["R", "W"].includes(action) &&
            (typeof item !== "string" || item.length === 0 || item.length > 100)
        ) {
            throw new Error("Invalid data item");
        }

        if (action === "W" && !Number.isSafeInteger(value)) {
            throw new Error("Write requires a safe integer");
        }

        if (
            this.committed.has(transaction) ||
            this.aborted.has(transaction)
        ) {
            throw new Error("Transaction already terminated");
        }

        this.history.push({
            transaction,
            action,
            item,
            value
        });

        this.transactions.add(transaction);
    }

    buildPrecedenceGraph() {
        const graph = new Map();

        for (const transaction of this.transactions) {
            graph.set(transaction, new Set());
        }

        const previous = new Map();

        for (const operation of this.history) {
            if (!["R", "W"].includes(operation.action)) continue;

            const operations = previous.get(operation.item) || [];

            for (const old of operations) {
                if (old.transaction === operation.transaction) continue;

                if (old.action === "W" || operation.action === "W") {
                    graph.get(old.transaction).add(operation.transaction);
                }
            }

            operations.push(operation);
            previous.set(operation.item, operations);
        }

        return graph;
    }

    checkSerializability(graph) {
        const indegree = new Map();

        for (const transaction of graph.keys()) {
            indegree.set(transaction, 0);
        }

        for (const neighbors of graph.values()) {
            for (const neighbor of neighbors) {
                indegree.set(neighbor, indegree.get(neighbor) + 1);
            }
        }

        const queue = [];

        for (const [transaction, degree] of indegree) {
            if (degree === 0) queue.push(transaction);
        }

        const order = [];

        while (queue.length > 0) {
            const current = queue.shift();
            order.push(current);

            for (const neighbor of graph.get(current)) {
                const degree = indegree.get(neighbor) - 1;
                indegree.set(neighbor, degree);

                if (degree === 0) queue.push(neighbor);
            }
        }

        return {
            serializable: order.length === graph.size,
            serialOrder: order.length === graph.size ? order : []
        };
    }

    detectDirtyReads() {
        const writers = new Map();
        const violations = [];

        this.history.forEach((operation, position) => {
            if (operation.action === "W") {
                writers.set(operation.item, operation.transaction);
            }

            if (operation.action === "R") {
                const writer = writers.get(operation.item);

                if (
                    writer &&
                    writer !== operation.transaction &&
                    !this.committed.has(writer)
                ) {
                    violations.push({
                        reader: operation.transaction,
                        writer,
                        item: operation.item,
                        position
                    });
                }
            }

            if (operation.action === "C") {
                this.committed.add(operation.transaction);
            }

            if (operation.action === "A") {
                this.aborted.add(operation.transaction);
            }
        });

        return violations;
    }

    detectNonrepeatableReads() {
        const reads = new Map();
        const violations = [];

        this.history.forEach((operation, position) => {
            if (operation.action === "R") {
                if (!reads.has(operation.transaction)) {
                    reads.set(operation.transaction, new Set());
                }

                reads.get(operation.transaction).add(operation.item);
            }

            if (operation.action === "W") {
                for (const [transaction, items] of reads) {
                    if (
                        transaction !== operation.transaction &&
                        items.has(operation.item)
                    ) {
                        violations.push({
                            transaction,
                            item: operation.item,
                            position
                        });
                    }
                }
            }
        });

        return violations;
    }

    checkTwoPhaseLocking() {
        const held = new Map();
        const released = new Set();
        const violations = [];

        for (let i = 0; i < this.history.length; i++) {
            const operation = this.history[i];

            if (!["R", "W"].includes(operation.action)) continue;

            const transaction = operation.transaction;
            const item = operation.item;
            const mode = operation.action === "W" ? "X" : "S";

            if (!held.has(transaction)) held.set(transaction, new Map());

            const locks = held.get(transaction);

            if (locks.has(item)) {
                if (locks.get(item) === "X" || locks.get(item) === mode) {
                    continue;
                }
            }

            if (released.has(transaction)) {
                violations.push({
                    transaction,
                    item,
                    position: i
                });
            }

            locks.set(item, mode);
        }

        return {
            compliant: violations.length === 0,
            violations
        };
    }

    checkLockCompatibility() {
        const locks = new Map();
        const violations = [];

        this.history.forEach((operation, position) => {
            if (!["R", "W"].includes(operation.action)) return;

            const item = operation.item;
            const transaction = operation.transaction;
            const requested = operation.action === "W" ? "X" : "S";

            if (!locks.has(item)) locks.set(item, new Map());

            const owners = locks.get(item);

            for (const [owner, mode] of owners) {
                if (owner === transaction) continue;

                if (requested === "X" || mode === "X") {
                    violations.push({
                        position,
                        transaction,
                        conflictingTransaction: owner,
                        item
                    });
                }
            }

            owners.set(transaction, requested);
        });

        return {
            compatible: violations.length === 0,
            violations
        };
    }

    addVersion(item, value, committedAt) {
        if (
            typeof item !== "string" ||
            !Number.isSafeInteger(value) ||
            !Number.isSafeInteger(committedAt) ||
            committedAt < 0
        ) {
            throw new Error("Invalid MVCC version");
        }

        if (!this.versions.has(item)) {
            this.versions.set(item, []);
        }

        const versions = this.versions.get(item);

        if (
            versions.length > 0 &&
            committedAt <= versions[versions.length - 1].committedAt
        ) {
            throw new Error("Commit timestamps must increase");
        }

        versions.push({ value, committedAt });
    }

    readSnapshot(item, snapshotTimestamp) {
        if (!Number.isSafeInteger(snapshotTimestamp) || snapshotTimestamp < 0) {
            throw new Error("Invalid snapshot timestamp");
        }

        const versions = this.versions.get(item) || [];

        let low = 0;
        let high = versions.length - 1;
        let result = null;

        while (low <= high) {
            const mid = Math.floor((low + high) / 2);

            if (versions[mid].committedAt <= snapshotTimestamp) {
                result = versions[mid];
                low = mid + 1;
            } else {
                high = mid - 1;
            }
        }

        return result;
    }

    analyze() {
        const graph = this.buildPrecedenceGraph();
        const dirtyReads = this.detectDirtyReads();
        const repeatedReads = this.detectNonrepeatableReads();

        const isolationChecks = {
            preventsDirtyReads:
                this.isolation !== IsolationLevel.READ_UNCOMMITTED,

            preventsNonrepeatableReads: [
                IsolationLevel.REPEATABLE_READ,
                IsolationLevel.SERIALIZABLE
            ].includes(this.isolation),

            preventsPhantoms:
                this.isolation === IsolationLevel.SERIALIZABLE
        };

        if (dirtyReads.length && isolationChecks.preventsDirtyReads) {
            this.warnings.push("Dirty reads violate the selected isolation level");
        }

        if (
            repeatedReads.length &&
            isolationChecks.preventsNonrepeatableReads
        ) {
            this.warnings.push("Potential non-repeatable reads detected");
        }

        return {
            isolation: this.isolation,
            transactions: [...this.transactions],
            serializability: this.checkSerializability(graph),
            twoPhaseLocking: this.checkTwoPhaseLocking(),
            lockCompatibility: this.checkLockCompatibility(),
            dirtyReads,
            nonrepeatableReads: repeatedReads,
            isolationChecks,
            precedenceGraph: Object.fromEntries(
                [...graph].map(([key, value]) => [key, [...value]])
            ),
            warnings: this.warnings
        };
    }
}

function main() {
    const analyzer = new ConcurrencyAnalyzer(
        IsolationLevel.SERIALIZABLE
    );

    const schedule = [
        ["T1", "W", "ACCOUNT_A", 500],
        ["T2", "R", "ACCOUNT_A", null],
        ["T1", "C", null, null],
        ["T2", "W", "ACCOUNT_B", 300],
        ["T2", "C", null, null]
    ];

    for (const operation of schedule) {
        analyzer.addOperation(...operation);
    }

    analyzer.addVersion("ACCOUNT_A", 1000, 1);
    analyzer.addVersion("ACCOUNT_A", 500, 2);

    console.log("CONCURRENCY CONTROL ANALYSIS");
    console.log(JSON.stringify(analyzer.analyze(), null, 2));

    console.log(
        "MVCC snapshot:",
        analyzer.readSnapshot("ACCOUNT_A", 1)
    );
}

main();
