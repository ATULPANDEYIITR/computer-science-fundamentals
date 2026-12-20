#!/usr/bin/env python3
"""Day 114: minimal test runner for unit, integration and regression checks."""
from dataclasses import dataclass
from typing import Callable, Any


def order_total(prices: list[float], discount: float = 0.0, tax: float = 0.0) -> float:
    if not prices or any(price < 0 for price in prices):
        raise ValueError("At least one non-negative price is required")
    if not 0 <= discount <= 1 or not 0 <= tax <= 1:
        raise ValueError("Discount and tax rates must be within 0..1")
    subtotal = sum(prices)
    return round(subtotal * (1 - discount) * (1 + tax), 2)


@dataclass(frozen=True)
class TestCase:
    name: str
    level: str
    check: Callable[[], None]


def equal(actual: Any, expected: Any) -> None:
    if actual != expected:
        raise AssertionError(f"Expected {expected!r}, received {actual!r}")


def raises(error_type: type[Exception], operation: Callable[[], Any]) -> None:
    try:
        operation()
    except error_type:
        return
    except Exception as error:
        raise AssertionError(f"Expected {error_type.__name__}, got {type(error).__name__}") from error
    raise AssertionError(f"Expected {error_type.__name__}, but no exception was raised")


def main() -> None:
    tests = [
        TestCase("unit: one item total", "UNIT",
                 lambda: equal(order_total([100.0]), 100.0)),
        TestCase("unit: discount and tax", "UNIT",
                 lambda: equal(order_total([100.0], 0.10, 0.18), 106.20)),
        TestCase("unit: reject empty order", "UNIT",
                 lambda: raises(ValueError, lambda: order_total([]))),
        TestCase("unit: reject invalid discount", "UNIT",
                 lambda: raises(ValueError, lambda: order_total([10], 1.5))),
        TestCase("integration: line items combined", "INTEGRATION",
                 lambda: equal(order_total([20, 30, 50], 0.10), 90.0)),
        TestCase("regression: zero discount preserves total", "REGRESSION",
                 lambda: equal(order_total([12.34, 7.66], 0.0), 20.0)),
    ]
    results = []
    for test in tests:
        try:
            test.check()
            status, detail = "PASS", "assertions satisfied"
        except Exception as error:
            status, detail = "FAIL", str(error)
        results.append((test, status, detail))
        print(f"{status:4} [{test.level}] {test.name}: {detail}")
    passed = sum(status == "PASS" for _, status, _ in results)
    failed = len(results) - passed
    print(f"Summary: {passed} passed, {failed} failed, {len(results)} total")
    if failed:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
