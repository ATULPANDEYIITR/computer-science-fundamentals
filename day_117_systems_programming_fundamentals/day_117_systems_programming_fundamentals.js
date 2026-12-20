"use strict";

/* Day 117: process resources, permissions, signals and a first-fit allocator. */
class Process {
    constructor(pid, files) {
        if (!Number.isSafeInteger(pid) || pid <= 0) throw new RangeError("PID must be positive");
        this.pid = pid;
        this.files = new Map(files.map(file => [file.path, file]));
        this.descriptors = new Map();
        this.nextFd = 3;
        this.state = "RUNNING";
    }
    openFile(path, mode) {
        if (this.state !== "RUNNING") throw new Error("Process is not running");
        if (!["r", "w", "rw"].includes(mode) || !this.files.has(path)) {
            throw new Error("Invalid mode or unknown file");
        }
        const file = this.files.get(path);
        if ((mode.includes("r") && !file.readable) ||
            (mode.includes("w") && !file.writable)) {
            throw new Error("Access denied for " + path);
        }
        const fd = this.nextFd++;
        this.descriptors.set(fd, {path, mode});
        return fd;
    }
    close(fd) {
        if (!this.descriptors.delete(fd)) throw new Error("Invalid file descriptor");
    }
    signal(name) {
        if (!["SIGTERM", "SIGINT"].includes(name)) throw new Error("Unsupported simulated signal");
        if (this.state === "RUNNING") this.state = "TERMINATING";
    }
}

class FirstFitArena {
    constructor(size) {
        if (!Number.isInteger(size) || size <= 0) throw new RangeError("Arena size must be positive");
        this.free = [{start: 0, size}];
        this.used = new Map();
    }
    allocate(request) {
        if (!Number.isInteger(request) || request <= 0) throw new RangeError("Request must be positive");
        const index = this.free.findIndex(block => block.size >= request);
        if (index < 0) throw new Error("No free block is large enough");
        const block = this.free[index];
        this.free.splice(index, 1);
        if (block.size > request) {
            this.free.splice(index, 0, {start: block.start + request, size: block.size - request});
        }
        this.used.set(block.start, request);
        return block.start;
    }
    release(address) {
        if (!this.used.has(address)) throw new Error("Unknown allocation address");
        this.free.push({start: address, size: this.used.get(address)});
        this.used.delete(address);
        this.free.sort((a, b) => a.start - b.start);
        const merged = [];
        for (const block of this.free) {
            const last = merged[merged.length - 1];
            if (last && last.start + last.size === block.start) last.size += block.size;
            else merged.push({...block});
        }
        this.free = merged;
    }
}

const process = new Process(1201, [
    {path: "/data/report.txt", readable: true, writable: false},
    {path: "/data/private.key", readable: false, writable: false}
]);
const fd = process.openFile("/data/report.txt", "r");
console.log("Process", process.pid, "opened descriptor", fd);
process.close(fd);
try {
    process.openFile("/data/private.key", "r");
} catch (error) {
    console.log("Expected access check:", error.message);
}
process.signal("SIGTERM");
console.log("Process state:", process.state);

const arena = new FirstFitArena(128);
const first = arena.allocate(32);
const second = arena.allocate(24);
arena.release(first);
arena.release(second);
console.log("Coalesced free blocks:", arena.free);
if (arena.free.length !== 1 || arena.free[0].size !== 128) {
    throw new Error("Free-block coalescing failed");
}
