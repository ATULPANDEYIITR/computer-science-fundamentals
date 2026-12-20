#include <algorithm>
#include <iostream>
#include <map>
#include <stdexcept>
#include <string>
#include <vector>
using namespace std;

/* Day 117: process descriptor checks and a simple first-fit arena model. */
struct FileResource { string path; bool readable; bool writable; };
class Process {
    map<string, FileResource> files;
    map<int, pair<string, string>> descriptors;
    int nextFd = 3;
public:
    int pid;
    string state = "RUNNING";
    Process(int processId, const vector<FileResource>& resources) : pid(processId) {
        if (pid <= 0) throw invalid_argument("PID must be positive");
        for (const auto& file : resources) files[file.path] = file;
    }
    int openFile(const string& path, const string& mode) {
        if (state != "RUNNING") throw logic_error("Process is not running");
        if (mode != "r" && mode != "w" && mode != "rw")
            throw invalid_argument("Unsupported open mode");
        if (!files.count(path)) throw out_of_range("Unknown file");
        const auto& file = files.at(path);
        if ((mode.find('r') != string::npos && !file.readable) ||
            (mode.find('w') != string::npos && !file.writable))
            throw runtime_error("Access denied for " + path);
        int fd = nextFd++;
        descriptors[fd] = {path, mode};
        return fd;
    }
    void closeFd(int fd) {
        if (!descriptors.erase(fd)) throw out_of_range("Invalid file descriptor");
    }
    void signal(const string& name) {
        if (name != "SIGTERM" && name != "SIGINT")
            throw invalid_argument("Unsupported simulated signal");
        if (state == "RUNNING") state = "TERMINATING";
    }
};

class FirstFitArena {
    vector<pair<int, int>> freeBlocks; // address, size
    map<int, int> allocated;
public:
    explicit FirstFitArena(int size) {
        if (size <= 0) throw invalid_argument("Arena size must be positive");
        freeBlocks.push_back({0, size});
    }
    int allocate(int request) {
        if (request <= 0) throw invalid_argument("Request must be positive");
        for (size_t i = 0; i < freeBlocks.size(); ++i) {
            auto [address, length] = freeBlocks[i];
            if (length >= request) {
                freeBlocks.erase(freeBlocks.begin() + static_cast<long>(i));
                if (length > request)
                    freeBlocks.insert(freeBlocks.begin() + static_cast<long>(i),
                                      {address + request, length - request});
                allocated[address] = request;
                return address;
            }
        }
        throw bad_alloc();
    }
    void release(int address) {
        auto item = allocated.find(address);
        if (item == allocated.end()) throw out_of_range("Unknown allocation");
        freeBlocks.push_back({address, item->second});
        allocated.erase(item);
        sort(freeBlocks.begin(), freeBlocks.end());
        vector<pair<int, int>> merged;
        for (auto block : freeBlocks) {
            if (!merged.empty() && merged.back().first + merged.back().second == block.first)
                merged.back().second += block.second;
            else merged.push_back(block);
        }
        freeBlocks = merged;
    }
    const vector<pair<int, int>>& free() const { return freeBlocks; }
};

int main() {
    try {
        Process process(1201, {
            {"/data/report.txt", true, false},
            {"/data/private.key", false, false}
        });
        int fd = process.openFile("/data/report.txt", "r");
        cout << "Process " << process.pid << " opened descriptor " << fd << '\\n';
        process.closeFd(fd);
        try { process.openFile("/data/private.key", "r"); }
        catch (const exception& error) { cout << "Expected access check: " << error.what() << '\\n'; }
        process.signal("SIGTERM");
        cout << "Process state: " << process.state << '\\n';

        FirstFitArena arena(128);
        int a = arena.allocate(32), b = arena.allocate(24);
        arena.release(a); arena.release(b);
        cout << "Coalesced free blocks:";
        for (auto block : arena.free())
            cout << " [" << block.first << ", " << block.second << "]";
        cout << '\\n';
    } catch (const exception& error) {
        cerr << "Systems programming lab error: " << error.what() << '\\n';
        return 1;
    }
}
