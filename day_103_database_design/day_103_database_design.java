import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * Database Design: University Course Registration System
 * Java 17 implementation.
 *
 * Defines entities, primary keys, relationships, cardinalities,
 * validates the schema, and generates a Mermaid ER diagram.
 */

public class DatabaseDesigner {

    static class Entity {
        private final String name;
        private final List<String> attributes;
        private final String primaryKey;

        Entity(String name, List<String> attributes, String primaryKey) {
            this.name = name;
            this.attributes = List.copyOf(attributes);
            this.primaryKey = primaryKey;
        }
    }

    static class Relationship {
        private final String source;
        private final String target;
        private final String cardinality;
        private final String description;

        Relationship(
                String source,
                String target,
                String cardinality,
                String description
        ) {
            this.source = source;
            this.target = target;
            this.cardinality = cardinality;
            this.description = description;
        }
    }

    private final List<Entity> entities = new ArrayList<>();
    private final List<Relationship> relationships = new ArrayList<>();

    public DatabaseDesigner() {
        entities.add(new Entity(
                "Department",
                List.of("department_id", "department_name", "location"),
                "department_id"
        ));

        entities.add(new Entity(
                "Student",
                List.of("student_id", "first_name", "last_name",
                        "email", "department_id"),
                "student_id"
        ));

        entities.add(new Entity(
                "Instructor",
                List.of("instructor_id", "instructor_name",
                        "email", "department_id"),
                "instructor_id"
        ));

        entities.add(new Entity(
                "Course",
                List.of("course_id", "course_name",
                        "credits", "department_id"),
                "course_id"
        ));

        entities.add(new Entity(
                "CourseSection",
                List.of("section_id", "course_id", "instructor_id",
                        "semester", "academic_year", "capacity"),
                "section_id"
        ));

        entities.add(new Entity(
                "Enrollment",
                List.of("enrollment_id", "student_id", "section_id",
                        "enrollment_date", "grade"),
                "enrollment_id"
        ));

        relationships.add(new Relationship(
                "Department", "Student", "1:N",
                "One department has many students."
        ));

        relationships.add(new Relationship(
                "Department", "Instructor", "1:N",
                "One department employs many instructors."
        ));

        relationships.add(new Relationship(
                "Department", "Course", "1:N",
                "One department offers many courses."
        ));

        relationships.add(new Relationship(
                "Course", "CourseSection", "1:N",
                "One course can have multiple sections."
        ));

        relationships.add(new Relationship(
                "Instructor", "CourseSection", "1:N",
                "One instructor can teach multiple sections."
        ));

        relationships.add(new Relationship(
                "Student", "Enrollment", "1:N",
                "One student can have multiple enrollments."
        ));

        relationships.add(new Relationship(
                "CourseSection", "Enrollment", "1:N",
                "One section can have multiple enrollments."
        ));
    }

    private boolean validIdentifier(String value) {
        return value != null &&
                value.matches("[A-Za-z_][A-Za-z0-9_]*");
    }

    public void validate() {
        Map<String, Entity> entityMap = new HashMap<>();
        Set<String> validCardinalities =
                Set.of("1:1", "1:N", "N:M");

        for (Entity entity : entities) {
            if (!validIdentifier(entity.name)) {
                throw new IllegalArgumentException(
                        "Invalid entity name: " + entity.name
                );
            }

            if (entityMap.containsKey(entity.name)) {
                throw new IllegalArgumentException(
                        "Duplicate entity: " + entity.name
                );
            }

            if (entity.attributes.isEmpty()) {
                throw new IllegalArgumentException(
                        entity.name + " has no attributes."
                );
            }

            Set<String> attributes = new HashSet<>();

            for (String attribute : entity.attributes) {
                if (!validIdentifier(attribute)) {
                    throw new IllegalArgumentException(
                            "Invalid attribute: " + attribute
                    );
                }

                if (!attributes.add(attribute)) {
                    throw new IllegalArgumentException(
                            "Duplicate attribute in " + entity.name
                    );
                }
            }

            if (!attributes.contains(entity.primaryKey)) {
                throw new IllegalArgumentException(
                        "Primary key missing in " + entity.name
                );
            }

            entityMap.put(entity.name, entity);
        }

        for (Relationship relationship : relationships) {
            if (!entityMap.containsKey(relationship.source)) {
                throw new IllegalArgumentException(
                        "Unknown source entity: " + relationship.source
                );
            }

            if (!entityMap.containsKey(relationship.target)) {
                throw new IllegalArgumentException(
                        "Unknown target entity: " + relationship.target
                );
            }

            if (!validCardinalities.contains(relationship.cardinality)) {
                throw new IllegalArgumentException(
                        "Invalid relationship cardinality."
                );
            }
        }
    }

    public String generateERD() {
        StringBuilder result = new StringBuilder("erDiagram\n");

        for (Relationship relationship : relationships) {
            result.append("    ")
                    .append(relationship.source)
                    .append(" ||--o{ ")
                    .append(relationship.target)
                    .append(" : \"")
                    .append(relationship.description)
                    .append("\"\n");
        }

        for (Entity entity : entities) {
            result.append("    ")
                    .append(entity.name)
                    .append(" {\n");

            for (String attribute : entity.attributes) {
                String marker = attribute.equals(entity.primaryKey)
                        ? " PK"
                        : "";

                result.append("        string ")
                        .append(attribute)
                        .append(marker)
                        .append("\n");
            }

            result.append("    }\n");
        }

        return result.toString();
    }

    public void generateReport() {
        System.out.println("UNIVERSITY DATABASE SCHEMA");
        System.out.println("=".repeat(55));

        for (Entity entity : entities) {
            System.out.println("\nENTITY: " + entity.name);
            System.out.println("PRIMARY KEY: " + entity.primaryKey);
            System.out.println("ATTRIBUTES:");

            for (String attribute : entity.attributes) {
                System.out.println("  - " + attribute);
            }
        }

        System.out.println("\nRELATIONSHIPS");
        System.out.println("-".repeat(55));

        for (Relationship relationship : relationships) {
            System.out.println(
                    relationship.source + " -- " +
                    relationship.cardinality + " --> " +
                    relationship.target
            );
        }
    }

    public void run() {
        validate();

        generateReport();

        System.out.println("\n\nENTITY RELATIONSHIP DIAGRAM");
        System.out.println("=".repeat(55));
        System.out.println(generateERD());

        System.out.println("\nVALIDATION");
        System.out.println("=".repeat(55));
        System.out.println("Database design validation successful.");
        System.out.println("Entities: " + entities.size());
        System.out.println("Relationships: " + relationships.size());
    }

    public static void main(String[] args) {
        try {
            DatabaseDesigner designer = new DatabaseDesigner();
            designer.run();
        } catch (IllegalArgumentException error) {
            System.err.println(
                    "Database design error: " + error.getMessage()
            );
            System.exit(1);
        }
    }
}
