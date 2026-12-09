#include <algorithm>
#include <cassert>
#include <chrono>
#include <functional>
#include <iomanip>
#include <iostream>
#include <map>
#include <set>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <utility>
#include <vector>

/*
 * RELATIONAL ALGEBRA ENGINE
 * C++17
 *
 * Supports:
 * Selection, projection, union, intersection,
 * difference, Cartesian product and natural join.
 *
 * Domain values use a strongly typed variant.
 */

using Value = std::variant<
    int,
    long long,
    double,
    std::string,
    bool
>;

using Tuple = std::vector<Value>;
using Schema = std::vector<std::string>;

class RelationalError : public std::runtime_error {
public:
    using std::runtime_error::runtime_error;
};

class SchemaError : public RelationalError {
public:
    using RelationalError::RelationalError;
};

std::string valueToString(const Value& value) {
    return std::visit(
        [](const auto& item) -> std::string {
            using T = std::decay_t<decltype(item)>;

            if constexpr (std::is_same_v<T, bool>) {
                return item ? "true" : "false";
            } else if constexpr (std::is_same_v<T, std::string>) {
                return item;
            } else {
                return std::to_string(item);
            }
        },
        value
    );
}

struct TupleLess {
    bool operator()(const Tuple& a, const Tuple& b) const {
        return a < b;
    }
};

class Relation {
private:
    Schema schema_;
    std::set<Tuple, TupleLess> rows_;

    void validateSchema() const {
        if (schema_.empty()) {
            throw SchemaError("Relation schema cannot be empty.");
        }

        std::set<std::string> names;

        for (const auto& name : schema_) {
            if (name.empty() || !names.insert(name).second) {
                throw SchemaError(
                    "Attribute names must be unique and nonempty."
                );
            }
        }
    }

public:
    Relation(Schema schema, std::vector<Tuple> rows)
        : schema_(std::move(schema)) {

        validateSchema();

        for (const auto& row : rows) {
            if (row.size() != schema_.size()) {
                throw SchemaError(
                    "Tuple cardinality does not match schema."
                );
            }

            rows_.insert(row);
        }
    }

    const Schema& schema() const {
        return schema_;
    }

    const std::set<Tuple, TupleLess>& rows() const {
        return rows_;
    }

    std::size_t size() const {
        return rows_.size();
    }

    std::size_t attributeIndex(
        const std::string& attribute
    ) const {
        auto it = std::find(
            schema_.begin(),
            schema_.end(),
            attribute
        );

        if (it == schema_.end()) {
            throw SchemaError(
                "Unknown attribute: " + attribute
            );
        }

        return static_cast<std::size_t>(
            std::distance(schema_.begin(), it)
        );
    }

    void display(const std::string& title) const {
        std::cout << "\n" << title << "\n";

        for (const auto& attribute : schema_) {
            std::cout << std::setw(18) << attribute;
        }

        std::cout << "\n";

        for (std::size_t i = 0; i < schema_.size(); ++i) {
            std::cout << std::string(18, '-');
        }

        std::cout << "\n";

        for (const auto& row : rows_) {
            for (const auto& value : row) {
                std::cout << std::setw(18)
                          << valueToString(value);
            }
            std::cout << "\n";
        }

        std::cout << "Tuples: " << size() << "\n";
    }
};

void requireCompatible(
    const Relation& left,
    const Relation& right,
    const std::string& operation
) {
    if (left.schema() != right.schema()) {
        throw SchemaError(
            operation + " requires identical ordered schemas."
        );
    }
}

Relation selection(
    const Relation& relation,
    const std::function<bool(const Tuple&)>& predicate
) {
    std::vector<Tuple> result;

    for (const auto& row : relation.rows()) {
        if (predicate(row)) {
            result.push_back(row);
        }
    }

    return Relation(relation.schema(), std::move(result));
}

Relation projection(
    const Relation& relation,
    const std::vector<std::string>& attributes
) {
    if (attributes.empty()) {
        throw SchemaError("Projection requires attributes.");
    }

    std::set<std::string> unique;
    std::vector<std::size_t> indexes;

    for (const auto& attribute : attributes) {
        if (!unique.insert(attribute).second) {
            throw SchemaError(
                "Duplicate projection attribute."
            );
        }

        indexes.push_back(
            relation.attributeIndex(attribute)
        );
    }

    std::vector<Tuple> result;

    for (const auto& row : relation.rows()) {
        Tuple projected;

        for (const auto index : indexes) {
            projected.push_back(row[index]);
        }

        result.push_back(std::move(projected));
    }

    return Relation(attributes, std::move(result));
}

Relation setUnion(
    const Relation& left,
    const Relation& right
) {
    requireCompatible(left, right, "Union");

    std::vector<Tuple> result(
        left.rows().begin(),
        left.rows().end()
    );

    result.insert(
        result.end(),
        right.rows().begin(),
        right.rows().end()
    );

    return Relation(left.schema(), std::move(result));
}

Relation setIntersection(
    const Relation& left,
    const Relation& right
) {
    requireCompatible(left, right, "Intersection");

    std::vector<Tuple> result;

    std::set_intersection(
        left.rows().begin(),
        left.rows().end(),
        right.rows().begin(),
        right.rows().end(),
        std::back_inserter(result),
        TupleLess{}
    );

    return Relation(left.schema(), std::move(result));
}

Relation setDifference(
    const Relation& left,
    const Relation& right
) {
    requireCompatible(left, right, "Difference");

    std::vector<Tuple> result;

    std::set_difference(
        left.rows().begin(),
        left.rows().end(),
        right.rows().begin(),
        right.rows().end(),
        std::back_inserter(result),
        TupleLess{}
    );

    return Relation(left.schema(), std::move(result));
}

Relation cartesianProduct(
    const Relation& left,
    const Relation& right
) {
    Schema resultSchema = left.schema();

    for (const auto& attribute : right.schema()) {
        if (
            std::find(
                resultSchema.begin(),
                resultSchema.end(),
                attribute
            ) != resultSchema.end()
        ) {
            throw SchemaError(
                "Cartesian product attribute collision: " +
                attribute
            );
        }

        resultSchema.push_back(attribute);
    }

    std::vector<Tuple> result;

    for (const auto& a : left.rows()) {
        for (const auto& b : right.rows()) {
            Tuple combined = a;
            combined.insert(
                combined.end(),
                b.begin(),
                b.end()
            );

            result.push_back(std::move(combined));
        }
    }

    return Relation(
        std::move(resultSchema),
        std::move(result)
    );
}

Relation naturalJoin(
    const Relation& left,
    const Relation& right
) {
    std::vector<std::pair<std::size_t, std::size_t>>
        commonIndexes;

    for (std::size_t i = 0; i < left.schema().size(); ++i) {
        const auto& name = left.schema()[i];

        auto it = std::find(
            right.schema().begin(),
            right.schema().end(),
            name
        );

        if (it != right.schema().end()) {
            const auto j = static_cast<std::size_t>(
                std::distance(right.schema().begin(), it)
            );

            commonIndexes.emplace_back(i, j);
        }
    }

    std::vector<std::size_t> rightOnly;

    Schema resultSchema = left.schema();

    for (std::size_t j = 0; j < right.schema().size(); ++j) {
        bool shared = false;

        for (const auto& pair : commonIndexes) {
            if (pair.second == j) {
                shared = true;
                break;
            }
        }

        if (!shared) {
            rightOnly.push_back(j);
            resultSchema.push_back(right.schema()[j]);
        }
    }

    std::vector<Tuple> result;

    // A hash-style map indexes the right relation by join key.
    std::map<Tuple, std::vector<Tuple>, TupleLess> index;

    for (const auto& rightRow : right.rows()) {
        Tuple key;

        for (const auto& pair : commonIndexes) {
            key.push_back(rightRow[pair.second]);
        }

        index[key].push_back(rightRow);
    }

    for (const auto& leftRow : left.rows()) {
        Tuple key;

        for (const auto& pair : commonIndexes) {
            key.push_back(leftRow[pair.first]);
        }

        auto found = index.find(key);

        if (found == index.end()) {
            continue;
        }

        for (const auto& rightRow : found->second) {
            Tuple combined = leftRow;

            for (const auto position : rightOnly) {
                combined.push_back(rightRow[position]);
            }

            result.push_back(std::move(combined));
        }
    }

    return Relation(
        std::move(resultSchema),
        std::move(result)
    );
}

int main() {
    try {
        Relation employees(
            {
                "employee_id",
                "name",
                "department_id",
                "salary"
            },
            {
                {101, std::string("Amit"), 10, 85000},
                {102, std::string("Neha"), 20, 95000},
                {103, std::string("Rahul"), 10, 72000},
                {104, std::string("Priya"), 30, 110000},
                {105, std::string("Sara"), 20, 88000},
                {106, std::string("Vikram"), 40, 65000}
            }
        );

        Relation departments(
            {"department_id", "department_name"},
            {
                {10, std::string("Engineering")},
                {20, std::string("Research")},
                {30, std::string("Security")},
                {40, std::string("Operations")}
            }
        );

        Relation current(
            {"employee_id", "name"},
            {
                {101, std::string("Amit")},
                {102, std::string("Neha")},
                {103, std::string("Rahul")}
            }
        );

        Relation promoted(
            {"employee_id", "name"},
            {
                {102, std::string("Neha")},
                {104, std::string("Priya")},
                {105, std::string("Sara")}
            }
        );

        // Selection: salary >= 85000.
        const auto highSalary = selection(
            employees,
            [&](const Tuple& row) {
                return std::get<int>(row[3]) >= 85000;
            }
        );

        // Projection: employee identifiers and names.
        const auto employeeNames = projection(
            employees,
            {"employee_id", "name"}
        );

        // Natural join on department_id.
        const auto employeeDepartments = naturalJoin(
            employees,
            departments
        );

        // Set operations.
        const auto combined = setUnion(current, promoted);
        const auto common = setIntersection(current, promoted);
        const auto removed = setDifference(current, promoted);

        // Cartesian product.
        Relation regions(
            {"region"},
            {{std::string("North")}, {std::string("South")}}
        );

        Relation quarters(
            {"quarter"},
            {{std::string("Q1")}, {std::string("Q2")}}
        );

        const auto product = cartesianProduct(
            regions,
            quarters
        );

        // Composition: selection followed by projection.
        const auto researchEmployees = projection(
            selection(
                employeeDepartments,
                [](const Tuple& row) {
                    return std::get<std::string>(row[5])
                        == "Research";
                }
            ),
            {"employee_id", "name", "department_name"}
        );

        highSalary.display("Selection");
        employeeNames.display("Projection");
        employeeDepartments.display("Natural Join");
        combined.display("Union");
        common.display("Intersection");
        removed.display("Difference");
        product.display("Cartesian Product");
        researchEmployees.display("Composed Query");

        // Mathematical set properties.
        assert(combined.size() == 5);
        assert(common.size() == 1);
        assert(removed.size() == 2);
        assert(employeeDepartments.size() == 6);
        assert(product.size() == 4);
        assert(highSalary.size() == 4);

        // Invalid schemas must be rejected.
        try {
            setUnion(employees, departments);
            throw RelationalError(
                "Expected union schema validation failure."
            );
        } catch (const SchemaError& error) {
            std::cout << "\nExpected validation: "
                      << error.what() << "\n";
        }

        // Invalid attribute must be rejected.
        try {
            projection(employees, {"unknown"});
            throw RelationalError(
                "Expected projection validation failure."
            );
        } catch (const SchemaError& error) {
            std::cout << "Expected validation: "
                      << error.what() << "\n";
        }

        std::cout << "\nAll C++17 tests passed.\n";
    }
    catch (const std::exception& error) {
        std::cerr << "Execution error: "
                  << error.what() << "\n";

        return 1;
    }

    return 0;
}
