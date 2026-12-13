#include <iostream>
#include <unordered_map>
#include <vector>
#include <string>
#include <stdexcept>
#include <mutex>
#include <iomanip>
#include <cstdint>
#include <limits>
#include <utility>

using namespace std;

class TransactionError : public runtime_error {
public:
    explicit TransactionError(const string& message)
        : runtime_error(message) {}
};

struct Account {
    int id;
    string owner;
    int64_t balanceCents;
};

struct Transaction {
    int id;
    int source;
    int destination;
    int64_t amountCents;
    string status;
};

class Bank {
private:
    unordered_map<int, Account> accounts;
    vector<Transaction> history;
    mutex transactionMutex;
    int nextTransactionId = 1;

    static int64_t toCents(double amount) {
        if (!isfinite(amount) || amount <= 0) {
            throw invalid_argument("Amount must be positive and finite.");
        }

        long double scaled = static_cast<long double>(amount) * 100.0L;

        if (scaled > numeric_limits<int64_t>::max()) {
            throw overflow_error("Amount exceeds supported range.");
        }

        int64_t cents = static_cast<int64_t>(round(scaled));

        if (fabsl(scaled - cents) > 1e-7L) {
            throw invalid_argument(
                "Amount cannot contain more than two decimal places."
            );
        }

        return cents;
    }

public:
    Bank() {
        accounts.emplace(1, Account{1, "Alice", 1000000});
        accounts.emplace(2, Account{2, "Bob", 500000});
    }

    double getBalance(int accountId) {
        lock_guard<mutex> guard(transactionMutex);

        auto it = accounts.find(accountId);

        if (it == accounts.end()) {
            throw TransactionError("Account not found.");
        }

        return static_cast<double>(it->second.balanceCents) / 100.0;
    }

    int transfer(
        int sourceId,
        int destinationId,
        double amount,
        bool simulateFailure = false
    ) {
        if (sourceId <= 0 || destinationId <= 0) {
            throw invalid_argument("Account IDs must be positive.");
        }

        if (sourceId == destinationId) {
            throw invalid_argument("Accounts must be different.");
        }

        int64_t amountCents = toCents(amount);

        lock_guard<mutex> guard(transactionMutex);

        // Preserve state for rollback.
        auto originalAccounts = accounts;

        try {
            auto source = accounts.find(sourceId);
            auto destination = accounts.find(destinationId);

            if (
                source == accounts.end() ||
                destination == accounts.end()
            ) {
                throw TransactionError("Account not found.");
            }

            if (source->second.balanceCents < amountCents) {
                throw TransactionError("Insufficient funds.");
            }

            if (
                destination->second.balanceCents >
                numeric_limits<int64_t>::max() - amountCents
            ) {
                throw overflow_error("Destination balance overflow.");
            }

            // Debit.
            source->second.balanceCents -= amountCents;

            if (simulateFailure) {
                throw TransactionError(
                    "Simulated failure after debit."
                );
            }

            // Credit.
            destination->second.balanceCents += amountCents;

            // Consistency checks.
            if (
                source->second.balanceCents < 0 ||
                destination->second.balanceCents < 0
            ) {
                throw TransactionError(
                    "Account consistency constraint violated."
                );
            }

            int transactionId = nextTransactionId++;

            history.push_back(Transaction{
                transactionId,
                sourceId,
                destinationId,
                amountCents,
                "COMMITTED"
            });

            // Commit: state changes and transaction record are retained.
            return transactionId;

        } catch (...) {
            // Rollback: restore the complete account snapshot.
            accounts.swap(originalAccounts);
            throw;
        }
    }

    void printBalances() {
        lock_guard<mutex> guard(transactionMutex);

        for (const auto& entry : accounts) {
            cout << entry.second.owner << ": $"
                 << fixed << setprecision(2)
                 << entry.second.balanceCents / 100.0
                 << '\n';
        }
    }

    void printHistory() {
        lock_guard<mutex> guard(transactionMutex);

        for (const auto& transaction : history) {
            cout << "Transaction ID: " << transaction.id
                 << ", From: " << transaction.source
                 << ", To: " << transaction.destination
                 << ", Amount: $"
                 << fixed << setprecision(2)
                 << transaction.amountCents / 100.0
                 << ", Status: " << transaction.status
                 << '\n';
        }
    }
};

int main() {
    try {
        Bank bank;

        cout << "INITIAL BALANCES\n";
        bank.printBalances();

        cout << "\nSUCCESSFUL TRANSACTION\n";

        int id = bank.transfer(1, 2, 500.00);

        cout << "Transaction committed. ID: " << id << '\n';

        cout << "\nSIMULATED FAILURE\n";

        try {
            bank.transfer(1, 2, 200.00, true);
        } catch (const exception& error) {
            cout << "Rollback confirmed: "
                 << error.what() << '\n';
        }

        cout << "\nFINAL BALANCES\n";
        bank.printBalances();

        cout << "\nTRANSACTION HISTORY\n";
        bank.printHistory();

    } catch (const exception& error) {
        cerr << "Application error: " << error.what() << '\n';
        return 1;
    }

    return 0;
}
