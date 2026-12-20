"use strict";

/* Day 118: cloud service sizing and a simplified monthly compute estimate. */
function planService(service, hoursPerMonth = 730) {
    if (!["IAAS", "PAAS", "SAAS"].includes(service.model)) {
        throw new TypeError("Unsupported cloud service model");
    }
    const numeric = [service.hourlyRate, service.demand,
        service.capacity, service.minInstances, service.maxInstances, hoursPerMonth];
    if (!numeric.every(Number.isFinite) || numeric.some(value => value < 0) ||
        service.capacity <= 0 || service.minInstances < 1 ||
        service.maxInstances < service.minInstances || hoursPerMonth <= 0) {
        throw new RangeError("Invalid resource planning inputs");
    }
    const desired = Math.max(1, Math.ceil(service.demand / service.capacity));
    const instances = Math.min(service.maxInstances,
        Math.max(service.minInstances, desired));
    return Object.freeze({
        service: service.name, model: service.model, desired, instances,
        provisionedCapacity: instances * service.capacity,
        monthlyComputeEstimate: Number((instances * service.hourlyRate *
            hoursPerMonth).toFixed(2))
    });
}

const plans = [
    {name: "public-api", model: "PAAS", hourlyRate: 0.08, demand: 235,
     capacity: 100, minInstances: 2, maxInstances: 8},
    {name: "worker-pool", model: "IAAS", hourlyRate: 0.12, demand: 410,
     capacity: 150, minInstances: 1, maxInstances: 10},
    {name: "managed-mail", model: "SAAS", hourlyRate: 0.02, demand: 50,
     capacity: 100, minInstances: 1, maxInstances: 2}
];
const results = plans.map(plan => planService(plan));
results.forEach(result => console.log(result));
const total = results.reduce((sum, result) =>
    sum + result.monthlyComputeEstimate, 0);
console.log("Illustrative monthly compute total:", total.toFixed(2));
