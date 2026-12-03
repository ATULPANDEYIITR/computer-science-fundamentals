import java.util.*;
import java.util.concurrent.atomic.AtomicLong;

/*
 * Time and Ordering in Distributed Systems
 *
 * Enterprise-oriented distributed event simulation.
 *
 * Java 17 features:
 * - Records
 * - Immutable domain objects
 * - Interfaces
 * - Enums
 * - Collections
 * - Streams
 * - Generics
 * - Custom exceptions
 * - Policy-based validation
 * - Explicit state transitions
 *
 * Compile:
 * javac DistributedTimeSystem.java
 *
 * Run:
 * java DistributedTimeSystem
 */

public class DistributedTimeSystem {

    enum EventType {
        LOCAL,
        SEND,
        RECEIVE
    }

    enum CausalRelation {
        BEFORE,
        AFTER,
        EQUAL,
        CONCURRENT
    }

    enum DeliveryStatus {
        PENDING,
        DELIVERED,
        REJECTED
    }

    static class DistributedSystemException extends RuntimeException {
        DistributedSystemException(String message) {
            super(message);
        }
    }

    record ClockConfiguration(
        double offset,
        double drift
    ) {
        ClockConfiguration {
            if (!Double.isFinite(offset) ||
                !Double.isFinite(drift) ||
                drift <= -1.0) {
                throw new IllegalArgumentException(
                    "Invalid clock configuration"
                );
            }
        }
    }

    record PhysicalTimestamp(
        String nodeId,
        double time
    ) {}

    static final class PhysicalClock {
        private final String nodeId;
        private double offset;
        private final double drift;

        PhysicalClock(
            String nodeId,
            ClockConfiguration configuration
        ) {
            this.nodeId = Objects.requireNonNull(nodeId);
            this.offset = configuration.offset();
            this.drift = configuration.drift();
        }

        synchronized PhysicalTimestamp read(double realTime) {
            if (!Double.isFinite(realTime) || realTime < 0) {
                throw new DistributedSystemException(
                    "Invalid physical time"
                );
            }

            return new PhysicalTimestamp(
                nodeId,
                realTime * (1.0 + drift) + offset
            );
        }

        synchronized void synchronize(double measuredOffset) {
            if (!Double.isFinite(measuredOffset)) {
                throw new DistributedSystemException(
                    "Invalid synchronization measurement"
                );
            }

            offset -= measuredOffset;
        }
    }

    static final class LamportClock {
        private long counter;

        synchronized long tick() {
            if (counter == Long.MAX_VALUE) {
                throw new DistributedSystemException(
                    "Lamport clock overflow"
                );
            }

            return ++counter;
        }

        synchronized long send() {
            return tick();
        }

        synchronized long receive(long remoteTimestamp) {
            if (remoteTimestamp < 0) {
                throw new DistributedSystemException(
                    "Invalid remote timestamp"
                );
            }

            counter = Math.max(counter, remoteTimestamp);

            return tick();
        }

        synchronized long current() {
            return counter;
        }
    }

    static final class VectorClock {
        private final String nodeId;
        private final Set<String> members;
        private final Map<String, Long> values;

        VectorClock(String nodeId, Collection<String> members) {
            this.nodeId = Objects.requireNonNull(nodeId);

            this.members = Collections.unmodifiableSet(
                new LinkedHashSet<>(members)
            );

            if (this.members.size() != members.size() ||
                !this.members.contains(nodeId)) {
                throw new DistributedSystemException(
                    "Invalid cluster membership"
                );
            }

            this.values = new LinkedHashMap<>();

            this.members.forEach(
                member -> values.put(member, 0L)
            );
        }

        synchronized Map<String, Long> tick() {
            long current = values.get(nodeId);

            if (current == Long.MAX_VALUE) {
                throw new DistributedSystemException(
                    "Vector clock overflow"
                );
            }

            values.put(nodeId, current + 1);

            return snapshot();
        }

        synchronized Map<String, Long> snapshot() {
            return Collections.unmodifiableMap(
                new LinkedHashMap<>(values)
            );
        }

        synchronized Map<String, Long> receive(
            Map<String, Long> remote
        ) {
            validate(remote);

            for (String member : members) {
                values.put(
                    member,
                    Math.max(
                        values.get(member),
                        remote.get(member)
                    )
                );
            }

            return tick();
        }

        private void validate(Map<String, Long> remote) {
            if (remote == null ||
                !remote.keySet().equals(members)) {
                throw new DistributedSystemException(
                    "Incompatible vector clock"
                );
            }

            for (long value : remote.values()) {
                if (value < 0) {
                    throw new DistributedSystemException(
                        "Negative vector component"
                    );
                }
            }
        }

        synchronized CausalRelation compare(
            VectorClock other
        ) {
            if (!members.equals(other.members)) {
                throw new DistributedSystemException(
                    "Different cluster membership"
                );
            }

            Map<String, Long> left = snapshot();
            Map<String, Long> right = other.snapshot();

            boolean less = false;
            boolean greater = false;

            for (String member : members) {
                long a = left.get(member);
                long b = right.get(member);

                if (a < b) less = true;
                if (a > b) greater = true;
            }

            if (!less && !greater) return CausalRelation.EQUAL;
            if (less && !greater) return CausalRelation.BEFORE;
            if (greater && !less) return CausalRelation.AFTER;

            return CausalRelation.CONCURRENT;
        }
    }

    record Message(
        String messageId,
        String sender,
        long lamportTime,
        Map<String, Long> vectorTime
    ) {
        Message {
            if (messageId == null || messageId.isBlank()) {
                throw new IllegalArgumentException("Message ID required");
            }

            Objects.requireNonNull(sender);

            if (lamportTime < 0) {
                throw new IllegalArgumentException("Invalid timestamp");
            }

            vectorTime = Map.copyOf(vectorTime);
        }
    }

    record DistributedEvent(
        String eventId,
        String nodeId,
        EventType eventType,
        double physicalTime,
        long lamportTime,
        Map<String, Long> vectorTime,
        String messageId
    ) {
        DistributedEvent {
            vectorTime = Map.copyOf(vectorTime);
        }
    }

    interface ClockPolicy {
        void validate(double physicalTime, long logicalTime);
    }

    static final class StandardClockPolicy implements ClockPolicy {
        @Override
        public void validate(double physicalTime, long logicalTime) {
            if (!Double.isFinite(physicalTime) ||
                logicalTime <= 0) {
                throw new DistributedSystemException(
                    "Event violates clock policy"
                );
            }
        }
    }

    static final class DistributedNode {
        private final String nodeId;
        private final PhysicalClock physicalClock;
        private final LamportClock lamportClock;
        private final VectorClock vectorClock;
        private final ClockPolicy policy;

        private final AtomicLong sequence = new AtomicLong();

        private final List<DistributedEvent> events =
            new ArrayList<>();

        DistributedNode(
            String nodeId,
            Collection<String> members,
            ClockConfiguration configuration,
            ClockPolicy policy
        ) {
            this.nodeId = nodeId;
            this.physicalClock = new PhysicalClock(
                nodeId,
                configuration
            );

            this.lamportClock = new LamportClock();

            this.vectorClock = new VectorClock(
                nodeId,
                members
            );

            this.policy = policy;
        }

        private synchronized DistributedEvent createEvent(
            EventType type,
            double realTime,
            String messageId
        ) {
            PhysicalTimestamp physical = physicalClock.read(realTime);

            long lamport = lamportClock.tick();

            Map<String, Long> vector = vectorClock.tick();

            policy.validate(physical.time(), lamport);

            DistributedEvent event = new DistributedEvent(
                nodeId + "-" + sequence.incrementAndGet(),
                nodeId,
                type,
                physical.time(),
                lamport,
                vector,
                messageId
            );

            events.add(event);
            return event;
        }

        synchronized DistributedEvent localEvent(double realTime) {
            return createEvent(EventType.LOCAL, realTime, null);
        }

        synchronized Message send(
            String messageId,
            double realTime
        ) {
            DistributedEvent event = createEvent(
                EventType.SEND,
                realTime,
                messageId
            );

            return new Message(
                messageId,
                nodeId,
                event.lamportTime(),
                event.vectorTime()
            );
        }

        synchronized DistributedEvent receive(
            Message message,
            double realTime
        ) {
            if (message.sender().equals(nodeId)) {
                throw new DistributedSystemException(
                    "Self-delivery is not supported"
                );
            }

            lamportClock.receive(message.lamportTime());
            vectorClock.receive(message.vectorTime());

            return createEvent(
                EventType.RECEIVE,
                realTime,
                message.messageId()
            );
        }

        synchronized List<DistributedEvent> events() {
            return List.copyOf(events);
        }

        String getNodeId() {
            return nodeId;
        }
    }

    static final class DeliveryPolicy {
        private final Set<String> deliveredMessages =
            new HashSet<>();

        synchronized void validate(Message message, String receiver) {
            if (message.sender().equals(receiver)) {
                throw new DistributedSystemException(
                    "Self-delivery rejected"
                );
            }

            String key = message.messageId() + ":" + receiver;

            if (deliveredMessages.contains(key)) {
                throw new DistributedSystemException(
                    "Duplicate message delivery"
                );
            }

            deliveredMessages.add(key);
        }
    }

    static final class DistributedEventService {
        private final Map<String, DistributedNode> nodes =
            new LinkedHashMap<>();

        private final DeliveryPolicy deliveryPolicy =
            new DeliveryPolicy();

        void register(DistributedNode node) {
            if (nodes.putIfAbsent(node.getNodeId(), node) != null) {
                throw new DistributedSystemException(
                    "Node already registered"
                );
            }
        }

        DistributedEvent deliver(
            Message message,
            String receiverId,
            double realTime
        ) {
            DistributedNode receiver = nodes.get(receiverId);

            if (receiver == null) {
                throw new DistributedSystemException(
                    "Unknown receiver"
                );
            }

            deliveryPolicy.validate(message, receiverId);

            return receiver.receive(message, realTime);
        }

        List<DistributedEvent> collectEvents() {
            return nodes.values()
                .stream()
                .flatMap(node -> node.events().stream())
                .toList();
        }

        List<DistributedEvent> orderedEvents() {
            return collectEvents()
                .stream()
                .sorted(
                    Comparator
                        .comparingLong(
                            DistributedEvent::lamportTime
                        )
                        .thenComparing(
                            DistributedEvent::nodeId
                        )
                        .thenComparing(
                            DistributedEvent::eventId
                        )
                )
                .toList();
        }

        Map<String, Long> eventCounts() {
            Map<String, Long> counts = new TreeMap<>();

            collectEvents().forEach(event ->
                counts.merge(
                    event.eventType().name(),
                    1L,
                    Long::sum
                )
            );

            return counts;
        }
    }

    public static void main(String[] args) {
        List<String> members = List.of("A", "B", "C");

        ClockPolicy policy = new StandardClockPolicy();

        DistributedNode a = new DistributedNode(
            "A",
            members,
            new ClockConfiguration(2.5, 0.0001),
            policy
        );

        DistributedNode b = new DistributedNode(
            "B",
            members,
            new ClockConfiguration(-1.5, -0.00005),
            policy
        );

        DistributedNode c = new DistributedNode(
            "C",
            members,
            new ClockConfiguration(0, 0),
            policy
        );

        DistributedEventService service =
            new DistributedEventService();

        service.register(a);
        service.register(b);
        service.register(c);

        a.localEvent(10.0);

        Message message = a.send("MSG-001", 11.0);

        b.localEvent(11.5);

        DistributedEvent received = service.deliver(
            message,
            "B",
            12.0
        );

        c.localEvent(13.0);

        System.out.println("MESSAGE DELIVERY");

        System.out.println(
            message.messageId() +
            " sender=" + message.sender() +
            " receiver=B"
        );

        System.out.println(
            "Receive Lamport timestamp: " +
            received.lamportTime()
        );

        VectorClock independentA = new VectorClock("A", members);
        VectorClock independentB = new VectorClock("B", members);

        independentA.tick();
        independentB.tick();

        System.out.println("\nCAUSALITY");

        System.out.println(
            "Independent events: " +
            independentA.compare(independentB)
        );

        VectorClock causalA = new VectorClock("A", members);
        VectorClock causalB = new VectorClock("B", members);

        causalA.tick();
        causalB.receive(causalA.snapshot());

        System.out.println(
            "Causal events: " +
            causalA.compare(causalB)
        );

        System.out.println("\nORDERED EVENTS");

        service.orderedEvents().forEach(event ->
            System.out.printf(
                "%-12s %-8s %-10s Physical=%.4f Lamport=%d Vector=%s%n",
                event.eventId(),
                event.nodeId(),
                event.eventType(),
                event.physicalTime(),
                event.lamportTime(),
                event.vectorTime()
            )
        );

        System.out.println("\nEVENT COUNTS");
        service.eventCounts().forEach(
            (type, count) ->
                System.out.println(type + ": " + count)
        );
    }
}
