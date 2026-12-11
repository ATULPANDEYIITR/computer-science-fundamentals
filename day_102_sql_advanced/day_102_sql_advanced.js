"use strict";

/*
 * Advanced SQL Concepts: Event-driven relational analytics.
 *
 * Implements joins, subqueries, CTE-like staged computations,
 * ranking, running totals, LAG/LEAD, and validation.
 *
 * Runtime: Node.js 18+
 * Dependencies: Node.js standard library only.
 */

const { EventEmitter } = require("node:events");
const { readFile, writeFile, rename, unlink } = require("node:fs/promises");
const path = require("node:path");

class ValidationError extends Error {}
class QueryError extends Error {}

const OrderStatus = Object.freeze({
    COMPLETED: "Completed",
    PENDING: "Pending",
    CANCELLED: "Cancelled"
});

const customers = [
    { id: 1, name: "Aarav Sharma", city: "Delhi", segment: "Enterprise" },
    { id: 2, name: "Priya Verma", city: "Mumbai", segment: "Business" },
    { id: 3, name: "Rahul Singh", city: "Lucknow", segment: "Retail" },
    { id: 4, name: "Neha Gupta", city: "Bengaluru", segment: "Business" },
    { id: 5, name: "Kabir Mehta", city: "Pune", segment: "Enterprise" },
    { id: 6, name: "Ananya Das", city: "Kolkata", segment: "Retail" }
];

const products = [
    { id: 1, name: "Laptop", category: "Electronics", price: 75000 },
    { id: 2, name: "Monitor", category: "Electronics", price: 18000 },
    { id: 3, name: "Keyboard", category: "Accessories", price: 2500 },
    { id: 4, name: "Chair", category: "Furniture", price: 12000 },
    { id: 5, name: "Desk", category: "Furniture", price: 22000 }
];

const orders = [
    { id: 101, customerId: 1, date: "2026-01-10", status: "Completed" },
    { id: 102, customerId: 1, date: "2026-02-12", status: "Completed" },
    { id: 103, customerId: 2, date: "2026-02-15", status: "Completed" },
    { id: 104, customerId: 2, date: "2026-03-05", status: "Pending" },
    { id: 105, customerId: 3, date: "2026-03-10", status: "Completed" },
    { id: 106, customerId: 4, date: "2026-03-15", status: "Cancelled" },
    { id: 107, customerId: 5, date: "2026-04-01", status: "Completed" }
];

const orderItems = [
    { id: 1, orderId: 101, productId: 1, quantity: 2, price: 75000 },
    { id: 2, orderId: 101, productId: 2, quantity: 2, price: 18000 },
    { id: 3, orderId: 102, productId: 3, quantity: 5, price: 2500 },
    { id: 4, orderId: 102, productId: 4, quantity: 1, price: 12000 },
    { id: 5, orderId: 103, productId: 1, quantity: 1, price: 75000 },
    { id: 6, orderId: 103, productId: 5, quantity: 2, price: 22000 },
    { id: 7, orderId: 104, productId: 2, quantity: 3, price: 18000 },
    { id: 8, orderId: 105, productId: 3, quantity: 2, price: 2500 },
    { id: 9, orderId: 107, productId: 1, quantity: 1, price: 75000 },
    { id: 10, orderId: 107, productId: 5, quantity: 1, price: 22000 }
];

function assert(condition, message) {
    if (!condition) {
        throw new ValidationError(message);
    }
}

function money(value) {
    assert(Number.isFinite(value) && value >= 0, "Invalid monetary amount");
    return Number(value.toFixed(2));
}

class RelationalIndex {
    constructor(rows, key) {
        this.map = new Map();

        for (const row of rows) {
            const value = row[key];

            if (!this.map.has(value)) {
                this.map.set(value, []);
            }

            this.map.get(value).push(row);
        }
    }

    get(key) {
        return this.map.get(key) ?? [];
    }
}

class SalesEngine extends EventEmitter {
    constructor(data) {
        super();

        this.customers = data.customers;
        this.products = data.products;
        this.orders = data.orders;
        this.items = data.items;

        this.validate();
        this.customerIndex = new Map(
            this.customers.map(customer => [customer.id, customer])
        );
        this.productIndex = new Map(
            this.products.map(product => [product.id, product])
        );
        this.ordersByCustomer = new RelationalIndex(
            this.orders,
            "customerId"
        );
        this.itemsByOrder = new RelationalIndex(
            this.items,
            "orderId"
        );
    }

    validate() {
        const unique = (rows, key) =>
            new Set(rows.map(row => row[key])).size === rows.length;

        assert(unique(this.customers, "id"), "Duplicate customer ID");
        assert(unique(this.products, "id"), "Duplicate product ID");
        assert(unique(this.orders, "id"), "Duplicate order ID");
        assert(unique(this.items, "id"), "Duplicate item ID");

        const customerIds = new Set(this.customers.map(c => c.id));
        const productIds = new Set(this.products.map(p => p.id));
        const orderIds = new Set(this.orders.map(o => o.id));

        for (const order of this.orders) {
            assert(customerIds.has(order.customerId),
                `Unknown customer in order ${order.id}`);

            assert(Object.values(OrderStatus).includes(order.status),
                `Invalid order status ${order.status}`);

            assert(/^\d{4}-\d{2}-\d{2}$/.test(order.date),
                `Invalid order date ${order.date}`);
        }

        for (const product of this.products) {
            assert(product.price >= 0 && Number.isFinite(product.price),
                "Invalid product price");
        }

        for (const item of this.items) {
            assert(orderIds.has(item.orderId), "Unknown order reference");
            assert(productIds.has(item.productId), "Unknown product reference");
            assert(Number.isInteger(item.quantity) && item.quantity > 0,
                "Quantity must be a positive integer");
            assert(Number.isFinite(item.price) && item.price >= 0,
                "Invalid item price");
        }
    }

    completedOrders() {
        return this.orders.filter(
            order => order.status === OrderStatus.COMPLETED
        );
    }

    innerJoin() {
        return this.completedOrders().map(order => {
            const customer = this.customerIndex.get(order.customerId);

            return {
                orderId: order.id,
                customer: customer.name,
                city: customer.city,
                date: order.date
            };
        });
    }

    leftJoin() {
        return this.customers.map(customer => {
            const customerOrders = this.ordersByCustomer.get(customer.id);

            return {
                customer: customer.name,
                totalOrders: customerOrders.length,
                completedOrders: customerOrders.filter(
                    order => order.status === OrderStatus.COMPLETED
                ).length
            };
        });
    }

    multiTableJoin() {
        const result = [];

        for (const order of this.completedOrders()) {
            const customer = this.customerIndex.get(order.customerId);

            for (const item of this.itemsByOrder.get(order.id)) {
                const product = this.productIndex.get(item.productId);

                result.push({
                    customer: customer.name,
                    orderId: order.id,
                    product: product.name,
                    quantity: item.quantity,
                    lineTotal: money(item.quantity * item.price)
                });
            }
        }

        return result;
    }

    productSubquery() {
        const average = this.products.reduce(
            (total, product) => total + product.price, 0
        ) / this.products.length;

        return this.products.filter(
            product => product.price > average
        );
    }

    correlatedExists() {
        return this.customers.filter(customer =>
            this.ordersByCustomer.get(customer.id).some(
                order => order.status === OrderStatus.COMPLETED
            )
        );
    }

    customerRevenueCTE() {
        const completed = this.completedOrders();
        const revenueByCustomer = new Map();

        for (const order of completed) {
            const total = this.itemsByOrder.get(order.id).reduce(
                (sum, item) => sum + item.quantity * item.price,
                0
            );

            revenueByCustomer.set(
                order.customerId,
                (revenueByCustomer.get(order.customerId) ?? 0) + total
            );
        }

        return this.customers.map(customer => ({
            customer: customer.name,
            revenue: money(revenueByCustomer.get(customer.id) ?? 0)
        })).sort((a, b) => b.revenue - a.revenue);
    }

    rankProducts() {
        const revenue = new Map();

        for (const item of this.items) {
            const order = this.orders.find(o => o.id === item.orderId);

            if (order.status !== OrderStatus.COMPLETED) continue;

            revenue.set(
                item.productId,
                (revenue.get(item.productId) ?? 0) +
                    item.quantity * item.price
            );
        }

        const sorted = [...revenue.entries()]
            .map(([productId, total]) => ({
                product: this.productIndex.get(productId).name,
                revenue: total
            }))
            .sort((a, b) => b.revenue - a.revenue);

        let previous = null;
        let rank = 0;
        let denseRank = 0;

        return sorted.map((row, index) => {
            if (previous !== row.revenue) {
                rank = index + 1;
                denseRank++;
            }

            previous = row.revenue;

            return {
                ...row,
                rowNumber: index + 1,
                rank,
                denseRank
            };
        });
    }

    monthlyRevenue() {
        const revenue = new Map();

        for (const order of this.completedOrders()) {
            const month = order.date.slice(0, 7);
            const total = this.itemsByOrder.get(order.id).reduce(
                (sum, item) => sum + item.quantity * item.price,
                0
            );

            revenue.set(month, (revenue.get(month) ?? 0) + total);
        }

        return [...revenue.entries()]
            .sort(([a], [b]) => a.localeCompare(b))
            .map(([month, total]) => ({
                month,
                revenue: money(total)
            }));
    }

    windowAnalytics() {
        const months = this.monthlyRevenue();
        let cumulative = 0;

        return months.map((row, index) => {
            cumulative += row.revenue;

            return {
                ...row,
                cumulativeRevenue: money(cumulative),
                previousRevenue: months[index - 1]?.revenue ?? null,
                nextRevenue: months[index + 1]?.revenue ?? null
            };
        });
    }

    groupedRevenue(minimum = 50000) {
        assert(Number.isFinite(minimum) && minimum >= 0,
            "Invalid minimum revenue");

        return this.customerRevenueCTE()
            .filter(row => row.revenue > minimum);
    }

    run() {
        const reports = {
            innerJoin: this.innerJoin(),
            leftJoin: this.leftJoin(),
            multiTableJoin: this.multiTableJoin(),
            productSubquery: this.productSubquery(),
            correlatedExists: this.correlatedExists(),
            customerRevenue: this.customerRevenueCTE(),
            productRanking: this.rankProducts(),
            monthlyWindow: this.windowAnalytics(),
            groupedRevenue: this.groupedRevenue()
        };

        for (const [name, report] of Object.entries(reports)) {
            this.emit("report", { name, report });
        }

        return reports;
    }
}

async function saveReportAtomically(filePath, report) {
    const destination = path.resolve(filePath);
    const temporary = `${destination}.${process.pid}.tmp`;

    try {
        await writeFile(
            temporary,
            JSON.stringify(report, null, 2),
            { encoding: "utf8", flag: "wx", mode: 0o600 }
        );

        await rename(temporary, destination);
    } catch (error) {
        try {
            await unlink(temporary);
        } catch {
            // Temporary file may not have been created.
        }

        throw new QueryError(`Report persistence failed: ${error.message}`);
    }
}

async function loadReport(filePath) {
    const content = await readFile(filePath, "utf8");
    return JSON.parse(content);
}

async function main() {
    const engine = new SalesEngine({
        customers,
        products,
        orders,
        items: orderItems
    });

    engine.on("report", ({ name, report }) => {
        console.log(`\n========== ${name} ==========`);
        console.table(report);
    });

    const reports = engine.run();

    assert(reports.leftJoin.length === customers.length,
        "LEFT JOIN lost customer rows");

    assert(reports.monthlyWindow.every(
        (row, index, array) =>
            index === 0 ||
            row.cumulativeRevenue >= array[index - 1].cumulativeRevenue
    ), "Running total must be non-decreasing");

    const output = path.resolve("advanced_sql_report.json");

    await saveReportAtomically(output, reports);

    const saved = await loadReport(output);

    assert(saved.customerRevenue.length === customers.length,
        "Persisted report is incomplete");

    console.log("\nAll analytics and persistence checks passed.");
    console.log(`Report saved to ${output}`);
}

main().catch(error => {
    console.error("Application failed:", error.message);
    process.exitCode = 1;
});
