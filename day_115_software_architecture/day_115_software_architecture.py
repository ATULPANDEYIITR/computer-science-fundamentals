#!/usr/bin/env python3
"""Day 115: architecture resilience pattern - a deterministic circuit breaker."""
from enum import Enum


class State(str, Enum):
    CLOSED = "CLOSED"
    OPEN = "OPEN"
    HALF_OPEN = "HALF_OPEN"


class CircuitBreaker:
    def __init__(self, failure_threshold: int, reset_timeout: int):
        if failure_threshold < 1 or reset_timeout < 1:
            raise ValueError("Threshold and reset timeout must be positive")
        self.threshold = failure_threshold
        self.reset_timeout = reset_timeout
        self.failures = 0
        self.opened_at = None
        self.state = State.CLOSED

    def call(self, operation, now: int):
        if self.state == State.OPEN:
            if now - self.opened_at < self.reset_timeout:
                raise RuntimeError("Circuit is OPEN; request rejected")
            self.state = State.HALF_OPEN
        try:
            result = operation()
        except Exception:
            if self.state == State.HALF_OPEN:
                self.state = State.OPEN
                self.opened_at = now
            else:
                self.failures += 1
                if self.failures >= self.threshold:
                    self.state = State.OPEN
                    self.opened_at = now
            raise
        self.state = State.CLOSED
        self.failures = 0
        self.opened_at = None
        return result


def payment_service(healthy: bool) -> str:
    if not healthy:
        raise ConnectionError("Payment provider unavailable")
    return "payment-authorized"


def main() -> None:
    breaker = CircuitBreaker(failure_threshold=2, reset_timeout=10)
    for instant, healthy in [(0, False), (1, False), (5, True), (12, True)]:
        try:
            answer = breaker.call(lambda: payment_service(healthy), instant)
            print(instant, answer, breaker.state.value)
        except Exception as error:
            print(instant, type(error).__name__, breaker.state.value, str(error))
    print("Final breaker state:", breaker.state.value)


if __name__ == "__main__":
    main()
