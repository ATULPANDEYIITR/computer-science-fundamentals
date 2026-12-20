#include <array>
#include <iostream>
#include <stdexcept>
#include <string>
#include <vector>
using namespace std;

/* Day 119: DFA recognition and bounded exhaustive subset-sum search. */
bool dfaAccepts(const string& input) {
    // State indices: q0=0, q1=1, q2=2. q2 is accepting.
    const int transition[3][2] = {{1, 0}, {1, 2}, {1, 0}};
    int state = 0;
    for (char symbol : input) {
        if (symbol != '0' && symbol != '1')
            throw invalid_argument("DFA alphabet contains only 0 and 1");
        state = transition[state][symbol - '0'];
    }
    return state == 2;
}

struct SearchResult { bool found; vector<int> witness; unsigned long long checked; };
SearchResult subsetSum(const vector<int>& values, int target) {
    if (values.size() > 20 || target < 0)
        throw invalid_argument("Use at most 20 values and a non-negative target");
    for (int value : values)
        if (value <= 0) throw invalid_argument("Values must be positive integers");
    unsigned long long limit = 1ULL << values.size();
    unsigned long long checked = 0;
    for (unsigned long long mask = 0; mask < limit; ++mask) {
        ++checked;
        int sum = 0;
        vector<int> chosen;
        for (size_t index = 0; index < values.size(); ++index) {
            if (mask & (1ULL << index)) {
                sum += values[index];
                chosen.push_back(values[index]);
            }
        }
        if (sum == target) return {true, chosen, checked};
    }
    return {false, {}, checked};
}

int main() {
    try {
        vector<string> samples{"", "0", "1", "01", "101", "010", "1101"};
        for (const auto& sample : samples)
            cout << '"' << sample << "\" "
                 << (dfaAccepts(sample) ? "accepted" : "rejected") << '\\n';
        auto result = subsetSum({3, 5, 7, 10}, 15);
        cout << "Subset-sum witness:";
        if (result.found) for (int value : result.witness) cout << " " << value;
        else cout << " none";
        cout << "\\nCandidate subsets examined: " << result.checked << '\\n';
    } catch (const exception& error) {
        cerr << "Theory lab error: " << error.what() << '\\n';
        return 1;
    }
}
