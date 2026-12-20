"use strict";

/* Day 119: deterministic finite automaton and bounded subset-sum search. */
const transitions = Object.freeze({
    q0: Object.freeze({"0": "q1", "1": "q0"}),
    q1: Object.freeze({"0": "q1", "1": "q2"}),
    q2: Object.freeze({"0": "q1", "1": "q0"})
});

function dfaAccepts(text) {
    let state = "q0";
    for (const symbol of text) {
        if (symbol !== "0" && symbol !== "1") {
            throw new TypeError("DFA alphabet contains only 0 and 1");
        }
        state = transitions[state][symbol];
    }
    return state === "q2";
}

function subsetSum(values, target) {
    if (!Array.isArray(values) || values.length > 20 ||
        values.some(value => !Number.isSafeInteger(value) || value <= 0) ||
        !Number.isSafeInteger(target) || target < 0) {
        throw new RangeError("Use at most 20 positive integers and a non-negative target");
    }
    let checked = 0;
    for (let mask = 0; mask < 2 ** values.length; mask++) {
        checked++;
        let sum = 0;
        const chosen = [];
        for (let index = 0; index < values.length; index++) {
            if ((mask & (1 << index)) !== 0) {
                sum += values[index];
                chosen.push(values[index]);
            }
        }
        if (sum === target) return {witness: chosen, checked};
    }
    return {witness: null, checked};
}

for (const sample of ["", "0", "1", "01", "101", "010", "1101"]) {
    console.log(JSON.stringify(sample), dfaAccepts(sample) ? "accepted" : "rejected");
}
const result = subsetSum([3, 5, 7, 10], 15);
console.log("Subset-sum witness:", result.witness);
console.log("Candidate subsets examined:", result.checked);
