
"use strict";

const { EventEmitter } = require("node:events");
const { randomUUID } = require("node:crypto");

class DatabaseError extends Error {
    constructor(message, code = "DATABASE_ERROR") {
        super(message);
        this.name = "DatabaseError";
        this.code = code;
    }
}

class ConstraintError extends DatabaseError {
    constructor(message) {
        super(message, "CONSTRAINT_VIOLATION");
        this.name = "ConstraintError";
    }
}

class Column {
    constructor({ name, type, nullable = false, unique = false }) {
        if (!name || !type) {
            throw new DatabaseError("Column name and type are required.");
        }

        this.name = name;
        this.type = type;
        this.nullable = nullable;
        this.unique = unique;
        Object.freeze(this);
    }
}

class Table {
    constructor(name, columns, primaryKey, foreignKeys = []) {
        this.name = name;
        this.columns = new Map(
            columns.map(column => [column.name, column])
        );
        this.primaryKey = primaryKey;
        this.foreignKeys = foreignKeys;
        this.rows = new Map();
        this.uniqueIndexes = new Map();

        if (!this.columns.has(primaryKey)) {
            throw new DatabaseError(
                `Primary key ${primaryKey} does not exist.`
            );
        }

        for (const column of columns) {
            if (column.unique || column.name === primaryKey) {
                this.uniqueIndexes.set(column.name, new Map());
            }
        }
    }

    validate(row) {
        for (const key of Object.keys(row)) {
            if (!this.columns.has(key)) {
                throw new ConstraintError(
                    `Unknown column ${this.name}.${key}`
                );
            }
        }

        for (const [name, column] of this.columns) {
            const value = row[name];

            if (
                (value === undefined || value === null) &&
                !column.nullable
            ) {
                throw new ConstraintError(
                    `${name} cannot be NULL.`
                );
            }

            if (value !== null && value !== undefined) {
                if (column.type === "string" && typeof value !== "string") {
                    throw new ConstraintError(`${name} must be a string.`);
                }

                if (column.type === "number" &&
                    (typeof value !== "number" || !Number.isFinite(value))) {
                    throw new ConstraintError(`${name} must be a finite number.`);
                }
            }
        }
    }

    insert(row) {
        this.validate(row);

        const key = row[this.primaryKey];

        if (this.rows.has(key)) {
            throw new ConstraintError(
                `Duplicate primary key in ${this.name}.`
            );
        }

        for (const [column, index] of this.uniqueIndexes) {
            const value = row[column];

            if (value !== null && value !== undefined && index.has(value)) {
                throw new ConstraintError(
                    `Unique constraint violated: ${column}`
                );
            }
        }

        const stored = Object.freeze({ ...row });
        this.rows.set(key, stored);

        for (const [column, index] of this.uniqueIndexes) {
            const value = row[column];

            if (value !== null && value !== undefined) {
                index.set(value, key);
            }
        }

        return stored;
    }

    findByPrimaryKey(key) {
        return this.rows.get(key) ?? null;
    }

    findWhere(predicate) {
        const results = [];

        for (const row of this.rows.values()) {
            if (predicate(row)) {
                results.push(row);
            }
        }

        return results;
    }

    all() {
        return [...this.rows.values()];
    }
}

class RelationalDatabase extends EventEmitter {
    constructor(name) {
        super();
        this.name = name;
        this.tables = new Map();
        this.version = 0;
    }

    createTable(table) {
        if (this.tables.has(table.name)) {
            throw new DatabaseError(
                `Table ${table.name} already exists.`
            );
        }

        this.tables.set(table.name, table);
        this.version++;
        this.emit("tableCreated", table.name);
    }

    getTable(name) {
        const table = this.tables.get(name);

        if (!table) {
            throw new DatabaseError(`Table ${name} does not exist.`);
        }

        return table;
    }

    insert(tableName, row) {
        const table = this.getTable(tableName);

        for (const foreignKey of table.foreignKeys) {
            const referenced = this.getTable(foreignKey.table);
            const exists = referenced.findByPrimaryKey(
                row[foreignKey.column]
            );

            if (!exists) {
                throw new ConstraintError(
                    `Foreign key violation in ${tableName}.`
                );
            }
        }

        const inserted = table.insert(row);
        this.version++;

        this.emit("rowInserted", {
            table: tableName,
            primaryKey: row[table.primaryKey]
        });

        return inserted;
    }

    transaction(callback) {
        // Snapshot all table rows. A failed transaction restores every table.
        const snapshot = new Map();

        for (const [name, table] of this.tables) {
            snapshot.set(name, new Map(table.rows));
        }

        const originalVersion = this.version;

        try {
            const result = callback(this);

            if (result && typeof result.then === "function") {
                throw new DatabaseError(
                    "Use transactionAsync for asynchronous transactions."
                );
            }

            this.emit("transactionCommitted", {
                version: this.version
            });

            return result;
        } catch (error) {
            for (const [name, rows] of snapshot) {
                const table = this.tables.get(name);
                table.rows = new Map(rows);

                // Rebuild indexes after rollback.
                for (const [column, index] of table.uniqueIndexes) {
                    index.clear();

                    for (const [key, row] of table.rows) {
                        const value = row[column];

                        if (value !== null && value !== undefined) {
                            index.set(value, key);
                        }
                    }
                }
            }

            this.version = originalVersion;

            this.emit("transactionRolledBack", {
                error: error.message
            });

            throw error;
        }
    }

    async transactionAsync(callback) {
        // Serialize asynchronous transactions to avoid interleaved writes.
        if (this.transactionLocked) {
            throw new DatabaseError("Concurrent transaction is not permitted.");
        }

        this.transactionLocked = true;

        try {
            return this.transaction(() => callback(this));
        } finally {
            this.transactionLocked = false;
        }
    }

    describe() {
        return [...this.tables.values()].map(table => ({
            table: table.name,
            columns: [...table.columns.values()].map(column => ({
                name: column.name,
                type: column.type,
                nullable: column.nullable,
                unique: column.unique
            })),
            primaryKey: table.primaryKey,
            rows: table.rows.size
        }));
    }
}

class LibraryService {
    constructor(database) {
        this.database = database;
    }

    registerAuthor(name, email) {
        return this.database.insert("authors", {
            authorId: randomUUID(),
            name,
            email
        });
    }

    registerBook(title, authorId, price) {
        if (price < 0) {
            throw new ConstraintError("Book price cannot be negative.");
        }

        return this.database.insert("books", {
            bookId: randomUUID(),
            title,
            authorId,
            price
        });
    }

    registerMember(name, email) {
        return this.database.insert("members", {
            memberId: randomUUID(),
            name,
            email
        });
    }

    getBooksWithAuthors() {
        const books = this.database.getTable("books").all();
        const authors = this.database.getTable("authors");

        return books.map(book => {
            const author = authors.findByPrimaryKey(book.authorId);

            return {
                title: book.title,
                author: author.name,
                price: book.price
            };
        });
    }

    getDatabaseStatistics() {
        return {
            tables: this.database.tables.size,
            books: this.database.getTable("books").all().length,
            authors: this.database.getTable("authors").all().length,
            members: this.database.getTable("members").all().length,
            version: this.database.version
        };
    }
}

function createDatabase() {
    const database = new RelationalDatabase("LibraryDB");

    database.on("tableCreated", name => {
        console.log(`Table created: ${name}`);
    });

    database.on("rowInserted", event => {
        console.log(`Inserted into ${event.table}`);
    });

    database.on("transactionRolledBack", event => {
        console.log(`Rollback: ${event.error}`);
    });

    database.createTable(new Table(
        "authors",
        [
            new Column({ name: "authorId", type: "string" }),
            new Column({ name: "name", type: "string" }),
            new Column({ name: "email", type: "string", unique: true })
        ],
        "authorId"
    ));

    database.createTable(new Table(
        "books",
        [
            new Column({ name: "bookId", type: "string" }),
            new Column({ name: "title", type: "string" }),
            new Column({ name: "authorId", type: "string" }),
            new Column({ name: "price", type: "number" })
        ],
        "bookId",
        [{ column: "authorId", table: "authors" }]
    ));

    database.createTable(new Table(
        "members",
        [
            new Column({ name: "memberId", type: "string" }),
            new Column({ name: "name", type: "string" }),
            new Column({ name: "email", type: "string", unique: true })
        ],
        "memberId"
    ));

    return database;
}

async function main() {
    const database = createDatabase();
    const library = new LibraryService(database);

    const author = library.registerAuthor(
        "Martin Fowler",
        "martin@example.com"
    );

    const secondAuthor = library.registerAuthor(
        "Robert Martin",
        "robert@example.com"
    );

    library.registerBook("Refactoring", author.authorId, 800);
    library.registerBook("Clean Architecture", secondAuthor.authorId, 650);

    library.registerMember("Aarav Sharma", "aarav@example.com");

    console.log("\nRELATIONAL JOIN");
    console.table(library.getBooksWithAuthors());

    console.log("\nDATABASE CATALOG");
    console.dir(database.describe(), { depth: null });

    console.log("\nTRANSACTION ROLLBACK");

    try {
        database.transaction(db => {
            db.insert("members", {
                memberId: randomUUID(),
                name: "Temporary Member",
                email: "temporary@example.com"
            });

            db.insert("members", {
                memberId: randomUUID(),
                name: "Duplicate Member",
                email: "temporary@example.com"
            });
        });
    } catch (error) {
        console.log(error.message);
    }

    console.log("\nDATABASE STATISTICS");
    console.log(library.getDatabaseStatistics());

    console.log("\nFOREIGN KEY VALIDATION");

    try {
        library.registerBook("Invalid Book", "unknown-author", 100);
    } catch (error) {
        console.log(error.message);
    }

    console.log("\nDATABASE OPERATIONS COMPLETED");
}

main().catch(error => {
    console.error("Fatal database error:", error.message);
    process.exitCode = 1;
});
