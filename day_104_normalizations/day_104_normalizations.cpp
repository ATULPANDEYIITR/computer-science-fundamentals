#include <algorithm>
#include <cctype>
#include <cstdlib>
#include <functional>
#include <iostream>
#include <regex>
#include <set>
#include <stdexcept>
#include <string>
#include <utility>
#include <vector>

using namespace std;

using AttributeSet = set<string>;
using FunctionalDependency = pair<AttributeSet, AttributeSet>;

class NormalizationAnalyzer {
private:
    vector<string> attributes;
    AttributeSet attributeSet;
    vector<FunctionalDependency> dependencies;
    bool atomic;

    static constexpr size_t MAX_ATTRIBUTES = 20;

    static bool isSubset(
        const AttributeSet& subset,
        const AttributeSet& superset
    ) {
        return includes(
            superset.begin(), superset.end(),
            subset.begin(), subset.end()
        );
    }

    bool isSuperkey(const AttributeSet& attributes) const {
        return closure(attributes) == attributeSet;
    }

public:
    NormalizationAnalyzer(
        vector<string> attrs,
        vector<FunctionalDependency> fds,
        bool isAtomic
    ) : attributes(move(attrs)),
        dependencies(move(fds)),
        atomic(isAtomic) {

        if (attributes.empty() || attributes.size() > MAX_ATTRIBUTES) {
            throw invalid_argument("Attribute count must be between 1 and 20.");
        }

        for (const auto& attribute : attributes) {
            static const regex identifier("^[A-Za-z_][A-Za-z0-9_]*$");

            if (!regex_match(attribute, identifier)) {
                throw invalid_argument("Invalid attribute: " + attribute);
            }

            if (!attributeSet.insert(attribute).second) {
                throw invalid_argument("Duplicate attribute: " + attribute);
            }
        }

        for (const auto& [lhs, rhs] : dependencies) {
            if (lhs.empty() || rhs.empty()) {
                throw invalid_argument("Empty dependency side.");
            }

            for (const auto& attribute : lhs) {
                if (!attributeSet.count(attribute)) {
                    throw invalid_argument("Unknown determinant attribute.");
                }
            }

            for (const auto& attribute : rhs) {
                if (!attributeSet.count(attribute)) {
                    throw invalid_argument("Unknown dependent attribute.");
                }
            }
        }
    }

    AttributeSet closure(const AttributeSet& input) const {
        AttributeSet result = input;
        bool changed = true;

        while (changed) {
            changed = false;

            for (const auto& [lhs, rhs] : dependencies) {
                if (isSubset(lhs, result)) {
                    for (const auto& attribute : rhs) {
                        if (result.insert(attribute).second) {
                            changed = true;
                        }
                    }
                }
            }
        }

        return result;
    }

    vector<AttributeSet> candidateKeys() const {
        vector<AttributeSet> keys;

        for (size_t size = 1; size <= attributes.size(); ++size) {
            vector<bool> selected(attributes.size(), false);

            fill(selected.begin(), selected.begin() + size, true);

            do {
                AttributeSet candidate;

                for (size_t i = 0; i < attributes.size(); ++i) {
                    if (selected[i]) {
                        candidate.insert(attributes[i]);
                    }
                }

                bool containsExistingKey = false;

                for (const auto& key : keys) {
                    if (isSubset(key, candidate)) {
                        containsExistingKey = true;
                        break;
                    }
                }

                if (!containsExistingKey && isSuperkey(candidate)) {
                    keys.push_back(candidate);
                }

            } while (prev_permutation(selected.begin(), selected.end()));
        }

        return keys;
    }

    void analyze() const {
        const auto keys = candidateKeys();

        if (keys.empty()) {
            throw runtime_error("No candidate key identified.");
        }

        AttributeSet prime;

        for (const auto& key : keys) {
            prime.insert(key.begin(), key.end());
        }

        vector<FunctionalDependency> violations2;
        vector<FunctionalDependency> violations3;
        vector<FunctionalDependency> violationsBCNF;

        for (const auto& [lhs, rhs] : dependencies) {
            const bool superkey = isSuperkey(lhs);

            for (const auto& attribute : rhs) {
                if (!superkey && !prime.count(attribute)) {
                    bool partial = false;

                    for (const auto& key : keys) {
                        if (key.size() < lhs.size() &&
                            isSubset(key, lhs)) {
                            partial = true;
                            break;
                        }
                    }

                    if (partial) {
                        violations2.push_back({lhs, {attribute}});
                    }

                    violations3.push_back({lhs, {attribute}});
                }

                if (!superkey) {
                    violationsBCNF.push_back({lhs, {attribute}});
                }
            }
        }

        const bool nf1 = atomic;
        const bool nf2 = nf1 && violations2.empty();
        const bool nf3 = nf2 && violations3.empty();
        const bool nfBCNF = nf3 && violationsBCNF.empty();

        cout << "\nCANDIDATE KEYS\n";

        for (const auto& key : keys) {
            printSet(key);
            cout << '\n';
        }

        cout << "\nPRIME ATTRIBUTES\n";
        printSet(prime);

        cout << "\nNORMAL FORMS\n";
        cout << "1NF: " << status(nf1) << '\n';
        cout << "2NF: " << status(nf2) << '\n';
        cout << "3NF: " << status(nf3) << '\n';
        cout << "BCNF: " << status(nfBCNF) << '\n';

        cout << "\nVIOLATIONS\n";

        printViolations("2NF", violations2);
        printViolations("3NF", violations3);
        printViolations("BCNF", violationsBCNF);

        cout << "\nHighest satisfied normal form: "
             << (nfBCNF ? "BCNF" : nf3 ? "3NF" :
                 nf2 ? "2NF" : nf1 ? "1NF" : "None")
             << '\n';
    }

private:
    static string status(bool value) {
        return value ? "SATISFIED" : "NOT SATISFIED";
    }

    static void printSet(const AttributeSet& attributes) {
        cout << "{";

        bool first = true;

        for (const auto& attribute : attributes) {
            if (!first) cout << ", ";
            cout << attribute;
            first = false;
        }

        cout << "}";
    }

    static void printViolations(
        const string& name,
        const vector<FunctionalDependency>& violations
    ) {
        cout << name << ":\n";

        if (violations.empty()) {
            cout << "  No violations detected.\n";
            return;
        }

        for (const auto& [lhs, rhs] : violations) {
            cout << "  ";
            printSet(lhs);
            cout << " -> ";
            printSet(rhs);
            cout << '\n';
        }
    }
};

vector<string> parseAttributes(const string& input) {
    vector<string> result;
    string current;

    for (char character : input) {
        if (character == ',') {
            if (current.empty()) {
                throw invalid_argument("Empty attribute name.");
            }

            result.push_back(current);
            current.clear();
        } else if (!isspace(static_cast<unsigned char>(character))) {
            current += character;
        }
    }

    if (current.empty()) {
        throw invalid_argument("Empty attribute name.");
    }

    result.push_back(current);
    return result;
}

FunctionalDependency parseDependency(
    const string& input,
    const AttributeSet& known
) {
    const size_t position = input.find("->");

    if (position == string::npos ||
        input.find("->", position + 2) != string::npos) {
        throw invalid_argument("Use the format A,B -> C.");
    }

    const auto left = parseAttributes(input.substr(0, position));
    const auto right = parseAttributes(input.substr(position + 2));

    AttributeSet lhs(left.begin(), left.end());
    AttributeSet rhs(right.begin(), right.end());

    for (const auto& attribute : lhs) {
        if (!known.count(attribute)) {
            throw invalid_argument("Unknown determinant attribute.");
        }
    }

    for (const auto& attribute : rhs) {
        if (!known.count(attribute)) {
            throw invalid_argument("Unknown dependent attribute.");
        }
    }

    return {lhs, rhs};
}

int main() {
    try {
        cout << "RELATIONAL DATABASE NORMALIZATION ANALYZER\n";
        cout << "============================================\n";

        string input;

        cout << "Enter relation attributes: ";
        getline(cin, input);

        const auto attributes = parseAttributes(input);

        AttributeSet known(attributes.begin(), attributes.end());

        if (attributes.size() > 20) {
            throw invalid_argument("Maximum supported attributes: 20.");
        }

        cout << "Are all attribute values atomic? (yes/no): ";
        getline(cin, input);

        if (input != "yes" && input != "no" &&
            input != "y" && input != "n") {
            throw invalid_argument("Enter yes or no.");
        }

        const bool atomic = input == "yes" || input == "y";

        cout << "Number of functional dependencies: ";
        getline(cin, input);

        size_t count = 0;
        size_t consumed = 0;

        try {
            count = stoul(input, &consumed);
        } catch (...) {
            throw invalid_argument("Invalid dependency count.");
        }

        if (consumed != input.size() || count > 1000) {
            throw invalid_argument("Dependency count must be 0 to 1000.");
        }

        vector<FunctionalDependency> dependencies;

        for (size_t i = 0; i < count; ++i) {
            cout << "FD " << i + 1 << " (A,B -> C): ";
            getline(cin, input);

            dependencies.push_back(parseDependency(input, known));
        }

        NormalizationAnalyzer analyzer(
            attributes, dependencies, atomic
        );

        analyzer.analyze();

    } catch (const exception& error) {
        cerr << "Error: " << error.what() << '\n';
        return EXIT_FAILURE;
    }

    return EXIT_SUCCESS;
}
