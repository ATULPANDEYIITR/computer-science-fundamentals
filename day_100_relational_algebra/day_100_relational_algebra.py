#!/usr/bin/env python3
"""
RELATIONAL ALGEBRA ENGINE
Implements selection, projection, natural join, union,
intersection, and set difference.

Python 3.10+
Standard library only.
"""

from __future__ import annotations

from dataclasses import dataclass
from typing import Any, Callable, Iterable


class RelationalAlgebraError(Exception):
    """Base exception for relational algebra operations."""


class SchemaError(RelationalAlgebraError):
    """Raised when relation schemas are incompatible."""


class AttributeErrorRA(RelationalAlgebraError):
    """Raised when an attribute does not exist."""


@dataclass(frozen=True)
class Relation:
    """
    An immutable mathematical relation.

    Attributes:
        schema: Ordered tuple of unique attribute names.
        rows: Tuple of unique tuples representing relation tuples.

    Relations use set semantics. Duplicate tuples are removed.
    """

    schema: tuple[str, ...]
    rows: tuple[tuple[Any, ...], ...]

    def __init__(
        self,
        schema: Iterable[str],
        rows: Iterable[Iterable[Any]]
    ):
        schema = tuple(schema)

        if not schema:
            raise SchemaError("A relation must have at least one attribute.")

        if any(not isinstance(name, str) or not name.strip()
               for name in schema):
            raise SchemaError("Attribute names must be nonempty strings.")

        if len(schema) != len(set(schema)):
            raise SchemaError("Duplicate attribute names are not permitted.")

        normalized = set()

        for row in rows:
            row = tuple(row)

            if len(row) != len(schema):
                raise SchemaError(
                    f"Expected {len(schema)} values, received {len(row)}."
                )

            try:
                hash(row)
            except TypeError as exc:
                raise RelationalAlgebraError(
                    "Relation values must be hashable."
                ) from exc

            normalized.add(row)

        object.__setattr__(self, "schema", schema)
        object.__setattr__(
            self,
            "rows",
            tuple(sorted(normalized, key=repr))
        )

    def __len__(self) -> int:
        return len(self.rows)

    def __iter__(self):
        return iter(self.rows)

    def as_dicts(self) -> list[dict[str, Any]]:
        return [
            dict(zip(self.schema, row))
            for row in self.rows
        ]

    def display(self, title: str = "Relation") -> None:
        print(f"\n{title}")
        print("-" * 65)
        print(" | ".join(self.schema))
        print("-" * 65)

        for row in self.rows:
            print(" | ".join(str(value) for value in row))

        print(f"Tuple count: {len(self.rows)}")


def validate_attributes(
    relation: Relation,
    attributes: Iterable[str]
) -> tuple[str, ...]:
    attributes = tuple(attributes)

    if not attributes:
        raise AttributeErrorRA("At least one attribute is required.")

    if len(attributes) != len(set(attributes)):
        raise AttributeErrorRA("Duplicate attributes are not allowed.")

    missing = set(attributes) - set(relation.schema)

    if missing:
        raise AttributeErrorRA(
            f"Unknown attributes: {sorted(missing)}"
        )

    return attributes


def selection(
    relation: Relation,
    predicate: Callable[[dict[str, Any]], bool]
) -> Relation:
    """
    Sigma operation: select tuples satisfying a predicate.

    Result schema remains unchanged.
    """
    if not callable(predicate):
        raise TypeError("Predicate must be callable.")

    selected = []

    for row in relation:
        record = dict(zip(relation.schema, row))

        try:
            if predicate(record):
                selected.append(row)
        except Exception as exc:
            raise RelationalAlgebraError(
                f"Selection predicate failed for {record}: {exc}"
            ) from exc

    return Relation(relation.schema, selected)


def projection(
    relation: Relation,
    attributes: Iterable[str]
) -> Relation:
    """
    Pi operation: retain specified attributes.

    Duplicate projected tuples are eliminated.
    """
    attributes = validate_attributes(relation, attributes)
    indexes = [relation.schema.index(a) for a in attributes]

    return Relation(
        attributes,
        (
            tuple(row[i] for i in indexes)
            for row in relation
        )
    )


def union(left: Relation, right: Relation) -> Relation:
    """
    Union: R union S.

    Both relations must have identical ordered schemas.
    """
    if left.schema != right.schema:
        raise SchemaError("Union requires identical ordered schemas.")

    return Relation(left.schema, (*left.rows, *right.rows))


def intersection(left: Relation, right: Relation) -> Relation:
    """Intersection: R intersect S."""
    if left.schema != right.schema:
        raise SchemaError(
            "Intersection requires identical ordered schemas."
        )

    return Relation(
        left.schema,
        set(left.rows).intersection(right.rows)
    )


def difference(left: Relation, right: Relation) -> Relation:
    """Difference: R minus S."""
    if left.schema != right.schema:
        raise SchemaError(
            "Difference requires identical ordered schemas."
        )

    return Relation(
        left.schema,
        set(left.rows).difference(right.rows)
    )


def cartesian_product(left: Relation, right: Relation) -> Relation:
    """
    Cartesian product.

    Attribute collisions are rejected rather than silently renamed.
    """
    collisions = set(left.schema).intersection(right.schema)

    if collisions:
        raise SchemaError(
            f"Cartesian product has duplicate attributes: {collisions}"
        )

    return Relation(
        left.schema + right.schema,
        (
            left_row + right_row
            for left_row in left
            for right_row in right
        )
    )


def natural_join(left: Relation, right: Relation) -> Relation:
    """
    Natural join.

    Matches tuples on all shared attribute names.
    If no attributes are shared, this becomes a Cartesian product.
    """
    common = tuple(
        attribute
        for attribute in left.schema
        if attribute in right.schema
    )

    left_indexes = [left.schema.index(a) for a in common]
    right_indexes = [right.schema.index(a) for a in common]

    right_only = [
        i for i, attribute in enumerate(right.schema)
        if attribute not in common
    ]

    result_schema = left.schema + tuple(
        right.schema[i] for i in right_only
    )

    # Hash join avoids comparing every pair when join keys exist.
    index: dict[tuple[Any, ...], list[tuple[Any, ...]]] = {}

    for row in right:
        key = tuple(row[i] for i in right_indexes)
        index.setdefault(key, []).append(row)

    result = []

    for left_row in left:
        key = tuple(left_row[i] for i in left_indexes)

        for right_row in index.get(key, []):
            result.append(
                left_row + tuple(right_row[i] for i in right_only)
            )

    return Relation(result_schema, result)


def rename(
    relation: Relation,
    mapping: dict[str, str]
) -> Relation:
    """Rename attributes while preserving tuple values."""
    unknown = set(mapping) - set(relation.schema)

    if unknown:
        raise AttributeErrorRA(f"Unknown attributes: {unknown}")

    new_schema = tuple(
        mapping.get(attribute, attribute)
        for attribute in relation.schema
    )

    if len(new_schema) != len(set(new_schema)):
        raise SchemaError("Renaming creates duplicate attribute names.")

    return Relation(new_schema, relation.rows)


def main() -> None:
    employees = Relation(
        ("employee_id", "employee_name", "department_id", "salary"),
        [
            (101, "Amit", 10, 85000),
            (102, "Neha", 20, 95000),
            (103, "Rahul", 10, 72000),
            (104, "Priya", 30, 110000),
            (105, "Sara", 20, 88000),
            (106, "Vikram", 40, 65000),
        ]
    )

    departments = Relation(
        ("department_id", "department_name"),
        [
            (10, "Engineering"),
            (20, "Research"),
            (30, "Security"),
            (40, "Operations"),
        ]
    )

    active_employees = Relation(
        ("employee_id", "employee_name"),
        [
            (101, "Amit"),
            (102, "Neha"),
            (103, "Rahul"),
            (104, "Priya"),
        ]
    )

    promoted_employees = Relation(
        ("employee_id", "employee_name"),
        [
            (102, "Neha"),
            (104, "Priya"),
            (105, "Sara"),
        ]
    )

    # 1. Selection.
    high_salary = selection(
        employees,
        lambda employee: employee["salary"] >= 85000
    )

    # 2. Projection.
    employee_names = projection(
        employees,
        ["employee_id", "employee_name"]
    )

    # 3. Natural join.
    employee_departments = natural_join(
        employees,
        departments
    )

    # 4. Union.
    all_candidates = union(
        active_employees,
        promoted_employees
    )

    # 5. Intersection.
    common_employees = intersection(
        active_employees,
        promoted_employees
    )

    # 6. Difference.
    not_promoted = difference(
        active_employees,
        promoted_employees
    )

    # 7. Cartesian product.
    sample_product = cartesian_product(
        Relation(("region",), [("North",), ("South",)]),
        Relation(("quarter",), [("Q1",), ("Q2",)])
    )

    # 8. Rename.
    renamed = rename(
        departments,
        {"department_id": "dept_id"}
    )

    # Demonstrate relational algebra identities.
    assert len(union(active_employees, promoted_employees)) == 5
    assert len(common_employees) == 2
    assert len(not_promoted) == 2
    assert len(employee_departments) == len(employees)
    assert len(sample_product) == 4
    assert renamed.schema == ("dept_id", "department_name")

    # Selection and projection can be composed.
    research_employees = projection(
        selection(
            employee_departments,
            lambda row: row["department_name"] == "Research"
        ),
        ["employee_name", "department_name"]
    )

    results = {
        "High salary employees": high_salary,
        "Employee names": employee_names,
        "Employee department join": employee_departments,
        "Union": all_candidates,
        "Intersection": common_employees,
        "Difference": not_promoted,
        "Cartesian product": sample_product,
        "Renamed departments": renamed,
        "Research employees": research_employees,
    }

    for title, relation in results.items():
        relation.display(title)

    # Invalid operations must fail explicitly.
    try:
        union(employees, departments)
    except SchemaError as exc:
        print(f"\nExpected schema validation: {exc}")

    try:
        projection(employees, ["unknown_attribute"])
    except AttributeErrorRA as exc:
        print(f"Expected attribute validation: {exc}")

    print("\nAll relational algebra assertions passed.")


if __name__ == "__main__":
    main()
