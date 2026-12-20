#include <functional>
#include <iostream>
#include <stdexcept>
#include <string>
using namespace std;

/* Day 115: a simple deterministic circuit breaker state machine. */
enum class State { Closed, Open, HalfOpen };
string stateName(State state) {
    if (state == State::Closed) return "CLOSED";
    if (state == State::Open) return "OPEN";
    return "HALF_OPEN";
}

class CircuitBreaker {
    int threshold;
    long long resetTimeout;
    int failures = 0;
    long long openedAt = 0;
    State state = State::Closed;
public:
    CircuitBreaker(int maxFailures, long long timeout)
        : threshold(maxFailures), resetTimeout(timeout) {
        if (threshold < 1 || resetTimeout < 1)
            throw invalid_argument("Threshold and timeout must be positive");
    }
    string call(const function<string()>& operation, long long now) {
        if (state == State::Open) {
            if (now - openedAt < resetTimeout)
                throw runtime_error("Circuit is OPEN; request rejected");
            state = State::HalfOpen;
        }
        try {
            string result = operation();
            state = State::Closed;
            failures = 0;
            return result;
        } catch (...) {
            if (state == State::HalfOpen) {
                state = State::Open;
                openedAt = now;
            } else if (++failures >= threshold) {
                state = State::Open;
                openedAt = now;
            }
            throw;
        }
    }
    State getState() const { return state; }
};

string paymentService(bool healthy) {
    if (!healthy) throw runtime_error("Payment provider unavailable");
    return "payment-authorized";
}

int main() {
    try {
        CircuitBreaker breaker(2, 10);
        const pair<long long, bool> calls[] = {
            {0, false}, {1, false}, {5, true}, {12, true}
        };
        for (const auto& [now, healthy] : calls) {
            try {
                cout << now << " " << breaker.call(
                    [healthy] { return paymentService(healthy); }, now)
                     << " " << stateName(breaker.getState()) << '\\n';
            } catch (const exception& error) {
                cout << now << " " << error.what() << " "
                     << stateName(breaker.getState()) << '\\n';
            }
        }
        cout << "Final breaker state: " << stateName(breaker.getState()) << '\\n';
    } catch (const exception& error) {
        cerr << "Architecture lab error: " << error.what() << '\\n';
        return 1;
    }
}
