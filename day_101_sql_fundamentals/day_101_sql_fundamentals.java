import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.util.function.Function;
import java.util.function.Predicate;
import java.util.stream.Collectors;

/*
 * SQL FUNDAMENTALS
 *
 * Enterprise-oriented relational data management model.
 *
 * Java: 17
 * Dependencies: Java standard library only.
 *
 * Demonstrates:
 * DDL, DML, SELECT, WHERE, ORDER BY, LIMIT,
 * DISTINCT, GROUP BY, HAVING, JOIN,
 * aggregation, constraints and transaction rollback.
 */

public class SQLFundamentals {

    enum OrderStatus {
        PENDING,
        COMPLETED,
        CANCELLED
    }

    record Customer(
        int id,
        String name,
        String email,
        String city
    ) {
        Customer {
            if (id <= 0) throw new IllegalArgumentException("Invalid customer ID.");
            name = required(name, "Customer name");
            email = required(email, "Customer email");
            city = required(city, "Customer city");
        }
    }

    record Product(
        int id,
        String name,
        String category,
        double price,
        int stock
    ) {
        Product {
            if (id <= 0) throw new IllegalArgumentException("Invalid product ID.");
            name = required(name, "Product name");
            category = required(category, "Category");

            if (!Double.isFinite(price) || price < 0) {
                throw new IllegalArgumentException("Invalid product price.");
            }

            if (stock < 0) {
                throw new IllegalArgumentException("Stock cannot be negative.");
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
            if (id <= 0 || customerId <= 0) {
                throw new IllegalArgumentException("Invalid order identifier.");
            }

            date = required(date, "Order date");
            Objects.requireNonNull(status, "Order status is required.");
        }
    }

    record OrderItem(
        int orderId,
        int productId,
        int quantity,
        double unitPrice
    ) {
        OrderItem {
            if (orderId <= 0 || productId <= 0 || quantity <= 0) {
                throw new IllegalArgumentException("Invalid order item.");
            }

            if (!Double.isFinite(unitPrice) || unitPrice < 0) {
                throw new IllegalArgumentException("Invalid unit price.");
            }
        }
    }

    record CategoryReport(
        String category,
        long productCount,
        double averagePrice,
        long totalStock
    ) {}

    record OrderReport(
        int orderId,
        String customerName,
        String orderDate,
        OrderStatus status
    ) {}

    record RevenueReport(
        String customerName,
        double revenue
    ) {}

    static final class DatabaseException extends RuntimeException {
        DatabaseException(String message) {
            super(message);
        }
    }

    static String required(String value, String field) {
        if (value == null || value.isBlank()) {
            throw new IllegalArgumentException(field + " cannot be empty.");
        }

        return value.strip();
    }

    interface Repository<T> {
        void insert(T entity);
        List<T> selectAll();
        int count();
    }

    static final class InMemoryTable<T> implements Repository<T> {

        private final List<T> records = new ArrayList<>();

        @Override
        public void insert(T entity) {
            records.add(Objects.requireNonNull(entity));
        }

        @Override
        public List<T> selectAll() {
            return List.copyOf(records);
        }

        @Override
        public int count() {
            return records.size();
        }

        void replaceAll(List<T> replacement) {
            records.clear();
            records.addAll(replacement);
        }

        List<T> snapshot() {
            return new ArrayList<>(records);
        }
    }

    static final class RepositoryService {

        private final InMemoryTable<Customer> customers =
            new InMemoryTable<>();

        private final InMemoryTable<Product> products =
            new InMemoryTable<>();

        private final InMemoryTable<Order> orders =
            new InMemoryTable<>();

        private final InMemoryTable<OrderItem> orderItems =
            new InMemoryTable<>();

        private int customerSequence = 1;
        private int productSequence = 1;
        private int orderSequence = 1;

        // DDL: Logical table initialization.
        void createSchema() {
            customers.replaceAll(List.of());
            products.replaceAll(List.of());
            orders.replaceAll(List.of());
            orderItems.replaceAll(List.of());

            customerSequence = 1;
            productSequence = 1;
            orderSequence = 1;
        }

        // DML: INSERT with unique and not-null constraints.
        Customer addCustomer(String name, String email, String city) {
            boolean duplicate = customers.selectAll()
                .stream()
                .anyMatch(customer -> customer.email().equalsIgnoreCase(email));

            if (duplicate) {
                throw new DatabaseException("Customer email already exists.");
            }

            Customer customer = new Customer(
                customerSequence++, name, email, city
            );

            customers.insert(customer);
            return customer;
        }

        Product addProduct(
            String name,
            String category,
            double price,
            int stock
        ) {
            boolean duplicate = products.selectAll()
                .stream()
                .anyMatch(product -> product.name().equalsIgnoreCase(name));

            if (duplicate) {
                throw new DatabaseException("Product already exists.");
            }

            Product product = new Product(
                productSequence++, name, category, price, stock
            );

            products.insert(product);
            return product;
        }

        Order addOrder(
            int customerId,
            String date,
            OrderStatus status
        ) {
            if (customers.selectAll().stream()
                .noneMatch(customer -> customer.id() == customerId)) {
                throw new DatabaseException("Customer foreign key violation.");
            }

            Order order = new Order(
                orderSequence++, customerId, date, status
            );

            orders.insert(order);
            return order;
        }

        void addOrderItem(
            int orderId,
            int productId,
            int quantity,
            double unitPrice
        ) {
            boolean validOrder = orders.selectAll().stream()
                .anyMatch(order -> order.id() == orderId);

            boolean validProduct = products.selectAll().stream()
                .anyMatch(product -> product.id() == productId);

            if (!validOrder || !validProduct) {
                throw new DatabaseException("Foreign key violation.");
            }

            boolean duplicate = orderItems.selectAll().stream()
                .anyMatch(item ->
                    item.orderId() == orderId &&
                    item.productId() == productId
                );

            if (duplicate) {
                throw new DatabaseException("Duplicate order item.");
            }

            orderItems.insert(
                new OrderItem(orderId, productId, quantity, unitPrice)
            );
        }

        // SELECT.
        List<Product> selectAllProducts() {
            return products.selectAll();
        }

        // WHERE.
        List<Product> filterProducts(Predicate<Product> predicate) {
            return products.selectAll()
                .stream()
                .filter(predicate)
                .toList();
        }

        // ORDER BY and LIMIT.
        List<Product> topProducts(int limit) {
            if (limit < 0) {
                throw new IllegalArgumentException("LIMIT cannot be negative.");
            }

            return products.selectAll()
                .stream()
                .sorted(
                    Comparator.comparingDouble(Product::price)
                        .reversed()
                        .thenComparing(Product::name)
                )
                .limit(limit)
                .toList();
        }

        // DISTINCT.
        Set<String> distinctCities() {
            return customers.selectAll()
                .stream()
                .map(Customer::city)
                .collect(Collectors.toCollection(HashSet::new));
        }

        // Aggregate functions.
        Map<String, Double> productAggregates() {
            List<Product> data = products.selectAll();

            if (data.isEmpty()) {
                return Map.of(
                    "count", 0.0,
                    "sum", 0.0,
                    "average", 0.0,
                    "minimum", 0.0,
                    "maximum", 0.0
                );
            }

            double sum = data.stream()
                .mapToDouble(Product::price)
                .sum();

            double average = data.stream()
                .mapToDouble(Product::price)
                .average()
                .orElse(0);

            double minimum = data.stream()
                .mapToDouble(Product::price)
                .min()
                .orElse(0);

            double maximum = data.stream()
                .mapToDouble(Product::price)
                .max()
                .orElse(0);

            Map<String, Double> result = new LinkedHashMap<>();

            result.put("count", (double) data.size());
            result.put("sum", sum);
            result.put("average", average);
            result.put("minimum", minimum);
            result.put("maximum", maximum);

            return Map.copyOf(result);
        }

        // GROUP BY category.
        List<CategoryReport> groupByCategory() {
            Map<String, List<Product>> groups =
                products.selectAll().stream()
                    .collect(Collectors.groupingBy(
                        Product::category,
                        LinkedHashMap::new,
                        Collectors.toList()
                    ));

            return groups.entrySet().stream()
                .map(entry -> {
                    List<Product> group = entry.getValue();

                    double average = group.stream()
                        .mapToDouble(Product::price)
                        .average()
                        .orElse(0);

                    long stock = group.stream()
                        .mapToLong(Product::stock)
                        .sum();

                    return new CategoryReport(
                        entry.getKey(),
                        group.size(),
                        average,
                        stock
                    );
                })
                .toList();
        }

        // HAVING.
        List<CategoryReport> havingAveragePrice(double threshold) {
            return groupByCategory().stream()
                .filter(report -> report.averagePrice() > threshold)
                .sorted(
                    Comparator.comparingDouble(
                        CategoryReport::averagePrice
                    ).reversed()
                )
                .toList();
        }

        // INNER JOIN.
        List<OrderReport> innerJoinOrders() {
            Map<Integer, Customer> customerIndex =
                customers.selectAll().stream()
                    .collect(Collectors.toMap(
                        Customer::id,
                        Function.identity()
                    ));

            return orders.selectAll().stream()
                .filter(order -> customerIndex.containsKey(order.customerId()))
                .map(order -> new OrderReport(
                    order.id(),
                    customerIndex.get(order.customerId()).name(),
                    order.date(),
                    order.status()
                ))
                .toList();
        }

        // LEFT JOIN.
        Map<String, Long> leftJoinCustomerOrderCounts() {
            Map<String, Long> result = new LinkedHashMap<>();

            for (Customer customer : customers.selectAll()) {
                long count = orders.selectAll().stream()
                    .filter(order ->
                        order.customerId() == customer.id()
                    )
                    .count();

                result.put(customer.name(), count);
            }

            return Map.copyOf(result);
        }

        // Revenue calculation from completed orders.
        List<RevenueReport> customerRevenue() {
            Map<Integer, Double> revenue = new HashMap<>();

            Set<Integer> completedOrders = orders.selectAll().stream()
                .filter(order -> order.status() == OrderStatus.COMPLETED)
                .map(Order::id)
                .collect(Collectors.toSet());

            for (OrderItem item : orderItems.selectAll()) {
                if (completedOrders.contains(item.orderId())) {
                    revenue.merge(
                        item.orderId(),
                        item.quantity() * item.unitPrice(),
                        Double::sum
                    );
                }
            }

            Map<Integer, Integer> orderCustomers = orders.selectAll().stream()
                .collect(Collectors.toMap(
                    Order::id,
                    Order::customerId
                ));

            Map<Integer, Double> customerTotals = new HashMap<>();

            for (Map.Entry<Integer, Double> entry : revenue.entrySet()) {
                int customerId = orderCustomers.get(entry.getKey());

                customerTotals.merge(
                    customerId,
                    entry.getValue(),
                    Double::sum
                );
            }

            return customers.selectAll().stream()
                .map(customer -> new RevenueReport(
                    customer.name(),
                    customerTotals.getOrDefault(customer.id(), 0.0)
                ))
                .sorted(
                    Comparator.comparingDouble(
                        RevenueReport::revenue
                    ).reversed()
                )
                .toList();
        }

        // DML: UPDATE.
        void updateProductPrice(int id, double newPrice) {
            if (!Double.isFinite(newPrice) || newPrice < 0) {
                throw new DatabaseException("Invalid product price.");
            }

            List<Product> updated = products.selectAll().stream()
                .map(product ->
                    product.id() == id
                        ? new Product(
                            product.id(),
                            product.name(),
                            product.category(),
                            newPrice,
                            product.stock()
                        )
                        : product
                )
                .toList();

            if (updated.stream().noneMatch(product -> product.id() == id)) {
                throw new DatabaseException("Product not found.");
            }

            products.replaceAll(updated);
        }

        // DML: DELETE with referential integrity.
        void deleteProduct(int id) {
            boolean referenced = orderItems.selectAll().stream()
                .anyMatch(item -> item.productId() == id);

            if (referenced) {
                throw new DatabaseException(
                    "Product is referenced by an order."
                );
            }

            List<Product> remaining = products.selectAll().stream()
                .filter(product -> product.id() != id)
                .toList();

            products.replaceAll(remaining);
        }

        // Simulated transaction with complete rollback.
        void executeTransaction() {
            List<Product> snapshot = products.snapshot();

            try {
                updateProductPrice(1, 60000);

                throw new DatabaseException(
                    "Simulated transaction failure."
                );

            } catch (RuntimeException exception) {
                products.replaceAll(snapshot);
                throw exception;
            }
        }

        int productCount() {
            return products.count();
        }
    }

    static void print(String title, Object data) {
        System.out.println("\n" + "=".repeat(65));
        System.out.println(title);
        System.out.println("=".repeat(65));
        System.out.println(data);
    }

    static void insertSampleData(RepositoryService service) {
        service.addCustomer(
            "Atul Pandey", "atul@example.com", "Lucknow"
        );

        service.addCustomer(
            "Priya Sharma", "priya@example.com", "Delhi"
        );

        service.addCustomer(
            "Rahul Verma", "rahul@example.com", "Mumbai"
        );

        service.addCustomer(
            "Neha Singh", "neha@example.com", "Lucknow"
        );

        service.addProduct("Laptop", "Electronics", 65000, 12);
        service.addProduct("Keyboard", "Electronics", 1500, 50);
        service.addProduct("Monitor", "Electronics", 12000, 20);
        service.addProduct("Office Chair", "Furniture", 8500, 15);
        service.addProduct("Notebook", "Stationery", 100, 200);

        service.addOrder(1, "2026-12-01", OrderStatus.COMPLETED);
        service.addOrder(2, "2026-12-02", OrderStatus.PENDING);
        service.addOrder(3, "2026-12-03", OrderStatus.COMPLETED);

        service.addOrderItem(1, 1, 1, 65000);
        service.addOrderItem(1, 2, 2, 1500);
        service.addOrderItem(2, 3, 1, 12000);
        service.addOrderItem(3, 4, 2, 8500);
    }

    public static void main(String[] args) {
        try {
            RepositoryService database = new RepositoryService();

            // DDL.
            database.createSchema();

            // DML.
            insertSampleData(database);

            print("1. SELECT ALL", database.selectAllProducts());

            print(
                "2. WHERE",
                database.filterProducts(
                    product -> product.category().equals("Electronics")
                )
            );

            print(
                "3. WHERE WITH AND",
                database.filterProducts(
                    product ->
                        product.category().equals("Electronics") &&
                        product.price() > 1000
                )
            );

            print(
                "4. BETWEEN",
                database.filterProducts(
                    product ->
                        product.price() >= 1000 &&
                        product.price() <= 15000
                )
            );

            print("5. ORDER BY AND LIMIT", database.topProducts(3));

            print("6. DISTINCT", database.distinctCities());

            print("7. AGGREGATES", database.productAggregates());

            print("8. GROUP BY", database.groupByCategory());

            print(
                "9. HAVING",
                database.havingAveragePrice(5000)
            );

            print("10. INNER JOIN", database.innerJoinOrders());

            print(
                "11. LEFT JOIN",
                database.leftJoinCustomerOrderCounts()
            );

            print("12. CUSTOMER REVENUE", database.customerRevenue());

            // UPDATE.
            database.updateProductPrice(2, 1600);

            // DELETE.
            database.addProduct(
                "Temporary Product", "Testing", 50, 10
            );

            database.deleteProduct(6);

            print("13. DML RESULTS", database.selectAllProducts());

            // Transaction rollback.
            double originalPrice = database.selectAllProducts().get(0).price();

            try {
                database.executeTransaction();
            } catch (DatabaseException exception) {
                System.out.println(
                    "\nTransaction rolled back: " + exception.getMessage()
                );
            }

            if (database.selectAllProducts().get(0).price() != originalPrice) {
                throw new AssertionError("Transaction rollback failed.");
            }

            // Constraint tests.
            try {
                database.addProduct(
                    "Invalid Product", "Testing", -100, 5
                );

                throw new AssertionError("Negative price was accepted.");

            } catch (IllegalArgumentException exception) {
                System.out.println(
                    "Constraint enforced: " + exception.getMessage()
                );
            }

            try {
                database.addCustomer(
                    "Duplicate", "atul@example.com", "Delhi"
                );

                throw new AssertionError("Duplicate email was accepted.");

            } catch (DatabaseException exception) {
                System.out.println(
                    "Unique constraint enforced: " + exception.getMessage()
                );
            }

            print(
                "14. DATABASE COUNTS",
                Map.of(
                    "customers", 4,
                    "products", database.productCount()
                )
            );

            System.out.println(
                "\nSQL FUNDAMENTALS EXECUTION COMPLETED."
            );

        } catch (RuntimeException exception) {
            System.err.println(
                "Execution failed: " + exception.getMessage()
            );

            exception.printStackTrace(System.err);
            System.exit(1);
        }
    }
}
