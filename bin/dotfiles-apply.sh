#!/usr/bin/env bash
#
# Apply this repo's dotfiles to $HOME with chezmoi.
#
# Usage: dotfiles-apply.sh [-y]
#   -y   skip the confirmation prompt
#
# chezmoi overwrites a differing managed file on its first apply, so this shows
# the full diff first. Files chezmoi does not manage are never touched.

set -euo pipefail

DOTFILES="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd)"
SOURCE="$DOTFILES/home"

# A checkout from before the chezmoi layout has no home/. Pointing chezmoi at
# the repo root instead would treat every top-level file as a dotfile for $HOME.
if [ ! -d "$SOURCE" ]; then
    echo "Error: $SOURCE does not exist; this checkout predates the chezmoi layout." >&2
    exit 1
fi

if ! command -v chezmoi >/dev/null 2>&1; then
    echo "Error: chezmoi is not installed (pacman/brew: chezmoi, Ubuntu: sh -c \"\$(curl -fsLS get.chezmoi.io)\")" >&2
    exit 1
fi

# Point chezmoi at this checkout so a plain `chezmoi apply` works afterwards.
config="${XDG_CONFIG_HOME:-$HOME/.config}/chezmoi/chezmoi.toml"
if [ ! -f "$config" ]; then
    mkdir -p "$(dirname "$config")"
    printf 'sourceDir = "%s"\n' "$SOURCE" > "$config"
fi

chezmoi() { command chezmoi --source "$SOURCE" "$@"; }

if [ -z "$(chezmoi status)" ]; then
    echo "Dotfiles are up to date."
    exit 0
fi

chezmoi apply --dry-run --verbose
if [ "${1:-}" != "-y" ]; then
    read -r -p "Apply these changes? [y/N] " answer
    [[ "$answer" =~ ^[Yy]$ ]] || { echo "Aborted."; exit 1; }
fi
chezmoi apply
