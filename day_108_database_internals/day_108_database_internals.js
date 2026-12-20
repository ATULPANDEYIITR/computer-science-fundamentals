"use strict";

/*
 * Day 108: Database internals.
 * Models durable pages, an LRU buffer pool, WAL ordering and redo recovery.
 * In-memory teaching simulation only; it performs no durable disk I/O.
 */

class BufferPool {
    constructor(capacity) {
        if (!Number.isInteger(capacity) || capacity < 1) {
            throw new RangeError("Capacity must be a positive integer");
        }
        this.capacity = capacity;
        this.frames = new Map(); // insertion order: least to most recently used
        this.hits = 0;
        this.misses = 0;
        this.evictions = 0;
    }

    get(pageId, disk) {
        if (this.frames.has(pageId)) {
            this.hits += 1;
            const page = this.frames.get(pageId);
            this.frames.delete(pageId);
            this.frames.set(pageId, page);
            return page;
        }
        this.misses += 1;
        if (!disk.has(pageId)) throw new Error("Unknown page " + pageId);
        if (this.frames.size >= this.capacity) {
            const oldest = this.frames.keys().next().value;
            this.frames.delete(oldest);
            this.evictions += 1;
        }
        const page = disk.get(pageId);
        this.frames.set(pageId, page);
        return page;
    }

    put(page) {
        if (this.frames.has(page.pageId)) this.frames.delete(page.pageId);
        else if (this.frames.size >= this.capacity) {
            const oldest = this.frames.keys().next().value;
            this.frames.delete(oldest);
            this.evictions += 1;
        }
        this.frames.set(page.pageId, page);
    }
}

class StorageEngine {
    constructor(pages, capacity = 2) {
        if (!Array.isArray(pages) || pages.length === 0) {
            throw new TypeError("Initial pages are required");
        }
        this.disk = new Map();
        for (const page of pages) {
            if (!Number.isSafeInteger(page.pageId) || page.pageId <= 0 ||
                !Array.isArray(page.rows) || this.disk.has(page.pageId)) {
                throw new TypeError("Invalid or duplicate page");
            }
            this.disk.set(page.pageId, Object.freeze({
                pageId: page.pageId, rows: [...page.rows], lsn: page.lsn || 0
            }));
        }
        this.buffer = new BufferPool(capacity);
        this.wal = [];
        this.nextLsn = 1;
        this.nextTxId = 1;
        this.committed = new Set();
    }

    readPage(id) { return this.buffer.get(id, this.disk); }
    begin() { return this.nextTxId++; }

    updatePage(txId, pageId, rows) {
        if (this.committed.has(txId)) throw new Error("Transaction already committed");
        if (!this.disk.has(pageId)) throw new Error("Unknown page");
        if (!Array.isArray(rows)) throw new TypeError("Rows must be an array");
        this.readPage(pageId);
        const record = Object.freeze({
            lsn: this.nextLsn++, txId, pageId, operation: "REPLACE_ROWS",
            payload: [...rows]
        });
        this.wal.push(record); // log record first, dirty page second
        const updated = Object.freeze({
            pageId, rows: [...rows], lsn: record.lsn
        });
        this.buffer.put(updated);
        return updated;
    }

    commit(txId) {
        if (!this.wal.some(record => record.txId === txId)) {
            throw new Error("No logged changes to commit");
        }
        this.committed.add(txId);
        // A production engine durably flushes the commit record here.
    }

    flushPage(pageId) {
        const page = this.buffer.frames.get(pageId);
        if (!page) return;
        const durableLsn = this.wal.reduce(
            (highest, record) => Math.max(highest, record.lsn), 0
        );
        if (durableLsn < page.lsn) throw new Error("WAL-before-data rule violated");
        this.disk.set(pageId, page);
    }

    crash() { this.buffer.frames.clear(); }

    recover() {
        for (const record of this.wal) {
            if (!this.committed.has(record.txId)) continue;
            const current = this.disk.get(record.pageId);
            if (record.lsn > current.lsn) {
                this.disk.set(record.pageId, Object.freeze({
                    pageId: record.pageId, rows: [...record.payload], lsn: record.lsn
                }));
            }
        }
    }

    scan(fragment) {
        const result = [];
        const ids = [...this.disk.keys()].sort((a, b) => a - b);
        for (const id of ids) {
            for (const row of this.readPage(id).rows) {
                if (String(row).includes(fragment)) result.push(row);
            }
        }
        return result;
    }
}

const engine = new StorageEngine([
    { pageId: 1, rows: ["customer: Ada", "customer: Lin"] },
    { pageId: 2, rows: ["order: 100", "order: 101"] },
    { pageId: 3, rows: ["order: 102", "invoice: 500"] }
], 2);

engine.readPage(1);
engine.readPage(1);
engine.readPage(2);
engine.readPage(3);
console.log("Buffer hits/misses/evictions:",
    engine.buffer.hits, engine.buffer.misses, engine.buffer.evictions);

const txId = engine.begin();
engine.updatePage(txId, 2, ["order: 100", "order: 101", "order: 102"]);
engine.commit(txId);
engine.crash();
engine.recover();
if (!engine.disk.get(2).rows.includes("order: 102")) {
    throw new Error("Recovery assertion failed");
}
console.log("Recovered page:", engine.disk.get(2));
console.log("Predicate scan:", engine.scan("Ada"));

try {
    new BufferPool(0);
} catch (error) {
    console.log("Expected validation:", error.message);
}
