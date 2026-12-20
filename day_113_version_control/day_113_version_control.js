"use strict";

/* Day 113: simplified Git commit DAG and movable branch references. */
class Repository {
    constructor() {
        this.commits = new Map();
        this.branches = new Map();
        this.head = null;
    }

    addCommit(id, message, parents = []) {
        if (!id || this.commits.has(id) || !message.trim()) {
            throw new Error("Commit ID must be new and message non-empty");
        }
        if (!parents.every(parent => this.commits.has(parent))) {
            throw new Error("Every parent commit must already exist");
        }
        this.commits.set(id, Object.freeze({id, message, parents: [...parents]}));
    }

    createBranch(name, commitId) {
        if (!name || this.branches.has(name) || !this.commits.has(commitId)) {
            throw new Error("Invalid or duplicate branch");
        }
        this.branches.set(name, commitId);
    }

    commitOn(branch, id, message) {
        if (!this.branches.has(branch)) throw new Error("Unknown branch");
        this.addCommit(id, message, [this.branches.get(branch)]);
        this.branches.set(branch, id);
    }

    isAncestor(ancestor, descendant) {
        if (!this.commits.has(ancestor) || !this.commits.has(descendant)) {
            throw new Error("Unknown commit");
        }
        const pending = [descendant];
        const visited = new Set();
        while (pending.length) {
            const current = pending.pop();
            if (current === ancestor) return true;
            if (visited.has(current)) continue;
            visited.add(current);
            pending.push(...this.commits.get(current).parents);
        }
        return false;
    }

    merge(target, source, mergeId) {
        if (!this.branches.has(target) || !this.branches.has(source)) {
            throw new Error("Unknown branch");
        }
        const targetTip = this.branches.get(target);
        const sourceTip = this.branches.get(source);
        if (this.isAncestor(sourceTip, targetTip)) return;
        this.addCommit(mergeId, "Merge " + source + " into " + target,
            [targetTip, sourceTip]);
        this.branches.set(target, mergeId);
    }
}

const repo = new Repository();
repo.addCommit("c1", "Initial project");
repo.createBranch("main", "c1");
repo.commitOn("main", "c2", "Add API contract");
repo.createBranch("feature/report", "c2");
repo.commitOn("feature/report", "c3", "Implement report export");
repo.commitOn("main", "c4", "Update documentation");
console.log("Feature based on main:", repo.isAncestor("c2", "c3"));
console.log("Main contains feature tip:", repo.isAncestor("c3", "c4"));
repo.merge("main", "feature/report", "c5");
console.log("Main after merge:", repo.branches.get("main"));
console.log("Merge parents:", repo.commits.get("c5").parents);
