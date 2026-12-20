import java.util.*;
import java.util.concurrent.*;
import java.util.concurrent.atomic.AtomicLong;

/* Day 116: Java worker pool and atomic shared counter. */
class Day116ConcurrencyAndParallelismAdvanced {
    static final class CounterTask implements Runnable {
        final AtomicLong counter;
        final int increments;
        CounterTask(AtomicLong counter, int increments) {
            this.counter = counter;
            this.increments = increments;
        }
        public void run() {
            for (int i = 0; i < increments; i++) counter.incrementAndGet();
        }
    }

    static long calculateJob(int jobId) {
        long total = 0;
        for (int value = jobId * 100; value < jobId * 100 + 100; value++)
            total += value;
        return total;
    }

    public static void main(String[] args) throws InterruptedException, ExecutionException {
        int workerCount = 4, increments = 50000;
        AtomicLong counter = new AtomicLong();
        ExecutorService pool = Executors.newFixedThreadPool(workerCount);
        try {
            List<Future<?>> futures = new ArrayList<>();
            long start = System.nanoTime();
            for (int i = 0; i < workerCount; i++)
                futures.add(pool.submit(new CounterTask(counter, increments)));
            for (Future<?> future : futures) future.get();
            double seconds = (System.nanoTime() - start) / 1_000_000_000.0;
            long expected = (long) workerCount * increments;
            if (counter.get() != expected) throw new AssertionError("Counter invariant failed");
            System.out.println("Threads: " + workerCount + ", counter: " +
                    counter.get() + ", expected: " + expected);
            System.out.printf("Elapsed seconds: %.6f%n", seconds);

            List<Callable<Long>> jobs = new ArrayList<>();
            for (int id = 1; id <= 6; id++) {
                final int jobId = id;
                jobs.add(() -> calculateJob(jobId));
            }
            System.out.println("Independent job results: " + pool.invokeAll(jobs).stream()
                    .map(future -> {
                        try { return future.get(); }
                        catch (Exception error) { throw new RuntimeException(error); }
                    }).toList());
        } finally {
            pool.shutdown();
            if (!pool.awaitTermination(5, TimeUnit.SECONDS)) pool.shutdownNow();
        }
    }
}
