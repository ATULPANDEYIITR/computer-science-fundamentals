#!/usr/bin/env python3
"""Day 120: secure inventory/order capstone integrating CS fundamentals."""
from dataclasses import dataclass
from threading import Lock


@dataclass
class Product:
    sku: str
    name: str
    stock: int
    version: int = 0


@dataclass(frozen=True)
class Order:
    order_id: int
    sku: str
    quantity: int
    principal: str
    idempotency_key: str


class InventoryService:
    def __init__(self, products: list[Product], roles: dict[str, str]):
        self.products = {product.sku: product for product in products}
        if len(self.products) != len(products):
            raise ValueError("SKU values must be unique")
        if any(product.stock < 0 or not product.sku for product in products):
            raise ValueError("Invalid product inventory")
        self.roles = dict(roles)
        self.orders: dict[int, Order] = {}
        self.idempotency: dict[str, int] = {}
        self.audit: list[str] = []
        self.next_order_id = 1
        self._lock = Lock()

    def search(self, sku: str) -> Product | None:
        return self.products.get(sku)

    def create_order(self, principal: str, sku: str, quantity: int,
                     idempotency_key: str) -> Order:
        if not principal or self.roles.get(principal) not in {"sales", "admin"}:
            self.audit.append("DENY unauthorized principal=" + str(principal))
            raise PermissionError("Principal cannot create orders")
        if not isinstance(quantity, int) or quantity <= 0:
            raise ValueError("Quantity must be a positive integer")
        if not idempotency_key or len(idempotency_key) > 100:
            raise ValueError("A valid idempotency key is required")
        with self._lock:
            if idempotency_key in self.idempotency:
                return self.orders[self.idempotency[idempotency_key]]
            product = self.products.get(sku)
            if product is None:
                raise KeyError("Unknown SKU")
            if product.stock < quantity:
                self.audit.append("DENY insufficient stock sku=" + sku)
                raise ValueError("Insufficient stock")
            old_stock, old_version = product.stock, product.version
            order_id = self.next_order_id
            try:
                product.stock -= quantity
                product.version += 1
                order = Order(order_id, sku, quantity, principal, idempotency_key)
                self.orders[order_id] = order
                self.idempotency[idempotency_key] = order_id
                self.next_order_id += 1
                self.audit.append("ALLOW order=" + str(order_id))
                return order
            except Exception:
                product.stock, product.version = old_stock, old_version
                self.orders.pop(order_id, None)
                self.idempotency.pop(idempotency_key, None)
                raise


def main() -> None:
    service = InventoryService(
        [Product("KB-001", "Mechanical keyboard", 5),
         Product("MS-002", "Wireless mouse", 2)],
        {"alice": "sales", "root": "admin", "guest": "viewer"}
    )
    print("Catalog search:", service.search("KB-001"))
    order = service.create_order("alice", "KB-001", 2, "request-2026-001")
    retry = service.create_order("alice", "KB-001", 2, "request-2026-001")
    assert retry.order_id == order.order_id
    print("Order:", order)
    print("Retry returned same order:", retry.order_id == order.order_id)
    print("Remaining stock:", service.search("KB-001").stock)

    before = service.search("MS-002").stock
    try:
        service.create_order("alice", "MS-002", 10, "request-2026-002")
    except ValueError as error:
        print("Expected stock protection:", error)
    assert service.search("MS-002").stock == before

    try:
        service.create_order("guest", "KB-001", 1, "request-2026-003")
    except PermissionError as error:
        print("Expected authorization denial:", error)
    print("Audit trail:", service.audit)


if __name__ == "__main__":
    main()
