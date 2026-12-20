#!/usr/bin/env python3
"""Day 109: practical, illustrative security threat-model and risk register."""
from dataclasses import dataclass
from typing import List


@dataclass(frozen=True)
class Asset:
    asset_id: str
    name: str
    criticality: int


@dataclass(frozen=True)
class Threat:
    threat_id: str
    asset_id: str
    scenario: str
    attack_surface: str
    likelihood: int
    impact: int
    control: str
    effectiveness: float


def validate_model(assets: List[Asset], threats: List[Threat]) -> None:
    asset_ids = {asset.asset_id for asset in assets}
    if len(asset_ids) != len(assets):
        raise ValueError("Asset identifiers must be unique")
    for asset in assets:
        if not asset.asset_id or not asset.name.strip():
            raise ValueError("Assets need an identifier and name")
        if not 1 <= asset.criticality <= 5:
            raise ValueError("Criticality must be between 1 and 5")
    seen = set()
    for threat in threats:
        if threat.threat_id in seen:
            raise ValueError("Threat identifiers must be unique")
        seen.add(threat.threat_id)
        if threat.asset_id not in asset_ids:
            raise ValueError("Threat refers to an unknown asset")
        if not 1 <= threat.likelihood <= 5 or not 1 <= threat.impact <= 5:
            raise ValueError("Likelihood and impact must be 1..5")
        if not 0 <= threat.effectiveness <= 1:
            raise ValueError("Control effectiveness must be between 0 and 1")


def risk_level(score: float) -> str:
    if score >= 15:
        return "HIGH"
    if score >= 6:
        return "MEDIUM"
    return "LOW"


def assess(threat: Threat) -> dict:
    inherent = threat.likelihood * threat.impact
    residual = inherent * (1.0 - threat.effectiveness)
    return {
        "threat": threat.threat_id,
        "scenario": threat.scenario,
        "surface": threat.attack_surface,
        "inherent": inherent,
        "residual": round(residual, 2),
        "level": risk_level(residual),
        "control": threat.control,
    }


def main() -> None:
    assets = [
        Asset("A1", "Customer account store", 5),
        Asset("A2", "Public application API", 4),
        Asset("A3", "Build and source repository", 4),
    ]
    threats = [
        Threat("T1", "A1", "Unauthorized disclosure", "Login and database roles",
               4, 5, "MFA, encryption and least privilege", 0.65),
        Threat("T2", "A2", "Service interruption", "Public API and dependencies",
               3, 4, "Rate limits, redundancy and recovery drills", 0.55),
        Threat("T3", "A3", "Unreviewed code modification", "Developer credentials",
               3, 5, "Protected branches and signed review workflow", 0.70),
    ]
    validate_model(assets, threats)
    results = sorted((assess(item) for item in threats),
                     key=lambda item: item["residual"], reverse=True)
    print("Illustrative residual-risk register")
    for item in results:
        print("{threat}: {level} residual={residual} (inherent={inherent})".format(**item))
        print("  Scenario:", item["scenario"])
        print("  Attack surface:", item["surface"])
        print("  Treatment:", item["control"])


if __name__ == "__main__":
    main()
