#!/usr/bin/env bash

# Install packages from the Archfile using paru
# Usage: arch-install.sh [-w|--workstation] [path/to/Archfile]
#   -w  also install Archfile.workstation (GUI apps and heavy builds)

DOTFILES="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd)"

if ! command -v paru >/dev/null 2>&1; then
    echo "Error: paru is not installed" >&2
    exit 1
fi

mapfile -t packages < <("$DOTFILES/bin/arch-packages.sh" "$@")
if [ "${#packages[@]}" -eq 0 ]; then
    echo "Error: no packages to install" >&2
    exit 1
fi

paru -S --needed --noconfirm "${packages[@]}"
