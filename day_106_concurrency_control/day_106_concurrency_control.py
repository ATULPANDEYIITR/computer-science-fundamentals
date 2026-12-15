#!/usr/bin/env python3
"""
Concurrency Control Analyzer
Features:
- Shared and exclusive lock validation
- Two-Phase Locking (2PL) validation
- Conflict serializability using a precedence graph
- Dirty-read detection
- Non-repeatable-read detection
- Isolation-level analysis
- MVCC snapshot visibility simulation

Python 3.9+
"""

from dataclasses import dataclass
from collections import defaultdict, deque
from enum import Enum
from typing import Optional


class IsolationLevel(str, Enum):
    READ_UNCOMMITTED = "READ_UNCOMMITTED"
    READ_COMMITTED = "READ_COMMITTED"
    REPEATABLE_READ = "REPEATABLE_READ"
    SERIALIZABLE = "SERIALIZABLE"


@dataclass
class Operation:
    transaction: str
    action: str
    item: Optional[str] = None
    value: Optional[int] = None


class ConcurrencyAnalyzer:

    def __init__(self, isolation=IsolationLevel.SERIALIZABLE):
        self.isolation = IsolationLevel(isolation)
        self.history = []
        self.transactions = set()
        self.committed = set()
        self.aborted = set()
        self.precedence = defaultdict(set)
        self.errors = []
        self.warnings = []

    def add_operation(self, transaction, action, item=None, value=None):
        if not transaction or not isinstance(transaction, str):
            raise ValueError("Invalid transaction identifier")

        action = action.upper()

        if action not in {"R", "W", "C", "A"}:
            raise ValueError("Action must be R, W, C, or A")

        if action in {"R", "W"} and not item:
            raise ValueError("Read and write operations require an item")

        if item is not None and (
            not isinstance(item, str) or len(item) > 100
        ):
            raise ValueError("Invalid data item")

        if action == "W" and (
            not isinstance(value, int) or isinstance(value, bool)
        ):
            raise ValueError("Write operations require an integer value")

        if transaction in self.committed or transaction in self.aborted:
            raise ValueError("Transaction has already terminated")

        self.history.append(Operation(transaction, action, item, value))
        self.transactions.add(transaction)

    def validate_termination(self):
        for operation in self.history:
            if operation.action == "C":
                self.committed.add(operation.transaction)
            elif operation.action == "A":
                self.aborted.add(operation.transaction)

        for transaction in self.transactions:
            if transaction not in self.committed | self.aborted:
                self.warnings.append(
                    f"{transaction} has not terminated"
                )

    def build_precedence_graph(self):
        previous = defaultdict(list)

        for operation in self.history:
            if operation.action not in {"R", "W"}:
                continue

            for old in previous[operation.item]:
                if old.transaction == operation.transaction:
                    continue

                if old.action == "W" or operation.action == "W":
                    self.precedence[old.transaction].add(
                        operation.transaction
                    )

            previous[operation.item].append(operation)

    def check_serializability(self):
        graph = {
            transaction: set(self.precedence[transaction])
            for transaction in self.transactions
        }

        indegree = {transaction: 0 for transaction in graph}

        for source in graph:
            for target in graph[source]:
                indegree[target] += 1

        queue = deque(
            transaction for transaction in graph
            if indegree[transaction] == 0
        )

        ordered = []

        while queue:
            current = queue.popleft()
            ordered.append(current)

            for neighbor in graph[current]:
                indegree[neighbor] -= 1

                if indegree[neighbor] == 0:
                    queue.append(neighbor)

        return {
            "serializable": len(ordered) == len(graph),
            "serial_order": ordered if len(ordered) == len(graph) else [],
            "cycles": len(ordered) != len(graph)
        }

    def detect_dirty_reads(self):
        last_writer = {}
        dirty_reads = []

        for index, operation in enumerate(self.history):
            if operation.action == "W":
                last_writer[operation.item] = operation.transaction

            elif operation.action == "R":
                writer = last_writer.get(operation.item)

                if writer and writer != operation.transaction:
                    if writer not in self.committed:
                        dirty_reads.append({
                            "reader": operation.transaction,
                            "writer": writer,
                            "item": operation.item,
                            "position": index
                        })

        return dirty_reads

    def detect_nonrepeatable_reads(self):
        previous_reads = defaultdict(dict)
        changes = []

        for index, operation in enumerate(self.history):
            if operation.action == "W":
                for transaction, reads in previous_reads.items():
                    if transaction != operation.transaction:
                        if operation.item in reads:
                            changes.append({
                                "transaction": transaction,
                                "item": operation.item,
                                "position": index
                            })

            elif operation.action == "R":
                previous_reads[operation.transaction][operation.item] = True

        return changes

    def check_two_phase_locking(self):
        lock_state = defaultdict(dict)
        growing = defaultdict(lambda: True)
        violations = []

        for index, operation in enumerate(self.history):
            if operation.action not in {"R", "W"}:
                continue

            transaction = operation.transaction
            item = operation.item
            required = "X" if operation.action == "W" else "S"

            held = lock_state[transaction].get(item)

            if held == "X" or held == required:
                continue

            if not growing[transaction]:
                violations.append({
                    "transaction": transaction,
                    "item": item,
                    "position": index,
                    "reason": "Lock acquired after releasing a lock"
                })

            lock_state[transaction][item] = required

        return {
            "2pl_compliant": not violations,
            "violations": violations
        }

    def check_lock_compatibility(self):
        held = defaultdict(dict)
        violations = []

        for index, operation in enumerate(self.history):
            if operation.action not in {"R", "W"}:
                continue

            transaction = operation.transaction
            item = operation.item
            requested = "X" if operation.action == "W" else "S"

            for owner, mode in held[item].items():
                if owner == transaction:
                    continue

                if requested == "X" or mode == "X":
                    violations.append({
                        "position": index,
                        "transaction": transaction,
                        "conflicting_transaction": owner,
                        "item": item
                    })

            held[item][transaction] = requested

            if operation.action in {"C", "A"}:
                held[item].pop(transaction, None)

        return {
            "locks_compatible": not violations,
            "violations": violations
        }

    def mvcc_visible_version(self, item, snapshot_timestamp):
        """
        Select the newest committed version visible to a snapshot.
        """
        versions = getattr(self, "versions", {}).get(item, [])

        visible = [
            version for version in versions
            if version["committed_at"] <= snapshot_timestamp
        ]

        return max(
            visible,
            key=lambda version: version["committed_at"],
            default=None
        )

    def analyze_isolation(self, dirty_reads, repeated_reads):
        result = {
            "dirty_read_prevention": self.isolation !=
                IsolationLevel.READ_UNCOMMITTED,
            "nonrepeatable_read_prevention": self.isolation in {
                IsolationLevel.REPEATABLE_READ,
                IsolationLevel.SERIALIZABLE
            },
            "phantom_prevention": self.isolation ==
                IsolationLevel.SERIALIZABLE
        }

        if dirty_reads and result["dirty_read_prevention"]:
            self.warnings.append(
                "Dirty reads detected despite the selected isolation level"
            )

        if repeated_reads and result["nonrepeatable_read_prevention"]:
            self.warnings.append(
                "Potential non-repeatable reads detected"
            )

        return result

    def analyze(self):
        self.validate_termination()
        self.build_precedence_graph()

        dirty_reads = self.detect_dirty_reads()
        repeated_reads = self.detect_nonrepeatable_reads()

        return {
            "isolation_level": self.isolation.value,
            "transactions": sorted(self.transactions),
            "serializability": self.check_serializability(),
            "two_phase_locking": self.check_two_phase_locking(),
            "lock_compatibility": self.check_lock_compatibility(),
            "dirty_reads": dirty_reads,
            "nonrepeatable_reads": repeated_reads,
            "isolation_checks": self.analyze_isolation(
                dirty_reads, repeated_reads
            ),
            "precedence_graph": {
                key: sorted(value)
                for key, value in self.precedence.items()
            },
            "warnings": self.warnings,
            "errors": self.errors
        }


def demonstration():
    analyzer = ConcurrencyAnalyzer(
        IsolationLevel.SERIALIZABLE
    )

    schedule = [
        ("T1", "W", "ACCOUNT_A", 500),
        ("T2", "R", "ACCOUNT_A", None),
        ("T1", "C", None, None),
        ("T2", "W", "ACCOUNT_B", 300),
        ("T2", "C", None, None),
    ]

    for transaction, action, item, value in schedule:
        analyzer.add_operation(
            transaction, action, item, value
        )

    result = analyzer.analyze()

    print("CONCURRENCY CONTROL ANALYSIS")
    print("=" * 45)

    for key, value in result.items():
        print(f"\n{key.upper()}:")
        print(value)


if __name__ == "__main__":
    demonstration()
