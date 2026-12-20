# Version Control: Git Repositories, Commits, Branches, Merges and Pull Requests

## 1. Learning objectives
Version control records how a project changes over time. This lab models the central Git idea: commits form a directed acyclic graph (DAG), and branch names are movable references to commits. You will connect working-tree changes, staging, commits, branches, merges and pull-request review.

## 2. Repository areas
Git separates three useful areas:
- **Working tree:** files currently checked out and editable.
- **Index (staging area):** the proposed content for the next commit.
- **Repository database:** content-addressed objects and commit history.

A commit records a snapshot, metadata and parent relationship. A branch is a lightweight name pointing to a commit, not a separate copy of all files. HEAD identifies the current checkout context. A merge combines histories and may require conflict resolution.

## 3. Commit graph and collaboration
A commit points to zero or more parents. Ordinary commits have one parent; a merge commit commonly has two. A branch can move forward as new commits are created. A fast-forward merge moves a branch reference when its current tip is already an ancestor of the incoming tip. Otherwise, Git may need a merge commit or a rebase workflow.

A pull request is a collaboration and review workflow hosted by platforms such as GitHub. It is not itself a Git object. It provides a place to inspect diffs, discuss changes, run checks and decide whether a branch should be merged.

## 4. Demonstration
The programs create an initial commit, add commits to a feature branch, create a separate main-branch commit, compare ancestry and create a merge commit with two parents. The model stores commit identifiers and parent links; it does not implement Git's object hashing, packfiles, diff algorithms, rebase conflict machinery or network protocol.

## 5. Implementations
- Python: dictionaries, immutable commit records, branch references and ancestry traversal. Run: python day_113_version_control.py
- JavaScript: Map-backed object graph and branch pointer operations. Run: node day_113_version_control.js
- C++17: maps, sets and graph traversal. Compile: g++ -std=c++17 -O2 -Wall -Wextra day_113_version_control.cpp -o vcs_lab; run ./vcs_lab.
- Java 17: records, maps, parent traversal and immutable merge commits. Compile: javac day_113_version_control.java; run java Day113VersionControl.
- PostgreSQL: isolated cs_day113 schema for commit objects, parent links, branches and file changes. Run: psql -v ON_ERROR_STOP=1 -U postgres -d your_database -f day_113_version_control.sql.

## 6. Essential Git commands
    git init
    git status
    git add path/to/file
    git diff
    git diff --staged
    git commit -m "Describe the change"
    git switch -c feature/example
    git log --oneline --graph --decorate --all
    git fetch origin
    git rebase origin/main
    git merge feature/example
    git push -u origin feature/example
    git request-pull
The final command illustrates the native Git request-pull facility; GitHub pull requests are normally opened through the repository website or GitHub CLI. Inspect the diff and tests before merging. Avoid rewriting shared history unless the team agrees.

## 7. Safety and good practices
Commit small logical changes, use descriptive messages, protect the main branch, review diffs for secrets, avoid committing generated credentials, and use .gitignore for local artifacts. A commit is not automatically a backup: push important work to a remote and maintain independent backups. Never force-push shared branches without coordination.

## 8. Complexity
Ancestry traversal visits O(V + E) commit graph nodes and parent edges in the worst case. Git stores objects by content hash and reuses identical content; this simulation uses in-memory maps. Merge complexity depends on changed paths and conflict patterns, not only the count of commits.

## 9. Exercises
- Create a feature branch with two commits and inspect the graph.
- Move a branch ref and explain why no files are copied by the branch operation.
- Construct diverging main and feature histories and merge them.
- Identify the common ancestor of two commits.
- Discuss merge commit versus rebase and when each preserves useful context.
- Use a pull request to review a diff and CI result.

## 10. Learning outcomes
You can explain Git's working tree, index and object database; model commits as a DAG; interpret branches as references; understand merge ancestry; and use pull requests as a review workflow.