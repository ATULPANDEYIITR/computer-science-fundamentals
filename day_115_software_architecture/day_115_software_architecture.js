"use strict";

/* Day 115: circuit breaker state machine with a deterministic clock. */
class CircuitBreaker {
    constructor(failureThreshold, resetTimeout) {
        if (!Number.isInteger(failureThreshold) || failureThreshold < 1 ||
            !Number.isInteger(resetTimeout) || resetTimeout < 1) {
            throw new RangeError("Threshold and reset timeout must be positive");
        }
        this.threshold = failureThreshold;
        this.resetTimeout = resetTimeout;
        this.failures = 0;
        this.openedAt = null;
        this.state = "CLOSED";
    }

    call(operation, now) {
        if (this.state === "OPEN") {
            if (now - this.openedAt < this.resetTimeout) {
                throw new Error("Circuit is OPEN; request rejected");
            }
            this.state = "HALF_OPEN";
        }
        try {
            const result = operation();
            this.state = "CLOSED";
            this.failures = 0;
            this.openedAt = null;
            return result;
        } catch (error) {
            if (this.state === "HALF_OPEN") {
                this.state = "OPEN";
                this.openedAt = now;
            } else {
                this.failures += 1;
                if (this.failures >= this.threshold) {
                    this.state = "OPEN";
                    this.openedAt = now;
                }
            }
            throw error;
        }
    }
}

function paymentService(healthy) {
    if (!healthy) throw new Error("Payment provider unavailable");
    return "payment-authorized";
}

const breaker = new CircuitBreaker(2, 10);
for (const [now, healthy] of [[0, false], [1, false], [5, true], [12, true]]) {
    try {
        console.log(now, breaker.call(() => paymentService(healthy), now), breaker.state);
    } catch (error) {
        console.log(now, error.message, breaker.state);
    }
}
console.log("Final breaker state:", breaker.state);
