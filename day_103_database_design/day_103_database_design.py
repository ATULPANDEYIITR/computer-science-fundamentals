#!/usr/bin/env python3
"""
Database Design: University Course Registration System
Python 3 implementation.

Models entities, attributes, primary keys, foreign keys,
relationships, cardinalities, and generates a Mermaid ER diagram.
"""

from dataclasses import dataclass
from typing import List, Tuple


@dataclass(frozen=True)
class Entity:
    name: str
    attributes: Tuple[str, ...]
    primary_key: str


@dataclass(frozen=True)
class Relationship:
    source: str
    target: str
    cardinality: str
    description: str


class DatabaseDesigner:
    def __init__(self):
        self.entities: List[Entity] = [
            Entity("Department",
                   ("department_id", "department_name", "location"),
                   "department_id"),

            Entity("Student",
                   ("student_id", "first_name", "last_name",
                    "email", "department_id"),
                   "student_id"),

            Entity("Instructor",
                   ("instructor_id", "instructor_name",
                    "email", "department_id"),
                   "instructor_id"),

            Entity("Course",
                   ("course_id", "course_name", "credits",
                    "department_id"),
                   "course_id"),

            Entity("CourseSection",
                   ("section_id", "course_id", "instructor_id",
                    "semester", "academic_year", "capacity"),
                   "section_id"),

            Entity("Enrollment",
                   ("enrollment_id", "student_id", "section_id",
                    "enrollment_date", "grade"),
                   "enrollment_id")
        ]

        self.relationships: List[Relationship] = [
            Relationship("Department", "Student", "1:N",
                         "One department has many students."),
            Relationship("Department", "Instructor", "1:N",
                         "One department employs many instructors."),
            Relationship("Department", "Course", "1:N",
                         "One department offers many courses."),
            Relationship("Course", "CourseSection", "1:N",
                         "One course can have multiple sections."),
            Relationship("Instructor", "CourseSection", "1:N",
                         "One instructor can teach multiple sections."),
            Relationship("Student", "Enrollment", "1:N",
                         "One student can have multiple enrollments."),
            Relationship("CourseSection", "Enrollment", "1:N",
                         "One section can have multiple enrollments.")
        ]

    def validate(self):
        """Validate entity definitions and relationship references."""

        entity_names = [entity.name for entity in self.entities]

        if len(entity_names) != len(set(entity_names)):
            raise ValueError("Duplicate entity names detected.")

        entity_map = {entity.name: entity for entity in self.entities}

        for entity in self.entities:
            if not entity.name.isidentifier():
                raise ValueError(f"Invalid entity name: {entity.name}")

            if not entity.attributes:
                raise ValueError(f"{entity.name} has no attributes.")

            if len(entity.attributes) != len(set(entity.attributes)):
                raise ValueError(
                    f"Duplicate attributes in {entity.name}."
                )

            if entity.primary_key not in entity.attributes:
                raise ValueError(
                    f"Primary key missing in {entity.name}."
                )

            for attribute in entity.attributes:
                if not attribute.isidentifier():
                    raise ValueError(
                        f"Invalid attribute: {attribute}"
                    )

        for relationship in self.relationships:
            if relationship.source not in entity_map:
                raise ValueError(
                    f"Unknown source entity: {relationship.source}"
                )

            if relationship.target not in entity_map:
                raise ValueError(
                    f"Unknown target entity: {relationship.target}"
                )

            if relationship.cardinality not in {"1:1", "1:N", "N:M"}:
                raise ValueError("Invalid relationship cardinality.")

        return True

    def generate_erd(self):
        """Generate Mermaid ER diagram syntax."""

        lines = ["erDiagram"]

        for relationship in self.relationships:
            lines.append(
                f"    {relationship.source} ||--o{{ "
                f"{relationship.target} : "
                f'"{relationship.description}"'
            )

        for entity in self.entities:
            lines.append(f"    {entity.name} {{")

            for attribute in entity.attributes:
                key_marker = (
                    " PK" if attribute == entity.primary_key else ""
                )

                lines.append(
                    f"        string {attribute}{key_marker}"
                )

            lines.append("    }")

        return "\n".join(lines)

    def generate_schema_report(self):
        lines = [
            "UNIVERSITY DATABASE SCHEMA",
            "=" * 55
        ]

        for entity in self.entities:
            lines.append(f"\nENTITY: {entity.name}")
            lines.append(f"PRIMARY KEY: {entity.primary_key}")
            lines.append("ATTRIBUTES:")

            for attribute in entity.attributes:
                lines.append(f"  - {attribute}")

        lines.append("\nRELATIONSHIPS")
        lines.append("-" * 55)

        for relationship in self.relationships:
            lines.append(
                f"{relationship.source} "
                f"-- {relationship.cardinality} --> "
                f"{relationship.target}"
            )

        return "\n".join(lines)

    def run(self):
        self.validate()

        print(self.generate_schema_report())

        print("\n\nENTITY RELATIONSHIP DIAGRAM")
        print("=" * 55)
        print(self.generate_erd())

        print("\n\nVALIDATION")
        print("=" * 55)
        print("Database design validation successful.")
        print(f"Entities: {len(self.entities)}")
        print(f"Relationships: {len(self.relationships)}")


def main():
    try:
        designer = DatabaseDesigner()
        designer.run()
    except (ValueError, TypeError) as error:
        print(f"Database design error: {error}")
        raise SystemExit(1)


if __name__ == "__main__":
    main()
