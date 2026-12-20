#!/usr/bin/env python3
"""Day 119: DFA simulation and a bounded exponential subset-sum solver."""
from itertools import combinations

TRANSITIONS = {
    "q0": {"0": "q1", "1": "q0"},
    "q1": {"0": "q1", "1": "q2"},
    "q2": {"0": "q1", "1": "q0"},
}
START = "q0"
ACCEPTING = {"q2"}


def dfa_accepts(text: str) -> bool:
    state = START
    for symbol in text:
        if symbol not in {"0", "1"}:
            raise ValueError("DFA alphabet contains only 0 and 1")
        state = TRANSITIONS[state][symbol]
    return state in ACCEPTING


def subset_sum(values: list[int], target: int) -> tuple[list[int] | None, int]:
    """Enumerate 2^n masks; hard limit protects against accidental large runs."""
    if len(values) > 20:
        raise ValueError("Exhaustive demonstration is limited to 20 values")
    if any(not isinstance(value, int) or value <= 0 for value in values):
        raise ValueError("Values must be positive integers")
    if target < 0:
        raise ValueError("Target cannot be negative")
    checked = 0
    for mask in range(1 << len(values)):
        checked += 1
        chosen = [values[i] for i in range(len(values)) if mask & (1 << i)]
        if sum(chosen) == target:
            return chosen, checked
    return None, checked


def main() -> None:
    samples = ["", "0", "1", "01", "101", "010", "1101"]
    for sample in samples:
        print(repr(sample), "accepted" if dfa_accepts(sample) else "rejected")
    witness, candidates = subset_sum([3, 5, 7, 10], 15)
    print("Subset-sum witness:", witness)
    print("Candidate subsets examined:", candidates)


if __name__ == "__main__":
    main()
