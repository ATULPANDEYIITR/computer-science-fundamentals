import java.util.*;
import java.util.function.Supplier;

/* Day 114: a small test runner for unit, integration and regression examples. */
class Day114SoftwareTesting {
    record TestCase(String name, String level, Runnable check) {}

    static double orderTotal(List<Double> prices, double discount, double tax) {
        if (prices == null || prices.isEmpty() ||
                prices.stream().anyMatch(p -> p == null || !Double.isFinite(p) || p < 0))
            throw new IllegalArgumentException("At least one valid price is required");
        if (!Double.isFinite(discount) || !Double.isFinite(tax) ||
                discount < 0 || discount > 1 || tax < 0 || tax > 1)
            throw new IllegalArgumentException("Rates must be within 0..1");
        double subtotal = prices.stream().mapToDouble(Double::doubleValue).sum();
        return Math.round(subtotal * (1 - discount) * (1 + tax) * 100.0) / 100.0;
    }

    static void equal(double actual, double expected) {
        if (Math.abs(actual - expected) > 0.000001)
            throw new AssertionError("Expected " + expected + ", received " + actual);
    }

    static void throwsExpected(Class<? extends Throwable> type, Runnable action) {
        try { action.run(); }
        catch (Throwable error) {
            if (type.isInstance(error)) return;
            throw new AssertionError("Expected " + type.getSimpleName() +
                    ", received " + error.getClass().getSimpleName());
        }
        throw new AssertionError("Expected exception was not thrown");
    }

    public static void main(String[] args) {
        List<TestCase> tests = List.of(
            new TestCase("one item total", "UNIT", () -> equal(orderTotal(List.of(100.0),0,0),100)),
            new TestCase("discount and tax", "UNIT", () -> equal(orderTotal(List.of(100.0),.1,.18),106.2)),
            new TestCase("reject empty order", "UNIT",
                    () -> throwsExpected(IllegalArgumentException.class, () -> orderTotal(List.of(),0,0))),
            new TestCase("reject invalid discount", "UNIT",
                    () -> throwsExpected(IllegalArgumentException.class, () -> orderTotal(List.of(10.0),1.5,0))),
            new TestCase("combine line items", "INTEGRATION",
                    () -> equal(orderTotal(List.of(20.0,30.0,50.0),.1,0),90)),
            new TestCase("zero discount regression", "REGRESSION",
                    () -> equal(orderTotal(List.of(12.34,7.66),0,0),20))
        );
        int passed = 0, failed = 0;
        for (TestCase test : tests) {
            try {
                test.check().run();
                passed++;
                System.out.println("PASS [" + test.level() + "] " + test.name());
            } catch (Throwable error) {
                failed++;
                System.out.println("FAIL [" + test.level() + "] " +
                        test.name() + ": " + error.getMessage());
            }
        }
        System.out.printf("Summary: %d passed, %d failed, %d total%n",
                passed, failed, tests.size());
        if (failed > 0) System.exit(1);
    }
}
