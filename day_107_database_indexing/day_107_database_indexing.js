"use strict";

/*
 * Database Indexing Demonstration
 * B-Tree, Hash, Clustered Indexes and Query Optimization.
 */

class DatabaseIndex {
    constructor() {
        this.records = new Map();
        this.btree = [];
        this.hashIndex = new Map();
        this.priceIndex = [];
        this.clustered = [];
        this.indexesBuilt = false;
    }

    insert(record) {
        if (!record || typeof record !== "object") {
            throw new TypeError("Invalid record");
        }

        const { id, category, price } = record;

        if (!Number.isSafeInteger(id) || id <= 0) {
            throw new RangeError("ID must be a positive safe integer");
        }

        if (this.records.has(id)) {
            throw new Error("Duplicate record ID");
        }

        if (
            typeof category !== "string" ||
            category.length === 0 ||
            category.length > 100
        ) {
            throw new TypeError("Invalid category");
        }

        if (
            typeof price !== "number" ||
            !Number.isFinite(price) ||
            price < 0
        ) {
            throw new RangeError("Invalid price");
        }

        const stored = Object.freeze({ id, category, price });

        this.records.set(id, stored);
        this.btree.push(id);

        if (!this.hashIndex.has(category)) {
            this.hashIndex.set(category, []);
        }

        this.hashIndex.get(category).push(id);
        this.priceIndex.push(stored);
        this.clustered.push(stored);

        this.indexesBuilt = false;
    }

    buildIndexes() {
        this.btree.sort((a, b) => a - b);

        this.priceIndex.sort(
            (a, b) => a.price - b.price || a.id - b.id
        );

        this.clustered.sort((a, b) => a.id - b.id);

        this.indexesBuilt = true;
    }

    ensureIndexes() {
        if (!this.indexesBuilt) {
            throw new Error("Build indexes before querying");
        }
    }

    lowerBound(array, target, getter = value => value) {
        let left = 0;
        let right = array.length;

        while (left < right) {
            const middle = left + Math.floor((right - left) / 2);

            if (getter(array[middle]) < target) {
                left = middle + 1;
            } else {
                right = middle;
            }
        }

        return left;
    }

    upperBound(array, target, getter = value => value) {
        let left = 0;
        let right = array.length;

        while (left < right) {
            const middle = left + Math.floor((right - left) / 2);

            if (getter(array[middle]) <= target) {
                left = middle + 1;
            } else {
                right = middle;
            }
        }

        return left;
    }

    btreeSearch(id) {
        this.ensureIndexes();

        const position = this.lowerBound(this.btree, id);

        if (
            position < this.btree.length &&
            this.btree[position] === id
        ) {
            return this.records.get(id);
        }

        return null;
    }

    hashSearch(category) {
        this.ensureIndexes();

        if (typeof category !== "string") {
            throw new TypeError("Category must be a string");
        }

        return (this.hashIndex.get(category) || [])
            .map(id => this.records.get(id));
    }

    rangeSearch(minimum, maximum) {
        this.ensureIndexes();

        if (
            !Number.isFinite(minimum) ||
            !Number.isFinite(maximum) ||
            minimum > maximum
        ) {
            throw new RangeError("Invalid range");
        }

        const start = this.lowerBound(
            this.priceIndex,
            minimum,
            record => record.price
        );

        const end = this.upperBound(
            this.priceIndex,
            maximum,
            record => record.price
        );

        return this.priceIndex.slice(start, end);
    }

    clusteredScan(minimumId, maximumId) {
        this.ensureIndexes();

        if (
            !Number.isSafeInteger(minimumId) ||
            !Number.isSafeInteger(maximumId) ||
            minimumId > maximumId
        ) {
            throw new RangeError("Invalid ID range");
        }

        const start = this.lowerBound(this.clustered, minimumId, r => r.id);
        const end = this.upperBound(this.clustered, maximumId, r => r.id);

        return this.clustered.slice(start, end);
    }

    optimizeQuery(type) {
        const plans = {
            primary_key: "B-Tree Index Scan",
            category: "Hash Index Scan",
            price_range: "B-Tree Range Index Scan",
            clustered_range: "Clustered Index Scan"
        };

        if (!Object.hasOwn(plans, type)) {
            throw new Error("Unsupported query type");
        }

        return plans[type];
    }
}

function benchmark(label, operation) {
    const start = process.hrtime.bigint();
    const result = operation();
    const end = process.hrtime.bigint();

    const milliseconds = Number(end - start) / 1e6;

    console.log(
        `${label}: ${result.length} records, ${milliseconds.toFixed(4)} ms`
    );
}

function main() {
    const database = new DatabaseIndex();

    let seed = 42;

    function random() {
        seed = (seed * 1664525 + 1013904223) >>> 0;
        return seed / 4294967296;
    }

    const categories = [
        "Electronics",
        "Books",
        "Clothing",
        "Furniture"
    ];

    for (let id = 1; id <= 10000; id++) {
        const category = categories[
            Math.floor(random() * categories.length)
        ];

        const price = Math.round(
            (10 + random() * 4990) * 100
        ) / 100;

        database.insert({ id, category, price });
    }

    database.buildIndexes();

    console.log("DATABASE INDEXING DEMONSTRATION");
    console.log("Records:", database.records.size);

    console.log("\n1. B-Tree Search");
    console.log(database.btreeSearch(500));

    console.log("\n2. Hash Search");
    console.log("Matches:", database.hashSearch("Books").length);

    console.log("\n3. Range Search");
    console.log("Matches:", database.rangeSearch(100, 500).length);

    console.log("\n4. Clustered Scan");
    console.log("Matches:", database.clusteredScan(100, 200).length);

    console.log("\n5. Query Optimization");

    for (const type of [
        "primary_key",
        "category",
        "price_range",
        "clustered_range"
    ]) {
        console.log(type, "->", database.optimizeQuery(type));
    }

    console.log("\n6. Performance Benchmark");

    benchmark("B-Tree equality", () => {
        const result = database.btreeSearch(500);
        return result ? [result] : [];
    });

    benchmark("Hash equality", () => database.hashSearch("Books"));

    benchmark("B-Tree range", () => database.rangeSearch(100, 500));

    benchmark(
        "Clustered scan",
        () => database.clusteredScan(100, 200)
    );
}

try {
    main();
} catch (error) {
    console.error("Execution error:", error.message);
    process.exitCode = 1;
}
