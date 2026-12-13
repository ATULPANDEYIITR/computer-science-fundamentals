import java.math.BigDecimal;
import java.math.RoundingMode;
import java.time.Instant;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.locks.ReentrantLock;

public class AcidTransactions {

    static class TransactionException extends RuntimeException {
        public TransactionException(String message) {
            super(message);
        }
    }

    static class Account {
        final int id;
        final String owner;
        long balanceCents;

        Account(int id, String owner, long balanceCents) {
            this.id = id;
            this.owner = owner;
            this.balanceCents = balanceCents;
        }

        Account copy() {
            return new Account(id, owner, balanceCents);
        }
    }

    record Transaction(
        String id,
        int source,
        int destination,
        long amountCents,
        String status,
        Instant timestamp
    ) {}

    static class Bank {

        private final Map<Integer, Account> accounts = new HashMap<>();
        private final List<Transaction> history = new ArrayList<>();
        private final ReentrantLock transactionLock =
            new ReentrantLock(true);

        Bank() {
            accounts.put(1, new Account(1, "Alice", 1_000_000));
            accounts.put(2, new Account(2, "Bob", 500_000));
        }

        private long toCents(BigDecimal amount) {
            if (amount == null || amount.signum() <= 0) {
                throw new IllegalArgumentException(
                    "Amount must be positive."
                );
            }

            try {
                return amount
                    .setScale(2, RoundingMode.UNNECESSARY)
                    .movePointRight(2)
                    .longValueExact();

            } catch (ArithmeticException exception) {
                throw new IllegalArgumentException(
                    "Invalid amount precision or range.",
                    exception
                );
            }
        }

        public long getBalance(int accountId) {
            transactionLock.lock();

            try {
                Account account = accounts.get(accountId);

                if (account == null) {
                    throw new TransactionException(
                        "Account not found."
                    );
                }

                return account.balanceCents;

            } finally {
                transactionLock.unlock();
            }
        }

        public Transaction transfer(
            int sourceId,
            int destinationId,
            BigDecimal amount,
            boolean simulateFailure
        ) {
            if (sourceId <= 0 || destinationId <= 0) {
                throw new IllegalArgumentException(
                    "Account IDs must be positive."
                );
            }

            if (sourceId == destinationId) {
                throw new IllegalArgumentException(
                    "Accounts must be different."
                );
            }

            long amountCents = toCents(amount);

            transactionLock.lock();

            // Snapshot for rollback.
            Map<Integer, Account> snapshot = new HashMap<>();

            try {
                for (var entry : accounts.entrySet()) {
                    snapshot.put(entry.getKey(), entry.getValue().copy());
                }

                Account source = accounts.get(sourceId);
                Account destination = accounts.get(destinationId);

                if (source == null || destination == null) {
                    throw new TransactionException(
                        "Account not found."
                    );
                }

                if (source.balanceCents < amountCents) {
                    throw new TransactionException(
                        "Insufficient funds."
                    );
                }

                if (destination.balanceCents >
                    Long.MAX_VALUE - amountCents) {
                    throw new ArithmeticException(
                        "Destination balance overflow."
                    );
                }

                // Debit.
                source.balanceCents -= amountCents;

                if (simulateFailure) {
                    throw new TransactionException(
                        "Simulated failure after debit."
                    );
                }

                // Credit.
                destination.balanceCents += amountCents;

                if (
                    source.balanceCents < 0 ||
                    destination.balanceCents < 0
                ) {
                    throw new TransactionException(
                        "Consistency constraint violated."
                    );
                }

                Transaction transaction = new Transaction(
                    UUID.randomUUID().toString(),
                    sourceId,
                    destinationId,
                    amountCents,
                    "COMMITTED",
                    Instant.now()
                );

                history.add(transaction);

                // Commit: preserve updated state.
                return transaction;

            } catch (RuntimeException exception) {
                // Rollback: restore the original snapshot.
                accounts.clear();
                accounts.putAll(snapshot);

                System.err.println(
                    "Transaction rolled back: " +
                    exception.getMessage()
                );

                throw exception;

            } finally {
                transactionLock.unlock();
            }
        }

        public void printBalances() {
            transactionLock.lock();

            try {
                accounts.values().stream()
                    .sorted((a, b) -> Integer.compare(a.id, b.id))
                    .forEach(account -> System.out.printf(
                        "%s: $%.2f%n",
                        account.owner,
                        account.balanceCents / 100.0
                    ));

            } finally {
                transactionLock.unlock();
            }
        }

        public void printHistory() {
            transactionLock.lock();

            try {
                history.forEach(System.out::println);

            } finally {
                transactionLock.unlock();
            }
        }
    }

    public static void main(String[] args) {
        Bank bank = new Bank();

        try {
            System.out.println("INITIAL BALANCES");
            bank.printBalances();

            System.out.println("\nSUCCESSFUL TRANSACTION");

            Transaction transaction = bank.transfer(
                1,
                2,
                new BigDecimal("500.00"),
                false
            );

            System.out.println("Committed: " + transaction);

            System.out.println("\nSIMULATED FAILURE");

            try {
                bank.transfer(
                    1,
                    2,
                    new BigDecimal("200.00"),
                    true
                );
            } catch (TransactionException exception) {
                System.out.println(
                    "Rollback confirmed: " + exception.getMessage()
                );
            }

            System.out.println("\nFINAL BALANCES");
            bank.printBalances();

            System.out.println("\nTRANSACTION HISTORY");
            bank.printHistory();

        } catch (RuntimeException exception) {
            System.err.println(
                "Application error: " + exception.getMessage()
            );

            System.exit(1);
        }
    }
}
