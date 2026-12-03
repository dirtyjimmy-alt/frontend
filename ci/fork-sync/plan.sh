#!/bin/sh
# Fetch and merge public refs in Dagger. This step has no push credentials.
set -eu
upstream=$1
fork=$2
output=$3
mkdir -p "$output"
output=$(cd "$output" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
git init -q "$work/repo"
cd "$work/repo"
git config core.hooksPath /dev/null
git config user.name "github-actions[bot]"
git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
git fetch -q --no-tags --no-recurse-submodules "$upstream" refs/heads/main:refs/sync/upstream
git fetch -q --no-tags --no-recurse-submodules "$fork" refs/heads/main:refs/sync/mirror refs/heads/downstream:refs/sync/work
incoming=$(git rev-parse refs/sync/upstream)
mirror=$(git rev-parse refs/sync/mirror)
working=$(git rev-parse refs/sync/work)
printf 'Upstream main %s\nFork main %s\nDownstream %s\n' "$incoming" "$mirror" "$working"
if ! git merge-base --is-ancestor "$mirror" "$incoming"; then
    echo "Fork main cannot fast-forward to upstream main. Inspect the histories before resuming." >&2
    exit 1
fi

# Bundle only the refs that change. An empty plan needs no write to GitHub.
set --
if [ "$mirror" != "$incoming" ]; then
    git update-ref refs/heads/proposed-main "$incoming"
    set -- "$@" refs/heads/proposed-main
fi
if ! git merge-base --is-ancestor "$incoming" "$working"; then
    git checkout -q --detach "$working"
    if git merge --ff --no-edit -m "Merge remnawave/main into downstream" "$incoming"; then
        git update-ref refs/heads/proposed-downstream HEAD
        set -- "$@" refs/heads/proposed-downstream
    else
        git diff --name-only --diff-filter=U > "$output/conflicts"
        if [ ! -s "$output/conflicts" ]; then
            echo "Git merge failed before producing a conflict list." >&2
            exit 1
        fi
    fi
fi
if [ "$#" -gt 0 ]; then
    git bundle create "$output/update.bundle" "$@"
fi
# The marker also makes a no-op plan exportable as a directory.
printf '%s\n' "$incoming" > "$output/upstream-head"
