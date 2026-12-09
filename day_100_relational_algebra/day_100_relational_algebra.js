"use strict";

/*
 * RELATIONAL ALGEBRA QUERY ENGINE
 * Node.js 18+
 *
 * Implements immutable relations, query plans, selection,
 * projection, joins, union, intersection and difference.
 *
 * Set semantics are enforced throughout.
 */

const { performance } = require("node:perf_hooks");

class RelationalError extends Error {
    constructor(message) {
        super(message);
        this.name = "RelationalError";
    }
}

class SchemaError extends RelationalError {
    constructor(message) {
        super(message);
        this.name = "SchemaError";
    }
}

class Relation {
    constructor(schema, rows) {
        if (!Array.isArray(schema) || schema.length === 0) {
            throw new SchemaError("Schema must contain attributes.");
        }

        if (
            schema.some(
                name => typeof name !== "string" || !name.trim()
            ) ||
            new Set(schema).size !== schema.length
        ) {
            throw new SchemaError(
                "Attribute names must be unique nonempty strings."
            );
        }

        if (!Array.isArray(rows)) {
            throw new RelationalError("Rows must be an array.");
        }

        this.schema = Object.freeze([...schema]);

        const normalized = new Map();

        for (const row of rows) {
            if (!Array.isArray(row) || row.length !== schema.length) {
                throw new SchemaError(
                    `Expected ${schema.length} values per tuple.`
                );
            }

            const copy = Object.freeze([...row]);

            if (copy.some(value => value === undefined)) {
                throw new RelationalError(
                    "Undefined values are not supported."
                );
            }

            normalized.set(this.key(copy), copy);
        }

        this.rows = Object.freeze([...normalized.values()]);
    }

    // JSON encoding is used for primitive educational datasets.
    // Production systems should use typed binary key encoding.
    static keyOf(row) {
        return JSON.stringify(row);
    }

    key(row) {
        return Relation.keyOf(row);
    }

    get size() {
        return this.rows.length;
    }

    records() {
        return this.rows.map(row =>
            Object.freeze(
                Object.fromEntries(
                    this.schema.map((attribute, index) => [
                        attribute,
                        row[index]
                    ])
                )
            )
        );
    }

    print(title) {
        console.log(`\n${title}`);
        console.table(this.records());
        console.log(`Tuple count: ${this.size}`);
    }
}

function requireAttributes(relation, attributes) {
    if (!Array.isArray(attributes) || attributes.length === 0) {
        throw new SchemaError("At least one attribute is required.");
    }

    if (new Set(attributes).size !== attributes.length) {
        throw new SchemaError("Duplicate projection attributes.");
    }

    for (const attribute of attributes) {
        if (!relation.schema.includes(attribute)) {
            throw new SchemaError(
                `Unknown attribute: ${attribute}`
            );
        }
    }
}

function selection(relation, predicate) {
    if (typeof predicate !== "function") {
        throw new TypeError("Selection requires a predicate.");
    }

    const selected = [];

    for (const row of relation.rows) {
        const record = Object.fromEntries(
            relation.schema.map((name, index) => [
                name,
                row[index]
            ])
        );

        if (predicate(record)) {
            selected.push(row);
        }
    }

    return new Relation(relation.schema, selected);
}

function projection(relation, attributes) {
    requireAttributes(relation, attributes);

    const positions = attributes.map(
        attribute => relation.schema.indexOf(attribute)
    );

    return new Relation(
        attributes,
        relation.rows.map(row =>
            positions.map(position => row[position])
        )
    );
}

function assertCompatible(left, right, operation) {
    if (
        left.schema.length !== right.schema.length ||
        left.schema.some(
            (attribute, index) =>
                attribute !== right.schema[index]
        )
    ) {
        throw new SchemaError(
            `${operation} requires identical ordered schemas.`
        );
    }
}

function union(left, right) {
    assertCompatible(left, right, "Union");

    return new Relation(
        left.schema,
        [...left.rows, ...right.rows]
    );
}

function intersection(left, right) {
    assertCompatible(left, right, "Intersection");

    const rightKeys = new Set(right.rows.map(Relation.keyOf));

    return new Relation(
        left.schema,
        left.rows.filter(row =>
            rightKeys.has(Relation.keyOf(row))
        )
    );
}

function difference(left, right) {
    assertCompatible(left, right, "Difference");

    const rightKeys = new Set(right.rows.map(Relation.keyOf));

    return new Relation(
        left.schema,
        left.rows.filter(row =>
            !rightKeys.has(Relation.keyOf(row))
        )
    );
}

function cartesianProduct(left, right) {
    const overlap = left.schema.filter(
        name => right.schema.includes(name)
    );

    if (overlap.length) {
        throw new SchemaError(
            `Cartesian product attribute collision: ${overlap}`
        );
    }

    const rows = [];

    for (const a of left.rows) {
        for (const b of right.rows) {
            rows.push([...a, ...b]);
        }
    }

    return new Relation(
        [...left.schema, ...right.schema],
        rows
    );
}

function naturalJoin(left, right) {
    const common = left.schema.filter(
        name => right.schema.includes(name)
    );

    const rightOnly = right.schema
        .map((name, index) => ({ name, index }))
        .filter(item => !common.includes(item.name));

    const leftPositions = common.map(
        name => left.schema.indexOf(name)
    );

    const rightPositions = common.map(
        name => right.schema.indexOf(name)
    );

    const index = new Map();

    for (const row of right.rows) {
        const key = JSON.stringify(
            rightPositions.map(position => row[position])
        );

        if (!index.has(key)) {
            index.set(key, []);
        }

        index.get(key).push(row);
    }

    const result = [];

    for (const leftRow of left.rows) {
        const key = JSON.stringify(
            leftPositions.map(position => leftRow[position])
        );

        for (const rightRow of index.get(key) || []) {
            result.push([
                ...leftRow,
                ...rightOnly.map(item => rightRow[item.index])
            ]);
        }
    }

    return new Relation(
        [...left.schema, ...rightOnly.map(item => item.name)],
        result
    );
}

/*
 * QueryPlan represents a sequence of relational operators.
 * Operators are evaluated only when execute() is called.
 */
class QueryPlan {
    constructor(source) {
        this.source = source;
        this.operations = [];
    }

    where(predicate) {
        this.operations.push(
            relation => selection(relation, predicate)
        );
        return this;
    }

    select(...attributes) {
        this.operations.push(
            relation => projection(relation, attributes)
        );
        return this;
    }

    join(other) {
        this.operations.push(
            relation => naturalJoin(relation, other)
        );
        return this;
    }

    execute() {
        return this.operations.reduce(
            (relation, operation) => operation(relation),
            this.source
        );
    }
}

/*
 * Asynchronous execution wrapper.
 * Independent plans can be evaluated concurrently.
 */
async function executeConcurrently(plans) {
    if (!Array.isArray(plans)) {
        throw new TypeError("Plans must be an array.");
    }

    return Promise.all(
        plans.map(async plan => {
            await Promise.resolve();
            return plan.execute();
        })
    );
}

async function main() {
    const employees = new Relation(
        ["employee_id", "name", "department_id", "salary"],
        [
            [101, "Amit", 10, 85000],
            [102, "Neha", 20, 95000],
            [103, "Rahul", 10, 72000],
            [104, "Priya", 30, 110000],
            [105, "Sara", 20, 88000],
            [106, "Vikram", 40, 65000]
        ]
    );

    const departments = new Relation(
        ["department_id", "department_name"],
        [
            [10, "Engineering"],
            [20, "Research"],
            [30, "Security"],
            [40, "Operations"]
        ]
    );

    const current = new Relation(
        ["employee_id", "name"],
        [
            [101, "Amit"],
            [102, "Neha"],
            [103, "Rahul"]
        ]
    );

    const promoted = new Relation(
        ["employee_id", "name"],
        [
            [102, "Neha"],
            [104, "Priya"],
            [105, "Sara"]
        ]
    );

    const start = performance.now();

    // Query optimization: filter before joining to reduce
    // the number of intermediate tuples.
    const query = new QueryPlan(employees)
        .where(employee => employee.salary >= 85000)
        .join(departments)
        .select("employee_id", "name", "department_name");

    const result = query.execute();

    result.print("Optimized employee department query");

    union(current, promoted).print("Union");
    intersection(current, promoted).print("Intersection");
    difference(current, promoted).print("Difference");

    projection(
        employees,
        ["department_id"]
    ).print("Distinct department identifiers");

    naturalJoin(employees, departments).print(
        "Complete natural join"
    );

    const [engineering, research] = await executeConcurrently([
        new QueryPlan(employees)
            .where(employee => employee.department_id === 10),

        new QueryPlan(employees)
            .where(employee => employee.department_id === 20)
    ]);

    engineering.print("Engineering employees");
    research.print("Research employees");

    console.log(
        `Execution time: ${(performance.now() - start).toFixed(3)} ms`
    );

    // Assertions.
    if (union(current, promoted).size !== 5) {
        throw new Error("Union assertion failed.");
    }

    if (intersection(current, promoted).size !== 1) {
        throw new Error("Intersection assertion failed.");
    }

    if (difference(current, promoted).size !== 2) {
        throw new Error("Difference assertion failed.");
    }

    if (result.size !== 3) {
        throw new Error("Query result assertion failed.");
    }

    console.log("\nAll relational algebra tests passed.");

    // Explicit schema validation test.
    try {
        union(employees, departments);
    } catch (error) {
        console.log(`Expected validation error: ${error.message}`);
    }

    // Explicit attribute validation test.
    try {
        projection(employees, ["unknown"]);
    } catch (error) {
        console.log(`Expected validation error: ${error.message}`);
    }
}

main().catch(error => {
    console.error("Execution failed:", error.message);
    process.exitCode = 1;
});
