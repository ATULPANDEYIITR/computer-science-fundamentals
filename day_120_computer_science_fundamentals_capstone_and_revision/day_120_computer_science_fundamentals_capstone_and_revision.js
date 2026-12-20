"use strict";

/* Day 120: secure order workflow with validation, idempotency and stock checks. */
class InventoryService {
    constructor(products, roles) {
        this.products = new Map();
        for (const product of products) {
            if (!product.sku || !Number.isSafeInteger(product.stock) || product.stock < 0 ||
                this.products.has(product.sku)) {
                throw new RangeError("Invalid or duplicate product");
            }
            this.products.set(product.sku, {...product, version: 0});
        }
        this.roles = new Map(Object.entries(roles));
        this.orders = new Map();
        this.idempotency = new Map();
        this.audit = [];
        this.nextOrderId = 1;
    }

    search(sku) {
        const product = this.products.get(sku);
        return product ? {...product} : null;
    }

    createOrder(principal, sku, quantity, key) {
        if (!["sales", "admin"].includes(this.roles.get(principal))) {
            this.audit.push("DENY unauthorized principal=" + principal);
            throw new Error("Principal cannot create orders");
        }
        if (!Number.isSafeInteger(quantity) || quantity <= 0) {
            throw new RangeError("Quantity must be a positive integer");
        }
        if (typeof key !== "string" || key.length === 0 || key.length > 100) {
            throw new RangeError("Valid idempotency key required");
        }
        // No await occurs in this critical section. A database transaction is
        // required when requests run across multiple Node processes/instances.
        if (this.idempotency.has(key)) {
            return this.orders.get(this.idempotency.get(key));
        }
        const product = this.products.get(sku);
        if (!product) throw new Error("Unknown SKU");
        if (product.stock < quantity) {
            this.audit.push("DENY insufficient stock sku=" + sku);
            throw new Error("Insufficient stock");
        }
        const oldStock = product.stock, oldVersion = product.version;
        const orderId = this.nextOrderId;
        try {
            product.stock -= quantity;
            product.version += 1;
            const order = Object.freeze({
                orderId, sku, quantity, principal, idempotencyKey: key
            });
            this.orders.set(orderId, order);
            this.idempotency.set(key, orderId);
            this.nextOrderId += 1;
            this.audit.push("ALLOW order=" + orderId);
            return order;
        } catch (error) {
            product.stock = oldStock;
            product.version = oldVersion;
            this.orders.delete(orderId);
            this.idempotency.delete(key);
            throw error;
        }
    }
}

const service = new InventoryService([
    {sku: "KB-001", name: "Mechanical keyboard", stock: 5},
    {sku: "MS-002", name: "Wireless mouse", stock: 2}
], {alice: "sales", root: "admin", guest: "viewer"});

console.log("Catalog search:", service.search("KB-001"));
const order = service.createOrder("alice", "KB-001", 2, "request-2026-001");
const retry = service.createOrder("alice", "KB-001", 2, "request-2026-001");
console.log("Order:", order);
console.log("Retry returned same order:", retry.orderId === order.orderId);
console.log("Remaining stock:", service.search("KB-001").stock);

const before = service.search("MS-002").stock;
try {
    service.createOrder("alice", "MS-002", 10, "request-2026-002");
} catch (error) {
    console.log("Expected stock protection:", error.message);
}
if (service.search("MS-002").stock !== before) throw new Error("Stock invariant failed");

try {
    service.createOrder("guest", "KB-001", 1, "request-2026-003");
} catch (error) {
    console.log("Expected authorization denial:", error.message);
}
console.log("Audit trail:", service.audit);
