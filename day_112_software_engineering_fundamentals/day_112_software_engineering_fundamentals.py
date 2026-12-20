#!/usr/bin/env python3
"""Day 112: SDLC workflow gates and requirement-to-test traceability."""
from dataclasses import dataclass
from enum import Enum


class State(str, Enum):
    PROPOSED = "PROPOSED"
    APPROVED = "APPROVED"
    DESIGNED = "DESIGNED"
    IMPLEMENTED = "IMPLEMENTED"
    TESTED = "TESTED"
    RELEASED = "RELEASED"


@dataclass(frozen=True)
class Requirement:
    requirement_id: str
    description: str
    acceptance_test: str
    priority: int


class DeliveryItem:
    transitions = {
        State.PROPOSED: State.APPROVED,
        State.APPROVED: State.DESIGNED,
        State.DESIGNED: State.IMPLEMENTED,
        State.IMPLEMENTED: State.TESTED,
        State.TESTED: State.RELEASED,
    }

    def __init__(self, name: str, requirements: list[Requirement]):
        if not name.strip() or not requirements:
            raise ValueError("A name and at least one requirement are required")
        ids = [item.requirement_id for item in requirements]
        if len(ids) != len(set(ids)):
            raise ValueError("Requirement identifiers must be unique")
        if any(not item.description.strip() or not item.acceptance_test.strip()
               or item.priority not in range(1, 6) for item in requirements):
            raise ValueError("Requirements need a description, test and priority 1..5")
        self.name = name
        self.requirements = requirements
        self.state = State.PROPOSED
        self.test_results = {}
        self.history = [self.state.value]

    def record_test(self, test_id: str, passed: bool) -> None:
        known = {item.acceptance_test for item in self.requirements}
        if test_id not in known:
            raise ValueError("Test is not linked to a requirement")
        self.test_results[test_id] = passed

    def advance(self) -> None:
        target = self.transitions.get(self.state)
        if target is None:
            raise ValueError("Item is already released")
        if target == State.TESTED:
            required = {r.acceptance_test for r in self.requirements}
            if not required.issubset(self.test_results):
                raise ValueError("Every acceptance test must have a result")
            if not all(self.test_results.values()):
                raise ValueError("Failed tests block the tested state")
        if target == State.RELEASED and not all(self.test_results.values()):
            raise ValueError("Release requires passing tests")
        self.state = target
        self.history.append(target.value)

    def traceability_gaps(self) -> list[str]:
        return [r.requirement_id for r in self.requirements
                if not r.acceptance_test or r.acceptance_test not in
                {item.acceptance_test for item in self.requirements}]


def main() -> None:
    requirements = [
        Requirement("REQ-01", "User can sign in securely", "TEST-AUTH-01", 5),
        Requirement("REQ-02", "Analyst can export a report", "TEST-REPORT-02", 3),
    ]
    delivery = DeliveryItem("Reporting service", requirements)
    for _ in range(3):
        delivery.advance()  # approved, designed, implemented
    delivery.record_test("TEST-AUTH-01", True)
    delivery.record_test("TEST-REPORT-02", True)
    delivery.advance()  # tested
    delivery.advance()  # released
    print("Lifecycle:", " -> ".join(delivery.history))
    print("Traceability gaps:", delivery.traceability_gaps())

    try:
        delivery.advance()
    except ValueError as error:
        print("Expected gate:", error)


if __name__ == "__main__":
    main()
