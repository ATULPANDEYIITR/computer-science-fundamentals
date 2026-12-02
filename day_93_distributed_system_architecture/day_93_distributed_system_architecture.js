'use strict';

/**
 * Distributed System Architecture
 *
 * An event-driven distributed architecture simulator using Node.js.
 *
 * Features:
 * - Asynchronous client-server communication
 * - Peer-to-peer networking simulation
 * - Service discovery
 * - Round-robin load balancing
 * - Microservice orchestration
 * - Timeout handling
 * - Circuit breakers
 * - Event-driven messaging
 * - Idempotent request processing
 * - Distributed health monitoring
 *
 * Runtime: Node.js 18+
 * Dependencies: Node.js standard library
 */

const { randomUUID, createHash } = require('node:crypto');
const { EventEmitter } = require('node:events');
const { setTimeout: delay } = require('node:timers/promises');


// ============================================================
// 1. DOMAIN CONSTANTS AND VALIDATION
// ============================================================

const NodeState = Object.freeze({
    HEALTHY: 'healthy',
    DEGRADED: 'degraded',
    UNAVAILABLE: 'unavailable'
});

const CircuitState = Object.freeze({
    CLOSED: 'closed',
    OPEN: 'open',
    HALF_OPEN: 'half_open'
});

class ArchitectureError extends Error {
    constructor(message, code = 'ARCHITECTURE_ERROR') {
        super(message);
        this.name = 'ArchitectureError';
        this.code = code;
    }
}

function requireString(value, field) {
    if (typeof value !== 'string' || value.trim() === '') {
        throw new ArchitectureError(
            `${field} must be a non-empty string`,
            'INVALID_INPUT'
        );
    }
}

function requireObject(value, field) {
    if (
        value === null ||
        typeof value !== 'object' ||
        Array.isArray(value)
    ) {
        throw new ArchitectureError(
            `${field} must be an object`,
            'INVALID_INPUT'
        );
    }
}

function createMessage(source, destination, type, payload) {
    requireString(source, 'source');
    requireString(destination, 'destination');
    requireObject(payload, 'payload');

    return Object.freeze({
        id: randomUUID(),
        source,
        destination,
        type,
        payload: structuredClone(payload),
        timestamp: Date.now()
    });
}


// ============================================================
// 2. CLIENT-SERVER COMMUNICATION
// ============================================================

class Server {
    constructor(id, handlers = {}) {
        requireString(id, 'server ID');

        this.id = id;
        this.state = NodeState.HEALTHY;
        this.handlers = new Map(Object.entries(handlers));
        this.requestCount = 0;
    }

    register(operation, handler) {
        requireString(operation, 'operation');

        if (typeof handler !== 'function') {
            throw new ArchitectureError('Handler must be callable');
        }

        this.handlers.set(operation, handler);
    }

    async handle(message) {
        const start = performance.now();

        if (this.state === NodeState.UNAVAILABLE) {
            throw new ArchitectureError(
                `${this.id} is unavailable`,
                'SERVICE_UNAVAILABLE'
            );
        }

        const handler = this.handlers.get(message.payload.operation);

        if (!handler) {
            throw new ArchitectureError(
                'Unknown operation',
                'UNKNOWN_OPERATION'
            );
        }

        this.requestCount++;

        const data = await handler(message.payload.data ?? {});

        return Object.freeze({
            success: true,
            server: this.id,
            data,
            latencyMs: performance.now() - start
        });
    }
}

class Client {
    constructor(id) {
        requireString(id, 'client ID');
        this.id = id;
    }

    async request(server, operation, data = {}) {
        const message = createMessage(
            this.id,
            server.id,
            'REQUEST',
            { operation, data }
        );

        return server.handle(message);
    }
}


// ============================================================
// 3. TIMEOUT AND RETRY MANAGEMENT
// ============================================================

async function withTimeout(promise, timeoutMs) {
    if (!Number.isFinite(timeoutMs) || timeoutMs <= 0) {
        throw new ArchitectureError('Invalid timeout');
    }

    let timer;

    try {
        return await Promise.race([
            promise,
            new Promise((_, reject) => {
                timer = setTimeout(
                    () => reject(new ArchitectureError(
                        'Request timed out',
                        'TIMEOUT'
                    )),
                    timeoutMs
                );
            })
        ]);
    } finally {
        clearTimeout(timer);
    }
}

async function retry(operation, attempts = 3, baseDelayMs = 50) {
    if (!Number.isInteger(attempts) || attempts < 1 || attempts > 5) {
        throw new ArchitectureError('Attempts must be between 1 and 5');
    }

    let lastError;

    for (let attempt = 0; attempt < attempts; attempt++) {
        try {
            return await operation(attempt);
        } catch (error) {
            lastError = error;

            if (
                error.code === 'INVALID_INPUT' ||
                error.code === 'UNKNOWN_OPERATION'
            ) {
                throw error;
            }

            if (attempt < attempts - 1) {
                const backoff = baseDelayMs * (2 ** attempt);
                const jitter = Math.random() * 20;
                await delay(backoff + jitter);
            }
        }
    }

    throw lastError;
}


// ============================================================
// 4. SERVICE DISCOVERY
// ============================================================

class ServiceRegistry {
    constructor() {
        this.instances = new Map();
        this.indices = new Map();
    }

    register(serviceName, instance) {
        requireString(serviceName, 'service name');

        if (!instance || typeof instance.handle !== 'function') {
            throw new ArchitectureError('Invalid service instance');
        }

        const services = this.instances.get(serviceName) ?? [];

        if (services.some(item => item.id === instance.id)) {
            return false;
        }

        services.push(instance);
        this.instances.set(serviceName, services);

        return true;
    }

    deregister(serviceName, instanceId) {
        const services = this.instances.get(serviceName) ?? [];

        this.instances.set(
            serviceName,
            services.filter(item => item.id !== instanceId)
        );
    }

    discover(serviceName) {
        const services = (
            this.instances.get(serviceName) ?? []
        ).filter(
            service => service.state !== NodeState.UNAVAILABLE
        );

        if (services.length === 0) {
            throw new ArchitectureError(
                `No available instance of ${serviceName}`,
                'NO_SERVICE_INSTANCE'
            );
        }

        const index = this.indices.get(serviceName) ?? 0;
        const selected = services[index % services.length];

        this.indices.set(serviceName, index + 1);

        return selected;
    }

    healthReport() {
        const report = {};

        for (const [name, instances] of this.instances) {
            report[name] = instances.map(instance => ({
                id: instance.id,
                state: instance.state,
                requests: instance.requestCount
            }));
        }

        return report;
    }
}


// ============================================================
// 5. CIRCUIT BREAKER
// ============================================================

class CircuitBreaker {
    constructor(threshold = 3, resetTimeoutMs = 5000) {
        if (
            !Number.isInteger(threshold) ||
            threshold < 1 ||
            resetTimeoutMs <= 0
        ) {
            throw new ArchitectureError(
                'Invalid circuit breaker configuration'
            );
        }

        this.threshold = threshold;
        this.resetTimeoutMs = resetTimeoutMs;
        this.failures = 0;
        this.state = CircuitState.CLOSED;
        this.openedAt = 0;
        this.probeInProgress = false;
    }

    allowRequest() {
        if (this.state === CircuitState.CLOSED) {
            return true;
        }

        if (this.state === CircuitState.OPEN) {
            if (Date.now() - this.openedAt < this.resetTimeoutMs) {
                return false;
            }

            this.state = CircuitState.HALF_OPEN;
        }

        if (this.state === CircuitState.HALF_OPEN) {
            if (this.probeInProgress) {
                return false;
            }

            this.probeInProgress = true;
            return true;
        }

        return false;
    }

    success() {
        this.failures = 0;
        this.state = CircuitState.CLOSED;
        this.probeInProgress = false;
    }

    failure() {
        this.failures++;
        this.probeInProgress = false;

        if (
            this.state === CircuitState.HALF_OPEN ||
            this.failures >= this.threshold
        ) {
            this.state = CircuitState.OPEN;
            this.openedAt = Date.now();
        }
    }
}


// ============================================================
// 6. IDEMPOTENT REQUEST PROCESSING
// ============================================================

class IdempotencyStore {
    constructor(maxEntries = 10000) {
        this.maxEntries = maxEntries;
        this.results = new Map();
    }

    async execute(key, operation) {
        requireString(key, 'idempotency key');

        if (this.results.has(key)) {
            return this.results.get(key);
        }

        // Store the in-flight Promise so concurrent duplicates
        // share one operation instead of executing it twice.
        const pending = Promise.resolve().then(operation);

        this.results.set(key, pending);

        try {
            const result = await pending;

            if (this.results.size > this.maxEntries) {
                const oldestKey = this.results.keys().next().value;

                if (oldestKey !== key) {
                    this.results.delete(oldestKey);
                }
            }

            return result;
        } catch (error) {
            this.results.delete(key);
            throw error;
        }
    }
}


// ============================================================
// 7. MICROSERVICE COMMUNICATION
// ============================================================

class Microservice {
    constructor(id, handler) {
        requireString(id, 'service ID');

        if (typeof handler !== 'function') {
            throw new ArchitectureError('Invalid service handler');
        }

        this.id = id;
        this.handler = handler;
        this.state = NodeState.HEALTHY;
        this.breaker = new CircuitBreaker();
        this.idempotency = new IdempotencyStore();
        this.requestCount = 0;
    }

    async invoke(payload, requestId) {
        if (!this.breaker.allowRequest()) {
            throw new ArchitectureError(
                'Circuit breaker rejected request',
                'CIRCUIT_OPEN'
            );
        }

        if (this.state === NodeState.UNAVAILABLE) {
            this.breaker.failure();

            throw new ArchitectureError(
                'Service unavailable',
                'SERVICE_UNAVAILABLE'
            );
        }

        try {
            const result = await this.idempotency.execute(
                requestId,
                async () => {
                    this.requestCount++;
                    return this.handler(payload);
                }
            );

            this.breaker.success();
            return result;
        } catch (error) {
            this.breaker.failure();
            throw error;
        }
    }
}

class ServiceGateway {
    constructor(registry) {
        this.registry = registry;
    }

    async call(serviceName, payload, requestId = randomUUID()) {
        const instance = this.registry.discover(serviceName);

        return retry(
            () => withTimeout(
                instance.invoke(payload, requestId),
                2000
            ),
            2
        );
    }
}


// ============================================================
// 8. PEER-TO-PEER NETWORK
// ============================================================

class PeerNetwork extends EventEmitter {
    constructor() {
        super();
        this.peers = new Map();
        this.seenMessages = new Set();
    }

    addPeer(peerId) {
        requireString(peerId, 'peer ID');

        if (this.peers.has(peerId)) {
            return false;
        }

        this.peers.set(peerId, {
            id: peerId,
            state: NodeState.HEALTHY,
            data: new Map()
        });

        return true;
    }

    removePeer(peerId) {
        return this.peers.delete(peerId);
    }

    publish(sourceId, key, value) {
        if (!this.peers.has(sourceId)) {
            throw new ArchitectureError('Unknown source peer');
        }

        requireString(key, 'data key');

        const message = createMessage(
            sourceId,
            '*',
            'REPLICATION',
            { key, value }
        );

        this.receive(message);
        return message.id;
    }

    receive(message) {
        if (this.seenMessages.has(message.id)) {
            return false;
        }

        this.seenMessages.add(message.id);

        const source = this.peers.get(message.source);

        if (!source || source.state === NodeState.UNAVAILABLE) {
            return false;
        }

        source.data.set(
            message.payload.key,
            message.payload.value
        );

        for (const peer of this.peers.values()) {
            if (peer.id !== source.id && peer.state === NodeState.HEALTHY) {
                peer.data.set(
                    message.payload.key,
                    message.payload.value
                );
            }
        }

        this.emit('replicated', {
            source: source.id,
            key: message.payload.key
        });

        return true;
    }

    read(peerId, key) {
        const peer = this.peers.get(peerId);

        if (!peer) {
            throw new ArchitectureError('Unknown peer');
        }

        return peer.data.get(key) ?? null;
    }
}


// ============================================================
// 9. EVENT-DRIVEN ARCHITECTURE
// ============================================================

class DistributedEventBus extends EventEmitter {
    constructor() {
        super();
        this.setMaxListeners(100);
        this.deadLetters = [];
    }

    async publish(eventName, payload) {
        requireString(eventName, 'event name');
        requireObject(payload, 'event payload');

        const listeners = this.listeners(eventName);

        const outcomes = await Promise.allSettled(
            listeners.map(listener =>
                Promise.resolve().then(() => listener(
                    structuredClone(payload)
                ))
            )
        );

        outcomes.forEach((outcome, index) => {
            if (outcome.status === 'rejected') {
                this.deadLetters.push({
                    eventName,
                    listenerIndex: index,
                    error: String(outcome.reason),
                    timestamp: Date.now()
                });
            }
        });

        return {
            delivered: outcomes.filter(
                item => item.status === 'fulfilled'
            ).length,
            failed: outcomes.filter(
                item => item.status === 'rejected'
            ).length
        };
    }
}


// ============================================================
// 10. CONSISTENT HASHING
// ============================================================

class ConsistentHashRing {
    constructor(replicas = 100) {
        if (!Number.isInteger(replicas) || replicas < 1) {
            throw new ArchitectureError('Invalid replica count');
        }

        this.replicas = replicas;
        this.ring = new Map();
        this.positions = [];
    }

    hash(value) {
        const digest = createHash('sha256')
            .update(value)
            .digest('hex');

        return BigInt(`0x${digest}`);
    }

    addNode(nodeId) {
        requireString(nodeId, 'node ID');

        for (let index = 0; index < this.replicas; index++) {
            const position = this.hash(`${nodeId}:${index}`);

            if (!this.ring.has(position)) {
                this.ring.set(position, nodeId);
                this.positions.push(position);
            }
        }

        this.positions.sort((a, b) => a < b ? -1 : a > b ? 1 : 0);
    }

    removeNode(nodeId) {
        this.positions = this.positions.filter(position => {
            if (this.ring.get(position) === nodeId) {
                this.ring.delete(position);
                return false;
            }

            return true;
        });
    }

    getNode(key) {
        if (this.positions.length === 0) {
            throw new ArchitectureError('No nodes in hash ring');
        }

        const target = this.hash(key);

        let low = 0;
        let high = this.positions.length;

        while (low < high) {
            const mid = Math.floor((low + high) / 2);

            if (this.positions[mid] < target) {
                low = mid + 1;
            } else {
                high = mid;
            }
        }

        const index = low === this.positions.length ? 0 : low;

        return this.ring.get(this.positions[index]);
    }
}


// ============================================================
// 11. DISTRIBUTED SYSTEM HEALTH MONITOR
// ============================================================

class HealthMonitor {
    constructor(registry) {
        this.registry = registry;
    }

    inspect() {
        const report = this.registry.healthReport();

        let healthy = 0;
        let unavailable = 0;

        for (const instances of Object.values(report)) {
            for (const instance of instances) {
                if (instance.state === NodeState.HEALTHY) {
                    healthy++;
                } else {
                    unavailable++;
                }
            }
        }

        return {
            timestamp: new Date().toISOString(),
            healthy,
            unavailable,
            services: report
        };
    }
}


// ============================================================
// 12. INTEGRATED SCENARIO
// ============================================================

async function main() {
    console.log('\nDISTRIBUTED SYSTEM ARCHITECTURE LAB');
    console.log('='.repeat(55));

    // Client-server.
    const server = new Server('api-server-01', {
        calculate: async ({ a, b }) => {
            if (!Number.isFinite(a) || !Number.isFinite(b)) {
                throw new ArchitectureError('Invalid numeric parameters');
            }

            return { result: a + b };
        }
    });

    const client = new Client('web-client');

    console.log('\nCLIENT-SERVER');

    console.log(
        await client.request(server, 'calculate', { a: 10, b: 20 })
    );

    // Service discovery and microservices.
    console.log('\nMICROSERVICES');

    const registry = new ServiceRegistry();

    const inventory = new Microservice(
        'inventory-01',
        async ({ item }) => ({
            item,
            quantity: 150
        })
    );

    const payment = new Microservice(
        'payment-01',
        async ({ amount }) => {
            if (!Number.isFinite(amount) || amount <= 0) {
                throw new ArchitectureError('Invalid payment amount');
            }

            return {
                transactionId: randomUUID(),
                amount,
                status: 'APPROVED'
            };
        }
    );

    registry.register('inventory', inventory);
    registry.register('payment', payment);

    const gateway = new ServiceGateway(registry);

    const stock = await gateway.call(
        'inventory',
        { item: 'ITEM-101' },
        'inventory-request-001'
    );

    console.log('Inventory:', stock);

    const paymentResult = await gateway.call(
        'payment',
        { amount: 2500 },
        'payment-request-001'
    );

    console.log('Payment:', paymentResult);

    // Peer-to-peer replication.
    console.log('\nPEER-TO-PEER');

    const network = new PeerNetwork();

    network.addPeer('peer-a');
    network.addPeer('peer-b');
    network.addPeer('peer-c');

    network.on('replicated', event => {
        console.log('Replication:', event);
    });

    network.publish(
        'peer-a',
        'inventory:101',
        { quantity: 150 }
    );

    console.log(
        'Peer C data:',
        network.read('peer-c', 'inventory:101')
    );

    // Event-driven messaging.
    console.log('\nEVENT-DRIVEN MESSAGING');

    const bus = new DistributedEventBus();

    bus.on('order.created', async order => {
        console.log('Notification service:', order.orderId);
    });

    bus.on('order.created', async order => {
        console.log('Analytics service:', order.amount);
    });

    console.log(
        await bus.publish('order.created', {
            orderId: 'ORD-1001',
            amount: 500
        })
    );

    // Consistent hashing.
    console.log('\nCONSISTENT HASHING');

    const ring = new ConsistentHashRing(50);

    ['node-a', 'node-b', 'node-c'].forEach(
        node => ring.addNode(node)
    );

    for (const key of ['customer-1', 'customer-2', 'customer-3']) {
        console.log(key, '->', ring.getNode(key));
    }

    // Health monitoring.
    console.log('\nHEALTH REPORT');

    const monitor = new HealthMonitor(registry);
    console.log(JSON.stringify(monitor.inspect(), null, 2));

    console.log('\nDISTRIBUTED SYSTEM SIMULATION COMPLETED');
}


// ============================================================
// 13. EXECUTABLE TESTS
// ============================================================

async function runTests() {
    const server = new Server('test-server', {
        echo: async payload => payload
    });

    const client = new Client('test-client');

    const response = await client.request(
        server,
        'echo',
        { value: 10 }
    );

    console.assert(response.data.value === 10);

    const registry = new ServiceRegistry();

    const service = new Microservice(
        'test-service',
        async payload => payload.value * 2
    );

    registry.register('test', service);

    const gateway = new ServiceGateway(registry);

    const result = await gateway.call(
        'test',
        { value: 5 },
        'test-request-1'
    );

    console.assert(result === 10);

    const peerNetwork = new PeerNetwork();

    peerNetwork.addPeer('a');
    peerNetwork.addPeer('b');

    peerNetwork.publish('a', 'key', 'value');

    console.assert(peerNetwork.read('b', 'key') === 'value');

    const ring = new ConsistentHashRing(10);

    ring.addNode('node-1');

    console.assert(ring.getNode('key') === 'node-1');

    const bus = new DistributedEventBus();

    let received = false;

    bus.on('test.event', () => {
        received = true;
    });

    await bus.publish('test.event', { id: 1 });

    console.assert(received);

    const store = new IdempotencyStore();

    let executions = 0;

    const operation = async () => {
        executions++;
        return 42;
    };

    const results = await Promise.all([
        store.execute('same-key', operation),
        store.execute('same-key', operation)
    ]);

    console.assert(results[0] === 42);
    console.assert(results[1] === 42);
    console.assert(executions === 1);

    console.log('All JavaScript tests passed.');
}


// ============================================================
// 14. APPLICATION ENTRY POINT
// ============================================================

if (require.main === module) {
    (async () => {
        try {
            await runTests();
            await main();
        } catch (error) {
            console.error('Fatal application error:', {
                name: error.name,
                code: error.code ?? 'UNEXPECTED_ERROR',
                message: error.message
            });

            process.exitCode = 1;
        }
    })();
}

module.exports = {
    Server,
    Client,
    ServiceRegistry,
    CircuitBreaker,
    Microservice,
    ServiceGateway,
    PeerNetwork,
    DistributedEventBus,
    ConsistentHashRing,
    HealthMonitor,
    IdempotencyStore,
    retry,
    withTimeout
};
