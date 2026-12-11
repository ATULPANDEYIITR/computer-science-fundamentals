import java.util.*;
import java.util.function.Function;
import java.util.stream.Collectors;

/*
 * Advanced SQL Concepts: Enterprise sales analytics.
 *
 * Domain-driven implementation of relational operations,
 * nested queries, CTE-style processing, and window analytics.
 *
 * Runtime: Java 17
 * File: AdvancedSQL.java
 */

public class AdvancedSQL {

    enum OrderStatus {
        PENDING,
        COMPLETED,
        CANCELLED
    }

    record Customer(
        int id,
        String name,
        String city,
        String segment
    ) {
        Customer {
            if (id <= 0 || name == null || name.isBlank()) {
                throw new IllegalArgumentException("Invalid customer");
            }
        }
    }

    record Product(
        int id,
        String name,
        String category,
        double price
    ) {
        Product {
            if (id <= 0 || name == null || name.isBlank()
                    || !Double.isFinite(price) || price < 0) {
                throw new IllegalArgumentException("Invalid product");
            }
        }
    }

    record Order(
        int id,
        int customerId,
        String date,
        OrderStatus status
    ) {
        Order {
            if (id <= 0 || customerId <= 0
                    || date == null || !date.matches("\\d{4}-\\d{2}-\\d{2}")
                    || status == null) {
                throw new IllegalArgumentException("Invalid order");
            }
        }
    }

    record OrderItem(
        int id,
        int orderId,
        int productId,
        int quantity,
        double unitPrice
    ) {
        OrderItem {
            if (id <= 0 || orderId <= 0 || productId <= 0
                    || quantity <= 0 || !Double.isFinite(unitPrice)
                    || unitPrice < 0) {
                throw new IllegalArgumentException("Invalid order item");
            }
        }

        double total() {
            return quantity * unitPrice;
        }
    }

    record Revenue(
        Customer customer,
        double amount
    ) {}

    record ProductRank(
        Product product,
        double revenue,
        long rowNumber,
        long rank,
        long denseRank
    ) {}

    record MonthlyWindow(
        String month,
        double revenue,
        double runningTotal,
        Double previous,
        Double next
    ) {}

    record JoinedOrder(
        int orderId,
        String customer,
        String city,
        String date
    ) {}

    static final class DataAccessException extends RuntimeException {
        DataAccessException(String message) {
            super(message);
        }
    }

    static final class SalesRepository {

        private final List<Customer> customers;
        private final List<Product> products;
        private final List<Order> orders;
        private final List<OrderItem> items;

        private final Map<Integer, Customer> customersById;
        private final Map<Integer, Product> productsById;
        private final Map<Integer, List<Order>> ordersByCustomer;
        private final Map<Integer, List<OrderItem>> itemsByOrder;

        SalesRepository() {
            customers = List.of(
                new Customer(1, "Aarav Sharma", "Delhi", "Enterprise"),
                new Customer(2, "Priya Verma", "Mumbai", "Business"),
                new Customer(3, "Rahul Singh", "Lucknow", "Retail"),
                new Customer(4, "Neha Gupta", "Bengaluru", "Business"),
                new Customer(5, "Kabir Mehta", "Pune", "Enterprise"),
                new Customer(6, "Ananya Das", "Kolkata", "Retail")
            );

            products = List.of(
                new Product(1, "Laptop", "Electronics", 75000),
                new Product(2, "Monitor", "Electronics", 18000),
                new Product(3, "Keyboard", "Accessories", 2500),
                new Product(4, "Chair", "Furniture", 12000),
                new Product(5, "Desk", "Furniture", 22000)
            );

            orders = List.of(
                new Order(101, 1, "2026-01-10", OrderStatus.COMPLETED),
                new Order(102, 1, "2026-02-12", OrderStatus.COMPLETED),
                new Order(103, 2, "2026-02-15", OrderStatus.COMPLETED),
                new Order(104, 2, "2026-03-05", OrderStatus.PENDING),
                new Order(105, 3, "2026-03-10", OrderStatus.COMPLETED),
                new Order(106, 4, "2026-03-15", OrderStatus.CANCELLED),
                new Order(107, 5, "2026-04-01", OrderStatus.COMPLETED)
            );

            items = List.of(
                new OrderItem(1, 101, 1, 2, 75000),
                new OrderItem(2, 101, 2, 2, 18000),
                new OrderItem(3, 102, 3, 5, 2500),
                new OrderItem(4, 102, 4, 1, 12000),
                new OrderItem(5, 103, 1, 1, 75000),
                new OrderItem(6, 103, 5, 2, 22000),
                new OrderItem(7, 104, 2, 3, 18000),
                new OrderItem(8, 105, 3, 2, 2500),
                new OrderItem(9, 107, 1, 1, 75000),
                new OrderItem(10, 107, 5, 1, 22000)
            );

            validateRelationships();

            customersById = customers.stream().collect(
                Collectors.toUnmodifiableMap(
                    Customer::id,
                    Function.identity()
                )
            );

            productsById = products.stream().collect(
                Collectors.toUnmodifiableMap(
                    Product::id,
                    Function.identity()
                )
            );

            ordersByCustomer = orders.stream().collect(
                Collectors.groupingBy(Order::customerId)
            );

            itemsByOrder = items.stream().collect(
                Collectors.groupingBy(OrderItem::orderId)
            );
        }

        private static <T> void requireUnique(
            List<T> values,
            Function<T, Integer> key,
            String description
        ) {
            Set<Integer> ids = new HashSet<>();

            for (T value : values) {
                if (!ids.add(key.apply(value))) {
                    throw new DataAccessException(
                        "Duplicate " + description
                    );
                }
            }
        }

        private void validateRelationships() {
            requireUnique(customers, Customer::id, "customer");
            requireUnique(products, Product::id, "product");
            requireUnique(orders, Order::id, "order");
            requireUnique(items, OrderItem::id, "order item");

            Set<Integer> customerIds = customers.stream()
                .map(Customer::id)
                .collect(Collectors.toSet());

            Set<Integer> productIds = products.stream()
                .map(Product::id)
                .collect(Collectors.toSet());

            Set<Integer> orderIds = orders.stream()
                .map(Order::id)
                .collect(Collectors.toSet());

            for (Order order : orders) {
                if (!customerIds.contains(order.customerId())) {
                    throw new DataAccessException(
                        "Invalid customer reference"
                    );
                }
            }

            for (OrderItem item : items) {
                if (!orderIds.contains(item.orderId())
                        || !productIds.contains(item.productId())) {
                    throw new DataAccessException(
                        "Invalid order item reference"
                    );
                }
            }
        }

        List<Customer> customers() {
            return customers;
        }

        List<Order> orders() {
            return orders;
        }

        List<OrderItem> items() {
            return items;
        }

        Map<Integer, List<Order>> ordersByCustomer() {
            return ordersByCustomer;
        }

        Map<Integer, List<OrderItem>> itemsByOrder() {
            return itemsByOrder;
        }

        Customer customer(int id) {
            Customer result = customersById.get(id);

            if (result == null) {
                throw new DataAccessException("Customer not found");
            }

            return result;
        }

        Product product(int id) {
            Product result = productsById.get(id);

            if (result == null) {
                throw new DataAccessException("Product not found");
            }

            return result;
        }

        double orderRevenue(int orderId) {
            return itemsByOrder.getOrDefault(orderId, List.of())
                .stream()
                .mapToDouble(OrderItem::total)
                .sum();
        }
    }

    static final class AnalyticsService {

        private final SalesRepository repository;

        AnalyticsService(SalesRepository repository) {
            this.repository = repository;
        }

        private List<Order> completedOrders() {
            return repository.orders().stream()
                .filter(o -> o.status() == OrderStatus.COMPLETED)
                .toList();
        }

        // INNER JOIN: only matching records are retained.
        List<JoinedOrder> innerJoin() {
            return completedOrders().stream()
                .map(order -> {
                    Customer customer =
                        repository.customer(order.customerId());

                    return new JoinedOrder(
                        order.id(),
                        customer.name(),
                        customer.city(),
                        order.date()
                    );
                })
                .toList();
        }

        // LEFT JOIN: customers without orders remain in the result.
        Map<String, Long> leftJoin() {
            return repository.customers().stream()
                .collect(Collectors.toMap(
                    Customer::name,
                    customer -> (long) repository.ordersByCustomer()
                        .getOrDefault(customer.id(), List.of()).size(),
                    (first, second) -> first,
                    LinkedHashMap::new
                ));
        }

        // Multi-table join through precomputed foreign-key indexes.
        List<String> multiTableJoin() {
            return completedOrders().stream()
                .flatMap(order -> repository.itemsByOrder()
                    .getOrDefault(order.id(), List.of())
                    .stream()
                    .map(item -> {
                        Customer customer =
                            repository.customer(order.customerId());

                        Product product =
                            repository.product(item.productId());

                        return customer.name() + " | "
                            + product.name() + " | "
                            + item.quantity() + " | "
                            + item.total();
                    })
                )
                .toList();
        }

        // Non-correlated scalar subquery equivalent.
        List<Product> aboveAverageProducts() {
            double average = repository.productsByIdValues()
                .stream()
                .mapToDouble(Product::price)
                .average()
                .orElse(0);

            return repository.productsByIdValues().stream()
                .filter(product -> product.price() > average)
                .toList();
        }

        // EXISTS: the customer is returned if at least one completed order exists.
        List<Customer> customersWithOrders() {
            return repository.customers().stream()
                .filter(customer ->
                    repository.ordersByCustomer()
                        .getOrDefault(customer.id(), List.of())
                        .stream()
                        .anyMatch(order ->
                            order.status() == OrderStatus.COMPLETED
                        )
                )
                .toList();
        }

        // CTE-style staged aggregation.
        List<Revenue> customerRevenue() {
            Map<Integer, Double> revenue = new HashMap<>();

            for (Order order : completedOrders()) {
                revenue.merge(
                    order.customerId(),
                    repository.orderRevenue(order.id()),
                    Double::sum
                );
            }

            return repository.customers().stream()
                .map(customer -> new Revenue(
                    customer,
                    revenue.getOrDefault(customer.id(), 0.0)
                ))
                .sorted(
                    Comparator.comparingDouble(Revenue::amount).reversed()
                )
                .toList();
        }

        // Window ranking: ROW_NUMBER, RANK, and DENSE_RANK.
        List<ProductRank> productRanking() {
            Map<Integer, Double> totals = new HashMap<>();

            for (Order order : completedOrders()) {
                for (OrderItem item : repository.itemsByOrder()
                        .getOrDefault(order.id(), List.of())) {
                    totals.merge(
                        item.productId(),
                        item.total(),
                        Double::sum
                    );
                }
            }

            List<Map.Entry<Integer, Double>> sorted =
                new ArrayList<>(totals.entrySet());

            sorted.sort(
                Comparator.<Map.Entry<Integer, Double>>
                    comparingDouble(Map.Entry::getValue)
                    .reversed()
                    .thenComparing(Map.Entry::getKey)
            );

            List<ProductRank> result = new ArrayList<>();

            double previous = Double.NaN;
            long rank = 0;
            long denseRank = 0;

            for (int i = 0; i < sorted.size(); i++) {
                var entry = sorted.get(i);

                if (Double.compare(entry.getValue(), previous) != 0) {
                    rank = i + 1L;
                    denseRank++;
                }

                previous = entry.getValue();

                result.add(new ProductRank(
                    repository.product(entry.getKey()),
                    entry.getValue(),
                    i + 1L,
                    rank,
                    denseRank
                ));
            }

            return List.copyOf(result);
        }

        // SUM OVER, LAG, and LEAD.
        List<MonthlyWindow> monthlyWindow() {
            Map<String, Double> totals = new TreeMap<>();

            for (Order order : completedOrders()) {
                String month = order.date().substring(0, 7);

                totals.merge(
                    month,
                    repository.orderRevenue(order.id()),
                    Double::sum
                );
            }

            List<Map.Entry<String, Double>> rows =
                new ArrayList<>(totals.entrySet());

            List<MonthlyWindow> result = new ArrayList<>();
            double running = 0;

            for (int i = 0; i < rows.size(); i++) {
                var row = rows.get(i);
                running += row.getValue();

                Double previous = i == 0
                    ? null : rows.get(i - 1).getValue();

                Double next = i + 1 == rows.size()
                    ? null : rows.get(i + 1).getValue();

                result.add(new MonthlyWindow(
                    row.getKey(),
                    row.getValue(),
                    running,
                    previous,
                    next
                ));
            }

            return List.copyOf(result);
        }

        // HAVING equivalent: filtering after aggregation.
        List<Revenue> having(double minimum) {
            if (!Double.isFinite(minimum) || minimum < 0) {
                throw new IllegalArgumentException(
                    "Minimum revenue must be non-negative"
                );
            }

            return customerRevenue().stream()
                .filter(row -> row.amount() > minimum)
                .toList();
        }
    }

    public static void main(String[] args) {
        try {
            SalesRepository repository = new SalesRepository();
            AnalyticsService analytics = new AnalyticsService(repository);

            System.out.println("\nINNER JOIN");
            analytics.innerJoin().forEach(System.out::println);

            System.out.println("\nLEFT JOIN");
            analytics.leftJoin().forEach(
                (customer, count) ->
                    System.out.println(customer + ": " + count)
            );

            System.out.println("\nMULTI-TABLE JOIN");
            analytics.multiTableJoin().forEach(System.out::println);

            System.out.println("\nABOVE-AVERAGE SUBQUERY");
            analytics.aboveAverageProducts().forEach(System.out::println);

            System.out.println("\nCORRELATED EXISTS");
            analytics.customersWithOrders().forEach(System.out::println);

            System.out.println("\nCTE-STYLE REVENUE");
            analytics.customerRevenue().forEach(System.out::println);

            System.out.println("\nPRODUCT WINDOW RANKING");
            analytics.productRanking().forEach(System.out::println);

            System.out.println("\nMONTHLY WINDOW ANALYSIS");
            analytics.monthlyWindow().forEach(System.out::println);

            System.out.println("\nHAVING");
            analytics.having(50000).forEach(System.out::println);

            if (analytics.leftJoin().size() != repository.customers().size()) {
                throw new DataAccessException("LEFT JOIN test failed");
            }

            List<MonthlyWindow> monthly = analytics.monthlyWindow();

            for (int i = 1; i < monthly.size(); i++) {
                if (monthly.get(i).runningTotal()
                        < monthly.get(i - 1).runningTotal()) {
                    throw new DataAccessException(
                        "Running total invariant failed"
                    );
                }
            }

            System.out.println("\nAll Java 17 tests passed.");

        } catch (RuntimeException error) {
            System.err.println("Application failure: " + error.getMessage());
            System.exit(1);
        }
    }
}
