import java.util.*;

/* Day 118: cloud resource plan and bounded autoscaling calculator. */
class Day118CloudAndModernComputingFundamentals {
    record ServicePlan(String name, String model, double hourlyRate, int demand,
                       int capacity, int minimum, int maximum) {}
    record PlanResult(String name, String model, int desired, int instances,
                      int provisionedCapacity, double monthlyCost) {}

    static PlanResult planService(ServicePlan plan, int hoursPerMonth) {
        if (!Set.of("IAAS", "PAAS", "SAAS").contains(plan.model()))
            throw new IllegalArgumentException("Unsupported cloud service model");
        if (!Double.isFinite(plan.hourlyRate()) || plan.hourlyRate() < 0 ||
                plan.demand() < 0 || plan.capacity() <= 0 ||
                plan.minimum() < 1 || plan.maximum() < plan.minimum() ||
                hoursPerMonth <= 0) {
            throw new IllegalArgumentException("Invalid resource planning input");
        }
        int desired = Math.max(1, (int) Math.ceil(
                (double) plan.demand() / plan.capacity()));
        int instances = Math.min(plan.maximum(), Math.max(plan.minimum(), desired));
        double cost = instances * plan.hourlyRate() * hoursPerMonth;
        return new PlanResult(plan.name(), plan.model(), desired, instances,
                instances * plan.capacity(), cost);
    }

    public static void main(String[] args) {
        List<ServicePlan> plans = List.of(
                new ServicePlan("public-api","PAAS",0.08,235,100,2,8),
                new ServicePlan("worker-pool","IAAS",0.12,410,150,1,10),
                new ServicePlan("managed-mail","SAAS",0.02,50,100,1,2)
        );
        double total = 0;
        for (ServicePlan plan : plans) {
            PlanResult result = planService(plan, 730);
            total += result.monthlyCost();
            System.out.printf("%s model=%s desired=%d instances=%d capacity=%d monthly_compute=%.2f%n",
                    result.name(), result.model(), result.desired(), result.instances(),
                    result.provisionedCapacity(), result.monthlyCost());
        }
        System.out.printf("Illustrative monthly compute total: %.2f%n", total);
    }
}
