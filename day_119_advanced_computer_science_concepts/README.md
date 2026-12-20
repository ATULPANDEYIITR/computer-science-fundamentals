# Advanced Computer Science Concepts: Complexity Theory, P vs NP, Computability and Automata

## 1. Learning objectives
This lab introduces foundational ideas that explain what computers can compute and how computational resources grow with problem size. It combines a deterministic finite automaton (DFA) with a brute-force subset-sum decision procedure.

## 2. Automata and formal languages
A finite automaton consists of a finite set of states, an input alphabet, a transition function, a start state and a set of accepting states. A deterministic finite automaton has exactly one next state for every state and input symbol. It reads input left to right and accepts when it finishes in an accepting state.

The examples implement a DFA over the alphabet {0,1} that accepts strings ending in 01. The transition table is complete, so every input symbol has a defined transition. Finite automata recognize regular languages. They cannot count arbitrary unbounded nested structure such as balanced parentheses; context-free grammars and pushdown automata add a stack abstraction.

## 3. Computability
A decision problem asks for a yes/no answer. A language is decidable when an algorithm halts on every input and returns the correct answer. A problem is recognizable when an algorithm halts and accepts members, but may run forever on non-members. Turing machines are a mathematical model of general computation. The halting problem demonstrates a fundamental limit: no algorithm can correctly decide for every arbitrary program and input whether that program eventually halts.

Computability asks whether a solution exists at all. Complexity theory asks how many computational resources are required when a solution exists.

## 4. Complexity classes and P versus NP
- **P:** decision problems solvable in polynomial time by a deterministic machine.
- **NP:** decision problems whose proposed solutions can be verified in polynomial time; equivalently, solvable in polynomial time by a nondeterministic machine.
- **NP-hard:** at least as hard as every problem in NP under the chosen reduction.
- **NP-complete:** both in NP and NP-hard.

P is known to be a subset of NP. Whether P equals NP remains an open problem. This lab does not solve or settle it. Subset Sum is a classic NP-complete decision problem for its standard binary-encoded formulation. The exhaustive solver enumerates every subset, which takes O(2^n) candidate checks, and is suitable only for tiny educational inputs.

## 5. Demonstration algorithms
The DFA recognizes or rejects a binary string ending in 01. The subset-sum demonstration explores all masks for a small list of positive integers and returns a witness subset if the target can be formed. The code caps input length to avoid accidental exponential workloads.

## 6. Implementations
- Python: explicit state transition map and bit-mask subset enumeration. Run: python day_119_advanced_computer_science_concepts.py
- JavaScript: DFA transition objects and bounded exhaustive search. Run: node day_119_advanced_computer_science_concepts.js
- C++17: fixed transition table and integer bit masks. Compile: g++ -std=c++17 -O2 -Wall -Wextra day_119_advanced_computer_science_concepts.cpp -o theory_lab; run ./theory_lab.
- Java 17: enum-based states, transition map and subset enumeration. Compile: javac day_119_advanced_computer_science_concepts.java; run java Day119AdvancedComputerScienceConcepts.
- PostgreSQL: isolated cs_day119 DFA state and transition tables with sample string traces. Run: psql -v ON_ERROR_STOP=1 -U postgres -d your_database -f day_119_advanced_computer_science_concepts.sql.

## 7. Complexity
DFA simulation is O(m) time for an input string of length m and O(1) extra state for this fixed machine. Exhaustive subset sum checks up to 2^n subsets; computing each subset's sum naively adds O(n), giving O(n × 2^n) time and O(1) auxiliary space for a bit-mask loop. Dynamic programming can solve the positive-integer version in pseudo-polynomial O(n × target) time and O(target) space, which is not polynomial in the bit-length of the target in general.

## 8. Exercises
- Trace the DFA for empty input, 0, 1, 01, 101 and 010.
- Change the accepted pattern to strings ending in 10.
- Increase subset size gradually and record candidate counts.
- Compare brute force with dynamic programming.
- Explain why a proposed subset is easy to verify even when finding one may be expensive.
- Explain why P being a subset of NP does not establish whether the sets are equal.
- Distinguish a decidable problem from an undecidable problem.

## 9. Learning outcomes
You can simulate a DFA, explain regular languages, distinguish computability from complexity, define P and NP at an introductory level, recognize an exponential search, and accurately describe P versus NP as an open question.