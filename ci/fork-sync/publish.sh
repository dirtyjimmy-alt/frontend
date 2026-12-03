#!/bin/sh
# Apply only ordinary fast-forward ref updates. A concurrent human push wins.
set -eu
plan=$(cd "$1" && pwd)
destination=$2
test -s "$plan/upstream-head"
if [ -f "$plan/update.bundle" ]; then
    work=$(mktemp -d)
    trap 'rm -rf "$work"' EXIT
    git init -q --bare "$work/repo.git"
    cd "$work/repo.git"
    git config core.hooksPath /dev/null
    # Limit the token to the authenticated push. It never appears in a URL.
    if [ -n "${FORK_WRITE_TOKEN:-}" ]; then
        case "$destination" in
            https://github.com/dirtyjimmy-alt/frontend.git) ;;
            *) echo "Unexpected authenticated push destination" >&2; exit 1 ;;
        esac
        cat > "$work/askpass" <<'ASKPASS'
#!/bin/sh
case "$1" in
    Username*) printf '%s\n' x-access-token ;;
    Password*) printf '%s\n' "$FORK_WRITE_TOKEN" ;;
    *) exit 1 ;;
esac
ASKPASS
        chmod 700 "$work/askpass"
        GIT_ASKPASS="$work/askpass"
        export GIT_ASKPASS
    fi
    GIT_TERMINAL_PROMPT=0
    export GIT_TERMINAL_PROMPT
    set --
    git bundle list-heads "$plan/update.bundle" > "$work/heads"
    while read -r sha ref; do
        case "$ref" in
            refs/heads/proposed-main) target=main ;;
            refs/heads/proposed-downstream) target=downstream ;;
            *) echo "Unexpected ref in bundle: $ref" >&2; exit 1 ;;
        esac
        git fetch -q --no-tags --no-recurse-submodules "$plan/update.bundle" "$ref:refs/sync/$target"
        test "$(git rev-parse "refs/sync/$target")" = "$sha"
        set -- "$@" "refs/sync/$target:refs/heads/$target"
    done < "$work/heads"
    test "$#" -gt 0
    git -c credential.helper= -c push.followTags=false push --atomic --porcelain "$destination" "$@"
elif [ ! -s "$plan/conflicts" ]; then
    echo "Fork main is current and downstream already contains it."
fi
if [ -s "$plan/conflicts" ]; then
    echo "Downstream was not changed. Resolve the following paths on downstream:" >&2
    cat "$plan/conflicts" >&2
    exit 1
fi
