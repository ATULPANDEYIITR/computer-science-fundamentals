#!/usr/bin/env python3
"""
Consensus Fundamentals: Distributed Consensus, Leader Election,
Quorum Voting, Log Replication, and Distributed Coordination.

A self-contained Raft-inspired deterministic cluster simulator.
Uses only the Python standard library.
"""

from __future__ import annotations

import logging
import random
import time
from dataclasses import dataclass, field
from enum import Enum
from typing import Optional


logging.basicConfig(
    level=logging.INFO,
    format="%(levelname)s | %(message)s"
)
logger = logging.getLogger("consensus")


class NodeRole(Enum):
    FOLLOWER = "follower"
    CANDIDATE = "candidate"
    LEADER = "leader"


class EntryStatus(Enum):
    PENDING = "pending"
    COMMITTED = "committed"


@dataclass(frozen=True)
class LogEntry:
    index: int
    term: int
    command: str


@dataclass
class Node:
    node_id: str
    current_term: int = 0
    voted_for: Optional[str] = None
    role: NodeRole = NodeRole.FOLLOWER
    log: list[LogEntry] = field(default_factory=list)
    commit_index: int = 0
    last_applied: int = 0
    votes_received: set[str] = field(default_factory=set)
    next_index: dict[str, int] = field(default_factory=dict)
    match_index: dict[str, int] = field(default_factory=dict)
    available: bool = True

    def last_log_index(self) -> int:
        return len(self.log)

    def last_log_term(self) -> int:
        return self.log[-1].term if self.log else 0


class ConsensusError(Exception):
    """Base exception for consensus operations."""


class ElectionError(ConsensusError):
    pass


class ReplicationError(ConsensusError):
    pass


class Cluster:
    """
    Simplified Raft-inspired consensus cluster.

    Election:
        Candidate increments its term and requests votes.
        A voter grants at most one vote per term.
        A candidate requires a strict majority.

    Replication:
        The leader sends log entries to followers.
        Entries become committed after majority replication.
        A committed entry is applied to the state machine.

    Network failures are represented by unavailable nodes.
    """

    def __init__(self, node_ids: list[str], seed: int = 42):
        if len(node_ids) < 3:
            raise ValueError("A cluster requires at least three nodes.")

        if len(node_ids) != len(set(node_ids)):
            raise ValueError("Node identifiers must be unique.")

        if any(not node_id.strip() for node_id in node_ids):
            raise ValueError("Node identifiers cannot be empty.")

        self.nodes = {
            node_id: Node(node_id)
            for node_id in node_ids
        }

        self.majority = len(node_ids) // 2 + 1
        self.leader_id: Optional[str] = None
        self.state_machine: dict[str, str] = {}
        self.random = random.Random(seed)
        self.events: list[str] = []

    def record(self, message: str) -> None:
        self.events.append(message)
        logger.info(message)

    def get_node(self, node_id: str) -> Node:
        try:
            return self.nodes[node_id]
        except KeyError as exc:
            raise ConsensusError(
                f"Unknown node: {node_id}"
            ) from exc

    def quorum(self, count: int) -> bool:
        return count >= self.majority

    def set_availability(
        self,
        node_id: str,
        available: bool
    ) -> None:
        node = self.get_node(node_id)
        node.available = available

        if not available and node.role == NodeRole.LEADER:
            self.leader_id = None
            node.role = NodeRole.FOLLOWER

        self.record(
            f"{node_id} availability changed to {available}"
        )

    def elect_leader(self, candidate_id: str) -> bool:
        candidate = self.get_node(candidate_id)

        if not candidate.available:
            raise ElectionError("Unavailable node cannot become candidate.")

        candidate.current_term += 1
        candidate.role = NodeRole.CANDIDATE
        candidate.voted_for = candidate_id
        candidate.votes_received = {candidate_id}

        self.leader_id = None

        self.record(
            f"{candidate_id} starts election for term "
            f"{candidate.current_term}"
        )

        for voter in self.nodes.values():
            if voter.node_id == candidate_id or not voter.available:
                continue

            granted = self.request_vote(candidate, voter)

            if granted:
                candidate.votes_received.add(voter.node_id)

        if not self.quorum(len(candidate.votes_received)):
            candidate.role = NodeRole.FOLLOWER
            self.record(
                f"Election failed: {len(candidate.votes_received)} "
                f"votes, {self.majority} required"
            )
            return False

        candidate.role = NodeRole.LEADER
        self.leader_id = candidate_id

        for node in self.nodes.values():
            if node.node_id != candidate_id:
                node.role = NodeRole.FOLLOWER
                node.voted_for = (
                    node.voted_for
                    if node.current_term == candidate.current_term
                    else None
                )

            candidate.next_index[node.node_id] = (
                candidate.last_log_index() + 1
            )
            candidate.match_index[node.node_id] = 0

        candidate.match_index[candidate_id] = (
            candidate.last_log_index()
        )

        self.record(
            f"{candidate_id} elected leader in term "
            f"{candidate.current_term}"
        )

        return True

    def request_vote(self, candidate: Node, voter: Node) -> bool:
        if not voter.available:
            return False

        if candidate.current_term < voter.current_term:
            return False

        if candidate.current_term > voter.current_term:
            voter.current_term = candidate.current_term
            voter.voted_for = None
            voter.role = NodeRole.FOLLOWER

        candidate_log = (
            candidate.last_log_term(),
            candidate.last_log_index()
        )

        voter_log = (
            voter.last_log_term(),
            voter.last_log_index()
        )

        log_is_up_to_date = candidate_log >= voter_log

        if (
            voter.voted_for in (None, candidate.node_id)
            and log_is_up_to_date
        ):
            voter.voted_for = candidate.node_id
            self.record(
                f"{voter.node_id} grants vote to "
                f"{candidate.node_id}"
            )
            return True

        return False

    def validate_leader(self) -> Node:
        if self.leader_id is None:
            raise ReplicationError("No elected leader exists.")

        leader = self.get_node(self.leader_id)

        if not leader.available or leader.role != NodeRole.LEADER:
            raise ReplicationError("Current leader is unavailable.")

        return leader

    def append_command(self, command: str) -> LogEntry:
        if not command or not command.strip():
            raise ValueError("Command cannot be empty.")

        leader = self.validate_leader()

        entry = LogEntry(
            index=leader.last_log_index() + 1,
            term=leader.current_term,
            command=command.strip()
        )

        leader.log.append(entry)
        leader.match_index[leader.node_id] = entry.index

        self.record(
            f"Leader {leader.node_id} appended "
            f"entry {entry.index}: {entry.command}"
        )

        replicated_nodes = {leader.node_id}

        for follower in self.nodes.values():
            if follower.node_id == leader.node_id:
                continue

            if not follower.available:
                continue

            if self.replicate_to_follower(leader, follower, entry):
                replicated_nodes.add(follower.node_id)

        if not self.quorum(len(replicated_nodes)):
            raise ReplicationError(
                f"Insufficient replication: "
                f"{len(replicated_nodes)}/{self.majority} nodes."
            )

        # Advance the commit index only for entries from the current term.
        leader.commit_index = entry.index

        for follower_id in replicated_nodes:
            follower = self.nodes[follower_id]
            follower.commit_index = min(
                entry.index,
                follower.last_log_index()
            )

        self.apply_committed_entries()

        self.record(
            f"Entry {entry.index} committed with "
            f"{len(replicated_nodes)} replicas"
        )

        return entry

    def replicate_to_follower(
        self,
        leader: Node,
        follower: Node,
        entry: LogEntry
    ) -> bool:
        if not follower.available:
            return False

        if follower.current_term > leader.current_term:
            leader.role = NodeRole.FOLLOWER
            self.leader_id = None
            raise ReplicationError(
                "A higher term was observed. Leadership is invalid."
            )

        follower.current_term = leader.current_term

        # The follower must have a matching preceding log entry.
        previous_index = entry.index - 1

        if previous_index > 0:
            if follower.last_log_index() < previous_index:
                return False

            if (
                follower.log[previous_index - 1].term
                != leader.log[previous_index - 1].term
            ):
                return False

        # Remove conflicting uncommitted suffixes.
        if follower.last_log_index() >= entry.index:
            existing = follower.log[entry.index - 1]

            if existing == entry:
                leader.match_index[follower.node_id] = entry.index
                return True

            if entry.index <= follower.commit_index:
                raise ReplicationError(
                    "Attempt to overwrite a committed entry."
                )

            del follower.log[entry.index - 1:]

        follower.log.append(entry)
        leader.match_index[follower.node_id] = entry.index

        return True

    def apply_committed_entries(self) -> None:
        for node in self.nodes.values():
            while node.last_applied < node.commit_index:
                node.last_applied += 1

                entry = node.log[node.last_applied - 1]

                # Example state-machine command: key=value.
                if "=" in entry.command:
                    key, value = entry.command.split("=", 1)
                    self.state_machine[key] = value

    def simulate_network_partition(
        self,
        isolated_node_ids: list[str]
    ) -> None:
        for node_id in isolated_node_ids:
            self.set_availability(node_id, False)

    def restore_network(self) -> None:
        for node in self.nodes.values():
            node.available = True

        self.record("Network connectivity restored.")

    def cluster_status(self) -> None:
        print("\nCLUSTER STATUS")
        print("-" * 75)

        for node in self.nodes.values():
            print(
                f"{node.node_id:8} | "
                f"Term={node.current_term:<3} | "
                f"Role={node.role.value:10} | "
                f"Available={str(node.available):5} | "
                f"Log={node.last_log_index():<3} | "
                f"Committed={node.commit_index}"
            )

        print(f"Leader: {self.leader_id}")
        print(f"Majority: {self.majority}")
        print(f"State machine: {self.state_machine}")


def run_tests() -> None:
    cluster = Cluster(["N1", "N2", "N3", "N4", "N5"])

    assert cluster.majority == 3

    assert cluster.elect_leader("N1")

    assert cluster.leader_id == "N1"

    entry = cluster.append_command("account_balance=5000")

    assert entry.index == 1
    assert cluster.state_machine["account_balance"] == "5000"

    # A repeated vote request in the same term cannot change a vote.
    candidate = cluster.get_node("N2")
    voter = cluster.get_node("N3")

    candidate.current_term = voter.current_term
    assert not cluster.request_vote(candidate, voter)

    # Losing two followers still leaves a majority of three.
    cluster.simulate_network_partition(["N4", "N5"])
    second = cluster.append_command("transaction_status=approved")

    assert second.index == 2

    # Losing another node prevents a majority write.
    cluster.set_availability("N3", False)

    try:
        cluster.append_command("transaction_status=failed")
    except ReplicationError:
        pass
    else:
        raise AssertionError("Write without quorum should fail.")

    # The previous failed attempt must not have been committed.
    assert cluster.get_node("N1").commit_index == 2

    cluster.restore_network()

    # A new election can take place after the old leader is removed.
    cluster.set_availability("N1", False)

    assert cluster.elect_leader("N2")

    # Input validation.
    try:
        cluster.append_command("")
    except ValueError:
        pass
    else:
        raise AssertionError("Empty command should fail.")

    print("\nAll consensus tests passed.")


def main() -> None:
    print("=" * 75)
    print("DISTRIBUTED CONSENSUS AND LEADER ELECTION SIMULATOR")
    print("=" * 75)

    cluster = Cluster(
        node_ids=["Node-A", "Node-B", "Node-C", "Node-D", "Node-E"]
    )

    cluster.cluster_status()

    print("\nPHASE 1: LEADER ELECTION")
    cluster.elect_leader("Node-A")
    cluster.cluster_status()

    print("\nPHASE 2: LOG REPLICATION")
    cluster.append_command("inventory=100")
    cluster.append_command("payment=verified")
    cluster.cluster_status()

    print("\nPHASE 3: NETWORK PARTITION")
    cluster.simulate_network_partition(["Node-D", "Node-E"])

    cluster.append_command("order=processed")
    cluster.cluster_status()

    print("\nPHASE 4: QUORUM FAILURE")
    cluster.set_availability("Node-C", False)

    try:
        cluster.append_command("order=delivered")
    except ReplicationError as error:
        print(f"Expected failure: {error}")

    print("\nPHASE 5: RECOVERY")
    cluster.restore_network()
    cluster.set_availability("Node-A", False)
    cluster.elect_leader("Node-B")
    cluster.cluster_status()

    print("\nPHASE 6: VALIDATION")
    run_tests()


if __name__ == "__main__":
    main()
