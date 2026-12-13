#!/usr/bin/env python3
"""Database normalization analyzer: Functional Dependencies, 1NF, 2NF, 3NF, BCNF."""

from itertools import combinations
import re
import sys


MAX_ATTRIBUTES = 20
IDENTIFIER = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*$")


class NormalizationAnalyzer:
    def __init__(self, attributes, dependencies, atomic=True):
        self.attributes = tuple(attributes)
        self.attribute_set = set(attributes)
        self.dependencies = dependencies
        self.atomic = atomic

        if not self.attributes:
            raise ValueError("At least one attribute is required.")
        if len(self.attributes) > MAX_ATTRIBUTES:
            raise ValueError(f"Maximum supported attributes: {MAX_ATTRIBUTES}.")
        if len(self.attribute_set) != len(self.attributes):
            raise ValueError("Duplicate attributes are not allowed.")

        for attribute in self.attributes:
            if not IDENTIFIER.fullmatch(attribute):
                raise ValueError(f"Invalid attribute name: {attribute}")

        for lhs, rhs in dependencies:
            if not lhs or not rhs:
                raise ValueError("Functional dependencies cannot have empty sides.")
            if not lhs.issubset(self.attribute_set):
                raise ValueError("Unknown attribute in dependency determinant.")
            if not rhs.issubset(self.attribute_set):
                raise ValueError("Unknown attribute in dependency dependent.")

    def closure(self, attributes):
        result = set(attributes)
        changed = True

        while changed:
            changed = False
            for lhs, rhs in self.dependencies:
                if lhs.issubset(result) and not rhs.issubset(result):
                    result.update(rhs)
                    changed = True

        return result

    def candidate_keys(self):
        keys = []

        for size in range(1, len(self.attributes) + 1):
            for subset in combinations(self.attributes, size):
                candidate = frozenset(subset)

                if any(key.issubset(candidate) for key in keys):
                    continue

                if self.closure(candidate) == self.attribute_set:
                    keys.append(candidate)

        return keys

    def analyze(self):
        keys = self.candidate_keys()

        if not keys:
            raise ValueError("No candidate key could be identified.")

        prime = set().union(*keys)
        all_attributes = self.attribute_set

        violations = {
            "2NF": [],
            "3NF": [],
            "BCNF": []
        }

        for lhs, rhs in self.dependencies:
            closure = self.closure(lhs)
            is_superkey = closure == all_attributes

            for attribute in rhs:
                if not is_superkey and attribute in prime:
                    # Does not violate 3NF, but may violate 2NF.
                    pass

                if (
                    not is_superkey
                    and attribute not in prime
                    and any(key.issubset(lhs) and lhs != key for key in keys)
                ):
                    violations["2NF"].append((lhs, attribute))

                if not is_superkey and attribute not in prime:
                    violations["3NF"].append((lhs, attribute))

                if not is_superkey:
                    violations["BCNF"].append((lhs, attribute))

        nf = {
            "1NF": self.atomic,
            "2NF": self.atomic and not violations["2NF"],
            "3NF": self.atomic and not violations["2NF"]
                   and not violations["3NF"],
            "BCNF": self.atomic and not violations["2NF"]
                    and not violations["3NF"]
                    and not violations["BCNF"]
        }

        return {
            "candidate_keys": keys,
            "prime_attributes": prime,
            "normal_forms": nf,
            "violations": violations
        }


def parse_attributes(value):
    attributes = [item.strip() for item in value.split(",")]

    if not attributes or any(not item for item in attributes):
        raise ValueError("Enter comma-separated attribute names.")

    return attributes


def parse_dependency(value, known_attributes):
    if value.count("->") != 1:
        raise ValueError("Use the format A,B -> C.")

    lhs_text, rhs_text = value.split("->")
    lhs = set(parse_attributes(lhs_text))
    rhs = set(parse_attributes(rhs_text))

    if not lhs.issubset(known_attributes):
        raise ValueError("Unknown determinant attribute.")
    if not rhs.issubset(known_attributes):
        raise ValueError("Unknown dependent attribute.")

    return frozenset(lhs), frozenset(rhs)


def format_attributes(attributes):
    return "{" + ", ".join(sorted(attributes)) + "}"


def main():
    print("=" * 65)
    print("       RELATIONAL DATABASE NORMALIZATION ANALYZER")
    print("=" * 65)

    try:
        attributes = parse_attributes(
            input("Enter relation attributes: ")
        )

        if len(attributes) > MAX_ATTRIBUTES:
            raise ValueError(f"Maximum supported attributes: {MAX_ATTRIBUTES}.")

        atomic_input = input("Are all attribute values atomic? (yes/no): ")
        atomic = atomic_input.strip().lower()

        if atomic not in ("yes", "no", "y", "n"):
            raise ValueError("Enter yes or no.")

        atomic = atomic in ("yes", "y")

        count = int(input("Number of functional dependencies: "))

        if not 0 <= count <= 1000:
            raise ValueError("Dependency count must be between 0 and 1000.")

        dependencies = []
        known = set(attributes)

        for index in range(count):
            dependency = input(f"FD {index + 1} (A,B -> C): ")
            dependencies.append(parse_dependency(dependency, known))

        analyzer = NormalizationAnalyzer(
            attributes, dependencies, atomic
        )

        result = analyzer.analyze()

        print("\n" + "=" * 65)
        print("FUNCTIONAL DEPENDENCY ANALYSIS")
        print("=" * 65)

        for lhs, rhs in dependencies:
            print(
                f"{format_attributes(lhs)} -> {format_attributes(rhs)}"
            )

        print("\nATTRIBUTE CLOSURES")

        for lhs, _ in dependencies:
            print(
                f"{format_attributes(lhs)}+ = "
                f"{format_attributes(analyzer.closure(lhs))}"
            )

        print("\nCANDIDATE KEYS")

        for key in result["candidate_keys"]:
            print(format_attributes(key))

        print(
            "\nPrime attributes:",
            format_attributes(result["prime_attributes"])
        )

        print("\nNORMAL FORM RESULTS")

        for normal_form, satisfied in result["normal_forms"].items():
            print(
                f"{normal_form}: "
                f"{'SATISFIED' if satisfied else 'NOT SATISFIED'}"
            )

        print("\nNORMAL FORM VIOLATIONS")

        for normal_form, violations in result["violations"].items():
            print(f"\n{normal_form}:")

            if not violations:
                print("  No violations detected.")
            else:
                for lhs, attribute in violations:
                    print(
                        f"  {format_attributes(lhs)} -> {attribute}"
                    )

        highest = next(
            (
                name for name in ("BCNF", "3NF", "2NF", "1NF")
                if result["normal_forms"][name]
            ),
            "None"
        )

        print("\nHighest satisfied normal form:", highest)

    except (ValueError, TypeError) as error:
        print(f"Input error: {error}", file=sys.stderr)
        sys.exit(1)
    except EOFError:
        print("Input ended unexpectedly.", file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
