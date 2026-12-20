#include <iostream>
#include <map>
#include <mutex>
#include <stdexcept>
#include <string>
#include <vector>
using namespace std;

/* Day 120: inventory service integrating maps, authorization and mutex locking. */
struct Product { string sku, name; int stock; long long version = 0; };
struct Order { int id; string sku; int quantity; string principal; string key; };

class InventoryService {
    map<string, Product> products;
    map<string, string> roles;
    map<int, Order> orders;
    map<string, int> idempotency;
    vector<string> audit;
    int nextOrderId = 1;
    mutex stateMutex;
public:
    InventoryService(const vector<Product>& initial,
                     const map<string, string>& userRoles) : roles(userRoles) {
        for (const auto& product : initial) {
            if (product.sku.empty() || product.stock < 0 ||
                !products.emplace(product.sku, product).second)
                throw invalid_argument("Invalid or duplicate product");
        }
    }
    const Product* search(const string& sku) const {
        auto item = products.find(sku);
        return item == products.end() ? nullptr : &item->second;
    }
    Order createOrder(const string& principal, const string& sku,
                      int quantity, const string& key) {
        lock_guard<mutex> guard(stateMutex);
        auto role = roles.find(principal);
        if (role == roles.end() || (role->second != "sales" && role->second != "admin")) {
            audit.push_back("DENY unauthorized principal=" + principal);
            throw runtime_error("Principal cannot create orders");
        }
        if (quantity <= 0 || key.empty() || key.size() > 100)
            throw invalid_argument("Invalid quantity or idempotency key");
        auto previous = idempotency.find(key);
        if (previous != idempotency.end()) return orders.at(previous->second);
        auto productIt = products.find(sku);
        if (productIt == products.end()) throw out_of_range("Unknown SKU");
        Product& product = productIt->second;
        if (product.stock < quantity) {
            audit.push_back("DENY insufficient stock sku=" + sku);
            throw runtime_error("Insufficient stock");
        }
        int oldStock = product.stock;
        long long oldVersion = product.version;
        int orderId = nextOrderId;
        try {
            product.stock -= quantity;
            ++product.version;
            Order order{orderId, sku, quantity, principal, key};
            orders.emplace(orderId, order);
            idempotency.emplace(key, orderId);
            ++nextOrderId;
            audit.push_back("ALLOW order=" + to_string(orderId));
            return order;
        } catch (...) {
            product.stock = oldStock;
            product.version = oldVersion;
            orders.erase(orderId);
            idempotency.erase(key);
            throw;
        }
    }
    void printAudit() const {
        for (const auto& event : audit) cout << event << '\\n';
    }
};

int main() {
    try {
        InventoryService service({
            {"KB-001","Mechanical keyboard",5,0},
            {"MS-002","Wireless mouse",2,0}
        }, {{"alice","sales"},{"root","admin"},{"guest","viewer"}});
        const Product* found = service.search("KB-001");
        if (found) cout << "Catalog search: " << found->name
                        << " stock=" << found->stock << '\\n';
        Order order = service.createOrder("alice","KB-001",2,"request-2026-001");
        Order retry = service.createOrder("alice","KB-001",2,"request-2026-001");
        cout << "Order ID: " << order.id << ", retry ID: " << retry.id << '\\n';
        found = service.search("KB-001");
        cout << "Remaining stock: " << found->stock << '\\n';
        try { service.createOrder("alice","MS-002",10,"request-2026-002"); }
        catch (const exception& error) { cout << "Expected stock protection: " << error.what() << '\\n'; }
        try { service.createOrder("guest","KB-001",1,"request-2026-003"); }
        catch (const exception& error) { cout << "Expected authorization denial: " << error.what() << '\\n'; }
        cout << "Audit trail:\\n";
        service.printAudit();
    } catch (const exception& error) {
        cerr << "Capstone error: " << error.what() << '\\n';
        return 1;
    }
}
