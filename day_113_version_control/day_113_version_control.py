#!/usr/bin/env python3
"""Day 113: simplified Git commit DAG, branch references and merge ancestry."""
from dataclasses import dataclass
from typing import Optional


@dataclass(frozen=True)
class Commit:
    commit_id: str
    message: str
    parents: tuple[str, ...]


class Repository:
    def __init__(self):
        self.commits: dict[str, Commit] = {}
        self.branches: dict[str, str] = {}
        self.head: Optional[str] = None

    def add_commit(self, commit_id: str, message: str,
                   parents: tuple[str, ...] = ()) -> None:
        if not commit_id or commit_id in self.commits or not message.strip():
            raise ValueError("Commit ID must be new and message non-empty")
        if any(parent not in self.commits for parent in parents):
            raise ValueError("Every parent must already exist")
        self.commits[commit_id] = Commit(commit_id, message, parents)

    def create_branch(self, name: str, commit_id: str) -> None:
        if not name or name in self.branches or commit_id not in self.commits:
            raise ValueError("Invalid or duplicate branch")
        self.branches[name] = commit_id

    def commit_on(self, branch: str, commit_id: str, message: str) -> None:
        if branch not in self.branches:
            raise KeyError("Unknown branch")
        self.add_commit(commit_id, message, (self.branches[branch],))
        self.branches[branch] = commit_id

    def is_ancestor(self, ancestor: str, descendant: str) -> bool:
        if ancestor not in self.commits or descendant not in self.commits:
            raise KeyError("Unknown commit")
        pending = [descendant]
        visited = set()
        while pending:
            current = pending.pop()
            if current == ancestor:
                return True
            if current not in visited:
                visited.add(current)
                pending.extend(self.commits[current].parents)
        return False

    def merge(self, target: str, source: str, merge_id: str) -> None:
        if target not in self.branches or source not in self.branches:
            raise KeyError("Unknown branch")
        target_tip, source_tip = self.branches[target], self.branches[source]
        if self.is_ancestor(source_tip, target_tip):
            return  # already integrated
        self.add_commit(merge_id, "Merge " + source + " into " + target,
                        (target_tip, source_tip))
        self.branches[target] = merge_id


def main() -> None:
    repo = Repository()
    repo.add_commit("c1", "Initial project", ())
    repo.create_branch("main", "c1")
    repo.commit_on("main", "c2", "Add API contract")
    repo.create_branch("feature/report", "c2")
    repo.commit_on("feature/report", "c3", "Implement report export")
    repo.commit_on("main", "c4", "Update documentation")
    print("Feature based on main:", repo.is_ancestor("c2", "c3"))
    print("Main contains feature tip:", repo.is_ancestor("c3", "c4"))
    repo.merge("main", "feature/report", "c5")
    print("Main after merge:", repo.branches["main"])
    print("Merge parents:", repo.commits["c5"].parents)


if __name__ == "__main__":
    main()
