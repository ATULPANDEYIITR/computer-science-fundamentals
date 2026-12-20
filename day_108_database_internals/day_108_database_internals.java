import java.util.*;

/*
 * Day 108: Database internals.
 * Models storage pages, LRU buffer frames, WAL records and redo recovery.
 * All storage is in memory; this is not a production database.
 */
class Day108DatabaseInternals {
    static final class Page {
        final int pageId;
        final List<String> rows;
        final long lsn;
        Page(int id, List<String> rows, long lsn) {
            if (id <= 0) throw new IllegalArgumentException("Page ID must be positive");
            this.pageId = id;
            this.rows = List.copyOf(rows);
            this.lsn = lsn;
        }
        public String toString() {
            return "Page{id=" + pageId + ", lsn=" + lsn + ", rows=" + rows + "}";
        }
    }
    static final class WALRecord {
        final long lsn;
        final int txId, pageId;
        final List<String> payload;
        WALRecord(long lsn, int txId, int pageId, List<String> rows) {
            this.lsn = lsn; this.txId = txId; this.pageId = pageId;
            this.payload = List.copyOf(rows);
        }
    }
    static final class BufferPool {
        final int capacity;
        final LinkedHashMap<Integer, Page> frames =
                new LinkedHashMap<>(16, 0.75f, true);
        int hits, misses, evictions;
        BufferPool(int capacity) {
            if (capacity < 1) throw new IllegalArgumentException("Capacity must be positive");
            this.capacity = capacity;
        }
        Page get(int id, Map<Integer, Page> disk) {
            Page cached = frames.get(id);
            if (cached != null) { hits++; return cached; }
            misses++;
            Page stored = disk.get(id);
            if (stored == null) throw new NoSuchElementException("Unknown page " + id);
            if (frames.size() == capacity) {
                Integer oldest = frames.keySet().iterator().next();
                frames.remove(oldest); evictions++;
            }
            frames.put(id, stored);
            return stored;
        }
        void put(Page page) {
            if (!frames.containsKey(page.pageId) && frames.size() == capacity) {
                Integer oldest = frames.keySet().iterator().next();
                frames.remove(oldest); evictions++;
            }
            frames.put(page.pageId, page);
        }
    }
    static final class StorageEngine {
        final Map<Integer, Page> disk = new TreeMap<>();
        final BufferPool buffer;
        final List<WALRecord> wal = new ArrayList<>();
        final Set<Integer> committed = new HashSet<>();
        long nextLsn = 1;
        int nextTxId = 1;

        StorageEngine(List<Page> initial, int capacity) {
            if (initial.isEmpty()) throw new IllegalArgumentException("Initial pages required");
            for (Page page : initial) {
                if (disk.putIfAbsent(page.pageId, page) != null)
                    throw new IllegalArgumentException("Duplicate page ID");
            }
            buffer = new BufferPool(capacity);
        }
        Page readPage(int id) { return buffer.get(id, disk); }
        int begin() { return nextTxId++; }
        void updatePage(int tx, int id, List<String> rows) {
            if (committed.contains(tx)) throw new IllegalStateException("Already committed");
            if (!disk.containsKey(id)) throw new NoSuchElementException("Unknown page");
            readPage(id);
            WALRecord record = new WALRecord(nextLsn++, tx, id, rows);
            wal.add(record); // log first, modify the buffer frame second
            buffer.put(new Page(id, rows, record.lsn));
        }
        void commit(int tx) {
            if (wal.stream().noneMatch(record -> record.txId == tx))
                throw new IllegalStateException("No logged changes");
            committed.add(tx);
            // Production engines flush a commit record before acknowledging COMMIT.
        }
        void flushPage(int id) {
            Page page = buffer.frames.get(id);
            if (page == null) return;
            long durableLsn = wal.stream().mapToLong(record -> record.lsn).max().orElse(0);
            if (durableLsn < page.lsn) throw new IllegalStateException("WAL-before-data violation");
            disk.put(id, page);
        }
        void crash() { buffer.frames.clear(); }
        void recover() {
            for (WALRecord record : wal) {
                if (!committed.contains(record.txId)) continue;
                Page current = disk.get(record.pageId);
                if (record.lsn > current.lsn)
                    disk.put(record.pageId, new Page(record.pageId, record.payload, record.lsn));
            }
        }
        List<String> scan(String fragment) {
            List<String> result = new ArrayList<>();
            for (int id : disk.keySet())
                for (String row : readPage(id).rows)
                    if (row.contains(fragment)) result.add(row);
            return result;
        }
    }
    public static void main(String[] args) {
        StorageEngine engine = new StorageEngine(List.of(
                new Page(1, List.of("customer: Ada", "customer: Lin"), 0),
                new Page(2, List.of("order: 100", "order: 101"), 0),
                new Page(3, List.of("order: 102", "invoice: 500"), 0)
        ), 2);
        engine.readPage(1); engine.readPage(1);
        engine.readPage(2); engine.readPage(3);
        System.out.printf("Buffer hits/misses/evictions: %d/%d/%d%n",
                engine.buffer.hits, engine.buffer.misses, engine.buffer.evictions);
        int tx = engine.begin();
        engine.updatePage(tx, 2, List.of("order: 100", "order: 101", "order: 102"));
        engine.commit(tx);
        engine.crash();
        engine.recover();
        System.out.println("Recovered page: " + engine.disk.get(2));
        System.out.println("Predicate scan: " + engine.scan("Ada"));
        try {
            new BufferPool(0);
        } catch (IllegalArgumentException expected) {
            System.out.println("Expected validation: " + expected.getMessage());
        }
    }
}
