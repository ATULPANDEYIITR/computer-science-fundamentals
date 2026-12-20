import java.util.*;

/* Day 112: requirements traceability and a gated software lifecycle. */
class Day112SoftwareEngineeringFundamentals {
    enum State { PROPOSED, APPROVED, DESIGNED, IMPLEMENTED, TESTED, RELEASED }
    record Requirement(String id, String description, String testId, int priority) {}

    static final class DeliveryItem {
        final String name;
        final List<Requirement> requirements;
        final Map<String, Boolean> results = new HashMap<>();
        final List<State> history = new ArrayList<>();
        State state = State.PROPOSED;

        DeliveryItem(String name, List<Requirement> requirements) {
            if (name == null || name.isBlank() || requirements.isEmpty())
                throw new IllegalArgumentException("Name and requirements required");
            Set<String> ids = new HashSet<>();
            for (Requirement req : requirements) {
                if (req.id().isBlank() || req.description().isBlank() ||
                        req.testId().isBlank() || req.priority() < 1 ||
                        req.priority() > 5 || !ids.add(req.id()))
                    throw new IllegalArgumentException("Invalid or duplicate requirement");
            }
            this.name = name;
            this.requirements = List.copyOf(requirements);
            history.add(state);
        }

        void recordTest(String testId, boolean passed) {
            if (requirements.stream().noneMatch(req -> req.testId().equals(testId)))
                throw new IllegalArgumentException("Test is not linked to a requirement");
            results.put(testId, passed);
        }

        void advance() {
            State target = switch (state) {
                case PROPOSED -> State.APPROVED;
                case APPROVED -> State.DESIGNED;
                case DESIGNED -> State.IMPLEMENTED;
                case IMPLEMENTED -> State.TESTED;
                case TESTED -> State.RELEASED;
                case RELEASED -> throw new IllegalStateException("Already released");
            };
            if (target == State.TESTED || target == State.RELEASED) {
                for (Requirement req : requirements) {
                    if (!Boolean.TRUE.equals(results.get(req.testId())))
                        throw new IllegalStateException("All linked tests must pass");
                }
            }
            state = target;
            history.add(state);
        }

        long traceabilityGaps() {
            return requirements.stream().filter(req -> req.testId().isBlank()).count();
        }
    }

    public static void main(String[] args) {
        DeliveryItem item = new DeliveryItem("Reporting service", List.of(
                new Requirement("REQ-01", "Secure sign-in", "TEST-AUTH-01", 5),
                new Requirement("REQ-02", "Export a report", "TEST-REPORT-02", 3)
        ));
        item.advance(); item.advance(); item.advance();
        item.recordTest("TEST-AUTH-01", true);
        item.recordTest("TEST-REPORT-02", true);
        item.advance(); item.advance();
        System.out.println("Lifecycle: " + item.history);
        System.out.println("Traceability gaps: " + item.traceabilityGaps());
        try {
            item.advance();
        } catch (IllegalStateException expected) {
            System.out.println("Expected gate: " + expected.getMessage());
        }
    }
}
