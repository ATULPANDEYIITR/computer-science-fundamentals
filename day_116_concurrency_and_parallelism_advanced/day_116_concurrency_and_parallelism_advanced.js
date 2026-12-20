"use strict";

/*
 * Day 116: bounded asynchronous task scheduling.
 * JavaScript's event loop overlaps asynchronous waits; this is not a claim
 * that ordinary JavaScript callbacks run CPU instructions in parallel.
 */
async function runWithLimit(items, limit, operation) {
    if (!Number.isInteger(limit) || limit < 1) {
        throw new RangeError("Concurrency limit must be positive");
    }
    const results = new Array(items.length);
    let nextIndex = 0;

    async function worker() {
        while (true) {
            const index = nextIndex++;
            if (index >= items.length) return;
            results[index] = await operation(items[index]);
        }
    }

    const workers = Array.from(
        {length: Math.min(limit, items.length)}, () => worker()
    );
    await Promise.all(workers);
    return results;
}

async function simulatedIo(jobId) {
    // Promise scheduling represents an I/O wait without blocking the event loop.
    await new Promise(resolve => setTimeout(resolve, 5));
    return {jobId, status: "complete", checksum: jobId * 17};
}

async function main() {
    const jobs = [1, 2, 3, 4, 5, 6, 7, 8];
    const results = await runWithLimit(jobs, 3, simulatedIo);
    console.log("Submitted jobs:", jobs.length);
    console.log("Concurrency limit:", 3);
    console.log("Results in input order:", results);
    if (results.length !== jobs.length ||
        results.some((item, index) => item.jobId !== jobs[index])) {
        throw new Error("Task scheduler lost or reordered result slots");
    }
}

main().catch(error => {
    console.error("Concurrency lab failed:", error.message);
    process.exitCode = 1;
});
