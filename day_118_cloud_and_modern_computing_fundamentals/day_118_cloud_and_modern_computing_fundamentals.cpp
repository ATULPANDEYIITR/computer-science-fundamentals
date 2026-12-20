#include <cmath>
#include <iomanip>
#include <iostream>
#include <stdexcept>
#include <string>
#include <vector>
using namespace std;

/* Day 118: cloud capacity sizing and illustrative compute cost estimate. */
struct ServicePlan {
    string name, model;
    double hourlyRate;
    int demand, capacity, minimum, maximum;
};
struct PlanResult {
    string name, model;
    int desired, instances, provisionedCapacity;
    double monthlyCost;
};
PlanResult planService(const ServicePlan& service, int hours = 730) {
    if (service.model != "IAAS" && service.model != "PAAS" && service.model != "SAAS")
        throw invalid_argument("Unsupported cloud service model");
    if (!isfinite(service.hourlyRate) || service.hourlyRate < 0 ||
        service.demand < 0 || service.capacity <= 0 ||
        service.minimum < 1 || service.maximum < service.minimum || hours <= 0)
        throw invalid_argument("Invalid resource planning input");
    int desired = max(1, static_cast<int>(ceil(
        static_cast<double>(service.demand) / service.capacity)));
    int instances = min(service.maximum, max(service.minimum, desired));
    double cost = instances * service.hourlyRate * hours;
    return {service.name, service.model, desired, instances,
            instances * service.capacity, cost};
}
int main() {
    try {
        vector<ServicePlan> plans{
            {"public-api","PAAS",0.08,235,100,2,8},
            {"worker-pool","IAAS",0.12,410,150,1,10},
            {"managed-mail","SAAS",0.02,50,100,1,2}
        };
        double total = 0;
        cout << fixed << setprecision(2);
        for (const auto& service : plans) {
            auto result = planService(service);
            total += result.monthlyCost;
            cout << result.name << " model=" << result.model
                 << " desired=" << result.desired
                 << " instances=" << result.instances
                 << " capacity=" << result.provisionedCapacity
                 << " monthly_compute=" << result.monthlyCost << '\\n';
        }
        cout << "Illustrative monthly compute total: " << total << '\\n';
    } catch (const exception& error) {
        cerr << "Cloud planning error: " << error.what() << '\\n';
        return 1;
    }
}
