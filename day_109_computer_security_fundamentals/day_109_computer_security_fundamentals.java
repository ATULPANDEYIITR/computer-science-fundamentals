import java.util.*;

/* Day 109: threat modeling and an illustrative security risk register. */
class Day109ComputerSecurityFundamentals {
    record Asset(String id, String name, int criticality) {}
    record Threat(String id, String assetId, String scenario, String surface,
                  int likelihood, int impact, String control, double effectiveness) {}
    record Assessment(String id, String scenario, String surface, String control,
                      double inherent, double residual, String level) {}

    static void validate(List<Asset> assets, List<Threat> threats) {
        Set<String> assetIds = new HashSet<>();
        for (Asset asset : assets) {
            if (asset.id() == null || asset.id().isBlank() ||
                    asset.name() == null || asset.name().isBlank() ||
                    asset.criticality() < 1 || asset.criticality() > 5 ||
                    !assetIds.add(asset.id())) {
                throw new IllegalArgumentException("Invalid or duplicate asset");
            }
        }
        Set<String> threatIds = new HashSet<>();
        for (Threat threat : threats) {
            if (!threatIds.add(threat.id()) || !assetIds.contains(threat.assetId()))
                throw new IllegalArgumentException("Invalid threat or asset reference");
            if (threat.likelihood() < 1 || threat.likelihood() > 5 ||
                    threat.impact() < 1 || threat.impact() > 5 ||
                    !Double.isFinite(threat.effectiveness()) ||
                    threat.effectiveness() < 0 || threat.effectiveness() > 1) {
                throw new IllegalArgumentException("Risk input outside allowed range");
            }
        }
    }

    static Assessment assess(Threat threat) {
        double inherent = threat.likelihood() * threat.impact();
        double residual = inherent * (1.0 - threat.effectiveness());
        String level = residual >= 15 ? "HIGH" : residual >= 6 ? "MEDIUM" : "LOW";
        return new Assessment(threat.id(), threat.scenario(), threat.surface(),
                threat.control(), inherent, residual, level);
    }

    public static void main(String[] args) {
        List<Asset> assets = List.of(
                new Asset("A1", "Customer account store", 5),
                new Asset("A2", "Public application API", 4),
                new Asset("A3", "Build and source repository", 4)
        );
        List<Threat> threats = List.of(
                new Threat("T1", "A1", "Unauthorized disclosure",
                        "Login and database roles", 4, 5,
                        "MFA, encryption and least privilege", 0.65),
                new Threat("T2", "A2", "Service interruption",
                        "Public API and dependencies", 3, 4,
                        "Rate limits, redundancy and recovery drills", 0.55),
                new Threat("T3", "A3", "Unreviewed code modification",
                        "Developer credentials", 3, 5,
                        "Protected branches and review workflow", 0.70)
        );
        validate(assets, threats);
        List<Assessment> results = threats.stream().map(Day109ComputerSecurityFundamentals::assess)
                .sorted(Comparator.comparingDouble(Assessment::residual).reversed())
                .toList();
        System.out.println("Illustrative residual-risk register");
        for (Assessment item : results) {
            System.out.printf("%s: %s residual=%.2f (inherent=%.2f)%n",
                    item.id(), item.level(), item.residual(), item.inherent());
            System.out.println("  Scenario: " + item.scenario());
            System.out.println("  Attack surface: " + item.surface());
            System.out.println("  Treatment: " + item.control());
        }
    }
}
