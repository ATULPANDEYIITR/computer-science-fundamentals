import java.util.ArrayList;
import java.util.HashSet;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Scanner;
import java.util.Set;
import java.util.TreeSet;
import java.util.regex.Pattern;

/**
 * Relational Database Normalization Analyzer.
 * Compatible with Java 17.
 */
public class NormalizationAnalyzer {

    private static final int MAX_ATTRIBUTES = 20;

    private static final Pattern IDENTIFIER =
            Pattern.compile("[A-Za-z_][A-Za-z0-9_]*");

    private record FunctionalDependency(
            Set<String> lhs,
            Set<String> rhs
    ) {}

    private record AnalysisResult(
            List<Set<String>> candidateKeys,
            Set<String> primeAttributes,
            List<String> violations2NF,
            List<String> violations3NF,
            List<String> violationsBCNF,
            boolean nf1,
            boolean nf2,
            boolean nf3,
            boolean bcnf
    ) {}

    private final List<String> attributes;
    private final Set<String> attributeSet;
    private final List<FunctionalDependency> dependencies;
    private final boolean atomic;

    public NormalizationAnalyzer(
            List<String> attributes,
            List<FunctionalDependency> dependencies,
            boolean atomic
    ) {
        if (attributes.isEmpty() || attributes.size() > MAX_ATTRIBUTES) {
            throw new IllegalArgumentException(
                    "Attribute count must be between 1 and 20."
            );
        }

        this.attributes = List.copyOf(attributes);
        this.attributeSet = new HashSet<>(attributes);
        this.dependencies = List.copyOf(dependencies);
        this.atomic = atomic;

        if (attributeSet.size() != attributes.size()) {
            throw new IllegalArgumentException(
                    "Duplicate attributes are not allowed."
            );
        }

        for (String attribute : attributes) {
            if (!IDENTIFIER.matcher(attribute).matches()) {
                throw new IllegalArgumentException(
                        "Invalid attribute: " + attribute
                );
            }
        }

        for (FunctionalDependency fd : dependencies) {
            if (fd.lhs().isEmpty() || fd.rhs().isEmpty()) {
                throw new IllegalArgumentException(
                        "Empty functional dependency side."
                );
            }

            if (!attributeSet.containsAll(fd.lhs()) ||
                !attributeSet.containsAll(fd.rhs())) {
                throw new IllegalArgumentException(
                        "Functional dependency contains unknown attributes."
                );
            }
        }
    }

    public Set<String> closure(Set<String> input) {
        Set<String> result = new HashSet<>(input);
        boolean changed;

        do {
            changed = false;

            for (FunctionalDependency fd : dependencies) {
                if (result.containsAll(fd.lhs())) {
                    if (result.addAll(fd.rhs())) {
                        changed = true;
                    }
                }
            }
        } while (changed);

        return result;
    }

    private void generateKeys(
            int start,
            int targetSize,
            List<String> current,
            List<Set<String>> keys
    ) {
        if (current.size() == targetSize) {
            Set<String> candidate = new HashSet<>(current);

            for (Set<String> existing : keys) {
                if (candidate.containsAll(existing)) {
                    return;
                }
            }

            if (closure(candidate).containsAll(attributeSet)) {
                keys.add(candidate);
            }

            return;
        }

        for (int i = start;
             i <= attributes.size() - (targetSize - current.size());
             i++) {

            current.add(attributes.get(i));

            generateKeys(i + 1, targetSize, current, keys);

            current.remove(current.size() - 1);
        }
    }

    public List<Set<String>> candidateKeys() {
        List<Set<String>> keys = new ArrayList<>();

        for (int size = 1; size <= attributes.size(); size++) {
            generateKeys(0, size, new ArrayList<>(), keys);
        }

        return keys;
    }

    public AnalysisResult analyze() {
        List<Set<String>> keys = candidateKeys();

        if (keys.isEmpty()) {
            throw new IllegalStateException(
                    "No candidate key identified."
            );
        }

        Set<String> prime = new HashSet<>();

        for (Set<String> key : keys) {
            prime.addAll(key);
        }

        List<String> violations2 = new ArrayList<>();
        List<String> violations3 = new ArrayList<>();
        List<String> violationsBCNF = new ArrayList<>();

        for (FunctionalDependency fd : dependencies) {
            boolean superkey = closure(fd.lhs()).containsAll(attributeSet);

            for (String attribute : fd.rhs()) {
                if (!superkey && !prime.contains(attribute)) {
                    boolean partial = false;

                    for (Set<String> key : keys) {
                        if (fd.lhs().containsAll(key)
                                && fd.lhs().size() > key.size()) {
                            partial = true;
                            break;
                        }
                    }

                    if (partial) {
                        violations2.add(
                                format(fd.lhs()) + " -> " + attribute
                        );
                    }

                    violations3.add(
                            format(fd.lhs()) + " -> " + attribute
                    );
                }

                if (!superkey) {
                    violationsBCNF.add(
                            format(fd.lhs()) + " -> " + attribute
                    );
                }
            }
        }

        boolean nf1 = atomic;
        boolean nf2 = nf1 && violations2.isEmpty();
        boolean nf3 = nf2 && violations3.isEmpty();
        boolean bcnf = nf3 && violationsBCNF.isEmpty();

        return new AnalysisResult(
                keys,
                prime,
                violations2,
                violations3,
                violationsBCNF,
                nf1,
                nf2,
                nf3,
                bcnf
        );
    }

    private static String format(Set<String> attributes) {
        return new TreeSet<>(attributes).toString();
    }

    private static void printViolations(
            String name,
            List<String> violations
    ) {
        System.out.println(name + ":");

        if (violations.isEmpty()) {
            System.out.println("  No violations detected.");
            return;
        }

        for (String violation : violations) {
            System.out.println("  " + violation);
        }
    }

    private void display() {
        AnalysisResult result = analyze();

        System.out.println("\nFUNCTIONAL DEPENDENCIES");

        for (FunctionalDependency fd : dependencies) {
            System.out.println(
                    format(fd.lhs()) + " -> " + format(fd.rhs())
            );
        }

        System.out.println("\nCANDIDATE KEYS");

        for (Set<String> key : result.candidateKeys()) {
            System.out.println(format(key));
        }

        System.out.println("\nPRIME ATTRIBUTES");
        System.out.println(format(result.primeAttributes()));

        System.out.println("\nNORMAL FORMS");

        System.out.println("1NF: " + status(result.nf1()));
        System.out.println("2NF: " + status(result.nf2()));
        System.out.println("3NF: " + status(result.nf3()));
        System.out.println("BCNF: " + status(result.bcnf()));

        System.out.println("\nVIOLATIONS");

        printViolations("2NF", result.violations2NF());
        printViolations("3NF", result.violations3NF());
        printViolations("BCNF", result.violationsBCNF());

        String highest = result.bcnf() ? "BCNF" :
                result.nf3() ? "3NF" :
                result.nf2() ? "2NF" :
                result.nf1() ? "1NF" : "None";

        System.out.println(
                "\nHighest satisfied normal form: " + highest
        );
    }

    private static String status(boolean value) {
        return value ? "SATISFIED" : "NOT SATISFIED";
    }

    private static List<String> parseAttributes(String input) {
        List<String> result = new ArrayList<>();

        for (String item : input.split(",", -1)) {
            String attribute = item.trim();

            if (attribute.isEmpty()) {
                throw new IllegalArgumentException(
                        "Empty attribute name."
                );
            }

            result.add(attribute);
        }

        return result;
    }

    private static FunctionalDependency parseDependency(
            String input,
            Set<String> known
    ) {
        String[] parts = input.split("->", -1);

        if (parts.length != 2) {
            throw new IllegalArgumentException(
                    "Use the format A,B -> C."
            );
        }

        Set<String> lhs = new LinkedHashSet<>(
                parseAttributes(parts[0])
        );

        Set<String> rhs = new LinkedHashSet<>(
                parseAttributes(parts[1])
        );

        if (!known.containsAll(lhs) || !known.containsAll(rhs)) {
            throw new IllegalArgumentException(
                    "Unknown attribute in functional dependency."
            );
        }

        return new FunctionalDependency(lhs, rhs);
    }

    public static void main(String[] args) {
        try (Scanner scanner = new Scanner(System.in)) {
            System.out.println(
                    "RELATIONAL DATABASE NORMALIZATION ANALYZER"
            );
            System.out.println(
                    "============================================"
            );

            System.out.print("Enter relation attributes: ");
            List<String> attributes = parseAttributes(scanner.nextLine());

            if (attributes.size() > MAX_ATTRIBUTES) {
                throw new IllegalArgumentException(
                        "Maximum supported attributes: 20."
                );
            }

            System.out.print(
                    "Are all attribute values atomic? (yes/no): "
            );

            String atomicInput = scanner.nextLine()
                    .trim().toLowerCase();

            if (!Set.of("yes", "no", "y", "n").contains(atomicInput)) {
                throw new IllegalArgumentException("Enter yes or no.");
            }

            boolean atomic = atomicInput.equals("yes")
                    || atomicInput.equals("y");

            System.out.print("Number of functional dependencies: ");

            int count;

            try {
                count = Integer.parseInt(scanner.nextLine().trim());
            } catch (NumberFormatException exception) {
                throw new IllegalArgumentException(
                        "Invalid dependency count."
                );
            }

            if (count < 0 || count > 1000) {
                throw new IllegalArgumentException(
                        "Dependency count must be between 0 and 1000."
                );
            }

            Set<String> known = new HashSet<>(attributes);

            List<FunctionalDependency> dependencies =
                    new ArrayList<>();

            for (int i = 0; i < count; i++) {
                System.out.print(
                        "FD " + (i + 1) + " (A,B -> C): "
                );

                dependencies.add(
                        parseDependency(scanner.nextLine(), known)
                );
            }

            NormalizationAnalyzer analyzer =
                    new NormalizationAnalyzer(
                            attributes, dependencies, atomic
                    );

            analyzer.display();

        } catch (Exception exception) {
            System.err.println("Error: " + exception.getMessage());
            System.exit(1);
        }
    }
}
