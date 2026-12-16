#include <algorithm>
#include <chrono>
#include <iomanip>
#include <iostream>
#include <map>
#include <random>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <vector>

using namespace std;

struct Record {
    int id;
    string category;
    double price;
};

class DatabaseIndex {
private:
    map<int, Record> records;

    // Ordered B-Tree-like index.
    map<int, int> btree;

    // Hash index for equality searches.
    unordered_map<string, vector<int>> hashIndex;

    // Ordered index for price range queries.
    vector<pair<double, int>> priceIndex;

    // Records physically arranged by primary key.
    vector<Record> clustered;

    bool indexesBuilt = false;

public:
    void insert(const Record& record) {
        if (record.id <= 0) {
            throw invalid_argument("ID must be positive");
        }

        if (record.category.empty() ||
            record.category.size() > 100) {
            throw invalid_argument("Invalid category");
        }

        if (record.price < 0 ||
            !isfinite(record.price)) {
            throw invalid_argument("Invalid price");
        }

        if (records.find(record.id) != records.end()) {
            throw invalid_argument("Duplicate record ID");
        }

        records.emplace(record.id, record);
        btree.emplace(record.id, record.id);
        hashIndex[record.category].push_back(record.id);
        priceIndex.emplace_back(record.price, record.id);
        clustered.push_back(record);

        indexesBuilt = false;
    }

    void buildIndexes() {
        sort(
            priceIndex.begin(),
            priceIndex.end()
        );

        sort(
            clustered.begin(),
            clustered.end(),
            [](const Record& a, const Record& b) {
                return a.id < b.id;
            }
        );

        indexesBuilt = true;
    }

    void ensureIndexes() const {
        if (!indexesBuilt) {
            throw logic_error("Indexes have not been built");
        }
    }

    bool btreeSearch(int id, Record& result) const {
        ensureIndexes();

        auto iterator = btree.find(id);

        if (iterator == btree.end()) {
            return false;
        }

        result = records.at(id);
        return true;
    }

    vector<Record> hashSearch(const string& category) const {
        ensureIndexes();

        vector<Record> result;

        auto iterator = hashIndex.find(category);

        if (iterator == hashIndex.end()) {
            return result;
        }

        for (int id : iterator->second) {
            result.push_back(records.at(id));
        }

        return result;
    }

    vector<Record> rangeSearch(
        double minimum,
        double maximum
    ) const {
        ensureIndexes();

        if (!isfinite(minimum) ||
            !isfinite(maximum) ||
            minimum > maximum) {
            throw invalid_argument("Invalid price range");
        }

        vector<Record> result;

        auto start = lower_bound(
            priceIndex.begin(),
            priceIndex.end(),
            make_pair(minimum, numeric_limits<int>::min())
        );

        auto end = upper_bound(
            priceIndex.begin(),
            priceIndex.end(),
            make_pair(maximum, numeric_limits<int>::max())
        );

        for (auto iterator = start; iterator != end; ++iterator) {
            result.push_back(records.at(iterator->second));
        }

        return result;
    }

    vector<Record> clusteredScan(
        int minimumId,
        int maximumId
    ) const {
        ensureIndexes();

        if (minimumId > maximumId) {
            throw invalid_argument("Invalid ID range");
        }

        auto start = lower_bound(
            clustered.begin(),
            clustered.end(),
            minimumId,
            [](const Record& record, int id) {
                return record.id < id;
            }
        );

        auto end = upper_bound(
            clustered.begin(),
            clustered.end(),
            maximumId,
            [](int id, const Record& record) {
                return id < record.id;
            }
        );

        return vector<Record>(start, end);
    }

    string optimizeQuery(const string& type) const {
        static const unordered_map<string, string> plans = {
            {"primary_key", "B-Tree Index Scan"},
            {"category", "Hash Index Scan"},
            {"price_range", "B-Tree Range Index Scan"},
            {"clustered_range", "Clustered Index Scan"}
        };

        auto iterator = plans.find(type);

        if (iterator == plans.end()) {
            throw invalid_argument("Unsupported query type");
        }

        return iterator->second;
    }

    size_t size() const {
        return records.size();
    }
};

template <typename Function>
void benchmark(const string& label, Function operation) {
    auto start = chrono::high_resolution_clock::now();

    auto result = operation();

    auto end = chrono::high_resolution_clock::now();

    chrono::duration<double, milli> elapsed = end - start;

    cout << label << ": "
         << result.size()
         << " records, "
         << fixed << setprecision(4)
         << elapsed.count()
         << " ms\n";
}

int main() {
    try {
        DatabaseIndex database;

        mt19937 generator(42);
        uniform_real_distribution<double> priceDistribution(
            10.0, 5000.0
        );

        vector<string> categories = {
            "Electronics",
            "Books",
            "Clothing",
            "Furniture"
        };

        uniform_int_distribution<int> categoryDistribution(
            0, static_cast<int>(categories.size()) - 1
        );

        for (int id = 1; id <= 10000; ++id) {
            Record record{
                id,
                categories[categoryDistribution(generator)],
                round(priceDistribution(generator) * 100.0) / 100.0
            };

            database.insert(record);
        }

        database.buildIndexes();

        cout << "DATABASE INDEXING DEMONSTRATION\n";
        cout << "Total records: " << database.size() << "\n";

        cout << "\n1. B-Tree Search\n";

        Record found{};

        if (database.btreeSearch(500, found)) {
            cout << "ID: " << found.id
                 << ", Category: " << found.category
                 << ", Price: " << found.price << "\n";
        }

        cout << "\n2. Hash Index Search\n";

        cout << "Matches: "
             << database.hashSearch("Books").size()
             << "\n";

        cout << "\n3. Price Range Search\n";

        cout << "Matches: "
             << database.rangeSearch(100, 500).size()
             << "\n";

        cout << "\n4. Clustered Range Scan\n";

        cout << "Matches: "
             << database.clusteredScan(100, 200).size()
             << "\n";

        cout << "\n5. Query Optimization\n";

        vector<string> queryTypes = {
            "primary_key",
            "category",
            "price_range",
            "clustered_range"
        };

        for (const auto& type : queryTypes) {
            cout << type << " -> "
                 << database.optimizeQuery(type)
                 << "\n";
        }

        cout << "\n6. Performance Benchmark\n";

        benchmark("B-Tree equality", [&]() {
            vector<Record> result;

            Record record{};

            if (database.btreeSearch(500, record)) {
                result.push_back(record);
            }

            return result;
        });

        benchmark("Hash equality", [&]() {
            return database.hashSearch("Books");
        });

        benchmark("B-Tree range", [&]() {
            return database.rangeSearch(100, 500);
        });

        benchmark("Clustered scan", [&]() {
            return database.clusteredScan(100, 200);
        });

    } catch (const exception& error) {
        cerr << "Error: " << error.what() << "\n";
        return 1;
    }

    return 0;
}
