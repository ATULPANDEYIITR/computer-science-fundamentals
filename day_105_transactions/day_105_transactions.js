"use strict";

/*
 * ACID Transactions Demonstration
 * Node.js 18+
 *
 * Demonstrates transaction lifecycle, commit, rollback,
 * atomicity, consistency, isolation and durability.
 *
 * Uses an in-memory transactional database model.
 */

const { randomUUID } = require("node:crypto");

class TransactionError extends Error {}

class AccountNotFoundError extends TransactionError {}

class InsufficientFundsError extends TransactionError {}

class TransactionManager {
    constructor() {
        this.accounts = new Map([
            [1, { id: 1, owner: "Alice", balance: 10000.00 }],
            [2, { id: 2, owner: "Bob", balance: 5000.00 }]
        ]);

        this.history = [];
        this.mutex = Promise.resolve();
    }

    validateAmount(amount) {
        if (
            typeof amount !== "number" ||
            !Number.isFinite(amount) ||
            amount <= 0
        ) {
            throw new TypeError("Amount must be a positive finite number.");
        }

        if (!Number.isSafeInteger(Math.round(amount * 100))) {
            throw new RangeError("Amount exceeds supported precision.");
        }

        if (Math.abs(amount * 100 - Math.round(amount * 100)) > 1e-8) {
            throw new RangeError("Maximum two decimal places are allowed.");
        }

        return Math.round(amount * 100);
    }

    async acquireLock() {
        let release;

        const previous = this.mutex;

        this.mutex = new Promise(resolve => {
            release = resolve;
        });

        await previous;

        return release;
    }

    async transfer(sourceId, destinationId, amount, options = {}) {
        if (
            !Number.isSafeInteger(sourceId) ||
            !Number.isSafeInteger(destinationId) ||
            sourceId <= 0 ||
            destinationId <= 0
        ) {
            throw new TypeError("Account IDs must be positive integers.");
        }

        if (sourceId === destinationId) {
            throw new TransactionError(
                "Source and destination must differ."
            );
        }

        const amountCents = this.validateAmount(amount);
        const release = await this.acquireLock();

        const transactionId = randomUUID();

        // Snapshot provides rollback capability.
        const snapshot = new Map(
            [...this.accounts.entries()].map(
                ([id, account]) => [id, { ...account }]
            )
        );

        try {
            const source = this.accounts.get(sourceId);
            const destination = this.accounts.get(destinationId);

            if (!source || !destination) {
                throw new AccountNotFoundError("Account not found.");
            }

            const sourceCents = Math.round(source.balance * 100);
            const destinationCents = Math.round(destination.balance * 100);

            if (sourceCents < amountCents) {
                throw new InsufficientFundsError(
                    "Insufficient account balance."
                );
            }

            // Debit operation.
            source.balance = (sourceCents - amountCents) / 100;

            if (options.simulateFailure === true) {
                throw new TransactionError(
                    "Simulated failure after debit."
                );
            }

            // Credit operation.
            destination.balance =
                (destinationCents + amountCents) / 100;

            if (
                source.balance < 0 ||
                destination.balance < 0 ||
                !Number.isFinite(source.balance) ||
                !Number.isFinite(destination.balance)
            ) {
                throw new TransactionError(
                    "Account consistency constraint violated."
                );
            }

            const transaction = Object.freeze({
                id: transactionId,
                sourceId,
                destinationId,
                amount: amountCents / 100,
                status: "COMMITTED",
                timestamp: new Date().toISOString()
            });

            this.history.push(transaction);

            // Commit: changes become visible after successful completion.
            return transaction;

        } catch (error) {
            // Rollback: restore the original snapshot.
            this.accounts = snapshot;

            console.error(
                `Transaction ${transactionId} rolled back: ${error.message}`
            );

            throw error;

        } finally {
            release();
        }
    }

    getBalance(accountId) {
        const account = this.accounts.get(accountId);

        if (!account) {
            throw new AccountNotFoundError("Account not found.");
        }

        return account.balance;
    }

    getHistory() {
        return [...this.history];
    }
}

async function main() {
    const bank = new TransactionManager();

    console.log("INITIAL BALANCES");
    console.log("Alice:", bank.getBalance(1));
    console.log("Bob:", bank.getBalance(2));

    console.log("\nSUCCESSFUL TRANSACTION");

    try {
        const transaction = await bank.transfer(
            1,
            2,
            500
        );

        console.log("Committed:", transaction);
    } catch (error) {
        console.error(error.message);
    }

    console.log("\nSIMULATED FAILURE");

    try {
        await bank.transfer(
            1,
            2,
            200,
            { simulateFailure: true }
        );
    } catch (error) {
        console.log("Rollback confirmed:", error.message);
    }

    console.log("\nFINAL BALANCES");
    console.log("Alice:", bank.getBalance(1));
    console.log("Bob:", bank.getBalance(2));

    console.log("\nTRANSACTION HISTORY");
    console.table(bank.getHistory());
}

main().catch(error => {
    console.error("Application error:", error.message);
    process.exitCode = 1;
});
