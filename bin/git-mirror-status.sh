#!/usr/bin/env bash

# Compare two git remotes of a mirrored repo (branches, tags, local position)
# Usage: git-mirror-status.sh [-n|--no-fetch] [remote-a] [remote-b]
#   remotes default to the first two configured on the repo
#   -n  skip fetching; compare whatever is already in refs/remotes (tags skipped)

set -uo pipefail

FETCH=1
case "${1:-}" in
    -n|--no-fetch) FETCH=0; shift ;;
    -h|--help) sed -n '3,7p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
esac

if ! git rev-parse --git-dir >/dev/null 2>&1; then
    echo "Error: not inside a git repository" >&2
    exit 1
fi

remotes=$(git remote)
A="${1:-$(echo "$remotes" | sed -n 1p)}"
B="${2:-$(echo "$remotes" | sed -n 2p)}"

if [ -z "$A" ] || [ -z "$B" ] || [ "$A" = "$B" ]; then
    echo "Error: need two distinct remotes. Configured: $(echo "$remotes" | tr '\n' ' ')" >&2
    exit 1
fi

for r in "$A" "$B"; do
    if ! git remote get-url "$r" >/dev/null 2>&1; then
        echo "Error: no such remote: $r" >&2
        exit 1
    fi
done

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

echo "==> Remotes:"
printf '    %-12s %s\n' "$A" "$(git remote get-url "$A")"
printf '    %-12s %s\n' "$B" "$(git remote get-url "$B")"
echo ""

if [ "$FETCH" -eq 1 ]; then
    for r in "$A" "$B"; do
        if ! git fetch --quiet --prune "$r" "+refs/heads/*:refs/remotes/$r/*"; then
            echo "Error: fetch from $r failed" >&2
            exit 1
        fi
    done
fi

# ---- branches ----------------------------------------------------------
git for-each-ref --format='%(refname:strip=3)' "refs/remotes/$A/" | grep -v '^HEAD$' | sort > "$TMP/ba"
git for-each-ref --format='%(refname:strip=3)' "refs/remotes/$B/" | grep -v '^HEAD$' | sort > "$TMP/bb"

echo "==> Branches:"
diverged=0
while IFS= read -r branch; do
    [ -z "$branch" ] && continue
    ra="refs/remotes/$A/$branch"
    rb="refs/remotes/$B/$branch"
    sa=$(git rev-parse --verify --quiet "$ra")
    sb=$(git rev-parse --verify --quiet "$rb")

    if [ -n "$sa" ] && [ -z "$sb" ]; then
        printf '    %-32s only on %s (%s)\n' "$branch" "$A" "${sa:0:7}"
        diverged=1
    elif [ -z "$sa" ] && [ -n "$sb" ]; then
        printf '    %-32s only on %s (%s)\n' "$branch" "$B" "${sb:0:7}"
        diverged=1
    elif [ "$sa" = "$sb" ]; then
        printf '    %-32s in sync (%s)\n' "$branch" "${sa:0:7}"
    else
        counts=$(git rev-list --left-right --count "$ra...$rb")
        ahead=$(echo "$counts" | cut -f1)
        behind=$(echo "$counts" | cut -f2)
        diverged=1
        if [ "$behind" -eq 0 ]; then
            printf '    %-32s %s ahead by %s\n' "$branch" "$A" "$ahead"
        elif [ "$ahead" -eq 0 ]; then
            printf '    %-32s %s ahead by %s\n' "$branch" "$B" "$behind"
        else
            printf '    %-32s diverged: %s +%s / %s +%s\n' "$branch" "$A" "$ahead" "$B" "$behind"
        fi
    fi
done < <(sort -u "$TMP/ba" "$TMP/bb")
[ -s "$TMP/ba" ] || [ -s "$TMP/bb" ] || echo "    (no remote branches found)"

# ---- tags --------------------------------------------------------------
echo ""
echo "==> Tags:"
if [ "$FETCH" -eq 0 ]; then
    echo "    (skipped with --no-fetch)"
else
    for pair in "$A:$TMP/ta" "$B:$TMP/tb"; do
        remote="${pair%%:*}"
        out="${pair#*:}"
        git ls-remote --tags --refs "$remote" \
            | sed 's|refs/tags/||' \
            | awk '{ print $2"\t"$1 }' \
            | sort > "$out"
    done

    only_a=$(comm -23 <(cut -f1 "$TMP/ta") <(cut -f1 "$TMP/tb"))
    only_b=$(comm -13 <(cut -f1 "$TMP/ta") <(cut -f1 "$TMP/tb"))
    mismatch=$(join -t"$(printf '\t')" "$TMP/ta" "$TMP/tb" | awk -F'\t' '$2 != $3 { print $1 }')

    tag_count=$(wc -l < "$TMP/ta" | tr -d ' ')
    if [ -z "$only_a$only_b$mismatch" ]; then
        if [ "$tag_count" -eq 0 ]; then
            echo "    (no tags on either remote)"
        else
            printf '    all %s tags match\n' "$tag_count"
        fi
    else
        [ -n "$only_a" ] && echo "$only_a" | sed "s/^/    only on $A: /"
        [ -n "$only_b" ] && echo "$only_b" | sed "s/^/    only on $B: /"
        [ -n "$mismatch" ] && echo "$mismatch" | sed 's/^/    different sha: /'
        diverged=1
    fi
fi

# ---- local branch ------------------------------------------------------
local_branch=$(git symbolic-ref --quiet --short HEAD)
if [ -n "$local_branch" ]; then
    echo ""
    echo "==> Local branch $local_branch:"
    for r in "$A" "$B"; do
        rref="refs/remotes/$r/$local_branch"
        if git rev-parse --verify --quiet "$rref" >/dev/null; then
            counts=$(git rev-list --left-right --count "HEAD...$rref")
            ahead=$(echo "$counts" | cut -f1)
            behind=$(echo "$counts" | cut -f2)
            if [ "$ahead" -eq 0 ] && [ "$behind" -eq 0 ]; then
                printf '    %-12s in sync\n' "$r"
            else
                printf '    %-12s %s to push, %s to pull\n' "$r" "$ahead" "$behind"
            fi
        else
            printf '    %-12s branch not on remote\n' "$r"
        fi
    done
fi

echo ""
if [ "$diverged" -eq 0 ]; then
    echo "==> Mirrors are in sync."
else
    echo "==> Mirrors differ. To push everything to a remote:"
    echo "    git push --mirror <remote>"
fi
