
import java.math.BigDecimal;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Optional;
import java.util.Set;
import java.util.UUID;
import java.util.function.Predicate;
import java.util.stream.Collectors;

public class DatabaseFundamentals {

    enum DataType {
        INTEGER,
        TEXT,
        DECIMAL
    }

    record Column(
        String name,
        DataType type,
        boolean nullable,
        boolean unique
    ) {
        Column {
            Objects.requireNonNull(name);
            Objects.requireNonNull(type);

            if (name.isBlank()) {
                throw new IllegalArgumentException(
                    "Column name cannot be empty."
                );
            }
        }
    }

    record ForeignKey(
        String column,
        String referencedTable,
        String referencedColumn
    ) {}

    record Author(
        int id,
        String name,
        String email
    ) {}

    record Book(
        int id,
        String title,
        int authorId,
        BigDecimal price
    ) {}

    record Member(
        UUID id,
        String name,
        String email
    ) {}

    record BookView(
        String title,
        String author,
        BigDecimal price
    ) {}

    static class DatabaseException extends RuntimeException {
        DatabaseException(String message) {
            super(message);
        }
    }

    static class ConstraintViolationException
            extends DatabaseException {
        ConstraintViolationException(String message) {
            super(message);
        }
    }

    static class Schema {
        private final String name;
        private final Map<String, Column> columns;
        private final String primaryKey;
        private final List<ForeignKey> foreignKeys;

        Schema(
            String name,
            List<Column> columns,
            String primaryKey,
            List<ForeignKey> foreignKeys
        ) {
            this.name = Objects.requireNonNull(name);
            this.primaryKey = Objects.requireNonNull(primaryKey);
            this.foreignKeys = List.copyOf(foreignKeys);

            Map<String, Column> columnMap = new LinkedHashMap<>();

            for (Column column : columns) {
                if (columnMap.putIfAbsent(
                    column.name(), column
                ) != null) {
                    throw new DatabaseException(
                        "Duplicate column: " + column.name()
                    );
                }
            }

            if (!columnMap.containsKey(primaryKey)) {
                throw new DatabaseException(
                    "Primary key column is missing."
                );
            }

            this.columns = Collections.unmodifiableMap(columnMap);
        }

        String name() {
            return name;
        }

        String primaryKey() {
            return primaryKey;
        }

        Map<String, Column> columns() {
            return columns;
        }

        List<ForeignKey> foreignKeys() {
            return foreignKeys;
        }
    }

    static class Table {
        private final Schema schema;
        private final Map<Object, Map<String, Object>> rows =
            new LinkedHashMap<>();

        private final Map<String, Map<Object, Object>> uniqueIndexes =
            new HashMap<>();

        Table(Schema schema) {
            this.schema = schema;

            for (Column column : schema.columns().values()) {
                if (column.unique() ||
                    column.name().equals(schema.primaryKey())) {
                    uniqueIndexes.put(column.name(), new HashMap<>());
                }
            }
        }

        private void validate(Map<String, Object> row) {
            for (String key : row.keySet()) {
                if (!schema.columns().containsKey(key)) {
                    throw new ConstraintViolationException(
                        "Unknown column: " + key
                    );
                }
            }

            for (Column column : schema.columns().values()) {
                Object value = row.get(column.name());

                if (value == null && !column.nullable()) {
                    throw new ConstraintViolationException(
                        column.name() + " cannot be NULL."
                    );
                }

                if (value == null) {
                    continue;
                }

                boolean valid = switch (column.type()) {
                    case INTEGER -> value instanceof Integer;
                    case TEXT -> value instanceof String;
                    case DECIMAL -> value instanceof BigDecimal;
                };

                if (!valid) {
                    throw new ConstraintViolationException(
                        "Incorrect type for " + column.name()
                    );
                }
            }
        }

        void insert(Map<String, Object> row) {
            validate(row);

            Object primaryValue = row.get(
                schema.primaryKey()
            );

            if (rows.containsKey(primaryValue)) {
                throw new ConstraintViolationException(
                    "Duplicate primary key."
                );
            }

            for (Map.Entry<String, Map<Object, Object>> entry :
                 uniqueIndexes.entrySet()) {
                Object value = row.get(entry.getKey());

                if (value != null &&
                    entry.getValue().containsKey(value)) {
                    throw new ConstraintViolationException(
                        "Unique constraint violation: " +
                        entry.getKey()
                    );
                }
            }

            Map<String, Object> stored =
                Collections.unmodifiableMap(new HashMap<>(row));

            rows.put(primaryValue, stored);

            for (String column : uniqueIndexes.keySet()) {
                Object value = stored.get(column);

                if (value != null) {
                    uniqueIndexes.get(column).put(
                        value, primaryValue
                    );
                }
            }
        }

        Optional<Map<String, Object>> findById(Object id) {
            return Optional.ofNullable(rows.get(id));
        }

        List<Map<String, Object>> select(
            Predicate<Map<String, Object>> condition
        ) {
            return rows.values().stream()
                .filter(condition)
                .toList();
        }

        List<Map<String, Object>> all() {
            return List.copyOf(rows.values());
        }

        int size() {
            return rows.size();
        }

        Schema schema() {
            return schema;
        }

        Table copy() {
            Table copy = new Table(schema);

            for (Map<String, Object> row : rows.values()) {
                copy.insert(row);
            }

            return copy;
        }
    }

    static class Database {
        private final String name;
        private final Map<String, Table> tables =
            new LinkedHashMap<>();

        Database(String name) {
            this.name = Objects.requireNonNull(name);
        }

        void createTable(Schema schema) {
            if (tables.containsKey(schema.name())) {
                throw new DatabaseException(
                    "Table already exists: " + schema.name()
                );
            }

            for (ForeignKey foreignKey :
                 schema.foreignKeys()) {

                Table referenced = tables.get(
                    foreignKey.referencedTable()
                );

                if (referenced == null) {
                    throw new DatabaseException(
                        "Referenced table does not exist."
                    );
                }

                if (!referenced.schema().primaryKey().equals(
                    foreignKey.referencedColumn()
                )) {
                    throw new DatabaseException(
                        "Referenced column must be a primary key."
                    );
                }
            }

            tables.put(schema.name(), new Table(schema));
        }

        Table table(String name) {
            Table table = tables.get(name);

            if (table == null) {
                throw new DatabaseException(
                    "Unknown table: " + name
                );
            }

            return table;
        }

        void insert(
            String tableName,
            Map<String, Object> row
        ) {
            Table table = table(tableName);

            // Validate all relationships before inserting.
            for (ForeignKey foreignKey :
                 table.schema().foreignKeys()) {

                Object value = row.get(foreignKey.column());

                Table referenced = table(
                    foreignKey.referencedTable()
                );

                if (value == null ||
                    referenced.findById(value).isEmpty()) {
                    throw new ConstraintViolationException(
                        "Foreign key violation: " +
                        foreignKey.column()
                    );
                }
            }

            table.insert(row);
        }

        void transaction(Runnable operation) {
            Map<String, Table> snapshot = new LinkedHashMap<>();

            tables.forEach(
                (name, table) -> snapshot.put(name, table.copy())
            );

            try {
                operation.run();
            } catch (RuntimeException error) {
                tables.clear();
                tables.putAll(snapshot);
                throw error;
            }
        }

        void printCatalog() {
            System.out.println("\nDATABASE: " + name);

            tables.forEach((name, table) -> {
                System.out.println(
                    "\nTable: " + name +
                    " | Rows: " + table.size()
                );

                table.schema().columns().values().forEach(
                    column -> System.out.println(
                        "  " + column.name() +
                        " " + column.type() +
                        (column.nullable() ? "" : " NOT NULL") +
                        (column.unique() ? " UNIQUE" : "") +
                        (column.name().equals(
                            table.schema().primaryKey()
                        ) ? " PRIMARY KEY" : "")
                    )
                );
            });
        }

        Map<String, Long> statistics() {
            return tables.entrySet().stream()
                .collect(Collectors.toMap(
                    Map.Entry::getKey,
                    entry -> (long) entry.getValue().size(),
                    (a, b) -> a,
                    LinkedHashMap::new
                ));
        }
    }

    static class LibraryService {
        private final Database database;

        LibraryService(Database database) {
            this.database = database;
        }

        void registerAuthor(Author author) {
            database.insert("authors", Map.of(
                "author_id", author.id(),
                "name", author.name(),
                "email", author.email()
            ));
        }

        void registerBook(Book book) {
            if (book.price().signum() < 0) {
                throw new ConstraintViolationException(
                    "Price cannot be negative."
                );
            }

            database.insert("books", Map.of(
                "book_id", book.id(),
                "title", book.title(),
                "author_id", book.authorId(),
                "price", book.price()
            ));
        }

        void registerMember(Member member) {
            database.insert("members", Map.of(
                "member_id", member.id(),
                "name", member.name(),
                "email", member.email()
            ));
        }

        List<BookView> getBooksWithAuthors() {
            Table books = database.table("books");
            Table authors = database.table("authors");

            List<BookView> result = new ArrayList<>();

            for (Map<String, Object> book : books.all()) {
                int authorId = (Integer) book.get("author_id");

                Map<String, Object> author = authors
                    .findById(authorId)
                    .orElseThrow(() ->
                        new DatabaseException(
                            "Orphaned book record detected."
                        )
                    );

                result.add(new BookView(
                    (String) book.get("title"),
                    (String) author.get("name"),
                    (BigDecimal) book.get("price")
                ));
            }

            return List.copyOf(result);
        }

        Map<String, Long> getBookCountByAuthor() {
            return getBooksWithAuthors().stream()
                .collect(Collectors.groupingBy(
                    BookView::author,
                    Collectors.counting()
                ));
        }
    }

    static Database buildDatabase() {
        Database database = new Database("LibraryDB");

        database.createTable(new Schema(
            "authors",
            List.of(
                new Column("author_id", DataType.INTEGER, false, false),
                new Column("name", DataType.TEXT, false, false),
                new Column("email", DataType.TEXT, false, true)
            ),
            "author_id",
            List.of()
        ));

        database.createTable(new Schema(
            "books",
            List.of(
                new Column("book_id", DataType.INTEGER, false, false),
                new Column("title", DataType.TEXT, false, false),
                new Column("author_id", DataType.INTEGER, false, false),
                new Column("price", DataType.DECIMAL, false, false)
            ),
            "book_id",
            List.of(
                new ForeignKey(
                    "author_id", "authors", "author_id"
                )
            )
        ));

        database.createTable(new Schema(
            "members",
            List.of(
                new Column("member_id", DataType.TEXT, false, false),
                new Column("name", DataType.TEXT, false, false),
                new Column("email", DataType.TEXT, false, true)
            ),
            "member_id",
            List.of()
        ));

        return database;
    }

    public static void main(String[] args) {
        try {
            Database database = buildDatabase();
            LibraryService service = new LibraryService(database);

            service.registerAuthor(new Author(
                1, "Martin Fowler", "martin@example.com"
            ));

            service.registerAuthor(new Author(
                2, "Robert Martin", "robert@example.com"
            ));

            service.registerBook(new Book(
                101,
                "Refactoring",
                1,
                new BigDecimal("800.00")
            ));

            service.registerBook(new Book(
                102,
                "Clean Architecture",
                2,
                new BigDecimal("650.00")
            ));

            service.registerMember(new Member(
                UUID.randomUUID(),
                "Aarav Sharma",
                "aarav@example.com"
            ));

            database.printCatalog();

            System.out.println("\nRELATIONAL JOIN");

            service.getBooksWithAuthors().forEach(
                book -> System.out.println(
                    book.title() + " | " +
                    book.author() + " | ₹" +
                    book.price()
                )
            );

            System.out.println("\nGROUPED AGGREGATION");
            System.out.println(service.getBookCountByAuthor());

            System.out.println("\nTRANSACTION TEST");

            try {
                database.transaction(() -> {
                    service.registerMember(new Member(
                        UUID.randomUUID(),
                        "Temporary Member",
                        "temporary@example.com"
                    ));

                    service.registerMember(new Member(
                        UUID.randomUUID(),
                        "Duplicate Member",
                        "temporary@example.com"
                    ));
                });
            } catch (ConstraintViolationException error) {
                System.out.println(
                    "Transaction rolled back: " +
                    error.getMessage()
                );
            }

            System.out.println("\nFOREIGN KEY TEST");

            try {
                service.registerBook(new Book(
                    103,
                    "Invalid Book",
                    999,
                    new BigDecimal("100.00")
                ));
            } catch (ConstraintViolationException error) {
                System.out.println(error.getMessage());
            }

            System.out.println("\nDATABASE STATISTICS");
            System.out.println(database.statistics());

            System.out.println("\nDATABASE OPERATIONS COMPLETED");

        } catch (DatabaseException error) {
            System.err.println(
                "Database failure: " + error.getMessage()
            );
            System.exit(1);
        }
    }
}
