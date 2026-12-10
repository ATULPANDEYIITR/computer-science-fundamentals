"use strict";

/*
 * SQL FUNDAMENTALS
 * A dependency-free Node.js relational query and aggregation engine.
 *
 * Concepts:
 * - Relational tables and records
 * - DDL and DML operations
 * - SELECT and WHERE
 * - Filtering and sorting
 * - DISTINCT and LIMIT
 * - GROUP BY and HAVING
 * - INNER JOIN and LEFT JOIN
 * - Aggregation
 * - Transactions and rollback
 * - Constraints and validation
 *
 * Runtime: Node.js 18+
 */

const assert = require("node:assert/strict");

class DatabaseError extends Error {
    constructor(message, code = "DATABASE_ERROR") {
        super(message);
        this.name = "DatabaseError";
        this.code = code;
    }
}

const deepClone = value => structuredClone(value);

class Table {
    constructor(name, schema, primaryKey) {
        if (!/^[a-z][a-z0-9_]*$/i.test(name)) {
            throw new DatabaseError("Invalid table name.");
        }

        this.name = name;
        this.schema = Object.freeze({ ...schema });
        this.primaryKey = primaryKey;
        this.rows = [];
        this.nextId = 1;
        this.uniqueIndexes = new Map();

        if (!Object.hasOwn(this.schema, primaryKey)) {
            throw new DatabaseError("Primary key is not in schema.");
        }
    }

    validate(record, existing = null) {
        const columns = Object.keys(this.schema);

        for (const key of Object.keys(record)) {
            if (!columns.includes(key)) {
                throw new DatabaseError(`Unknown column: ${key}`);
            }
        }

        for (const [column, rules] of Object.entries(this.schema)) {
            const value = record[column];

            if (rules.required && (value === undefined || value === null)) {
                throw new DatabaseError(`${column} cannot be NULL.`);
            }

            if (value === undefined || value === null) continue;

            if (rules.type === "string" && typeof value !== "string") {
                throw new DatabaseError(`${column} must be a string.`);
            }

            if (
                rules.type === "number" &&
                (typeof value !== "number" || !Number.isFinite(value))
            ) {
                throw new DatabaseError(`${column} must be numeric.`);
            }

            if (
                rules.type === "integer" &&
                (!Number.isSafeInteger(value))
            ) {
                throw new DatabaseError(`${column} must be an integer.`);
            }

            if (rules.min !== undefined && value < rules.min) {
                throw new DatabaseError(`${column} is below minimum.`);
            }

            if (rules.max !== undefined && value > rules.max) {
                throw new DatabaseError(`${column} exceeds maximum.`);
            }

            if (rules.allowed && !rules.allowed.includes(value)) {
                throw new DatabaseError(`${column} has an invalid value.`);
            }

            if (rules.nonEmpty && value.trim().length === 0) {
                throw new DatabaseError(`${column} cannot be empty.`);
            }

            if (rules.unique) {
                const duplicate = this.rows.some(row =>
                    row[column] === value &&
                    row[this.primaryKey] !== existing?.[this.primaryKey]
                );

                if (duplicate) {
                    throw new DatabaseError(`${column} must be unique.`);
                }
            }
        }
    }

    insert(record) {
        const normalized = { ...record };

        if (normalized[this.primaryKey] === undefined) {
            normalized[this.primaryKey] = this.nextId;
        }

        if (this.rows.some(
            row => row[this.primaryKey] === normalized[this.primaryKey]
        )) {
            throw new DatabaseError("Duplicate primary key.");
        }

        this.validate(normalized);

        this.rows.push(Object.freeze(normalized));
        this.nextId = Math.max(
            this.nextId,
            normalized[this.primaryKey] + 1
        );

        return deepClone(normalized);
    }

    select(predicate = () => true) {
        return this.rows
            .filter(predicate)
            .map(deepClone);
    }

    update(predicate, changes) {
        const targets = this.rows.filter(predicate);
        const replacements = [];

        for (const row of targets) {
            const updated = { ...row, ...changes };

            if (updated[this.primaryKey] !== row[this.primaryKey]) {
                throw new DatabaseError("Primary key updates are prohibited.");
            }

            this.validate(updated, row);
            replacements.push([row, Object.freeze(updated)]);
        }

        for (const [original, replacement] of replacements) {
            const index = this.rows.indexOf(original);
            this.rows[index] = replacement;
        }

        return replacements.length;
    }

    delete(predicate) {
        const initialLength = this.rows.length;
        this.rows = this.rows.filter(row => !predicate(row));
        return initialLength - this.rows.length;
    }

    distinct(column) {
        if (!Object.hasOwn(this.schema, column)) {
            throw new DatabaseError(`Unknown column: ${column}`);
        }

        return [...new Set(this.rows.map(row => row[column]))];
    }

    addUniqueIndex(column) {
        if (!Object.hasOwn(this.schema, column)) {
            throw new DatabaseError("Cannot index an unknown column.");
        }

        const index = new Map();

        for (const row of this.rows) {
            const value = row[column];

            if (index.has(value)) {
                throw new DatabaseError("Unique index creation failed.");
            }

            index.set(value, row[this.primaryKey]);
        }

        this.uniqueIndexes.set(column, index);
    }
}

class RelationalDatabase {
    constructor() {
        this.tables = new Map();
        this.transactionActive = false;
    }

    createTable(name, schema, primaryKey) {
        if (this.tables.has(name)) {
            throw new DatabaseError(`Table already exists: ${name}`);
        }

        const table = new Table(name, schema, primaryKey);
        this.tables.set(name, table);

        return table;
    }

    table(name) {
        const table = this.tables.get(name);

        if (!table) {
            throw new DatabaseError(`Table does not exist: ${name}`);
        }

        return table;
    }

    dropTable(name) {
        if (!this.tables.has(name)) {
            throw new DatabaseError("Cannot drop a missing table.");
        }

        this.tables.delete(name);
    }

    async transaction(operation) {
        if (this.transactionActive) {
            throw new DatabaseError("Nested transactions are unsupported.");
        }

        const snapshot = new Map(
            [...this.tables.entries()].map(([name, table]) => {
                const copy = new Table(
                    name,
                    table.schema,
                    table.primaryKey
                );

                copy.rows = [...table.rows];
                copy.nextId = table.nextId;
                copy.uniqueIndexes = new Map(table.uniqueIndexes);

                return [name, copy];
            })
        );

        this.transactionActive = true;

        try {
            const result = await operation();
            this.transactionActive = false;
            return result;
        } catch (error) {
            this.tables = snapshot;
            this.transactionActive = false;
            throw error;
        }
    }
}

class QueryEngine {
    static select(rows, {
        where = () => true,
        columns = null,
        orderBy = [],
        limit = Infinity
    } = {}) {
        if (!Number.isSafeInteger(limit) && limit !== Infinity) {
            throw new DatabaseError("LIMIT must be a safe integer.");
        }

        if (limit < 0) {
            throw new DatabaseError("LIMIT cannot be negative.");
        }

        let result = rows.filter(where).map(deepClone);

        for (const column of columns || []) {
            if (result.some(row => !Object.hasOwn(row, column))) {
                throw new DatabaseError(`Unknown selected column: ${column}`);
            }
        }

        if (columns) {
            result = result.map(row =>
                Object.fromEntries(columns.map(column => [column, row[column]]))
            );
        }

        if (orderBy.length) {
            result.sort((a, b) => {
                for (const { column, direction = "ASC" } of orderBy) {
                    const sign = direction === "DESC" ? -1 : 1;
                    const left = a[column];
                    const right = b[column];

                    if (left < right) return -sign;
                    if (left > right) return sign;
                }

                return 0;
            });
        }

        return result.slice(0, limit);
    }

    static innerJoin(left, right, leftKey, rightKey) {
        const index = new Map();

        for (const row of right) {
            const key = row[rightKey];

            if (!index.has(key)) index.set(key, []);
            index.get(key).push(row);
        }

        const result = [];

        for (const leftRow of left) {
            for (const rightRow of index.get(leftRow[leftKey]) || []) {
                result.push({
                    ...leftRow,
                    ...Object.fromEntries(
                        Object.entries(rightRow).map(([key, value]) => [
                            `right_${key}`,
                            value
                        ])
                    )
                });
            }
        }

        return result;
    }

    static leftJoin(left, right, leftKey, rightKey) {
        const index = new Map();

        for (const row of right) {
            const key = row[rightKey];

            if (!index.has(key)) index.set(key, []);
            index.get(key).push(row);
        }

        const rightColumns = right.length
            ? Object.keys(right[0])
            : [];

        return left.flatMap(leftRow => {
            const matches = index.get(leftRow[leftKey]);

            if (!matches) {
                return [{
                    ...leftRow,
                    ...Object.fromEntries(
                        rightColumns.map(key => [`right_${key}`, null])
                    )
                }];
            }

            return matches.map(rightRow => ({
                ...leftRow,
                ...Object.fromEntries(
                    Object.entries(rightRow).map(([key, value]) => [
                        `right_${key}`,
                        value
                    ])
                )
            }));
        });
    }

    static groupBy(rows, keyFunction, aggregateFunctions) {
        const groups = new Map();

        for (const row of rows) {
            const key = keyFunction(row);

            if (!groups.has(key)) groups.set(key, []);
            groups.get(key).push(row);
        }

        return [...groups.entries()].map(([key, group]) => {
            const aggregates = {};

            for (const [name, operation] of Object.entries(
                aggregateFunctions
            )) {
                aggregates[name] = operation(group);
            }

            return { group: key, ...aggregates };
        });
    }
}

function createDatabase() {
    const database = new RelationalDatabase();

    const customers = database.createTable("customers", {
        customer_id: { type: "integer", required: true },
        full_name: { type: "string", required: true, nonEmpty: true },
        email: { type: "string", required: true, unique: true },
        city: { type: "string", required: true }
    }, "customer_id");

    const products = database.createTable("products", {
        product_id: { type: "integer", required: true },
        product_name: { type: "string", required: true, unique: true },
        category: { type: "string", required: true },
        price: { type: "number", required: true, min: 0 },
        stock: { type: "integer", required: true, min: 0 }
    }, "product_id");

    const orders = database.createTable("orders", {
        order_id: { type: "integer", required: true },
        customer_id: { type: "integer", required: true },
        order_date: { type: "string", required: true },
        status: {
            type: "string",
            required: true,
            allowed: ["PENDING", "COMPLETED", "CANCELLED"]
        }
    }, "order_id");

    customers.insert({
        full_name: "Atul Pandey",
        email: "atul@example.com",
        city: "Lucknow"
    });

    customers.insert({
        full_name: "Priya Sharma",
        email: "priya@example.com",
        city: "Delhi"
    });

    customers.insert({
        full_name: "Rahul Verma",
        email: "rahul@example.com",
        city: "Mumbai"
    });

    customers.insert({
        full_name: "Neha Singh",
        email: "neha@example.com",
        city: "Lucknow"
    });

    products.insert({
        product_name: "Laptop",
        category: "Electronics",
        price: 65000,
        stock: 12
    });

    products.insert({
        product_name: "Keyboard",
        category: "Electronics",
        price: 1500,
        stock: 50
    });

    products.insert({
        product_name: "Monitor",
        category: "Electronics",
        price: 12000,
        stock: 20
    });

    products.insert({
        product_name: "Office Chair",
        category: "Furniture",
        price: 8500,
        stock: 15
    });

    products.insert({
        product_name: "Notebook",
        category: "Stationery",
        price: 100,
        stock: 200
    });

    orders.insert({
        customer_id: 1,
        order_date: "2026-12-01",
        status: "COMPLETED"
    });

    orders.insert({
        customer_id: 2,
        order_date: "2026-12-02",
        status: "PENDING"
    });

    orders.insert({
        customer_id: 3,
        order_date: "2026-12-03",
        status: "COMPLETED"
    });

    return database;
}

function print(title, data) {
    console.log(`\n${"=".repeat(65)}`);
    console.log(title);
    console.log("=".repeat(65));
    console.table(data);
}

async function main() {
    const db = createDatabase();

    const customers = db.table("customers");
    const products = db.table("products");
    const orders = db.table("orders");

    // SELECT
    print("1. SELECT ALL PRODUCTS", products.select());

    // WHERE
    print(
        "2. WHERE: Electronics",
        QueryEngine.select(products.select(), {
            where: product => product.category === "Electronics"
        })
    );

    // AND and comparison operators
    print(
        "3. WHERE WITH MULTIPLE CONDITIONS",
        QueryEngine.select(products.select(), {
            where: product =>
                product.category === "Electronics" &&
                product.price > 1000
        })
    );

    // IN and BETWEEN
    print(
        "4. IN AND BETWEEN",
        QueryEngine.select(products.select(), {
            where: product =>
                ["Electronics", "Furniture"].includes(product.category) &&
                product.price >= 1000 &&
                product.price <= 15000
        })
    );

    // ORDER BY and LIMIT
    print(
        "5. ORDER BY AND LIMIT",
        QueryEngine.select(products.select(), {
            orderBy: [
                { column: "price", direction: "DESC" }
            ],
            limit: 3
        })
    );

    // DISTINCT
    print("6. DISTINCT CITIES", customers.distinct("city").map(city => ({
        city
    })));

    // Aggregation
    const allProducts = products.select();
    const prices = allProducts.map(product => product.price);

    print("7. AGGREGATE FUNCTIONS", [{
        count: prices.length,
        sum: prices.reduce((a, b) => a + b, 0),
        average: prices.reduce((a, b) => a + b, 0) / prices.length,
        minimum: Math.min(...prices),
        maximum: Math.max(...prices)
    }]);

    // GROUP BY and HAVING
    const grouped = QueryEngine.groupBy(
        allProducts,
        product => product.category,
        {
            product_count: group => group.length,
            average_price: group =>
                group.reduce((sum, item) => sum + item.price, 0) /
                group.length,
            total_stock: group =>
                group.reduce((sum, item) => sum + item.stock, 0)
        }
    );

    print(
        "8. GROUP BY AND HAVING",
        grouped.filter(group => group.average_price > 5000)
    );

    // INNER JOIN
    print(
        "9. INNER JOIN CUSTOMERS AND ORDERS",
        QueryEngine.innerJoin(
            customers.select(),
            orders.select(),
            "customer_id",
            "customer_id"
        )
    );

    // LEFT JOIN
    print(
        "10. LEFT JOIN CUSTOMERS AND ORDERS",
        QueryEngine.leftJoin(
            customers.select(),
            orders.select(),
            "customer_id",
            "customer_id"
        )
    );

    // DML: INSERT
    products.insert({
        product_name: "Desk",
        category: "Furniture",
        price: 15000,
        stock: 8
    });

    // DML: UPDATE
    products.update(
        product => product.product_name === "Keyboard",
        { price: 1600 }
    );

    // DML: DELETE
    products.delete(
        product => product.product_name === "Desk"
    );

    print("11. DML RESULTS", products.select());

    // Index creation
    products.addUniqueIndex("product_name");

    // Transaction and rollback
    const previousStock = products.select(
        product => product.product_id === 1
    )[0].stock;

    try {
        await db.transaction(async () => {
            products.update(
                product => product.product_id === 1,
                { stock: previousStock - 1 }
            );

            throw new Error("Simulated failure");
        });
    } catch (error) {
        console.log("\nTransaction rolled back:", error.message);
    }

    const restoredStock = products.select(
        product => product.product_id === 1
    )[0].stock;

    assert.equal(previousStock, restoredStock);

    // Validation
    const invalidCases = [
        () => products.insert({
            product_name: "Invalid",
            category: "Testing",
            price: -10,
            stock: 5
        }),
        () => customers.insert({
            full_name: "Duplicate",
            email: "atul@example.com",
            city: "Delhi"
        }),
        () => products.insert({
            product_name: "Broken",
            category: "Testing",
            price: 10,
            stock: -1
        })
    ];

    for (const operation of invalidCases) {
        assert.throws(operation, DatabaseError);
    }

    // Async execution example
    const report = await Promise.resolve({
        product_count: products.select().length,
        customer_count: customers.select().length,
        order_count: orders.select().length
    });

    print("12. ASYNCHRONOUS DATABASE REPORT", [report]);

    console.log("\nAll SQL fundamentals demonstrations completed.");
}

main().catch(error => {
    console.error("Execution failed:", error);
    process.exitCode = 1;
});
