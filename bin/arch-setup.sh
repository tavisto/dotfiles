#!/usr/bin/env bash

set -euo pipefail

DOTFILES="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd)"

if ! command -v paru >/dev/null 2>&1; then
    echo "Error: paru is not installed. Install it first:" >&2
    echo "  sudo pacman -S --needed base-devel && git clone https://aur.archlinux.org/paru.git && cd paru && makepkg -si" >&2
    exit 1
fi

# Install packages from Archfile
if [ ! -f "$DOTFILES/Archfile" ]; then
    echo "Warning: Archfile not found, skipping package install" >&2
else
    echo "Installing packages from Archfile and Archfile.workstation..."
    "$DOTFILES/bin/arch-install.sh" --workstation
fi

# Install Flatpak apps from Flatfile
if [ ! -f "$DOTFILES/Flatfile" ]; then
    echo "Warning: Flatfile not found, skipping flatpak install" >&2
elif ! command -v flatpak >/dev/null 2>&1; then
    echo "Warning: flatpak not installed, skipping flatpak install" >&2
else
    echo "Installing Flatpak apps from Flatfile..."
    "$DOTFILES/bin/flatpak-install.sh"
fi

# Place dotfiles with chezmoi (source of truth: home/, per-OS rules in home/.chezmoiignore).
echo "Applying dotfiles..."
"$DOTFILES/bin/dotfiles-apply.sh"

# Enable Podman socket for k3d compatibility
if command -v podman >/dev/null 2>&1; then
    echo "Enabling Podman socket..."
    systemctl --user enable --now podman.socket
fi

# Create local k3d cluster and set as default kube context
if command -v k3d >/dev/null 2>&1 && command -v kubectl >/dev/null 2>&1; then
    export DOCKER_HOST="unix://${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/podman/podman.sock"
    if k3d cluster list | grep -q '^local '; then
        echo "k3d cluster 'local' already exists, skipping..."
    else
        echo "Creating k3d cluster 'local'..."
        k3d cluster create local \
            --k3s-arg '--kubelet-arg=feature-gates=KubeletInUserNamespace=true@server:*'
    fi
    echo "Setting k3d-local as default kube context..."
    kubectl config use-context k3d-local
fi

# Enable Ollama as a system daemon
if command -v ollama >/dev/null 2>&1; then
    echo "Enabling Ollama service..."
    sudo systemctl enable --now ollama
    sudo usermod -aG ollama "$USER"
fi

# Set ghostty as KDE default terminal
if command -v ghostty >/dev/null 2>&1 && command -v kwriteconfig6 >/dev/null 2>&1; then
    echo "Setting Ghostty as default KDE terminal..."
    kwriteconfig6 --file kdeglobals --group General --key TerminalApplication ghostty
    kwriteconfig6 --file kdeglobals --group General --key TerminalService ghostty
fi

echo "Arch setup completed successfully!"
