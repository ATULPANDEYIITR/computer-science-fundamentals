# Systems Programming Fundamentals: System Calls, Processes, Memory, Files and Signals

## 1. Learning objectives
Systems programming interacts with operating-system abstractions. This lab models process lifecycle, file descriptors, permission checks, signals and memory allocation. The code simulates these concepts in user space; it does not invoke privileged kernel operations or alter system processes.

## 2. System-call boundary
Applications normally request operating-system services through system calls. A system call crosses from user mode into a controlled kernel interface. The kernel validates arguments and permissions, performs the operation, and returns a result or error. Common categories include process creation and control, file operations, memory management, networking, clocks and synchronization.

A library function is not necessarily a system call. A standard library may buffer operations or perform additional work before making one or more kernel requests.

## 3. Processes and signals
A process has an identity, address space, open resources, credentials and lifecycle state. Threads share many process resources while maintaining independent execution state. Signals notify a process of asynchronous events; handling rules differ by signal and operating system. Sending a termination signal is not identical to immediately removing a process.

## 4. File descriptors and permissions
A file descriptor is a process-local handle to an open file or another I/O object. Access checks involve the caller's credentials and the resource permissions. Applications should check errors from open, read, write and close operations, avoid leaking descriptors, and validate file paths when working with untrusted input.

## 5. Memory allocation
This lab uses a simple first-fit allocator over a simulated contiguous memory arena. Allocation finds the first free block large enough, splits any remainder, and records the allocated region. Freeing returns a block and coalesces adjacent free blocks. This demonstrates external fragmentation and allocator bookkeeping. It is not a replacement for virtual memory, paging, heap allocators or kernel memory management.

## 6. Implementations
- Python: process model, descriptor table and first-fit allocator. Run: python day_117_systems_programming_fundamentals.py
- JavaScript: object-based process table and free-list allocator. Run: node day_117_systems_programming_fundamentals.js
- C++17: typed process/descriptor structures and coalescing free-list. Compile: g++ -std=c++17 -O2 -Wall -Wextra day_117_systems_programming_fundamentals.cpp -o systems_lab; run ./systems_lab.
- Java 17: records, collections and allocator block management. Compile: javac day_117_systems_programming_fundamentals.java; run java Day117SystemsProgrammingFundamentals.
- PostgreSQL: isolated cs_day117 process, descriptor, memory allocation and syscall-audit tables. Run: psql -v ON_ERROR_STOP=1 -U postgres -d your_database -f day_117_systems_programming_fundamentals.sql.

## 7. Useful Linux tools
Study actual systems safely with:
    ps -ef
    top
    lsof -p PID
    cat /proc/PID/status
    cat /proc/meminfo
    free -h
    df -h
    strace -c ls
Replace PID with a process you own or are authorized to inspect. Tracing and process inspection may be restricted by system policy. Never send signals to processes you do not own or administer.

## 8. Complexity
First-fit allocation scans at most F free blocks, so allocation is O(F). Free and coalescing are O(F) in this simple list implementation. Descriptor lookup is average O(1) with a map. Real allocators use bins, trees, thread-local caches, arenas and page-level mechanisms to reduce overhead and fragmentation.

## 9. Safety and exercises
- Request an allocation larger than the arena and confirm graceful failure.
- Free adjacent blocks and confirm that they coalesce.
- Attempt to open a file for which the process lacks permission.
- Send a graceful termination signal and inspect the state transition.
- Explain the difference between process exit, signal delivery and resource cleanup.
- Compare the simulated allocator with virtual memory and demand paging.

## 10. Learning outcomes
You can explain the user/kernel boundary, process and descriptor abstractions, access checks, signal handling, allocator fragmentation and the distinction between a teaching simulation and actual OS behavior.