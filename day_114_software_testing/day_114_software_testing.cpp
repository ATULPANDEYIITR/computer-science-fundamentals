#include <cmath>
#include <functional>
#include <iomanip>
#include <iostream>
#include <stdexcept>
#include <string>
#include <vector>
using namespace std;

/* Day 114: test runner and order-total function for test-level examples. */
double orderTotal(const vector<double>& prices, double discount = 0, double tax = 0) {
    if (prices.empty()) throw invalid_argument("At least one price is required");
    if (!isfinite(discount) || !isfinite(tax) ||
        discount < 0 || discount > 1 || tax < 0 || tax > 1)
        throw invalid_argument("Rates must be within 0..1");
    double subtotal = 0;
    for (double price : prices) {
        if (!isfinite(price) || price < 0)
            throw invalid_argument("Prices must be finite and non-negative");
        subtotal += price;
    }
    return round(subtotal * (1 - discount) * (1 + tax) * 100.0) / 100.0;
}
struct TestCase { string name, level; function<void()> run; };
void equal(double actual, double expected) {
    if (fabs(actual - expected) > 0.000001)
        throw runtime_error("Expected " + to_string(expected) + ", got " + to_string(actual));
}
template <typename F>
void throwsInvalid(F operation) {
    try { operation(); }
    catch (const invalid_argument&) { return; }
    throw runtime_error("Expected invalid_argument was not thrown");
}
int main() {
    vector<TestCase> tests{
        {"one item total","UNIT",[] { equal(orderTotal({100}), 100); }},
        {"discount and tax","UNIT",[] { equal(orderTotal({100}, .1, .18), 106.2); }},
        {"reject empty order","UNIT",[] { throwsInvalid([] { orderTotal({}); }); }},
        {"reject invalid discount","UNIT",[] { throwsInvalid([] { orderTotal({10}, 1.5); }); }},
        {"combine line items","INTEGRATION",[] { equal(orderTotal({20,30,50}, .1), 90); }},
        {"zero discount regression","REGRESSION",[] { equal(orderTotal({12.34,7.66}), 20); }}
    };
    int passed = 0, failed = 0;
    for (const auto& test : tests) {
        try {
            test.run(); ++passed;
            cout << "PASS [" << test.level << "] " << test.name << '\\n';
        } catch (const exception& error) {
            ++failed;
            cout << "FAIL [" << test.level << "] " << test.name
                 << ": " << error.what() << '\\n';
        }
    }
    cout << "Summary: " << passed << " passed, " << failed
         << " failed, " << tests.size() << " total\\n";
    return failed == 0 ? 0 : 1;
}
