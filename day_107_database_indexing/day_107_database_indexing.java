import java.util.*;
import java.util.concurrent.ThreadLocalRandom;

public class DatabaseIndex {

    static final class Record {
        final int id;
        final String category;
        final double price;

        Record(int id, String category, double price) {
            this.id = id;
            this.category = category;
            this.price = price;
        }

        @Override
        public String toString() {
            return "Record{id=" + id +
                    ", category='" + category +
                    "', price=" + price + "}";
        }
    }

    private final Map<Integer, Record> records = new HashMap<>();

    // Ordered index.
    private final NavigableMap<Integer, Integer> btree =
            new TreeMap<>();

    // Hash-based index.
    private final Map<String, List<Integer>> hashIndex =
            new HashMap<>();

    // Ordered secondary index.
    private final NavigableMap<Double, List<Integer>> priceIndex =
            new TreeMap<>();

    // Clustered record storage.
    private final List<Record> clustered = new ArrayList<>();

    private boolean indexesBuilt = false;

    public void insert(Record record) {
        Objects.requireNonNull(record, "Record cannot be null");

        if (record.id <= 0) {
            throw new IllegalArgumentException(
                    "ID must be positive"
            );
        }

        if (record.category == null ||
                record.category.isBlank() ||
                record.category.length() > 100) {
            throw new IllegalArgumentException(
                    "Invalid category"
            );
        }

        if (!Double.isFinite(record.price) || record.price < 0) {
            throw new IllegalArgumentException(
                    "Invalid price"
            );
        }

        if (records.containsKey(record.id)) {
            throw new IllegalArgumentException(
                    "Duplicate record ID"
            );
        }

        records.put(record.id, record);
        btree.put(record.id, record.id);

        hashIndex.computeIfAbsent(
                record.category,
                key -> new ArrayList<>()
        ).add(record.id);

        priceIndex.computeIfAbsent(
                record.price,
                key -> new ArrayList<>()
        ).add(record.id);

        clustered.add(record);

        indexesBuilt = false;
    }

    public void buildIndexes() {
        clustered.sort(
                Comparator.comparingInt(record -> record.id)
        );

        indexesBuilt = true;
    }

    private void ensureIndexes() {
        if (!indexesBuilt) {
            throw new IllegalStateException(
                    "Build indexes before querying"
            );
        }
    }

    public Optional<Record> btreeSearch(int id) {
        ensureIndexes();

        Integer recordId = btree.get(id);

        if (recordId == null) {
            return Optional.empty();
        }

        return Optional.ofNullable(records.get(recordId));
    }

    public List<Record> hashSearch(String category) {
        ensureIndexes();

        Objects.requireNonNull(category, "Category cannot be null");

        List<Integer> ids = hashIndex.get(category);

        if (ids == null) {
            return List.of();
        }

        List<Record> result = new ArrayList<>(ids.size());

        for (int id : ids) {
            result.add(records.get(id));
        }

        return result;
    }

    public List<Record> rangeSearch(
            double minimum,
            double maximum
    ) {
        ensureIndexes();

        if (!Double.isFinite(minimum) ||
                !Double.isFinite(maximum) ||
                minimum > maximum) {
            throw new IllegalArgumentException(
                    "Invalid price range"
            );
        }

        List<Record> result = new ArrayList<>();

        NavigableMap<Double, List<Integer>> range =
                priceIndex.subMap(minimum, true, maximum, true);

        for (List<Integer> ids : range.values()) {
            for (int id : ids) {
                result.add(records.get(id));
            }
        }

        return result;
    }

    public List<Record> clusteredScan(
            int minimumId,
            int maximumId
    ) {
        ensureIndexes();

        if (minimumId > maximumId) {
            throw new IllegalArgumentException(
                    "Invalid ID range"
            );
        }

        int start = lowerBound(minimumId);
        int end = upperBound(maximumId);

        return new ArrayList<>(clustered.subList(start, end));
    }

    private int lowerBound(int target) {
        int left = 0;
        int right = clustered.size();

        while (left < right) {
            int middle = left + (right - left) / 2;

            if (clustered.get(middle).id < target) {
                left = middle + 1;
            } else {
                right = middle;
            }
        }

        return left;
    }

    private int upperBound(int target) {
        int left = 0;
        int right = clustered.size();

        while (left < right) {
            int middle = left + (right - left) / 2;

            if (clustered.get(middle).id <= target) {
                left = middle + 1;
            } else {
                right = middle;
            }
        }

        return left;
    }

    public String optimizeQuery(String queryType) {
        Map<String, String> plans = Map.of(
                "primary_key", "B-Tree Index Scan",
                "category", "Hash Index Scan",
                "price_range", "B-Tree Range Index Scan",
                "clustered_range", "Clustered Index Scan"
        );

        String plan = plans.get(queryType);

        if (plan == null) {
            throw new IllegalArgumentException(
                    "Unsupported query type"
            );
        }

        return plan;
    }

    public int size() {
        return records.size();
    }

    private static void benchmark(
            String label,
            java.util.function.Supplier<List<Record>> operation
    ) {
        long start = System.nanoTime();

        List<Record> result = operation();

        long elapsed = System.nanoTime() - start;

        System.out.printf(
                "%s: %d records, %.4f ms%n",
                label,
                result.size(),
                elapsed / 1_000_000.0
        );
    }

    public static void main(String[] args) {
        try {
            DatabaseIndex database = new DatabaseIndex();

            Random random = new Random(42);

            String[] categories = {
                    "Electronics",
                    "Books",
                    "Clothing",
                    "Furniture"
            };

            for (int id = 1; id <= 10000; id++) {
                String category = categories[
                        random.nextInt(categories.length)
                ];

                double price = Math.round(
                        (10 + random.nextDouble() * 4990) * 100
                ) / 100.0;

                database.insert(
                        new Record(id, category, price)
                );
            }

            database.buildIndexes();

            System.out.println(
                    "DATABASE INDEXING DEMONSTRATION"
            );

            System.out.println(
                    "Total records: " + database.size()
            );

            System.out.println("\n1. B-Tree Search");

            System.out.println(
                    database.btreeSearch(500).orElse(null)
            );

            System.out.println("\n2. Hash Index Search");

            System.out.println(
                    "Matches: " +
                    database.hashSearch("Books").size()
            );

            System.out.println("\n3. Price Range Search");

            System.out.println(
                    "Matches: " +
                    database.rangeSearch(100, 500).size()
            );

            System.out.println("\n4. Clustered Range Scan");

            System.out.println(
                    "Matches: " +
                    database.clusteredScan(100, 200).size()
            );

            System.out.println("\n5. Query Optimization");

            for (String type : List.of(
                    "primary_key",
                    "category",
                    "price_range",
                    "clustered_range"
            )) {
                System.out.println(
                        type + " -> " +
                        database.optimizeQuery(type)
                );
            }

            System.out.println("\n6. Performance Benchmark");

            benchmark("B-Tree equality", () ->
                    database.btreeSearch(500)
                            .map(List::of)
                            .orElseGet(List::of)
            );

            benchmark("Hash equality", () ->
                    database.hashSearch("Books")
            );

            benchmark("B-Tree range", () ->
                    database.rangeSearch(100, 500)
            );

            benchmark("Clustered scan", () ->
                    database.clusteredScan(100, 200)
            );

        } catch (RuntimeException error) {
            System.err.println(
                    "Execution error: " + error.getMessage()
            );

            System.exit(1);
        }
    }
}
