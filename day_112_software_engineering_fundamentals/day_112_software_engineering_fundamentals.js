"use strict";

/* Day 112: requirement traceability and a guarded SDLC state machine. */
const NEXT = Object.freeze({
    PROPOSED: "APPROVED", APPROVED: "DESIGNED", DESIGNED: "IMPLEMENTED",
    IMPLEMENTED: "TESTED", TESTED: "RELEASED"
});

class DeliveryItem {
    constructor(name, requirements) {
        if (!name || !Array.isArray(requirements) || requirements.length === 0) {
            throw new TypeError("Name and requirements are required");
        }
        const ids = new Set();
        for (const req of requirements) {
            if (!req.id || ids.has(req.id) || !req.description ||
                !req.testId || !Number.isInteger(req.priority) ||
                req.priority < 1 || req.priority > 5) {
                throw new RangeError("Invalid or duplicate requirement");
            }
            ids.add(req.id);
        }
        this.name = name;
        this.requirements = requirements.map(req => Object.freeze({...req}));
        this.state = "PROPOSED";
        this.results = new Map();
        this.history = [this.state];
    }

    recordTest(testId, passed) {
        if (!this.requirements.some(req => req.testId === testId)) {
            throw new Error("Test is not linked to a requirement");
        }
        if (typeof passed !== "boolean") throw new TypeError("Test result must be boolean");
        this.results.set(testId, passed);
    }

    advance() {
        const target = NEXT[this.state];
        if (!target) throw new Error("Item is already released");
        if (target === "TESTED" || target === "RELEASED") {
            const required = this.requirements.map(req => req.testId);
            if (!required.every(id => this.results.has(id))) {
                throw new Error("Every acceptance test needs a result");
            }
            if (!required.every(id => this.results.get(id) === true)) {
                throw new Error("Failed tests block progression");
            }
        }
        this.state = target;
        this.history.push(target);
    }

    traceabilityGaps() {
        return this.requirements.filter(req => !req.testId).map(req => req.id);
    }
}

const item = new DeliveryItem("Reporting service", [
    {id: "REQ-01", description: "User can sign in securely",
     testId: "TEST-AUTH-01", priority: 5},
    {id: "REQ-02", description: "Analyst can export a report",
     testId: "TEST-REPORT-02", priority: 3}
]);
item.advance(); item.advance(); item.advance();
item.recordTest("TEST-AUTH-01", true);
item.recordTest("TEST-REPORT-02", true);
item.advance();
item.advance();
console.log("Lifecycle:", item.history.join(" -> "));
console.log("Traceability gaps:", item.traceabilityGaps());
try {
    item.advance();
} catch (error) {
    console.log("Expected gate:", error.message);
}
