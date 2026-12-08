
#include <algorithm>
#include <cmath>
#include <iostream>
#include <map>
#include <optional>
#include <set>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <utility>
#include <vector>

using namespace std;

enum class DataType {
    Integer,
    Text,
    Decimal
};

using Value = variant<int, string, double>;

struct Column {
    string name;
    DataType type;
    bool nullable = false;
    bool unique = false;
};

struct Record {
    unordered_map<string, Value> values;
};

struct ForeignKey {
    string column;
    string referencedTable;
    string referencedColumn;
};

class DatabaseException : public runtime_error {
public:
    explicit DatabaseException(const string& message)
        : runtime_error(message) {}
};

class Table {
private:
    string name;
    vector<Column> columns;
    string primaryKey;
    vector<ForeignKey> foreignKeys;

    vector<Record> records;

    unordered_map<string, unordered_map<string, size_t>> indexes;

    string valueToKey(const Value& value) const {
        return visit([](const auto& item) {
            return to_string(item);
        }, value);
    }

    const Column* findColumn(const string& columnName) const {
        auto it = find_if(
            columns.begin(),
            columns.end(),
            [&](const Column& column) {
                return column.name == columnName;
            }
        );

        return it == columns.end() ? nullptr : &(*it);
    }

    void validateType(const Column& column, const Value& value) const {
        bool valid = false;

        switch (column.type) {
            case DataType::Integer:
                valid = holds_alternative<int>(value);
                break;

            case DataType::Text:
                valid = holds_alternative<string>(value);
                break;

            case DataType::Decimal:
                valid = holds_alternative<double>(value) ||
                        holds_alternative<int>(value);
                break;
        }

        if (!valid) {
            throw DatabaseException(
                "Invalid data type for column: " + column.name
            );
        }

        if (column.type == DataType::Decimal) {
            double number = holds_alternative<double>(value)
                ? get<double>(value)
                : static_cast<double>(get<int>(value));

            if (!isfinite(number)) {
                throw DatabaseException(
                    "Non-finite decimal value rejected."
                );
            }
        }
    }

public:
    Table(
        string tableName,
        vector<Column> tableColumns,
        string primaryKeyColumn,
        vector<ForeignKey> keys = {}
    )
        : name(move(tableName)),
          columns(move(tableColumns)),
          primaryKey(move(primaryKeyColumn)),
          foreignKeys(move(keys)) {

        if (name.empty() || columns.empty()) {
            throw DatabaseException("Invalid table definition.");
        }

        if (!findColumn(primaryKey)) {
            throw DatabaseException("Primary key column does not exist.");
        }

        for (const auto& column : columns) {
            if (column.name.empty()) {
                throw DatabaseException("Column name cannot be empty.");
            }

            if (indexes.count(column.name)) {
                throw DatabaseException("Duplicate column name.");
            }

            if (column.unique || column.name == primaryKey) {
                indexes[column.name] = {};
            }
        }
    }

    const string& getName() const {
        return name;
    }

    const string& getPrimaryKey() const {
        return primaryKey;
    }

    const vector<Record>& getRecords() const {
        return records;
    }

    const vector<ForeignKey>& getForeignKeys() const {
        return foreignKeys;
    }

    void validate(const Record& record) const {
        for (const auto& [key, value] : record.values) {
            if (!findColumn(key)) {
                throw DatabaseException(
                    "Unknown column: " + key
                );
            }
        }

        for (const auto& column : columns) {
            auto it = record.values.find(column.name);

            if (it == record.values.end()) {
                if (!column.nullable) {
                    throw DatabaseException(
                        "Required column missing: " + column.name
                    );
                }
            } else {
                validateType(column, it->second);
            }
        }
    }

    void insert(const Record& record) {
        validate(record);

        const Value& primaryValue =
            record.values.at(primaryKey);

        string primaryKeyValue = valueToKey(primaryValue);

        if (indexes.at(primaryKey).count(primaryKeyValue)) {
            throw DatabaseException("Duplicate primary key.");
        }

        for (const auto& column : columns) {
            if (!column.unique || column.name == primaryKey) {
                continue;
            }

            const auto& value = record.values.at(column.name);
            string key = valueToKey(value);

            if (indexes.at(column.name).count(key)) {
                throw DatabaseException(
                    "Unique constraint violation: " + column.name
                );
            }
        }

        size_t position = records.size();
        records.push_back(record);

        for (auto& [column, index] : indexes) {
            auto it = record.values.find(column);

            if (it != record.values.end()) {
                index[valueToKey(it->second)] = position;
            }
        }
    }

    vector<Record> selectAll() const {
        return records;
    }

    vector<Record> selectEqual(
        const string& column,
        const Value& value
    ) const {
        if (!findColumn(column)) {
            throw DatabaseException("Unknown search column.");
        }

        vector<Record> result;
        string key = valueToKey(value);

        auto index = indexes.find(column);

        if (index != indexes.end()) {
            auto found = index->second.find(key);

            if (found != index->second.end()) {
                result.push_back(records.at(found->second));
            }

            return result;
        }

        for (const auto& record : records) {
            auto it = record.values.find(column);

            if (it != record.values.end() &&
                valueToKey(it->second) == key) {
                result.push_back(record);
            }
        }

        return result;
    }

    void describe() const {
        cout << "\nTable: " << name << "\n";

        for (const auto& column : columns) {
            cout << "  " << column.name << " ";

            switch (column.type) {
                case DataType::Integer:
                    cout << "INTEGER";
                    break;
                case DataType::Text:
                    cout << "TEXT";
                    break;
                case DataType::Decimal:
                    cout << "DECIMAL";
                    break;
            }

            if (column.name == primaryKey) {
                cout << " PRIMARY KEY";
            }

            if (column.unique) {
                cout << " UNIQUE";
            }

            if (!column.nullable) {
                cout << " NOT NULL";
            }

            cout << "\n";
        }

        cout << "  Records: " << records.size() << "\n";
    }
};

class Database {
private:
    string name;
    map<string, Table> tables;

public:
    explicit Database(string databaseName)
        : name(move(databaseName)) {}

    void createTable(Table table) {
        const string tableName = table.getName();

        if (tables.count(tableName)) {
            throw DatabaseException("Table already exists.");
        }

        for (const auto& foreignKey : table.getForeignKeys()) {
            auto referenced = tables.find(
                foreignKey.referencedTable
            );

            if (referenced == tables.end()) {
                throw DatabaseException(
                    "Referenced table does not exist."
                );
            }

            if (referenced->second.getPrimaryKey() !=
                foreignKey.referencedColumn) {
                throw DatabaseException(
                    "Referenced column is not the primary key."
                );
            }
        }

        tables.emplace(tableName, move(table));
    }

    Table& getTable(const string& tableName) {
        auto it = tables.find(tableName);

        if (it == tables.end()) {
            throw DatabaseException("Table not found.");
        }

        return it->second;
    }

    const Table& getTable(const string& tableName) const {
        auto it = tables.find(tableName);

        if (it == tables.end()) {
            throw DatabaseException("Table not found.");
        }

        return it->second;
    }

    void insert(const string& tableName, const Record& record) {
        Table& table = getTable(tableName);
        table.validate(record);

        // Validate every foreign key before modifying the table.
        for (const auto& foreignKey : table.getForeignKeys()) {
            const auto& value = record.values.at(
                foreignKey.column
            );

            const Table& referenced =
                getTable(foreignKey.referencedTable);

            auto matches = referenced.selectEqual(
                foreignKey.referencedColumn,
                value
            );

            if (matches.empty()) {
                throw DatabaseException(
                    "Foreign key constraint violation."
                );
            }
        }

        table.insert(record);
    }

    void describe() const {
        cout << "\nDATABASE: " << name << "\n";

        for (const auto& [tableName, table] : tables) {
            table.describe();
        }
    }

    void demonstrateJoin() const {
        cout << "\nRELATIONAL JOIN: BOOKS AND AUTHORS\n";

        const auto& books = getTable("books").getRecords();
        const auto& authors = getTable("authors").getRecords();

        for (const auto& book : books) {
            int authorId = get<int>(
                book.values.at("author_id")
            );

            for (const auto& author : authors) {
                if (get<int>(
                    author.values.at("author_id")
                ) == authorId) {
                    cout
                        << get<string>(book.values.at("title"))
                        << " | "
                        << get<string>(author.values.at("name"))
                        << "\n";
                }
            }
        }
    }

    void demonstrateAggregation() const {
        cout << "\nAGGREGATION BY AUTHOR\n";

        map<int, int> counts;

        for (const auto& book :
             getTable("books").getRecords()) {
            counts[get<int>(
                book.values.at("author_id")
            )]++;
        }

        for (const auto& [authorId, count] : counts) {
            cout << "Author " << authorId
                 << ": " << count << " books\n";
        }
    }

    void demonstrateTransaction() {
        cout << "\nTRANSACTION SIMULATION\n";

        // Build a working copy and publish it only after validation.
        Table working = getTable("members");

        try {
            Record first;
            first.values = {
                {"member_id", 100},
                {"name", string("Temporary Member")},
                {"email", string("temporary@example.com")}
            };

            working.insert(first);

            Record duplicate;
            duplicate.values = {
                {"member_id", 101},
                {"name", string("Duplicate Member")},
                {"email", string("temporary@example.com")}
            };

            working.insert(duplicate);

            getTable("members") = move(working);

        } catch (const exception& error) {
            cout << "Transaction rolled back: "
                 << error.what() << "\n";
        }

        cout << "Committed member count: "
             << getTable("members").getRecords().size()
             << "\n";
    }
};

int main() {
    try {
        Database database("LibraryDB");

        database.createTable(Table(
            "authors",
            {
                {"author_id", DataType::Integer, false, false},
                {"name", DataType::Text, false, false},
                {"email", DataType::Text, false, true}
            },
            "author_id"
        ));

        database.createTable(Table(
            "books",
            {
                {"book_id", DataType::Integer, false, false},
                {"title", DataType::Text, false, false},
                {"author_id", DataType::Integer, false, false},
                {"price", DataType::Decimal, false, false}
            },
            "book_id",
            {
                {"author_id", "authors", "author_id"}
            }
        ));

        database.createTable(Table(
            "members",
            {
                {"member_id", DataType::Integer, false, false},
                {"name", DataType::Text, false, false},
                {"email", DataType::Text, false, true}
            },
            "member_id"
        ));

        database.insert("authors", {
            {
                {"author_id", 1},
                {"name", string("Martin Fowler")},
                {"email", string("martin@example.com")}
            }
        });

        database.insert("authors", {
            {
                {"author_id", 2},
                {"name", string("Robert Martin")},
                {"email", string("robert@example.com")}
            }
        });

        database.insert("books", {
            {
                {"book_id", 101},
                {"title", string("Refactoring")},
                {"author_id", 1},
                {"price", 800.0}
            }
        });

        database.insert("books", {
            {
                {"book_id", 102},
                {"title", string("Clean Architecture")},
                {"author_id", 2},
                {"price", 650.0}
            }
        });

        database.insert("members", {
            {
                {"member_id", 1},
                {"name", string("Aarav Sharma")},
                {"email", string("aarav@example.com")}
            }
        });

        database.describe();
        database.demonstrateJoin();
        database.demonstrateAggregation();

        cout << "\nINDEXED PRIMARY KEY SEARCH\n";

        auto results = database.getTable("books").selectEqual(
            "book_id",
            101
        );

        for (const auto& record : results) {
            cout << get<string>(
                record.values.at("title")
            ) << "\n";
        }

        database.demonstrateTransaction();

        cout << "\nFOREIGN KEY FAILURE TEST\n";

        try {
            database.insert("books", {
                {
                    {"book_id", 103},
                    {"title", string("Invalid Book")},
                    {"author_id", 999},
                    {"price", 100.0}
                }
            });
        } catch (const DatabaseException& error) {
            cout << error.what() << "\n";
        }

        cout << "\nDATABASE OPERATIONS COMPLETED\n";

    } catch (const exception& error) {
        cerr << "Fatal error: " << error.what() << "\n";
        return 1;
    }

    return 0;
}
