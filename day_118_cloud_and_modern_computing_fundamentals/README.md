# Cloud and Modern Computing Fundamentals: Virtualization, Containers, Cloud Models and Elasticity

## 1. Learning objectives
Modern computing platforms combine virtualization, containers, distributed infrastructure, managed services and automated operations. This lab models a simple cloud workload plan, estimates compute cost, and calculates how many service instances are needed for a target load.

## 2. Virtual machines and containers
A virtual machine (VM) virtualizes a hardware environment and normally runs a guest operating system. A hypervisor allocates CPU, memory, network and storage resources to VMs. Containers isolate processes while sharing the host kernel. Containers are usually lighter to start and package application dependencies, but they are not a substitute for every VM security or isolation property.

An image is an immutable template used to create a container. A container is a running instance of an image with runtime configuration and allocated resources. Orchestration systems schedule workloads, restart failed instances, manage service discovery and roll out updates.

## 3. Cloud service models
- **IaaS:** provider supplies virtualized compute, storage and network; customer manages more of the operating system and application stack.
- **PaaS:** provider manages much of the runtime/platform; customer focuses on application code and data.
- **SaaS:** customer consumes a complete application and configures access and data use.

Responsibility is shared. The provider's responsibilities and the customer's responsibilities vary by service and contract.

## 4. Deployment model and elasticity
A cloud workload spans regions, availability zones, networks, identities, compute, storage and managed services. Elasticity changes capacity in response to demand. Autoscaling should use measurable signals such as CPU, queue depth, latency or request rate, plus minimum/maximum limits and cooldown periods. Scaling too aggressively can increase cost and destabilize downstream dependencies.

## 5. Cost model in this lab
The demonstration uses a simplified hourly rate and a 730-hour month. Estimated monthly cost is instance count × hourly unit rate × 730. This excludes storage, network egress, managed service premiums, support, taxes, discounts, reserved capacity and idle non-compute resources. It is a planning illustration, not a quote.

Required instances are rounded up from demand divided by per-instance capacity, then clamped to configured minimum and maximum capacity.

## 6. Implementations
- Python: resource records, input validation, autoscaling calculation and monthly estimate. Run: python day_118_cloud_and_modern_computing_fundamentals.py
- JavaScript: finite-value checks and deployment planning. Run: node day_118_cloud_and_modern_computing_fundamentals.js
- C++17: typed cloud resource structures and capacity calculations. Compile: g++ -std=c++17 -O2 -Wall -Wextra day_118_cloud_and_modern_computing_fundamentals.cpp -o cloud_lab; run ./cloud_lab.
- Java 17: records and bounded instance-count calculation. Compile: javac day_118_cloud_and_modern_computing_fundamentals.java; run java Day118CloudAndModernComputingFundamentals.
- PostgreSQL: isolated cs_day118 service catalog, resource plans, deployments and scaling event history. Run: psql -v ON_ERROR_STOP=1 -U postgres -d your_database -f day_118_cloud_and_modern_computing_fundamentals.sql.

## 7. Cloud design checklist
Select regions and availability zones deliberately, define identity boundaries, encrypt sensitive data, isolate networks, use immutable deployment artifacts, manage secrets outside images, monitor service objectives, test backups and disaster recovery, control egress, set budgets and review resource utilization. Use infrastructure as code and policy checks to make environments reproducible.

## 8. Complexity and trade-offs
Instance sizing is O(1) per service record. Planning a fleet of S services is O(S). Real autoscaling includes control-loop delay, startup time, queue dynamics, capacity fragmentation and downstream limits. A single monthly compute rate does not capture the full total cost of ownership.

## 9. Exercises
- Increase request demand and observe the calculated instance count.
- Test demand below minimum and above maximum capacity.
- Compare IaaS, PaaS and SaaS responsibilities for the same workload.
- Compare a VM and a container for isolation, portability and operational overhead.
- Add storage and network egress to the cost model.
- Explain why autoscaling cannot repair a database bottleneck if the database cannot scale with the application.

## 10. Learning outcomes
You can explain virtualization and containers, distinguish cloud service models, estimate basic compute cost, model elasticity with guardrails, and identify operational responsibilities in a cloud deployment.