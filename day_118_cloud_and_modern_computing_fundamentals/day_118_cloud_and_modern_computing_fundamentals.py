#!/usr/bin/env python3
"""Day 118: cloud resource planning, bounded autoscaling and cost estimation."""
from dataclasses import dataclass
from math import ceil


@dataclass(frozen=True)
class ServicePlan:
    name: str
    service_model: str
    hourly_rate: float
    demand_per_minute: int
    capacity_per_instance: int
    minimum_instances: int
    maximum_instances: int


def plan_service(service: ServicePlan, hours_per_month: int = 730) -> dict:
    if service.service_model not in {"IAAS", "PAAS", "SAAS"}:
        raise ValueError("Unknown cloud service model")
    if service.hourly_rate < 0 or service.demand_per_minute < 0:
        raise ValueError("Rate and demand cannot be negative")
    if service.capacity_per_instance <= 0:
        raise ValueError("Capacity must be positive")
    if service.minimum_instances < 1 or service.maximum_instances < service.minimum_instances:
        raise ValueError("Invalid autoscaling bounds")
    desired = max(1, ceil(service.demand_per_minute / service.capacity_per_instance))
    instances = min(service.maximum_instances, max(service.minimum_instances, desired))
    monthly = instances * service.hourly_rate * hours_per_month
    return {
        "service": service.name, "model": service.service_model,
        "desired": desired, "instances": instances,
        "capacity": instances * service.capacity_per_instance,
        "monthly_compute_estimate": round(monthly, 2),
    }


def main() -> None:
    plans = [
        ServicePlan("public-api", "PAAS", 0.08, 235, 100, 2, 8),
        ServicePlan("worker-pool", "IAAS", 0.12, 410, 150, 1, 10),
        ServicePlan("managed-mail", "SAAS", 0.02, 50, 100, 1, 2),
    ]
    total = 0.0
    for service in plans:
        result = plan_service(service)
        total += result["monthly_compute_estimate"]
        print(result)
    print("Illustrative monthly compute total:", round(total, 2))


if __name__ == "__main__":
    main()
