#!/usr/bin/env bash

set -euo pipefail

if ! command -v brew >/dev/null 2>&1; then
    echo "Error: Homebrew is not installed or not in PATH" >&2
    exit 1
fi

BREW=$(command -v brew)
status=0

# Update first so bundle resolves formulae against fresh metadata
echo "Updating Homebrew..."
if ! "$BREW" update; then
    echo "Error: Failed to update Homebrew" >&2
    exit 1
fi

if [ ! -f "Brewfile" ]; then
    echo "Warning: Brewfile not found in current directory" >&2
    echo "Skipping bundle installation..."
else
    echo "Installing packages from Brewfile..."
    # Keep going on failure so upgrade/cleanup still run; report at the end
    if ! "$BREW" bundle; then
        echo "Warning: Some Brewfile dependencies failed to install" >&2
        status=1
    fi
fi

echo "Upgrading installed packages..."
if ! "$BREW" upgrade; then
    echo "Error: Failed to upgrade packages" >&2
    exit 1
fi

echo "Cleaning up old versions..."
if ! "$BREW" cleanup; then
    echo "Error: Failed to cleanup old versions" >&2
    exit 1
fi

if [ "$status" -ne 0 ]; then
    echo "Homebrew setup finished with bundle errors (see above)" >&2
    exit "$status"
fi

echo "Homebrew setup completed successfully!"
