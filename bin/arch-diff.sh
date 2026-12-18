#!/usr/bin/env bash

# Compare Archfile against installed packages
# Usage: arch-diff.sh [-w|--workstation] [path/to/Archfile]
#   -w  also count Archfile.workstation as wanted

DOTFILES="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd)"
wanted=$("$DOTFILES/bin/arch-packages.sh" "$@" | sort) || exit 1
installed=$(pacman -Qq | sort)

missing=$(comm -23 <(echo "$wanted") <(echo "$installed"))
untracked=$(comm -13 <(echo "$wanted") <(pacman -Qeq | sort))

echo "==> In Archfile, not installed:"
if [ -z "$missing" ]; then
    echo "    (none)"
else
    echo "$missing" | sed 's/^/    /'
fi

echo ""
echo "==> Explicitly installed, not in Archfile:"
if [ -z "$untracked" ]; then
    echo "    (none)"
else
    echo "$untracked" | sed 's/^/    /'
fi
