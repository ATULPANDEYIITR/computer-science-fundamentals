#!/usr/bin/env python3
"""Day 116: thread pool and synchronized shared state."""
from concurrent.futures import ThreadPoolExecutor
from threading import Lock
from time import perf_counter


class LockedCounter:
    """Protects a compound shared-state update with one mutex."""
    def __init__(self):
        self.value = 0
        self._lock = Lock()

    def increment(self) -> None:
        with self._lock:
            self.value += 1


def worker(counter: LockedCounter, increments: int) -> int:
    for _ in range(increments):
        counter.increment()
    return increments


def process_job(job_id: int) -> tuple[int, int]:
    # Deterministic CPU work; task completion order is not guaranteed.
    total = sum(range(job_id * 100, job_id * 100 + 100))
    return job_id, total


def main() -> None:
    counter = LockedCounter()
    workers, increments = 4, 5000
    start = perf_counter()
    with ThreadPoolExecutor(max_workers=workers) as executor:
        futures = [executor.submit(worker, counter, increments)
                   for _ in range(workers)]
        completed = sum(future.result() for future in futures)
    elapsed = perf_counter() - start
    expected = workers * increments
    assert counter.value == expected
    print("Thread workers:", workers, "completed increments:", completed)
    print("Counter:", counter.value, "expected:", expected)
    print("Elapsed seconds:", round(elapsed, 6))

    with ThreadPoolExecutor(max_workers=3) as executor:
        jobs = list(executor.map(process_job, range(1, 7)))
    print("Bounded-pool job results:", sorted(jobs))


if __name__ == "__main__":
    main()
