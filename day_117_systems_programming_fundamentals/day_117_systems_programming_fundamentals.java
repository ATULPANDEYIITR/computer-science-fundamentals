import java.util.*;

/* Day 117: process file descriptors, access checks and a first-fit allocator. */
class Day117SystemsProgrammingFundamentals {
    record FileResource(String path, boolean readable, boolean writable) {}
    static final class Process {
        final int pid;
        final Map<String, FileResource> files = new HashMap<>();
        final Map<Integer, String> descriptors = new HashMap<>();
        int nextFd = 3;
        String state = "RUNNING";
        Process(int pid, List<FileResource> resources) {
            if (pid <= 0) throw new IllegalArgumentException("PID must be positive");
            this.pid = pid;
            resources.forEach(file -> files.put(file.path(), file));
        }
        int openFile(String path, String mode) {
            if (!state.equals("RUNNING")) throw new IllegalStateException("Process is not running");
            if (!List.of("r", "w", "rw").contains(mode) || !files.containsKey(path))
                throw new IllegalArgumentException("Invalid mode or file");
            FileResource file = files.get(path);
            if ((mode.contains("r") && !file.readable()) ||
                    (mode.contains("w") && !file.writable()))
                throw new SecurityException("Access denied for " + path);
            int fd = nextFd++;
            descriptors.put(fd, path + ":" + mode);
            return fd;
        }
        void close(int fd) {
            if (descriptors.remove(fd) == null) throw new IllegalArgumentException("Invalid descriptor");
        }
        void signal(String name) {
            if (!List.of("SIGTERM", "SIGINT").contains(name))
                throw new IllegalArgumentException("Unsupported simulated signal");
            if (state.equals("RUNNING")) state = "TERMINATING";
        }
    }

    static final class FirstFitArena {
        static final class Block {
            int start, size;
            Block(int start, int size) { this.start = start; this.size = size; }
            public String toString() { return "[" + start + ", " + size + "]"; }
        }
        final List<Block> free = new ArrayList<>();
        final Map<Integer, Integer> used = new HashMap<>();
        FirstFitArena(int size) {
            if (size <= 0) throw new IllegalArgumentException("Arena size must be positive");
            free.add(new Block(0, size));
        }
        int allocate(int request) {
            if (request <= 0) throw new IllegalArgumentException("Request must be positive");
            for (int i = 0; i < free.size(); i++) {
                Block block = free.get(i);
                if (block.size >= request) {
                    free.remove(i);
                    if (block.size > request)
                        free.add(i, new Block(block.start + request, block.size - request));
                    used.put(block.start, request);
                    return block.start;
                }
            }
            throw new OutOfMemoryError("No free block is large enough");
        }
        void release(int address) {
            Integer size = used.remove(address);
            if (size == null) throw new IllegalArgumentException("Unknown allocation");
            free.add(new Block(address, size));
            free.sort(Comparator.comparingInt(block -> block.start));
            List<Block> merged = new ArrayList<>();
            for (Block block : free) {
                if (!merged.isEmpty()) {
                    Block last = merged.get(merged.size() - 1);
                    if (last.start + last.size == block.start) {
                        last.size += block.size;
                        continue;
                    }
                }
                merged.add(new Block(block.start, block.size));
            }
            free.clear();
            free.addAll(merged);
        }
    }

    public static void main(String[] args) {
        Process process = new Process(1201, List.of(
                new FileResource("/data/report.txt", true, false),
                new FileResource("/data/private.key", false, false)
        ));
        int fd = process.openFile("/data/report.txt", "r");
        System.out.println("Process " + process.pid + " opened descriptor " + fd);
        process.close(fd);
        try {
            process.openFile("/data/private.key", "r");
        } catch (SecurityException expected) {
            System.out.println("Expected access check: " + expected.getMessage());
        }
        process.signal("SIGTERM");
        System.out.println("Process state: " + process.state);

        FirstFitArena arena = new FirstFitArena(128);
        int first = arena.allocate(32), second = arena.allocate(24);
        arena.release(first); arena.release(second);
        System.out.println("Coalesced free blocks: " + arena.free);
    }
}
