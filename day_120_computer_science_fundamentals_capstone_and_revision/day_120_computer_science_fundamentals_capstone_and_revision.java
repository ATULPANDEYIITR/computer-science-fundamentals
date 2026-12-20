import java.util.*;
import java.util.concurrent.locks.ReentrantLock;

/* Day 120: integrated inventory/order service with RBAC and idempotency. */
class Day120ComputerScienceFundamentalsCapstoneAndRevision {
    static final class Product {
        final String sku, name;
        int stock;
        long version;
        Product(String sku, String name, int stock) {
            if (sku == null || sku.isBlank() || stock < 0)
                throw new IllegalArgumentException("Invalid product");
            this.sku = sku; this.name = name; this.stock = stock;
        }
    }
    record Order(int id, String sku, int quantity, String principal, String key) {}

    static final class InventoryService {
        final Map<String, Product> products = new HashMap<>();
        final Map<String, String> roles;
        final Map<Integer, Order> orders = new HashMap<>();
        final Map<String, Integer> idempotency = new HashMap<>();
        final List<String> audit = new ArrayList<>();
        final ReentrantLock lock = new ReentrantLock();
        int nextOrderId = 1;

        InventoryService(List<Product> initial, Map<String, String> roles) {
            this.roles = Map.copyOf(roles);
            for (Product product : initial) {
                if (products.putIfAbsent(product.sku, product) != null)
                    throw new IllegalArgumentException("Duplicate SKU");
            }
        }
        Product search(String sku) { return products.get(sku); }

        Order createOrder(String principal, String sku, int quantity, String key) {
            lock.lock();
            try {
                String role = roles.get(principal);
                if (!Set.of("sales", "admin").contains(role)) {
                    audit.add("DENY unauthorized principal=" + principal);
                    throw new SecurityException("Principal cannot create orders");
                }
                if (quantity <= 0 || key == null || key.isBlank() || key.length() > 100)
                    throw new IllegalArgumentException("Invalid quantity or idempotency key");
                if (idempotency.containsKey(key)) return orders.get(idempotency.get(key));
                Product product = products.get(sku);
                if (product == null) throw new NoSuchElementException("Unknown SKU");
                if (product.stock < quantity) {
                    audit.add("DENY insufficient stock sku=" + sku);
                    throw new IllegalStateException("Insufficient stock");
                }
                int oldStock = product.stock;
                long oldVersion = product.version;
                int orderId = nextOrderId;
                try {
                    product.stock -= quantity;
                    product.version++;
                    Order order = new Order(orderId, sku, quantity, principal, key);
                    orders.put(orderId, order);
                    idempotency.put(key, orderId);
                    nextOrderId++;
                    audit.add("ALLOW order=" + orderId);
                    return order;
                } catch (RuntimeException error) {
                    product.stock = oldStock;
                    product.version = oldVersion;
                    orders.remove(orderId);
                    idempotency.remove(key);
                    throw error;
                }
            } finally {
                lock.unlock();
            }
        }
    }

    public static void main(String[] args) {
        InventoryService service = new InventoryService(List.of(
                new Product("KB-001", "Mechanical keyboard", 5),
                new Product("MS-002", "Wireless mouse", 2)
        ), Map.of("alice", "sales", "root", "admin", "guest", "viewer"));

        System.out.println("Catalog search: " + service.search("KB-001").name);
        Order order = service.createOrder("alice", "KB-001", 2, "request-2026-001");
        Order retry = service.createOrder("alice", "KB-001", 2, "request-2026-001");
        System.out.println("Order: " + order);
        System.out.println("Retry returned same order: " + (retry.id() == order.id()));
        System.out.println("Remaining stock: " + service.search("KB-001").stock);

        int before = service.search("MS-002").stock;
        try {
            service.createOrder("alice", "MS-002", 10, "request-2026-002");
        } catch (IllegalStateException expected) {
            System.out.println("Expected stock protection: " + expected.getMessage());
        }
        if (service.search("MS-002").stock != before) throw new AssertionError("Stock invariant failed");
        try {
            service.createOrder("guest", "KB-001", 1, "request-2026-003");
        } catch (SecurityException expected) {
            System.out.println("Expected authorization denial: " + expected.getMessage());
        }
        System.out.println("Audit trail: " + service.audit);
    }
}
