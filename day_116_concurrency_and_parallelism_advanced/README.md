# Concurrency and Parallelism Advanced: Threads, Processes, Async Tasks and Synchronization

## 1. Learning objectives
Concurrency means multiple tasks make progress during overlapping periods. Parallelism means multiple tasks execute at the same instant on separate execution resources. Concurrency is a program-structure property; parallelism depends on hardware and runtime scheduling.

## 2. Execution models
- **Process:** an operating-system resource container with its own address space. Processes communicate through IPC such as pipes, sockets and shared memory.
- **Thread:** an execution path within a process. Threads share process memory, which makes communication efficient but requires synchronization.
- **Asynchronous task:** a unit of work scheduled by an event loop. Async I/O is useful when a program waits on network, disk or timers; it does not automatically execute CPU instructions in parallel.
- **Thread pool:** reuses a bounded set of worker threads and avoids creating an unbounded thread per task.
- **Process pool:** can execute CPU-bound work in separate processes, with inter-process communication and serialization overhead.

## 3. Race conditions and synchronization
A race condition occurs when the result depends on uncontrolled timing. A critical section accesses shared state. A mutex provides mutual exclusion, while an atomic operation makes a supported update indivisible. Locks need a consistent acquisition order to reduce deadlock risk. Keep critical sections small and avoid holding locks while calling unknown or blocking code.

## 4. Demonstration
The Python program starts several worker threads that increment shared state through a lock and uses a bounded executor to process jobs. The JavaScript program runs asynchronous tasks with a bounded worker count; its event loop overlaps I/O waits but the example does not claim CPU parallelism. C++17 uses std::thread and std::atomic for safe shared counting. Java 17 uses ExecutorService and AtomicInteger. The SQL file illustrates transaction schedules and lock conflicts.

## 5. Run commands
- Python: python day_116_concurrency_and_parallelism_advanced.py
- JavaScript: node day_116_concurrency_and_parallelism_advanced.js
- C++17: g++ -std=c++17 -O2 -Wall -Wextra -pthread day_116_concurrency_and_parallelism_advanced.cpp -o concurrency_lab; run ./concurrency_lab.
- Java 17: javac day_116_concurrency_and_parallelism_advanced.java; run java Day116ConcurrencyAndParallelismAdvanced.
- PostgreSQL: psql -v ON_ERROR_STOP=1 -U postgres -d your_database -f day_116_concurrency_and_parallelism_advanced.sql

## 6. Performance and correctness
More workers do not guarantee higher throughput. Scheduling, synchronization, memory bandwidth, cache locality, I/O capacity, task size and contention affect performance. Measure throughput and latency separately. For correctness, test invariants rather than relying on a particular thread execution order. Use barriers, latches, futures or deterministic test hooks rather than arbitrary sleeps.

## 7. Complexity
The shared-counter operation is O(1), but a lock can serialize all workers. A pool with W workers runs at most W tasks simultaneously. For N equal independent tasks of duration T, idealized wall time is approximately ceil(N/W) × T, but real execution includes startup, scheduling and contention overhead.

## 8. Exercises
- Remove the lock around the Python counter and discuss why observed results can vary.
- Increase and decrease worker counts and measure throughput.
- Explain why the JavaScript async example is concurrent but not necessarily parallel.
- Use a process pool for a CPU-bound workload and measure serialization overhead.
- Draw a wait-for graph for two transactions holding locks in opposite order.
- Explain the difference between an atomic counter and a mutex-protected compound invariant.

## 9. Learning outcomes
You can distinguish concurrency from parallelism, select between processes, threads and asynchronous tasks, use safe shared-state primitives, and reason about contention and deadlocks.