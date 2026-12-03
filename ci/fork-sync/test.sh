#!/bin/sh
# Regression tests use temporary local bare repositories; no network or credentials.
set -eu
here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_TERMINAL_PROMPT=0
export GIT_AUTHOR_NAME=Fixture GIT_AUTHOR_EMAIL=fixture@example.invalid
export GIT_COMMITTER_NAME=Fixture GIT_COMMITTER_EMAIL=fixture@example.invalid
unset FORK_WRITE_TOKEN
up="$root/upstream.git"
fork="$root/fork.git"
git init -q --bare -b main "$up"
git init -q --bare -b main "$fork"
git init -q -b main "$root/edit"
cd "$root/edit"
printf '%s\n' original > common
git add common
git commit -qm base
git push -q "$up" HEAD:refs/heads/main
git push -q "$fork" HEAD:refs/heads/main HEAD:refs/heads/downstream
git branch downstream

plan() { sh "$here/plan.sh" "$up" "$fork" "$root/$1"; }
publish() { sh "$here/publish.sh" "$root/$1" "$fork"; }
ref() { git --git-dir="$1" rev-parse "refs/heads/$2"; }
absent() { ! git --git-dir="$fork" show-ref --verify --quiet "$1"; }

plan noop
publish noop
test ! -e "$root/noop/update.bundle"

# A downstream edit must survive a non-overlapping upstream edit.
git switch -q downstream
printf '%s\n' ours > fork-only
git add fork-only
git commit -qm downstream
original_down=$(git rev-parse HEAD)
git push -q "$fork" HEAD:refs/heads/downstream
git switch -q main
printf '%s\n' theirs > upstream-only
git add upstream-only
git commit -qm upstream
official=$(git rev-parse HEAD)
git tag v-fixture
git push -q "$up" HEAD:refs/heads/main HEAD:refs/heads/dev refs/tags/v-fixture
plan clean
publish clean
test "$(ref "$fork" main)" = "$official"
merged=$(ref "$fork" downstream)
test "$(git --git-dir="$fork" rev-parse "$merged^1")" = "$original_down"
test "$(git --git-dir="$fork" rev-parse "$merged^2")" = "$official"
test "$(git --git-dir="$fork" show "$merged:fork-only")" = ours
test "$(git --git-dir="$fork" show "$merged:upstream-only")" = theirs
absent refs/tags/v-fixture
absent refs/heads/dev
plan repeat
publish repeat
test ! -e "$root/repeat/update.bundle"
test "$(ref "$fork" downstream)" = "$merged"

# A conflict updates just the mirror; a retry must not reset downstream.
git fetch -q "$fork" refs/heads/downstream
git switch -q downstream
git merge -q --ff-only FETCH_HEAD
printf '%s\n' local > common
git commit -qam 'local conflicting edit'
git push -q "$fork" HEAD:refs/heads/downstream
conflicting=$(git rev-parse HEAD)
git switch -q main
printf '%s\n' external > common
git commit -qam 'upstream conflicting edit'
git push -q "$up" HEAD:refs/heads/main
plan conflict
if publish conflict; then echo 'Expected a conflict' >&2; exit 1; fi
test "$(cat "$root/conflict/conflicts")" = common
test "$(ref "$fork" main)" = "$(ref "$up" main)"
test "$(ref "$fork" downstream)" = "$conflicting"
plan unresolved
if publish unresolved; then echo 'Expected the unresolved conflict' >&2; exit 1; fi
test ! -e "$root/unresolved/update.bundle"

# Resolve on the working branch and check the next run is a no-op.
git switch -q downstream
if git merge --no-edit main; then echo 'Missing fixture conflict' >&2; exit 1; fi
printf '%s\n' resolved > common
git add common
git commit -qm 'resolve upstream merge'
git push -q "$fork" HEAD:refs/heads/downstream
plan resolved
publish resolved
test ! -e "$root/resolved/update.bundle"

# If a human pushes between planning and publishing, both refs stay intact.
git switch -q main
printf '%s\n' later > upstream-only
git commit -qam 'later upstream change'
git push -q "$up" HEAD:refs/heads/main
plan race
before_race=$(ref "$fork" main)
git switch -q downstream
printf '%s\n' human > fork-only
git commit -qam 'concurrent downstream change'
git push -q "$fork" HEAD:refs/heads/downstream
human=$(git rev-parse HEAD)
if publish race; then echo 'Concurrent push should have won' >&2; exit 1; fi
test "$(ref "$fork" main)" = "$before_race"
test "$(ref "$fork" downstream)" = "$human"
plan fresh
publish fresh
test "$(ref "$fork" main)" = "$(ref "$up" main)"
git --git-dir="$fork" merge-base --is-ancestor "$human" "$(ref "$fork" downstream)"

# An upstream history rewrite must leave the mirror untouched.
before_rewrite=$(ref "$fork" main)
git --git-dir="$up" update-ref refs/heads/main "$(git rev-list --max-parents=0 main)"
if plan rewritten; then echo 'Expected a rejected upstream rewrite' >&2; exit 1; fi
test "$(ref "$fork" main)" = "$before_rewrite"
echo 'Passed: no-op, clean merge, branch filtering, conflict, recovery, concurrent push and rewritten history.'
