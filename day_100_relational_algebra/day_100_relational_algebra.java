import java.util.*;
import java.util.function.Predicate;
import java.util.stream.Collectors;

/*
 * RELATIONAL ALGEBRA ENTERPRISE ENGINE
 *
 * Java 17
 *
 * Features:
 * - Immutable relation records
 * - Typed tuple values
 * - Schema validation
 * - Selection and projection
 * - Natural joins
 * - Union, intersection and difference
 * - Composable query execution
 * - Explicit operation errors
 */

public class RelationalAlgebraEngine {

    public static final class RelationalException
            extends RuntimeException {
        public RelationalException(String message) {
            super(message);
        }
    }

    public static final class SchemaException
            extends RelationalException {
        public SchemaException(String message) {
            super(message);
        }
    }

    public record Tuple(List<Object> values) {
        public Tuple {
            Objects.requireNonNull(values, "Tuple values");

            values = Collections.unmodifiableList(
                    new ArrayList<>(values)
            );

            if (values.stream().anyMatch(Objects::isNull)) {
                throw new RelationalException(
                        "NULL tuple values are not supported."
                );
            }
        }

        public Object get(int index) {
            return values.get(index);
        }
    }

    public record Relation(
            List<String> schema,
            Set<Tuple> tuples
    ) {
        public Relation {
            Objects.requireNonNull(schema, "Schema");
            Objects.requireNonNull(tuples, "Tuples");

            schema = List.copyOf(schema);

            if (schema.isEmpty()) {
                throw new SchemaException(
                        "A relation requires attributes."
                );
            }

            if (schema.stream().anyMatch(
                    name -> name == null || name.isBlank()
            )) {
                throw new SchemaException(
                        "Attribute names cannot be empty."
                );
            }

            if (new HashSet<>(schema).size() != schema.size()) {
                throw new SchemaException(
                        "Duplicate attributes are prohibited."
                );
            }

            LinkedHashSet<Tuple> normalized = new LinkedHashSet<>();

            for (Tuple tuple : tuples) {
                if (tuple.values().size() != schema.size()) {
                    throw new SchemaException(
                            "Tuple cardinality differs from schema."
                    );
                }

                normalized.add(tuple);
            }

            tuples = Collections.unmodifiableSet(normalized);
        }

        public static Relation of(
                List<String> schema,
                List<List<Object>> rows
        ) {
            Set<Tuple> tuples = rows.stream()
                    .map(Tuple::new)
                    .collect(Collectors.toCollection(
                            LinkedHashSet::new
                    ));

            return new Relation(schema, tuples);
        }

        public int size() {
            return tuples.size();
        }

        public int indexOf(String attribute) {
            int index = schema.indexOf(attribute);

            if (index < 0) {
                throw new SchemaException(
                        "Unknown attribute: " + attribute
                );
            }

            return index;
        }

        public void display(String title) {
            System.out.println("\n" + title);
            System.out.println(String.join(" | ", schema));

            tuples.forEach(tuple ->
                    System.out.println(
                            tuple.values().stream()
                                    .map(String::valueOf)
                                    .collect(Collectors.joining(" | "))
                    )
            );

            System.out.println("Tuple count: " + size());
        }
    }

    @FunctionalInterface
    public interface TuplePredicate {
        boolean test(Map<String, Object> record);
    }

    public interface RelationalOperator {
        Relation apply(Relation input);
    }

    public static class RelationalService {

        public Relation select(
                Relation source,
                TuplePredicate predicate
        ) {
            Objects.requireNonNull(predicate);

            Set<Tuple> result = source.tuples().stream()
                    .filter(tuple -> {
                        Map<String, Object> record =
                                toRecord(source, tuple);

                        return predicate.test(record);
                    })
                    .collect(Collectors.toCollection(
                            LinkedHashSet::new
                    ));

            return new Relation(source.schema(), result);
        }

        public Relation project(
                Relation source,
                List<String> attributes
        ) {
            if (attributes == null || attributes.isEmpty()) {
                throw new SchemaException(
                        "Projection requires attributes."
                );
            }

            if (new HashSet<>(attributes).size()
                    != attributes.size()) {
                throw new SchemaException(
                        "Duplicate projection attributes."
                );
            }

            List<Integer> indexes = attributes.stream()
                    .map(source::indexOf)
                    .toList();

            Set<Tuple> result = source.tuples().stream()
                    .map(tuple -> new Tuple(
                            indexes.stream()
                                    .map(tuple::get)
                                    .toList()
                    ))
                    .collect(Collectors.toCollection(
                            LinkedHashSet::new
                    ));

            return new Relation(attributes, result);
        }

        public Relation union(
                Relation left,
                Relation right
        ) {
            requireCompatible(left, right, "Union");

            Set<Tuple> result = new LinkedHashSet<>(
                    left.tuples()
            );

            result.addAll(right.tuples());

            return new Relation(left.schema(), result);
        }

        public Relation intersection(
                Relation left,
                Relation right
        ) {
            requireCompatible(left, right, "Intersection");

            Set<Tuple> result = new LinkedHashSet<>(
                    left.tuples()
            );

            result.retainAll(right.tuples());

            return new Relation(left.schema(), result);
        }

        public Relation difference(
                Relation left,
                Relation right
        ) {
            requireCompatible(left, right, "Difference");

            Set<Tuple> result = new LinkedHashSet<>(
                    left.tuples()
            );

            result.removeAll(right.tuples());

            return new Relation(left.schema(), result);
        }

        public Relation cartesianProduct(
                Relation left,
                Relation right
        ) {
            Set<String> collisions = new HashSet<>(
                    left.schema()
            );

            collisions.retainAll(right.schema());

            if (!collisions.isEmpty()) {
                throw new SchemaException(
                        "Cartesian product collisions: " + collisions
                );
            }

            List<String> schema = new ArrayList<>(
                    left.schema()
            );

            schema.addAll(right.schema());

            Set<Tuple> result = new LinkedHashSet<>();

            for (Tuple a : left.tuples()) {
                for (Tuple b : right.tuples()) {
                    List<Object> values = new ArrayList<>(
                            a.values()
                    );

                    values.addAll(b.values());

                    result.add(new Tuple(values));
                }
            }

            return new Relation(schema, result);
        }

        public Relation naturalJoin(
                Relation left,
                Relation right
        ) {
            List<String> common = left.schema().stream()
                    .filter(right.schema()::contains)
                    .toList();

            List<Integer> leftIndexes = common.stream()
                    .map(left::indexOf)
                    .toList();

            List<Integer> rightIndexes = common.stream()
                    .map(right::indexOf)
                    .toList();

            List<Integer> rightOnly = new ArrayList<>();

            List<String> schema = new ArrayList<>(
                    left.schema()
            );

            for (int i = 0; i < right.schema().size(); i++) {
                if (!common.contains(right.schema().get(i))) {
                    rightOnly.add(i);
                    schema.add(right.schema().get(i));
                }
            }

            // Index the right relation to avoid nested full scans.
            Map<List<Object>, List<Tuple>> index = new HashMap<>();

            for (Tuple tuple : right.tuples()) {
                List<Object> key = rightIndexes.stream()
                        .map(tuple::get)
                        .toList();

                index.computeIfAbsent(
                        key,
                        ignored -> new ArrayList<>()
                ).add(tuple);
            }

            Set<Tuple> result = new LinkedHashSet<>();

            for (Tuple leftTuple : left.tuples()) {
                List<Object> key = leftIndexes.stream()
                        .map(leftTuple::get)
                        .toList();

                for (Tuple rightTuple :
                        index.getOrDefault(key, List.of())) {

                    List<Object> combined = new ArrayList<>(
                            leftTuple.values()
                    );

                    for (int position : rightOnly) {
                        combined.add(rightTuple.get(position));
                    }

                    result.add(new Tuple(combined));
                }
            }

            return new Relation(schema, result);
        }

        private static Map<String, Object> toRecord(
                Relation relation,
                Tuple tuple
        ) {
            Map<String, Object> record = new LinkedHashMap<>();

            for (int i = 0; i < relation.schema().size(); i++) {
                record.put(
                        relation.schema().get(i),
                        tuple.get(i)
                );
            }

            return Collections.unmodifiableMap(record);
        }

        private static void requireCompatible(
                Relation left,
                Relation right,
                String operation
        ) {
            if (!left.schema().equals(right.schema())) {
                throw new SchemaException(
                        operation +
                        " requires identical ordered schemas."
                );
            }
        }
    }

    /*
     * QueryPipeline separates operator definition
     * from execution.
     */
    public static class QueryPipeline {

        private final List<RelationalOperator> operators =
                new ArrayList<>();

        private final Relation source;

        public QueryPipeline(Relation source) {
            this.source = Objects.requireNonNull(source);
        }

        public QueryPipeline add(
                RelationalOperator operator
        ) {
            operators.add(Objects.requireNonNull(operator));
            return this;
        }

        public Relation execute() {
            Relation current = source;

            for (RelationalOperator operator : operators) {
                current = operator.apply(current);
            }

            return current;
        }
    }

    public static void main(String[] args) {

        RelationalService service = new RelationalService();

        Relation employees = Relation.of(
                List.of(
                        "employee_id",
                        "name",
                        "department_id",
                        "salary"
                ),
                List.of(
                        List.of(101, "Amit", 10, 85000),
                        List.of(102, "Neha", 20, 95000),
                        List.of(103, "Rahul", 10, 72000),
                        List.of(104, "Priya", 30, 110000),
                        List.of(105, "Sara", 20, 88000),
                        List.of(106, "Vikram", 40, 65000)
                )
        );

        Relation departments = Relation.of(
                List.of("department_id", "department_name"),
                List.of(
                        List.of(10, "Engineering"),
                        List.of(20, "Research"),
                        List.of(30, "Security"),
                        List.of(40, "Operations")
                )
        );

        Relation current = Relation.of(
                List.of("employee_id", "name"),
                List.of(
                        List.of(101, "Amit"),
                        List.of(102, "Neha"),
                        List.of(103, "Rahul")
                )
        );

        Relation promoted = Relation.of(
                List.of("employee_id", "name"),
                List.of(
                        List.of(102, "Neha"),
                        List.of(104, "Priya"),
                        List.of(105, "Sara")
                )
        );

        // Selection.
        Relation highSalary = service.select(
                employees,
                record -> (Integer) record.get("salary") >= 85000
        );

        // Projection.
        Relation employeeNames = service.project(
                employees,
                List.of("employee_id", "name")
        );

        // Natural join.
        Relation employeeDepartments = service.naturalJoin(
                employees,
                departments
        );

        // Set operations.
        Relation allEmployees = service.union(
                current,
                promoted
        );

        Relation commonEmployees = service.intersection(
                current,
                promoted
        );

        Relation notPromoted = service.difference(
                current,
                promoted
        );

        // Composed relational query.
        QueryPipeline pipeline = new QueryPipeline(employees)
                .add(relation -> service.select(
                        relation,
                        record -> (Integer) record.get("salary") >= 85000
                ))
                .add(relation -> service.naturalJoin(
                        relation,
                        departments
                ))
                .add(relation -> service.project(
                        relation,
                        List.of(
                                "employee_id",
                                "name",
                                "department_name"
                        )
                ));

        Relation finalResult = pipeline.execute();

        // Additional relational operations.
        Relation regions = Relation.of(
                List.of("region"),
                List.of(
                        List.of("North"),
                        List.of("South")
                )
        );

        Relation quarters = Relation.of(
                List.of("quarter"),
                List.of(
                        List.of("Q1"),
                        List.of("Q2")
                )
        );

        Relation product = service.cartesianProduct(
                regions,
                quarters
        );

        highSalary.display("Selection");
        employeeNames.display("Projection");
        employeeDepartments.display("Natural Join");
        allEmployees.display("Union");
        commonEmployees.display("Intersection");
        notPromoted.display("Difference");
        finalResult.display("Composed Query");
        product.display("Cartesian Product");

        // Enterprise data integrity assertions.
        if (allEmployees.size() != 5
                || commonEmployees.size() != 1
                || notPromoted.size() != 2
                || employeeDepartments.size() != 6
                || finalResult.size() != 4
                || product.size() != 4) {
            throw new RelationalException(
                    "Relational algebra integrity test failed."
            );
        }

        // Expected schema incompatibility.
        try {
            service.union(employees, departments);
            throw new RelationalException(
                    "Union should have rejected incompatible schemas."
            );
        } catch (SchemaException expected) {
            System.out.println(
                    "\nExpected schema error: " +
                    expected.getMessage()
            );
        }

        System.out.println(
                "\nAll Java 17 relational algebra tests passed."
        );
    }
}
