/* Day 115: a simple circuit breaker state machine. */
import java.util.function.Supplier;

class Day115SoftwareArchitecture {
    enum State { CLOSED, OPEN, HALF_OPEN }

    static final class CircuitBreaker {
        final int threshold;
        final long resetTimeout;
        int failures;
        long openedAt;
        State state = State.CLOSED;

        CircuitBreaker(int threshold, long resetTimeout) {
            if (threshold < 1 || resetTimeout < 1)
                throw new IllegalArgumentException("Threshold and timeout must be positive");
            this.threshold = threshold;
            this.resetTimeout = resetTimeout;
        }

        String call(Supplier<String> operation, long now) {
            if (state == State.OPEN) {
                if (now - openedAt < resetTimeout)
                    throw new IllegalStateException("Circuit is OPEN; request rejected");
                state = State.HALF_OPEN;
            }
            try {
                String result = operation.get();
                state = State.CLOSED;
                failures = 0;
                return result;
            } catch (RuntimeException error) {
                if (state == State.HALF_OPEN) {
                    state = State.OPEN;
                    openedAt = now;
                } else if (++failures >= threshold) {
                    state = State.OPEN;
                    openedAt = now;
                }
                throw error;
            }
        }
    }

    static String paymentService(boolean healthy) {
        if (!healthy) throw new IllegalStateException("Payment provider unavailable");
        return "payment-authorized";
    }

    public static void main(String[] args) {
        CircuitBreaker breaker = new CircuitBreaker(2, 10);
        long[] times = {0, 1, 5, 12};
        boolean[] health = {false, false, true, true};
        for (int i = 0; i < times.length; i++) {
            final boolean available = health[i];
            try {
                String result = breaker.call(() -> paymentService(available), times[i]);
                System.out.println(times[i] + " " + result + " " + breaker.state);
            } catch (RuntimeException error) {
                System.out.println(times[i] + " " + error.getMessage() + " " + breaker.state);
            }
        }
        System.out.println("Final breaker state: " + breaker.state);
    }
}
