#include <algorithm>
#include <cassert>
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
 * SQL FUNDAMENTALS
 * C++17 relational query processing and database operations.
 *
 * Demonstrates:
 * DDL, DML, SELECT, WHERE, ORDER BY, LIMIT,
 * DISTINCT, GROUP BY, HAVING, INNER JOIN,
 * LEFT JOIN, aggregate functions and transactions.
 *
 * Compile:
 * g++ -std=c++17 -O2 -Wall -Wextra -pedantic sql_fundamentals.cpp -o sql_demo
 */

enum class OrderStatus {
    PENDING,
    COMPLETED,
    CANCELLED
};

struct Customer {
    int id;
    std::string name;
    std::string email;
    std::string city;
};

struct Product {
    int id;
    std::string name;
    std::string category;
    double price;
    int stock;
};

struct Order {
    int id;
    int customerId;
    std::string date;
    OrderStatus status;
};

struct OrderItem {
    int orderId;
    int productId;
    int quantity;
    double unitPrice;
};

struct CategoryStatistics {
    int count = 0;
    double totalPrice = 0;
    int totalStock = 0;

    double averagePrice() const {
        return count == 0 ? 0.0 : totalPrice / count;
    }
};

class DatabaseException : public std::runtime_error {
public:
    explicit DatabaseException(const std::string& message)
        : std::runtime_error(message) {}
};

class RepositoryDatabase {
private:
    std::vector<Customer> customers;
    std::vector<Product> products;
    std::vector<Order> orders;
    std::vector<OrderItem> orderItems;

    std::unordered_map<int, std::size_t> productIndex;
    std::unordered_map<int, std::size_t> customerIndex;

    int nextCustomerId = 1;
    int nextProductId = 1;
    int nextOrderId = 1;

    static bool validText(const std::string& value) {
        return !value.empty() &&
            value.find_first_not_of(" \t\n\r") != std::string::npos;
    }

    static void require(bool condition, const std::string& message) {
        if (!condition) {
            throw DatabaseException(message);
        }
    }

    static std::string statusName(OrderStatus status) {
        switch (status) {
            case OrderStatus::PENDING: return "PENDING";
            case OrderStatus::COMPLETED: return "COMPLETED";
            case OrderStatus::CANCELLED: return "CANCELLED";
        }

        throw DatabaseException("Invalid order status.");
    }

public:
    // DDL equivalent: Initialize the relational schema.
    void createSchema() {
        customers.clear();
        products.clear();
        orders.clear();
        orderItems.clear();

        productIndex.clear();
        customerIndex.clear();

        nextCustomerId = 1;
        nextProductId = 1;
        nextOrderId = 1;

        std::cout << "Relational schema initialized.\n";
    }

    // DML: INSERT customer.
    int insertCustomer(
        const std::string& name,
        const std::string& email,
        const std::string& city
    ) {
        require(validText(name), "Customer name cannot be empty.");
        require(validText(email), "Customer email cannot be empty.");
        require(validText(city), "Customer city cannot be empty.");

        for (const auto& customer : customers) {
            require(
                customer.email != email,
                "Duplicate customer email."
            );
        }

        const int id = nextCustomerId++;

        customerIndex[id] = customers.size();

        customers.push_back({
            id, name, email, city
        });

        return id;
    }

    // DML: INSERT product.
    int insertProduct(
        const std::string& name,
        const std::string& category,
        double price,
        int stock
    ) {
        require(validText(name), "Product name cannot be empty.");
        require(validText(category), "Category cannot be empty.");
        require(std::isfinite(price) && price >= 0,
                "Invalid product price.");
        require(stock >= 0, "Stock cannot be negative.");

        for (const auto& product : products) {
            require(
                product.name != name,
                "Duplicate product name."
            );
        }

        const int id = nextProductId++;

        productIndex[id] = products.size();

        products.push_back({
            id, name, category, price, stock
        });

        return id;
    }

    // DML: INSERT order.
    int insertOrder(
        int customerId,
        const std::string& date,
        OrderStatus status
    ) {
        require(
            customerIndex.count(customerId) > 0,
            "Customer foreign key violation."
        );

        require(validText(date), "Order date cannot be empty.");

        const int id = nextOrderId++;

        orders.push_back({
            id, customerId, date, status
        });

        return id;
    }

    // DML: INSERT order item.
    void insertOrderItem(
        int orderId,
        int productId,
        int quantity,
        double unitPrice
    ) {
        require(
            std::any_of(
                orders.begin(), orders.end(),
                [orderId](const Order& order) {
                    return order.id == orderId;
                }
            ),
            "Order foreign key violation."
        );

        require(
            productIndex.count(productId) > 0,
            "Product foreign key violation."
        );

        require(quantity > 0, "Quantity must be positive.");
        require(
            std::isfinite(unitPrice) && unitPrice >= 0,
            "Invalid unit price."
        );

        for (const auto& item : orderItems) {
            require(
                item.orderId != orderId ||
                item.productId != productId,
                "Duplicate order-product combination."
            );
        }

        orderItems.push_back({
            orderId, productId, quantity, unitPrice
        });
    }

    // SELECT * FROM products.
    void selectAllProducts() const {
        std::cout << "\nALL PRODUCTS\n";

        for (const auto& product : products) {
            std::cout
                << product.id << " | "
                << product.name << " | "
                << product.category << " | "
                << product.price << " | "
                << product.stock << '\n';
        }
    }

    // SELECT with WHERE.
    std::vector<Product> filterProducts(
        const std::function<bool(const Product&)>& predicate
    ) const {
        std::vector<Product> result;

        for (const auto& product : products) {
            if (predicate(product)) {
                result.push_back(product);
            }
        }

        return result;
    }

    // ORDER BY and LIMIT.
    std::vector<Product> sortedProducts(
        bool descending,
        std::size_t limit
    ) const {
        auto result = products;

        std::sort(
            result.begin(),
            result.end(),
            [descending](const Product& a, const Product& b) {
                if (a.price == b.price) {
                    return a.name < b.name;
                }

                return descending
                    ? a.price > b.price
                    : a.price < b.price;
            }
        );

        if (result.size() > limit) {
            result.resize(limit);
        }

        return result;
    }

    // DISTINCT.
    std::set<std::string> distinctCities() const {
        std::set<std::string> cities;

        for (const auto& customer : customers) {
            cities.insert(customer.city);
        }

        return cities;
    }

    // COUNT, SUM, AVG, MIN, MAX.
    void aggregateProducts() const {
        if (products.empty()) {
            std::cout << "No products available.\n";
            return;
        }

        const double total = std::accumulate(
            products.begin(),
            products.end(),
            0.0,
            [](double sum, const Product& product) {
                return sum + product.price;
            }
        );

        const auto minimum = std::min_element(
            products.begin(),
            products.end(),
            [](const Product& a, const Product& b) {
                return a.price < b.price;
            }
        );

        const auto maximum = std::max_element(
            products.begin(),
            products.end(),
            [](const Product& a, const Product& b) {
                return a.price < b.price;
            }
        );

        std::cout
            << "\nPRODUCT AGGREGATES\n"
            << "COUNT: " << products.size() << '\n'
            << "SUM: " << total << '\n'
            << "AVG: " << total / products.size() << '\n'
            << "MIN: " << minimum->price << '\n'
            << "MAX: " << maximum->price << '\n';
    }

    // GROUP BY category.
    std::map<std::string, CategoryStatistics>
    groupByCategory() const {
        std::map<std::string, CategoryStatistics> groups;

        for (const auto& product : products) {
            auto& group = groups[product.category];

            ++group.count;
            group.totalPrice += product.price;
            group.totalStock += product.stock;
        }

        return groups;
    }

    // HAVING average price > threshold.
    void havingAveragePrice(double threshold) const {
        std::cout << "\nHAVING: CATEGORY AVERAGE ABOVE "
                  << threshold << '\n';

        for (const auto& [category, stats] : groupByCategory()) {
            if (stats.averagePrice() > threshold) {
                std::cout
                    << category
                    << " | Count: " << stats.count
                    << " | Average: " << stats.averagePrice()
                    << " | Stock: " << stats.totalStock
                    << '\n';
            }
        }
    }

    // INNER JOIN.
    void innerJoinOrders() const {
        std::cout << "\nINNER JOIN: CUSTOMERS AND ORDERS\n";

        for (const auto& order : orders) {
            const auto customer = customerIndex.find(
                order.customerId
            );

            if (customer == customerIndex.end()) {
                continue;
            }

            const auto& person = customers[customer->second];

            std::cout
                << order.id << " | "
                << person.name << " | "
                << order.date << " | "
                << statusName(order.status)
                << '\n';
        }
    }

    // LEFT JOIN.
    void leftJoinCustomers() const {
        std::cout << "\nLEFT JOIN: ALL CUSTOMERS\n";

        for (const auto& customer : customers) {
            int count = 0;

            for (const auto& order : orders) {
                if (order.customerId == customer.id) {
                    ++count;
                }
            }

            std::cout
                << customer.name
                << " | Orders: " << count
                << '\n';
        }
    }

    // DML: UPDATE.
    void updateProductPrice(int productId, double newPrice) {
        require(
            std::isfinite(newPrice) && newPrice >= 0,
            "Invalid updated price."
        );

        auto iterator = productIndex.find(productId);

        require(
            iterator != productIndex.end(),
            "Product not found."
        );

        products[iterator->second].price = newPrice;
    }

    // DML: DELETE.
    bool deleteProduct(int productId) {
        require(
            std::none_of(
                orderItems.begin(),
                orderItems.end(),
                [productId](const OrderItem& item) {
                    return item.productId == productId;
                }
            ),
            "Cannot delete a referenced product."
        );

        const auto iterator = productIndex.find(productId);

        if (iterator == productIndex.end()) {
            return false;
        }

        products.erase(products.begin() + iterator->second);

        productIndex.clear();

        for (std::size_t i = 0; i < products.size(); ++i) {
            productIndex[products[i].id] = i;
        }

        return true;
    }

    // Atomic operation with rollback.
    void executeStockTransaction(
        int productId,
        int quantity
    ) {
        require(quantity > 0, "Quantity must be positive.");

        const auto iterator = productIndex.find(productId);

        require(
            iterator != productIndex.end(),
            "Product not found."
        );

        Product& product = products[iterator->second];

        const int previousStock = product.stock;

        try {
            require(
                previousStock >= quantity,
                "Insufficient stock."
            );

            product.stock -= quantity;

            // Simulated operation after the stock update.
            throw DatabaseException("Simulated transaction failure.");

        } catch (...) {
            product.stock = previousStock;
            throw;
        }
    }

    const std::vector<Product>& getProducts() const {
        return products;
    }

    const std::vector<Customer>& getCustomers() const {
        return customers;
    }
};

void printProducts(const std::vector<Product>& products) {
    for (const auto& product : products) {
        std::cout
            << product.name << " | "
            << product.category << " | "
            << product.price << " | "
            << product.stock << '\n';
    }
}

int main() {
    try {
        RepositoryDatabase database;

        // DDL.
        database.createSchema();

        // DML.
        database.insertCustomer(
            "Atul Pandey", "atul@example.com", "Lucknow"
        );

        database.insertCustomer(
            "Priya Sharma", "priya@example.com", "Delhi"
        );

        database.insertCustomer(
            "Rahul Verma", "rahul@example.com", "Mumbai"
        );

        database.insertCustomer(
            "Neha Singh", "neha@example.com", "Lucknow"
        );

        database.insertProduct(
            "Laptop", "Electronics", 65000, 12
        );

        database.insertProduct(
            "Keyboard", "Electronics", 1500, 50
        );

        database.insertProduct(
            "Monitor", "Electronics", 12000, 20
        );

        database.insertProduct(
            "Office Chair", "Furniture", 8500, 15
        );

        database.insertProduct(
            "Notebook", "Stationery", 100, 200
        );

        database.insertOrder(1, "2026-12-01", OrderStatus::COMPLETED);
        database.insertOrder(2, "2026-12-02", OrderStatus::PENDING);
        database.insertOrder(3, "2026-12-03", OrderStatus::COMPLETED);

        database.insertOrderItem(1, 1, 1, 65000);
        database.insertOrderItem(1, 2, 2, 1500);
        database.insertOrderItem(2, 3, 1, 12000);
        database.insertOrderItem(3, 4, 2, 8500);

        // SELECT.
        database.selectAllProducts();

        // WHERE.
        std::cout << "\nWHERE: ELECTRONICS ABOVE 1000\n";

        printProducts(database.filterProducts(
            [](const Product& product) {
                return product.category == "Electronics" &&
                       product.price > 1000;
            }
        ));

        // BETWEEN.
        std::cout << "\nBETWEEN 1000 AND 15000\n";

        printProducts(database.filterProducts(
            [](const Product& product) {
                return product.price >= 1000 &&
                       product.price <= 15000;
            }
        ));

        // ORDER BY and LIMIT.
        std::cout << "\nTOP THREE PRODUCTS\n";
        printProducts(database.sortedProducts(true, 3));

        // DISTINCT.
        std::cout << "\nDISTINCT CITIES\n";

        for (const auto& city : database.distinctCities()) {
            std::cout << city << '\n';
        }

        // Aggregation.
        database.aggregateProducts();

        // GROUP BY.
        std::cout << "\nGROUP BY CATEGORY\n";

        for (const auto& [category, stats] :
             database.groupByCategory()) {
            std::cout
                << category
                << " | Count: " << stats.count
                << " | Average: " << stats.averagePrice()
                << " | Stock: " << stats.totalStock
                << '\n';
        }

        // HAVING.
        database.havingAveragePrice(5000);

        // JOIN.
        database.innerJoinOrders();
        database.leftJoinCustomers();

        // UPDATE.
        database.updateProductPrice(2, 1600);

        // DELETE an unreferenced product.
        database.insertProduct(
            "Temporary Product", "Testing", 50, 10
        );

        database.deleteProduct(6);

        // Transaction rollback.
        const int initialStock = database.getProducts()[0].stock;

        try {
            database.executeStockTransaction(1, 2);
        } catch (const DatabaseException& error) {
            std::cout
                << "\nTransaction rolled back: "
                << error.what() << '\n';
        }

        assert(database.getProducts()[0].stock == initialStock);

        // Constraint validation.
        try {
            database.insertProduct(
                "Invalid Product", "Testing", -10, 5
            );

            throw DatabaseException(
                "Negative price validation failed."
            );
        } catch (const DatabaseException& error) {
            std::cout
                << "Constraint validation: "
                << error.what() << '\n';
        }

        std::cout
            << "\nSQL FUNDAMENTALS EXECUTION COMPLETED.\n";

        return 0;

    } catch (const std::exception& error) {
        std::cerr
            << "Execution failed: "
            << error.what() << '\n';

        return 1;
    }
}
