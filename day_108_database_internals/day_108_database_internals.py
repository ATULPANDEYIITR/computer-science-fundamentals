#!/usr/bin/env python3
"""Day 108: educational storage engine, buffer pool, WAL and redo recovery.

All storage is in memory. The model highlights responsibilities and ordering;
it is not a production database or a replacement for PostgreSQL.
"""
from collections import OrderedDict
from dataclasses import dataclass
from typing import Dict, List


@dataclass(frozen=True)
class Page:
    page_id: int
    rows: tuple
    lsn: int = 0


@dataclass(frozen=True)
class WALRecord:
    lsn: int
    txid: int
    page_id: int
    operation: str
    payload: tuple


class BufferPool:
    """Bounded LRU cache. First key is least recently used."""
    def __init__(self, capacity: int):
        if not isinstance(capacity, int) or capacity < 1:
            raise ValueError("Buffer capacity must be a positive integer")
        self.capacity = capacity
        self.frames: OrderedDict[int, Page] = OrderedDict()
        self.hits = self.misses = self.evictions = 0

    def get(self, page_id: int, disk: Dict[int, Page]) -> Page:
        if page_id in self.frames:
            self.hits += 1
            self.frames.move_to_end(page_id)
            return self.frames[page_id]
        self.misses += 1
        if page_id not in disk:
            raise KeyError("Unknown page: " + str(page_id))
        if len(self.frames) >= self.capacity:
            self.frames.popitem(last=False)
            self.evictions += 1
        page = disk[page_id]
        self.frames[page_id] = page
        return page

    def put(self, page: Page) -> None:
        if page.page_id in self.frames:
            self.frames.move_to_end(page.page_id)
        elif len(self.frames) >= self.capacity:
            self.frames.popitem(last=False)
            self.evictions += 1
        self.frames[page.page_id] = page


class StorageEngine:
    """Models durable pages, an append-only log, commit state and recovery."""
    def __init__(self, pages: List[Page], buffer_capacity: int = 2):
        if not pages or len({p.page_id for p in pages}) != len(pages):
            raise ValueError("At least one page with unique IDs is required")
        if any(p.page_id <= 0 for p in pages):
            raise ValueError("Page IDs must be positive")
        self.disk = {p.page_id: p for p in pages}
        self.buffer = BufferPool(buffer_capacity)
        self.wal: List[WALRecord] = []
        self.next_lsn = self.next_txid = 1
        self.committed = set()

    def read_page(self, page_id: int) -> Page:
        return self.buffer.get(page_id, self.disk)

    def begin(self) -> int:
        txid = self.next_txid
        self.next_txid += 1
        return txid

    def update_page(self, txid: int, page_id: int, rows: tuple) -> Page:
        if txid in self.committed:
            raise ValueError("A committed transaction cannot be modified")
        if page_id not in self.disk:
            raise KeyError("Unknown page")
        if not isinstance(rows, tuple):
            raise TypeError("Page contents must be a tuple")
        self.read_page(page_id)
        record = WALRecord(self.next_lsn, txid, page_id, "REPLACE_ROWS", rows)
        self.next_lsn += 1
        self.wal.append(record)  # WAL record precedes the dirty buffer update.
        page = Page(page_id, rows, record.lsn)
        self.buffer.put(page)
        return page

    def commit(self, txid: int) -> None:
        if not any(record.txid == txid for record in self.wal):
            raise ValueError("Cannot commit a transaction with no logged changes")
        self.committed.add(txid)
        # A real engine flushes a commit record before acknowledging COMMIT.

    def flush_page(self, page_id: int) -> None:
        page = self.buffer.frames.get(page_id)
        if page is None:
            return
        durable_lsn = max((record.lsn for record in self.wal), default=0)
        if durable_lsn < page.lsn:
            raise RuntimeError("WAL must be durable before the data page")
        self.disk[page_id] = page

    def simulate_crash(self) -> None:
        self.buffer.frames.clear()  # volatile frames disappear

    def recover(self) -> None:
        for record in self.wal:
            if record.txid not in self.committed:
                continue
            current = self.disk[record.page_id]
            if record.lsn > current.lsn:
                self.disk[record.page_id] = Page(
                    record.page_id, record.payload, record.lsn
                )

    def scan(self, fragment: str) -> list:
        result = []
        for page_id in sorted(self.disk):
            result.extend(row for row in self.read_page(page_id).rows
                          if fragment in str(row))
        return result


def main() -> None:
    engine = StorageEngine([
        Page(1, ("customer: Ada", "customer: Lin")),
        Page(2, ("order: 100", "order: 101")),
        Page(3, ("order: 102", "invoice: 500")),
    ], 2)
    engine.read_page(1)
    engine.read_page(1)
    engine.read_page(2)
    engine.read_page(3)
    print("Buffer hits/misses/evictions:",
          engine.buffer.hits, engine.buffer.misses, engine.buffer.evictions)

    txid = engine.begin()
    engine.update_page(txid, 2, ("order: 100", "order: 101", "order: 102"))
    engine.commit(txid)
    engine.simulate_crash()
    engine.recover()
    assert "order: 102" in engine.disk[2].rows
    print("Recovered page:", engine.disk[2])
    print("Predicate scan:", engine.scan("Ada"))

    try:
        BufferPool(0)
    except ValueError as error:
        print("Expected validation:", error)


if __name__ == "__main__":
    main()
