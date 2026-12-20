#include <algorithm>
#include <iomanip>
#include <iostream>
#include <set>
#include <stdexcept>
#include <string>
#include <vector>
using namespace std;

/* Day 109: threat modeling and an illustrative security risk register. */
struct Asset {
    string id, name;
    int criticality;
};
struct Threat {
    string id, assetId, scenario, surface, control;
    int likelihood, impact;
    double effectiveness;
};
struct Assessment {
    string id, scenario, surface, control, level;
    double inherent, residual;
};

void validate(const vector<Asset>& assets, const vector<Threat>& threats) {
    set<string> assetIds;
    for (const auto& asset : assets) {
        if (asset.id.empty() || asset.name.empty() ||
            asset.criticality < 1 || asset.criticality > 5 ||
            !assetIds.insert(asset.id).second)
            throw invalid_argument("Invalid or duplicate asset");
    }
    set<string> threatIds;
    for (const auto& threat : threats) {
        if (!threatIds.insert(threat.id).second ||
            !assetIds.count(threat.assetId))
            throw invalid_argument("Invalid threat ID or asset reference");
        if (threat.likelihood < 1 || threat.likelihood > 5 ||
            threat.impact < 1 || threat.impact > 5 ||
            threat.effectiveness < 0 || threat.effectiveness > 1)
            throw invalid_argument("Risk inputs are outside allowed ranges");
    }
}

string classify(double risk) {
    if (risk >= 15) return "HIGH";
    if (risk >= 6) return "MEDIUM";
    return "LOW";
}

Assessment assess(const Threat& threat) {
    double inherent = threat.likelihood * threat.impact;
    double residual = inherent * (1.0 - threat.effectiveness);
    return {threat.id, threat.scenario, threat.surface, threat.control,
            classify(residual), inherent, residual};
}

int main() {
    try {
        vector<Asset> assets{
            {"A1", "Customer account store", 5},
            {"A2", "Public application API", 4},
            {"A3", "Build and source repository", 4}
        };
        vector<Threat> threats{
            {"T1", "A1", "Unauthorized disclosure", "Login and database roles",
             "MFA, encryption and least privilege", 4, 5, 0.65},
            {"T2", "A2", "Service interruption", "Public API and dependencies",
             "Rate limits, redundancy and recovery drills", 3, 4, 0.55},
            {"T3", "A3", "Unreviewed code modification", "Developer credentials",
             "Protected branches and review workflow", 3, 5, 0.70}
        };
        validate(assets, threats);
        vector<Assessment> results;
        for (const auto& threat : threats) results.push_back(assess(threat));
        sort(results.begin(), results.end(), [](const auto& left, const auto& right) {
            return left.residual > right.residual;
        });
        cout << fixed << setprecision(2) << "Illustrative residual-risk register\n";
        for (const auto& item : results) {
            cout << item.id << ": " << item.level << " residual=" << item.residual
                 << " (inherent=" << item.inherent << ")\n"
                 << "  Scenario: " << item.scenario << "\n"
                 << "  Attack surface: " << item.surface << "\n"
                 << "  Treatment: " << item.control << "\n";
        }
    } catch (const exception& error) {
        cerr << "Security model error: " << error.what() << '\n';
        return 1;
    }
    return 0;
}
