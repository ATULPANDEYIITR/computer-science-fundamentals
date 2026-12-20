"use strict";

/* Day 114: a compact test runner with isolated cases and failure summaries. */
function orderTotal(prices, discount = 0, tax = 0) {
    if (!Array.isArray(prices) || prices.length === 0 ||
        prices.some(price => !Number.isFinite(price) || price < 0)) {
        throw new RangeError("At least one finite non-negative price is required");
    }
    if (![discount, tax].every(value =>
        Number.isFinite(value) && value >= 0 && value <= 1)) {
        throw new RangeError("Rates must be within 0..1");
    }
    const subtotal = prices.reduce((sum, price) => sum + price, 0);
    return Math.round(subtotal * (1 - discount) * (1 + tax) * 100) / 100;
}

function assertEqual(actual, expected) {
    if (actual !== expected) {
        throw new Error("Expected " + expected + ", received " + actual);
    }
}

function assertThrows(expectedName, operation) {
    try {
        operation();
    } catch (error) {
        if (error.name === expectedName) return;
        throw new Error("Expected " + expectedName + ", received " + error.name);
    }
    throw new Error("Expected " + expectedName + " but no exception was raised");
}

const tests = [
    {name: "one item total", level: "UNIT", run: () => assertEqual(orderTotal([100]), 100)},
    {name: "discount and tax", level: "UNIT",
     run: () => assertEqual(orderTotal([100], 0.1, 0.18), 106.2)},
    {name: "reject empty order", level: "UNIT",
     run: () => assertThrows("RangeError", () => orderTotal([]))},
    {name: "reject invalid discount", level: "UNIT",
     run: () => assertThrows("RangeError", () => orderTotal([10], 1.5))},
    {name: "combine line items", level: "INTEGRATION",
     run: () => assertEqual(orderTotal([20, 30, 50], 0.1), 90)},
    {name: "zero discount regression", level: "REGRESSION",
     run: () => assertEqual(orderTotal([12.34, 7.66]), 20)}
];

let passed = 0, failed = 0;
for (const test of tests) {
    try {
        test.run();
        passed++;
        console.log("PASS [" + test.level + "] " + test.name);
    } catch (error) {
        failed++;
        console.log("FAIL [" + test.level + "] " + test.name + ": " + error.message);
    }
}
console.log("Summary: " + passed + " passed, " + failed + " failed, " + tests.length + " total");
if (failed > 0) process.exitCode = 1;
