#!/usr/bin/env python3
"""Day 117: safe user-space models of process resources and memory allocation."""
from dataclasses import dataclass


@dataclass(frozen=True)
class File:
    path: str
    readable: bool
    writable: bool


class Process:
    def __init__(self, pid: int, files: dict[str, File]):
        if pid <= 0:
            raise ValueError("PID must be positive")
        self.pid = pid
        self.files = files
        self.descriptors: dict[int, tuple[str, str]] = {}
        self.next_fd = 3
        self.state = "RUNNING"

    def open_file(self, path: str, mode: str) -> int:
        if self.state != "RUNNING":
            raise RuntimeError("Process is not running")
        if mode not in {"r", "w", "rw"} or path not in self.files:
            raise ValueError("Invalid mode or unknown file")
        resource = self.files[path]
        if ("r" in mode and not resource.readable) or ("w" in mode and not resource.writable):
            raise PermissionError("Access denied for " + path)
        fd = self.next_fd
        self.next_fd += 1
        self.descriptors[fd] = (path, mode)
        return fd

    def close(self, fd: int) -> None:
        if fd not in self.descriptors:
            raise OSError("Invalid file descriptor")
        del self.descriptors[fd]

    def signal(self, name: str) -> None:
        if name not in {"SIGTERM", "SIGINT"}:
            raise ValueError("Only graceful simulated signals are supported")
        if self.state == "RUNNING":
            self.state = "TERMINATING"


class FirstFitArena:
    def __init__(self, size: int):
        if size <= 0:
            raise ValueError("Arena size must be positive")
        self.free = [(0, size)]
        self.used: dict[int, int] = {}

    def allocate(self, request: int) -> int:
        if request <= 0:
            raise ValueError("Allocation size must be positive")
        for index, (start, length) in enumerate(self.free):
            if length >= request:
                self.free.pop(index)
                if length > request:
                    self.free.insert(index, (start + request, length - request))
                self.used[start] = request
                return start
        raise MemoryError("No free block is large enough")

    def release(self, address: int) -> None:
        if address not in self.used:
            raise ValueError("Unknown allocation address")
        self.free.append((address, self.used.pop(address)))
        self.free.sort()
        merged = []
        for start, length in self.free:
            if merged and merged[-1][0] + merged[-1][1] == start:
                previous, old_length = merged[-1]
                merged[-1] = (previous, old_length + length)
            else:
                merged.append((start, length))
        self.free = merged


def main() -> None:
    files = {
        "/data/report.txt": File("/data/report.txt", True, False),
        "/data/private.key": File("/data/private.key", False, False),
    }
    process = Process(1201, files)
    fd = process.open_file("/data/report.txt", "r")
    print("Process", process.pid, "opened descriptor", fd)
    process.close(fd)
    try:
        process.open_file("/data/private.key", "r")
    except PermissionError as error:
        print("Expected access check:", error)
    process.signal("SIGTERM")
    print("Process state:", process.state)

    arena = FirstFitArena(128)
    first = arena.allocate(32)
    second = arena.allocate(24)
    arena.release(first)
    arena.release(second)
    print("Coalesced free blocks:", arena.free)
    assert arena.free == [(0, 128)]


if __name__ == "__main__":
    main()
