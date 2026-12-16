#!/usr/bin/env python3
"""
Database Indexing Demonstration
Features:
- B-Tree indexing
- Hash indexing
- Clustered indexing
- Simple query optimization
- Equality and range searches
- Performance benchmarking
"""

from bisect import bisect_left, bisect_right
from dataclasses import dataclass
from collections import defaultdict
from time import perf_counter
import random


@dataclass(frozen=True)
class Record:
    record_id: int
    category: str
    price: float


class DatabaseIndex:
    def __init__(self):
        self.records = {}
        self.btree = []
        self.hash_index = defaultdict(list)
        self.price_index = []
        self.clustered = []

    def insert(self, record):
        if not isinstance(record, Record):
            raise TypeError("Invalid record type")

        if record.record_id <= 0:
            raise ValueError("Record ID must be positive")

        if record.record_id in self.records:
            raise ValueError("Duplicate record ID")

        if not record.category or len(record.category) > 100:
            raise ValueError("Invalid category")

        if record.price < 0:
            raise ValueError("Price cannot be negative")

        self.records[record.record_id] = record
        self.btree.append(record.record_id)
        self.hash_index[record.category].append(record.record_id)
        self.price_index.append((record.price, record.record_id))
        self.clustered.append(record)

    def build_indexes(self):
        self.btree.sort()
        self.price_index.sort()
        self.clustered.sort(key=lambda r: r.record_id)

    def btree_search(self, record_id):
        position = bisect_left(self.btree, record_id)

        if position < len(self.btree):
            if self.btree[position] == record_id:
                return self.records[record_id]

        return None

    def hash_search(self, category):
        return [
            self.records[record_id]
            for record_id in self.hash_index.get(category, [])
        ]

    def range_search(self, minimum, maximum):
        if minimum > maximum:
            raise ValueError("Minimum cannot exceed maximum")

        start = bisect_left(self.price_index, (minimum, 0))
        end = bisect_right(self.price_index, (maximum, float("inf")))

        return [
            self.records[record_id]
            for _, record_id in self.price_index[start:end]
        ]

    def clustered_scan(self, minimum_id, maximum_id):
        if minimum_id > maximum_id:
            raise ValueError("Invalid ID range")

        start = bisect_left(self.btree, minimum_id)
        end = bisect_right(self.btree, maximum_id)

        return [
            self.records[record_id]
            for record_id in self.btree[start:end]
        ]

    def optimize_query(self, query_type):
        strategies = {
            "primary_key": "B-Tree Index Scan",
            "category": "Hash Index Scan",
            "price_range": "B-Tree Range Index Scan",
            "clustered_range": "Clustered Index Scan",
        }

        if query_type not in strategies:
            raise ValueError("Unsupported query type")

        return strategies[query_type]


def benchmark(label, operation):
    start = perf_counter()
    result = operation()
    elapsed = perf_counter() - start

    print(
        f"{label}: {len(result)} records, "
        f"{elapsed:.6f} seconds"
    )


def main():
    database = DatabaseIndex()

    random.seed(42)

    categories = ["Electronics", "Books", "Clothing", "Furniture"]

    for record_id in range(1, 10001):
        database.insert(
            Record(
                record_id=record_id,
                category=random.choice(categories),
                price=round(random.uniform(10, 5000), 2)
            )
        )

    database.build_indexes()

    print("DATABASE INDEXING DEMONSTRATION")
    print("=" * 45)
    print("Total records:", len(database.records))

    print("\n1. B-Tree Primary Key Search")
    print(database.btree_search(500))

    print("\n2. Hash Index Search")
    print("Matching records:", len(database.hash_search("Books")))

    print("\n3. B-Tree Price Range Search")
    print("Matching records:", len(database.range_search(100, 500)))

    print("\n4. Clustered Range Scan")
    print("Matching records:", len(database.clustered_scan(100, 200)))

    print("\n5. Query Optimizer")
    for query_type in (
        "primary_key",
        "category",
        "price_range",
        "clustered_range"
    ):
        print(
            query_type,
            "->",
            database.optimize_query(query_type)
        )

    print("\n6. Performance Benchmark")
    benchmark("B-Tree equality", lambda: [
        database.btree_search(500)
    ] if database.btree_search(500) else [])

    benchmark(
        "Hash equality",
        lambda: database.hash_search("Books")
    )

    benchmark(
        "B-Tree range",
        lambda: database.range_search(100, 500)
    )

    benchmark(
        "Clustered scan",
        lambda: database.clustered_scan(100, 200)
    )


if __name__ == "__main__":
    try:
        main()
    except (ValueError, TypeError) as error:
        print("Input error:", error)
    except Exception as error:
        print("Execution error:", error)
