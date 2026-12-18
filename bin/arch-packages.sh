#!/usr/bin/env bash

# Print the package names from the Archfile, one per line
# Usage: arch-packages.sh [-w|--workstation] [path/to/Archfile]
#   -w  also list Archfile.workstation, found next to the Archfile

DOTFILES="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd)"

workstation=0
case "${1:-}" in -w | --workstation) workstation=1; shift ;; esac

archfiles=("${1:-$DOTFILES/Archfile}")
if [ "$workstation" = 1 ]; then
    archfiles+=("${archfiles[0]}.workstation")
fi

for f in "${archfiles[@]}"; do
    if [ ! -f "$f" ]; then
        echo "Error: $f not found" >&2
        exit 1
    fi
done

sed -e 's/[[:space:]]*#.*//' -e 's/[[:space:]]*$//' -e '/^$/d' "${archfiles[@]}"
