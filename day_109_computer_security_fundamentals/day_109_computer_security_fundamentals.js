"use strict";

/* Day 109: threat modeling and an illustrative CIA-oriented risk register. */

function validateModel(assets, threats) {
    if (!Array.isArray(assets) || !Array.isArray(threats)) {
        throw new TypeError("Assets and threats must be arrays");
    }
    const ids = new Set();
    for (const asset of assets) {
        if (!asset.id || !asset.name || !Number.isInteger(asset.criticality) ||
            asset.criticality < 1 || asset.criticality > 5) {
            throw new RangeError("Invalid asset record");
        }
        if (ids.has(asset.id)) throw new Error("Duplicate asset identifier");
        ids.add(asset.id);
    }
    const threatIds = new Set();
    for (const threat of threats) {
        if (threatIds.has(threat.id)) throw new Error("Duplicate threat identifier");
        threatIds.add(threat.id);
        if (!ids.has(threat.assetId)) throw new Error("Threat refers to unknown asset");
        if (![threat.likelihood, threat.impact].every(
            value => Number.isInteger(value) && value >= 1 && value <= 5
        )) throw new RangeError("Likelihood and impact must be integers from 1 to 5");
        if (!Number.isFinite(threat.effectiveness) ||
            threat.effectiveness < 0 || threat.effectiveness > 1) {
            throw new RangeError("Effectiveness must be within 0..1");
        }
    }
}

function classify(score) {
    if (score >= 15) return "HIGH";
    if (score >= 6) return "MEDIUM";
    return "LOW";
}

function assess(threat) {
    const inherent = threat.likelihood * threat.impact;
    const residual = inherent * (1 - threat.effectiveness);
    return Object.freeze({
        id: threat.id, scenario: threat.scenario, surface: threat.surface,
        control: threat.control, inherent,
        residual: Number(residual.toFixed(2)), level: classify(residual)
    });
}

const assets = [
    { id: "A1", name: "Customer account store", criticality: 5 },
    { id: "A2", name: "Public application API", criticality: 4 },
    { id: "A3", name: "Build and source repository", criticality: 4 }
];
const threats = [
    { id: "T1", assetId: "A1", scenario: "Unauthorized disclosure",
      surface: "Login and database roles", likelihood: 4, impact: 5,
      effectiveness: 0.65, control: "MFA, encryption and least privilege" },
    { id: "T2", assetId: "A2", scenario: "Service interruption",
      surface: "Public API and dependencies", likelihood: 3, impact: 4,
      effectiveness: 0.55, control: "Rate limits, redundancy and recovery drills" },
    { id: "T3", assetId: "A3", scenario: "Unreviewed code modification",
      surface: "Developer credentials", likelihood: 3, impact: 5,
      effectiveness: 0.70, control: "Protected branches and review workflow" }
];

validateModel(assets, threats);
const results = threats.map(assess)
    .sort((a, b) => b.residual - a.residual);
console.log("Illustrative residual-risk register");
for (const item of results) {
    console.log(item.id + ": " + item.level + " residual=" + item.residual +
        " (inherent=" + item.inherent + ")");
    console.log("  Scenario:", item.scenario);
    console.log("  Attack surface:", item.surface);
    console.log("  Treatment:", item.control);
}
