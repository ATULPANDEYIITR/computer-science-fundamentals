#include <algorithm>
#include <iostream>
#include <list>
#include <map>
#include <stdexcept>
#include <string>
#include <vector>
using namespace std;

/*
 * Day 108: Database internals.
 * Demonstrates pages, an LRU buffer pool, write-ahead logging and redo.
 * This is an in-memory teaching model, not a real database storage engine.
 */
struct Page {
    int pageId;
    vector<string> rows;
    long long lsn = 0;
};
struct WALRecord {
    long long lsn;
    int txId;
    int pageId;
    vector<string> payload;
};

class BufferPool {
    size_t capacity;
    list<int> lru; // front = least recently used
    map<int, Page> frames;
public:
    int hits = 0, misses = 0, evictions = 0;

    explicit BufferPool(size_t limit) : capacity(limit) {
        if (capacity == 0) throw invalid_argument("Capacity must be positive");
    }
    Page get(int id, const map<int, Page>& disk) {
        auto cached = frames.find(id);
        if (cached != frames.end()) {
            ++hits;
            lru.remove(id);
            lru.push_back(id);
            return cached->second;
        }
        ++misses;
        auto stored = disk.find(id);
        if (stored == disk.end()) throw out_of_range("Unknown page");
        if (frames.size() == capacity) {
            frames.erase(lru.front());
            lru.pop_front();
            ++evictions;
        }
        frames[id] = stored->second;
        lru.push_back(id);
        return frames.at(id);
    }
    void put(const Page& page) {
        if (frames.count(page.pageId)) {
            frames[page.pageId] = page;
            lru.remove(page.pageId);
        } else if (frames.size() == capacity) {
            frames.erase(lru.front());
            lru.pop_front();
            ++evictions;
        }
        frames[page.pageId] = page;
        lru.push_back(page.pageId);
    }
    const map<int, Page>& allFrames() const { return frames; }
    void clear() { frames.clear(); lru.clear(); }
};

class StorageEngine {
    map<int, Page> disk;
    BufferPool buffer;
    vector<WALRecord> wal;
    long long nextLsn = 1;
    int nextTxId = 1;
    map<int, bool> committed;
public:
    StorageEngine(const vector<Page>& initial, size_t capacity)
        : buffer(capacity) {
        if (initial.empty()) throw invalid_argument("Initial pages required");
        for (const auto& page : initial) {
            if (page.pageId <= 0 || !disk.emplace(page.pageId, page).second)
                throw invalid_argument("Page IDs must be positive and unique");
        }
    }
    Page readPage(int id) { return buffer.get(id, disk); }
    int begin() { return nextTxId++; }

    void updatePage(int tx, int id, const vector<string>& rows) {
        if (committed[tx]) throw logic_error("Transaction already committed");
        if (!disk.count(id)) throw out_of_range("Unknown page");
        readPage(id);
        WALRecord entry{nextLsn++, tx, id, rows};
        wal.push_back(entry); // WAL record precedes the dirty buffer frame.
        buffer.put(Page{id, rows, entry.lsn});
    }
    void commit(int tx) {
        bool found = false;
        for (const auto& entry : wal) found = found || entry.txId == tx;
        if (!found) throw logic_error("No logged changes to commit");
        committed[tx] = true;
        // A real engine durably flushes its commit record before returning.
    }
    void flushPage(int id) {
        auto frame = buffer.allFrames().find(id);
        if (frame == buffer.allFrames().end()) return;
        long long durableLsn = 0;
        for (const auto& entry : wal) durableLsn = max(durableLsn, entry.lsn);
        if (durableLsn < frame->second.lsn)
            throw logic_error("WAL must be durable before data page");
        disk[id] = frame->second;
    }
    void crash() { buffer.clear(); }
    void recover() {
        for (const auto& entry : wal) {
            if (!committed[entry.txId]) continue;
            Page& current = disk.at(entry.pageId);
            if (entry.lsn > current.lsn)
                current = Page{entry.pageId, entry.payload, entry.lsn};
        }
    }
    vector<string> scan(const string& fragment) {
        vector<string> result;
        for (const auto& item : disk)
            for (const auto& row : readPage(item.first).rows)
                if (row.find(fragment) != string::npos) result.push_back(row);
        return result;
    }
    const Page& durablePage(int id) const { return disk.at(id); }
    const BufferPool& metrics() const { return buffer; }
};

int main() {
    try {
        StorageEngine engine({
            {1, {"customer: Ada", "customer: Lin"}, 0},
            {2, {"order: 100", "order: 101"}, 0},
            {3, {"order: 102", "invoice: 500"}, 0}
        }, 2);
        engine.readPage(1); engine.readPage(1);
        engine.readPage(2); engine.readPage(3);
        const auto& stats = engine.metrics();
        cout << "Buffer hits/misses/evictions: " << stats.hits << "/"
             << stats.misses << "/" << stats.evictions << '\\n';

        int tx = engine.begin();
        engine.updatePage(tx, 2, {"order: 100", "order: 101", "order: 102"});
        engine.commit(tx);
        engine.crash();
        engine.recover();
        cout << "Recovered page LSN: " << engine.durablePage(2).lsn << '\\n';
        for (const auto& row : engine.scan("Ada")) cout << row << '\\n';
    } catch (const exception& error) {
        cerr << "Database internals lab error: " << error.what() << '\\n';
        return 1;
    }
    return 0;
}
