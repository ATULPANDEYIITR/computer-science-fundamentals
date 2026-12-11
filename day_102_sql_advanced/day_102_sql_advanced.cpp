#include <algorithm>
#include <cmath>
#include <iomanip>
#include <iostream>
#include <map>
#include <numeric>
#include <set>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <vector>

/*
 * Advanced SQL Concepts: Repository-independent sales governance analytics.
 *
 * Implements relational joins, subquery evaluation, CTE-style aggregation,
 * ranking, window calculations, and eligibility checks.
 *
 * Compile:
 * g++ -std=c++17 -O2 -Wall -Wextra -pedantic advanced_sql.cpp -o advanced_sql
 */

using namespace std;

enum class OrderStatus {
    Pending,
    Completed,
    Cancelled
};

struct Customer {
    int id;
    string name;
    string city;
    string segment;
};

struct Product {
    int id;
    string name;
    string category;
    double price;
};

struct Order {
    int id;
    int customerId;
    string date;
    OrderStatus status;
};

struct OrderItem {
    int id;
    int orderId;
    int productId;
    int quantity;
    double unitPrice;
};

struct RevenueRow {
    int customerId;
    string customer;
    double revenue;
};

struct ProductRanking {
    string product;
    double revenue;
    int rowNumber;
    int rank;
    int denseRank;
};

struct MonthlyWindow {
    string month;
    double revenue;
    double runningTotal;
    double previousRevenue;
    double nextRevenue;
};

class SalesDatabase {
private:
    vector<Customer> customers;
    vector<Product> products;
    vector<Order> orders;
    vector<OrderItem> items;

    unordered_map<int, size_t> customerIndex;
    unordered_map<int, size_t> productIndex;
    unordered_map<int, size_t> orderIndex;

    unordered_map<int, vector<size_t>> itemsByOrder;
    unordered_map<int, vector<size_t>> ordersByCustomer;

    static bool isCompleted(OrderStatus status) {
        return status == OrderStatus::Completed;
    }

    static double roundMoney(double value) {
        return round(value * 100.0) / 100.0;
    }

    void validate() const {
        set<int> customerIds;
        set<int> productIds;
        set<int> orderIds;
        set<int> itemIds;

        for (const auto& customer : customers) {
            if (customer.id <= 0 ||
                customer.name.empty() ||
                !customerIds.insert(customer.id).second) {
                throw invalid_argument("Invalid or duplicate customer");
            }
        }

        for (const auto& product : products) {
            if (product.id <= 0 ||
                product.price < 0 ||
                !isfinite(product.price) ||
                !productIds.insert(product.id).second) {
                throw invalid_argument("Invalid or duplicate product");
            }
        }

        for (const auto& order : orders) {
            if (order.id <= 0 ||
                customerIds.count(order.customerId) == 0 ||
                order.date.size() != 10 ||
                !orderIds.insert(order.id).second) {
                throw invalid_argument("Invalid order or customer reference");
            }
        }

        for (const auto& item : items) {
            if (item.id <= 0 ||
                orderIds.count(item.orderId) == 0 ||
                productIds.count(item.productId) == 0 ||
                item.quantity <= 0 ||
                item.unitPrice < 0 ||
                !isfinite(item.unitPrice) ||
                !itemIds.insert(item.id).second) {
                throw invalid_argument("Invalid order item");
            }
        }
    }

    void buildIndexes() {
        for (size_t i = 0; i < customers.size(); ++i) {
            customerIndex.emplace(customers[i].id, i);
        }

        for (size_t i = 0; i < products.size(); ++i) {
            productIndex.emplace(products[i].id, i);
        }

        for (size_t i = 0; i < orders.size(); ++i) {
            orderIndex.emplace(orders[i].id, i);
            ordersByCustomer[orders[i].customerId].push_back(i);
        }

        for (size_t i = 0; i < items.size(); ++i) {
            itemsByOrder[items[i].orderId].push_back(i);
        }
    }

    double orderRevenue(int orderId) const {
        double total = 0;

        const auto found = itemsByOrder.find(orderId);

        if (found == itemsByOrder.end()) {
            return 0;
        }

        for (size_t index : found->second) {
            const auto& item = items[index];
            total += item.quantity * item.unitPrice;
        }

        return total;
    }

public:
    SalesDatabase() {
        customers = {
            {1, "Aarav Sharma", "Delhi", "Enterprise"},
            {2, "Priya Verma", "Mumbai", "Business"},
            {3, "Rahul Singh", "Lucknow", "Retail"},
            {4, "Neha Gupta", "Bengaluru", "Business"},
            {5, "Kabir Mehta", "Pune", "Enterprise"},
            {6, "Ananya Das", "Kolkata", "Retail"}
        };

        products = {
            {1, "Laptop", "Electronics", 75000},
            {2, "Monitor", "Electronics", 18000},
            {3, "Keyboard", "Accessories", 2500},
            {4, "Chair", "Furniture", 12000},
            {5, "Desk", "Furniture", 22000}
        };

        orders = {
            {101, 1, "2026-01-10", OrderStatus::Completed},
            {102, 1, "2026-02-12", OrderStatus::Completed},
            {103, 2, "2026-02-15", OrderStatus::Completed},
            {104, 2, "2026-03-05", OrderStatus::Pending},
            {105, 3, "2026-03-10", OrderStatus::Completed},
            {106, 4, "2026-03-15", OrderStatus::Cancelled},
            {107, 5, "2026-04-01", OrderStatus::Completed}
        };

        items = {
            {1, 101, 1, 2, 75000},
            {2, 101, 2, 2, 18000},
            {3, 102, 3, 5, 2500},
            {4, 102, 4, 1, 12000},
            {5, 103, 1, 1, 75000},
            {6, 103, 5, 2, 22000},
            {7, 104, 2, 3, 18000},
            {8, 105, 3, 2, 2500},
            {9, 107, 1, 1, 75000},
            {10, 107, 5, 1, 22000}
        };

        validate();
        buildIndexes();
    }

    vector<RevenueRow> customerRevenue() const {
        unordered_map<int, double> revenue;

        for (const auto& order : orders) {
            if (!isCompleted(order.status)) continue;

            revenue[order.customerId] += orderRevenue(order.id);
        }

        vector<RevenueRow> result;

        for (const auto& customer : customers) {
            result.push_back({
                customer.id,
                customer.name,
                roundMoney(revenue[customer.id])
            });
        }

        sort(result.begin(), result.end(),
             [](const RevenueRow& a, const RevenueRow& b) {
                 if (a.revenue != b.revenue) {
                     return a.revenue > b.revenue;
                 }
                 return a.customerId < b.customerId;
             });

        return result;
    }

    vector<string> innerJoin() const {
        vector<string> result;

        for (const auto& order : orders) {
            if (!isCompleted(order.status)) continue;

            const auto& customer =
                customers[customerIndex.at(order.customerId)];

            result.push_back(
                customer.name + " | " +
                to_string(order.id) + " | " +
                order.date
            );
        }

        return result;
    }

    vector<pair<string, size_t>> leftJoin() const {
        vector<pair<string, size_t>> result;

        for (const auto& customer : customers) {
            const auto found = ordersByCustomer.find(customer.id);

            const size_t count =
                found == ordersByCustomer.end() ? 0 : found->second.size();

            result.emplace_back(customer.name, count);
        }

        return result;
    }

    vector<string> multipleTableJoin() const {
        vector<string> result;

        for (const auto& order : orders) {
            if (!isCompleted(order.status)) continue;

            const string& customer =
                customers[customerIndex.at(order.customerId)].name;

            const auto found = itemsByOrder.find(order.id);

            if (found == itemsByOrder.end()) continue;

            for (size_t index : found->second) {
                const auto& item = items[index];
                const auto& product =
                    products[productIndex.at(item.productId)];

                result.push_back(
                    customer + " | " +
                    product.name + " | " +
                    to_string(item.quantity) + " | " +
                    to_string(roundMoney(item.quantity * item.unitPrice))
                );
            }
        }

        return result;
    }

    vector<Product> aboveAverageProducts() const {
        const double total = accumulate(
            products.begin(), products.end(), 0.0,
            [](double sum, const Product& product) {
                return sum + product.price;
            }
        );

        const double average = total / products.size();

        vector<Product> result;

        copy_if(
            products.begin(),
            products.end(),
            back_inserter(result),
            [average](const Product& product) {
                return product.price > average;
            }
        );

        return result;
    }

    vector<Customer> customersWithCompletedOrders() const {
        vector<Customer> result;

        for (const auto& customer : customers) {
            const auto found = ordersByCustomer.find(customer.id);

            if (found == ordersByCustomer.end()) continue;

            const bool exists = any_of(
                found->second.begin(),
                found->second.end(),
                [&](size_t index) {
                    return isCompleted(orders[index].status);
                }
            );

            if (exists) result.push_back(customer);
        }

        return result;
    }

    vector<ProductRanking> productRanking() const {
        unordered_map<int, double> totals;

        for (const auto& order : orders) {
            if (!isCompleted(order.status)) continue;

            const auto found = itemsByOrder.find(order.id);

            if (found == itemsByOrder.end()) continue;

            for (size_t index : found->second) {
                const auto& item = items[index];
                totals[item.productId] += item.quantity * item.unitPrice;
            }
        }

        vector<pair<int, double>> sorted(
            totals.begin(), totals.end()
        );

        sort(sorted.begin(), sorted.end(),
             [](const auto& a, const auto& b) {
                 if (a.second != b.second) return a.second > b.second;
                 return a.first < b.first;
             });

        vector<ProductRanking> result;

        double previous = -1;
        int rank = 0;
        int denseRank = 0;

        for (size_t i = 0; i < sorted.size(); ++i) {
            const auto& [productId, revenue] = sorted[i];

            if (revenue != previous) {
                rank = static_cast<int>(i + 1);
                ++denseRank;
            }

            previous = revenue;

            result.push_back({
                products[productIndex.at(productId)].name,
                roundMoney(revenue),
                static_cast<int>(i + 1),
                rank,
                denseRank
            });
        }

        return result;
    }

    vector<MonthlyWindow> monthlyWindow() const {
        map<string, double> monthly;

        for (const auto& order : orders) {
            if (!isCompleted(order.status)) continue;

            monthly[order.date.substr(0, 7)] += orderRevenue(order.id);
        }

        vector<pair<string, double>> rows(
            monthly.begin(), monthly.end()
        );

        vector<MonthlyWindow> result;
        double running = 0;

        for (size_t i = 0; i < rows.size(); ++i) {
            running += rows[i].second;

            const double previous =
                i == 0 ? 0 : rows[i - 1].second;

            const double next =
                i + 1 == rows.size() ? 0 : rows[i + 1].second;

            result.push_back({
                rows[i].first,
                roundMoney(rows[i].second),
                roundMoney(running),
                roundMoney(previous),
                roundMoney(next)
            });
        }

        return result;
    }

    vector<RevenueRow> having(double minimum) const {
        if (!isfinite(minimum) || minimum < 0) {
            throw invalid_argument("Minimum revenue must be non-negative");
        }

        vector<RevenueRow> result;

        for (const auto& row : customerRevenue()) {
            if (row.revenue > minimum) {
                result.push_back(row);
            }
        }

        return result;
    }

    void printReports() const {
        cout << fixed << setprecision(2);

        cout << "\nINNER JOIN\n";
        for (const auto& row : innerJoin()) {
            cout << row << '\n';
        }

        cout << "\nLEFT JOIN\n";
        for (const auto& [name, count] : leftJoin()) {
            cout << name << " | Orders: " << count << '\n';
        }

        cout << "\nMULTI-TABLE JOIN\n";
        for (const auto& row : multipleTableJoin()) {
            cout << row << '\n';
        }

        cout << "\nABOVE-AVERAGE SUBQUERY\n";
        for (const auto& product : aboveAverageProducts()) {
            cout << product.name << " | " << product.price << '\n';
        }

        cout << "\nCORRELATED EXISTS\n";
        for (const auto& customer : customersWithCompletedOrders()) {
            cout << customer.name << '\n';
        }

        cout << "\nCTE-STYLE CUSTOMER REVENUE\n";
        for (const auto& row : customerRevenue()) {
            cout << row.customer << " | " << row.revenue << '\n';
        }

        cout << "\nPRODUCT WINDOW RANKING\n";
        for (const auto& row : productRanking()) {
            cout << row.product
                 << " | Revenue: " << row.revenue
                 << " | ROW_NUMBER: " << row.rowNumber
                 << " | RANK: " << row.rank
                 << " | DENSE_RANK: " << row.denseRank << '\n';
        }

        cout << "\nMONTHLY WINDOW FUNCTIONS\n";
        for (const auto& row : monthlyWindow()) {
            cout << row.month
                 << " | Revenue: " << row.revenue
                 << " | Running: " << row.runningTotal
                 << " | Previous: " << row.previousRevenue
                 << " | Next: " << row.nextRevenue << '\n';
        }

        cout << "\nHAVING FILTER\n";
        for (const auto& row : having(50000)) {
            cout << row.customer << " | " << row.revenue << '\n';
        }
    }

    void test() const {
        if (leftJoin().size() != customers.size()) {
            throw runtime_error("LEFT JOIN integrity failure");
        }

        if (customersWithCompletedOrders().empty()) {
            throw runtime_error("EXISTS evaluation failure");
        }

        const auto windows = monthlyWindow();

        for (size_t i = 1; i < windows.size(); ++i) {
            if (windows[i].runningTotal < windows[i - 1].runningTotal) {
                throw runtime_error("Running total is not monotonic");
            }
        }

        const auto rankings = productRanking();

        for (size_t i = 0; i < rankings.size(); ++i) {
            if (rankings[i].rowNumber != static_cast<int>(i + 1)) {
                throw runtime_error("Ranking invariant failure");
            }
        }

        bool rejected = false;

        try {
            having(-100);
        } catch (const invalid_argument&) {
            rejected = true;
        }

        if (!rejected) {
            throw runtime_error("Invalid threshold was accepted");
        }

        cout << "\nAll C++17 integrity tests passed.\n";
    }
};

int main() {
    try {
        SalesDatabase database;
        database.test();
        database.printReports();
    } catch (const exception& error) {
        cerr << "Execution error: " << error.what() << '\n';
        return 1;
    }

    return 0;
}
