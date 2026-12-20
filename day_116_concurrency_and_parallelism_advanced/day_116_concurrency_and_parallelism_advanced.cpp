#include <atomic>
#include <chrono>
#include <iostream>
#include <stdexcept>
#include <thread>
#include <vector>
using namespace std;

/* Day 116: C++17 threads and atomic shared-state updates. */
void incrementWorker(atomic<long long>& counter, int iterations) {
    for (int i = 0; i < iterations; ++i) {
        counter.fetch_add(1, memory_order_relaxed);
    }
}
long long calculateJob(int jobId) {
    long long total = 0;
    for (int value = jobId * 100; value < jobId * 100 + 100; ++value)
        total += value;
    return total;
}
int main() {
    try {
        const int workerCount = 4;
        const int increments = 50000;
        atomic<long long> counter{0};
        vector<thread> workers;
        auto start = chrono::steady_clock::now();
        for (int i = 0; i < workerCount; ++i)
            workers.emplace_back(incrementWorker, ref(counter), increments);
        for (auto& worker : workers) worker.join();
        auto elapsed = chrono::duration<double>(
            chrono::steady_clock::now() - start).count();

        long long expected = 1LL * workerCount * increments;
        if (counter.load() != expected) throw runtime_error("Counter invariant failed");
        cout << "Threads: " << workerCount << ", counter: " << counter
             << ", expected: " << expected << '\\n';
        cout << "Elapsed seconds: " << elapsed << '\\n';

        cout << "Independent job results: ";
        for (int id = 1; id <= 6; ++id) cout << calculateJob(id) << " ";
        cout << '\\n';
    } catch (const exception& error) {
        cerr << "Concurrency lab error: " << error.what() << '\\n';
        return 1;
    }
}
