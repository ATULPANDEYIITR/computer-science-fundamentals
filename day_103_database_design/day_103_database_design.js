"use strict";

/**
 * Database Design: University Course Registration System
 * JavaScript implementation.
 *
 * Models entities, primary keys, relationships, cardinalities,
 * validates the schema, and generates a Mermaid ER diagram.
 */

class Entity {
    constructor(name, attributes, primaryKey) {
        this.name = name;
        this.attributes = [...attributes];
        this.primaryKey = primaryKey;
    }
}

class Relationship {
    constructor(source, target, cardinality, description) {
        this.source = source;
        this.target = target;
        this.cardinality = cardinality;
        this.description = description;
    }
}

class DatabaseDesigner {
    constructor() {
        this.entities = [
            new Entity("Department",
                ["department_id", "department_name", "location"],
                "department_id"),

            new Entity("Student",
                ["student_id", "first_name", "last_name",
                    "email", "department_id"],
                "student_id"),

            new Entity("Instructor",
                ["instructor_id", "instructor_name",
                    "email", "department_id"],
                "instructor_id"),

            new Entity("Course",
                ["course_id", "course_name", "credits",
                    "department_id"],
                "course_id"),

            new Entity("CourseSection",
                ["section_id", "course_id", "instructor_id",
                    "semester", "academic_year", "capacity"],
                "section_id"),

            new Entity("Enrollment",
                ["enrollment_id", "student_id", "section_id",
                    "enrollment_date", "grade"],
                "enrollment_id")
        ];

        this.relationships = [
            new Relationship("Department", "Student", "1:N",
                "One department has many students."),

            new Relationship("Department", "Instructor", "1:N",
                "One department employs many instructors."),

            new Relationship("Department", "Course", "1:N",
                "One department offers many courses."),

            new Relationship("Course", "CourseSection", "1:N",
                "One course can have multiple sections."),

            new Relationship("Instructor", "CourseSection", "1:N",
                "One instructor can teach multiple sections."),

            new Relationship("Student", "Enrollment", "1:N",
                "One student can have multiple enrollments."),

            new Relationship("CourseSection", "Enrollment", "1:N",
                "One section can have multiple enrollments.")
        ];
    }

    validate() {
        const validCardinalities = new Set(["1:1", "1:N", "N:M"]);
        const entityMap = new Map();

        for (const entity of this.entities) {
            if (!/^[A-Za-z_][A-Za-z0-9_]*$/.test(entity.name)) {
                throw new Error(`Invalid entity name: ${entity.name}`);
            }

            if (entityMap.has(entity.name)) {
                throw new Error(`Duplicate entity: ${entity.name}`);
            }

            if (!Array.isArray(entity.attributes) ||
                entity.attributes.length === 0) {
                throw new Error(`${entity.name} has no attributes.`);
            }

            const uniqueAttributes = new Set(entity.attributes);

            if (uniqueAttributes.size !== entity.attributes.length) {
                throw new Error(
                    `Duplicate attributes in ${entity.name}.`
                );
            }

            if (!entity.attributes.includes(entity.primaryKey)) {
                throw new Error(
                    `Primary key missing in ${entity.name}.`
                );
            }

            for (const attribute of entity.attributes) {
                if (!/^[A-Za-z_][A-Za-z0-9_]*$/.test(attribute)) {
                    throw new Error(`Invalid attribute: ${attribute}`);
                }
            }

            entityMap.set(entity.name, entity);
        }

        for (const relationship of this.relationships) {
            if (!entityMap.has(relationship.source)) {
                throw new Error(
                    `Unknown source: ${relationship.source}`
                );
            }

            if (!entityMap.has(relationship.target)) {
                throw new Error(
                    `Unknown target: ${relationship.target}`
                );
            }

            if (!validCardinalities.has(relationship.cardinality)) {
                throw new Error("Invalid relationship cardinality.");
            }
        }

        return true;
    }

    generateERD() {
        const lines = ["erDiagram"];

        for (const relationship of this.relationships) {
            lines.push(
                `    ${relationship.source} ||--o{ ` +
                `${relationship.target} : ` +
                `"${relationship.description}"`
            );
        }

        for (const entity of this.entities) {
            lines.push(`    ${entity.name} {`);

            for (const attribute of entity.attributes) {
                const marker =
                    attribute === entity.primaryKey ? " PK" : "";

                lines.push(`        string ${attribute}${marker}`);
            }

            lines.push("    }");
        }

        return lines.join("\n");
    }

    generateReport() {
        const lines = [
            "UNIVERSITY DATABASE SCHEMA",
            "=".repeat(55)
        ];

        for (const entity of this.entities) {
            lines.push(`\nENTITY: ${entity.name}`);
            lines.push(`PRIMARY KEY: ${entity.primaryKey}`);
            lines.push("ATTRIBUTES:");

            for (const attribute of entity.attributes) {
                lines.push(`  - ${attribute}`);
            }
        }

        lines.push("\nRELATIONSHIPS");
        lines.push("-".repeat(55));

        for (const relationship of this.relationships) {
            lines.push(
                `${relationship.source} -- ` +
                `${relationship.cardinality} --> ` +
                `${relationship.target}`
            );
        }

        return lines.join("\n");
    }

    run() {
        this.validate();

        console.log(this.generateReport());

        console.log("\n\nENTITY RELATIONSHIP DIAGRAM");
        console.log("=".repeat(55));
        console.log(this.generateERD());

        console.log("\n\nVALIDATION");
        console.log("=".repeat(55));
        console.log("Database design validation successful.");
        console.log(`Entities: ${this.entities.length}`);
        console.log(`Relationships: ${this.relationships.length}`);
    }
}

function main() {
    try {
        const designer = new DatabaseDesigner();
        designer.run();
    } catch (error) {
        console.error(`Database design error: ${error.message}`);
        process.exitCode = 1;
    }
}

main();
