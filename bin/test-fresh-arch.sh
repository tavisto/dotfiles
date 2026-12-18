#!/usr/bin/env bash
#
# Prove the dotfiles bootstrap works on a fresh CachyOS box, in a container.
#
# Usage: test-fresh-arch.sh [-m config|quick|full|workstation] [-i] [-k]
#   -m config       dotfiles only, no tools installed (fastest)
#   -m quick        config + Archfile packages from the official repos (default)
#   -m full         config + the whole Archfile through paru, AUR included (slow)
#   -m workstation  full + Archfile.workstation: GUI apps and long source builds (slowest)
#   -i         no checks: create the user, put the repo in place and drop into fish,
#              like a fresh install, so you run the bootstrap yourself (ignores -m;
#              needs a real terminal; the container is deleted when you exit)
#   -k         keep the temp clone of the repo on the host (prints the path)
#
# Env: ENGINE (docker or podman, auto-detected), IMAGE, PACMAN_EXTRA
# (e.g. --disable-sandbox if pacman's landlock sandbox fails in your container;
# the network sandbox is already switched off in the container by the script).
#
# Only COMMITTED work is tested: the repo is cloned into the container, so
# stage and commit first. The script itself is mounted live, so edits to it
# do not need a commit.
#
# Host side: clones the current branch into a temp dir and runs a container.
# Container side (--inside): creates a user, runs the real bootstrap scripts as
# that user, then asserts on the result. Exits non-zero if any check fails.
# With -i it stops after creating the user and the repo and hands you a shell.

# shellcheck disable=SC2329
set -euo pipefail

IMAGE="${IMAGE:-docker.io/cachyos/cachyos:latest}"
TEST_USER=thingdoer
REPO_PATH="src/github.com/tavisto/dotfiles"

# ---------------------------------------------------------------- container side
inside() {
    local mode=$1
    local home="/home/$TEST_USER" repo="/home/$TEST_USER/$REPO_PATH"
    local fail=0

    # Keep the terminal (fd 3) for the -i shell; every other step runs with
    # stdin closed so nothing can wait for a key.
    exec 3<&0 </dev/null
    # shellcheck disable=SC2086  # PACMAN_EXTRA is deliberately word-split
    local pacman="pacman --noconfirm --needed ${PACMAN_EXTRA:-}"

    step() { printf '\n== %s\n' "$*"; }
    die() { printf 'SETUP FAILED: %s\n' "$*" >&2; exit 2; }

    # pacman 7 isolates the network for install scripts and hooks, which a
    # container cannot do, so every hook would be skipped with an error.
    sed -i '/^\[options\]/a DisableSandboxNetwork' /etc/pacman.conf

    step "Base packages"
    if [ "${INTERACTIVE:-}" = 1 ]; then
        # What a fresh CachyOS has, minus chezmoi: the Archfile installs that.
        $pacman -Syu git sudo fish cachyos-fish-config base-devel || die "base package install"
        $pacman -S paru || echo "Note: paru is not available here, install it by hand to use arch-install.sh"
    else
        $pacman -Syu git sudo chezmoi fish cachyos-fish-config || die "base package install"
    fi

    step "Create user $TEST_USER (passwordless sudo, like a fresh install's first user)"
    useradd -m -s /bin/bash "$TEST_USER"
    echo "$TEST_USER ALL=(ALL) NOPASSWD: ALL" > "/etc/sudoers.d/$TEST_USER"

    step "Clone the repo to the real path"
    # Root owns /src inside the container; the test user would trip git's
    # ownership check, so clone as root and hand the result over.
    git -c safe.directory='*' clone -q /src "$repo" || die "clone"
    chown -R "$TEST_USER:$TEST_USER" "$home"

    if [ "${INTERACTIVE:-}" = 1 ]; then
        cat <<BANNER

Fresh box. You are $TEST_USER (passwordless sudo) in fish, in your home directory.
The repo is at ~/$REPO_PATH, cloned from your committed branch.

  Packages:  ~/$REPO_PATH/bin/arch-install.sh
  Dotfiles:  ~/$REPO_PATH/bin/dotfiles-apply.sh

Type exit to leave; the container is then deleted.

BANNER
        usermod -s /usr/bin/fish "$TEST_USER"
        exec su - "$TEST_USER" <&3
    fi

    # su hands its child the container's terminal whatever our stdin is, so the
    # redirect has to be inside the command string. With no stdin, chezmoi's
    # "overwrite this edited file?" prompt fails instead of waiting for a key.
    run_as_user() { su - "$TEST_USER" -c "$1 </dev/null"; }

    if [ "$mode" = quick ]; then
        step "Install Archfile packages from the official repos"
        # shellcheck disable=SC2046
        $pacman -S $(grep -v '^#' "$repo/Archfile" | grep -v '^$' | grep -v '# AUR' \
            | sed 's/[[:space:]]*#.*//; s/[[:space:]]*$//') || die "Archfile (official repos)"
    elif [ "$mode" = full ] || [ "$mode" = workstation ]; then
        step "Install the Archfile through paru ($mode)"
        $pacman -S base-devel paru || die "paru install"
        local flag=""
        [ "$mode" = workstation ] && flag="--workstation"
        run_as_user "$repo/bin/arch-install.sh $flag" || die "arch-install.sh"
    fi

    step "Apply dotfiles"
    run_as_user "$repo/bin/dotfiles-apply.sh -y" || die "dotfiles-apply.sh"

    # Each t_* function runs as the test user; check_user ships its body over,
    # so shellcheck cannot see them being called (SC2329 is disabled below).
    check_user() {
        local name=$1 fn=$2 out
        if out="$(su - "$TEST_USER" -c "$(declare -f "$fn"); $fn </dev/null" 2>&1)"; then
            printf 'PASS  %s\n' "$name"
        else
            printf 'FAIL  %s\n' "$name"
            [ -z "$out" ] || printf '%s\n' "$out" | sed 's/^/        /'
            fail=$((fail + 1))
        fi
    }

    t_bin_link() { [ "$(readlink "$HOME/bin")" = "$HOME/src/github.com/tavisto/dotfiles/bin" ]; }
    t_files_present() {
        local f
        for f in .config/git/config .config/git/ignore .config/fish/config.fish .config/fish/tips.txt .config/starship.toml \
            .config/atuin/config.toml .config/ghostty/config .config/git/allowed_signers .config/bat/config; do
            [ -f "$HOME/$f" ] || { echo "missing $f" >&2; return 1; }
        done
    }
    t_os_rules() { [ ! -e "$HOME/.config/lsd" ] && [ ! -e "$HOME/.config/wezterm" ]; }
    t_git_xdg() {
        [ "$(git config --global --get gpg.ssh.program)" = /opt/1Password/op-ssh-sign ] || return 1
        [ ! -e "$HOME/.gitconfig" ] || return 1
        local d
        d="$(mktemp -d)"
        git -C "$d" init -q
        touch "$d/CLAUDE.md"
        git -C "$d" check-ignore -q CLAUDE.md
    }
    t_verify() { chezmoi verify; }
    t_idempotent() {
        local out
        out="$("$HOME/src/github.com/tavisto/dotfiles/bin/dotfiles-apply.sh" -y)" || return 1
        [[ "$out" == *'up to date'* ]]
    }
    t_greeting() {
        local out
        out="$(fish -c fish_greeting 2>&1 | sed 's/\x1b\[[0-9;]*m//g')" || return 1
        [ "$(printf '%s\n' "$out" | grep -c .)" -eq 2 ] || { printf '%s\n' "$out" >&2; return 1; }
    }
    t_tools() {
        local t
        for t in starship atuin zoxide bat fd rg fzf; do
            command -v "$t" >/dev/null || { echo "missing $t" >&2; return 1; }
        done
    }
    # Last: leaves a local edit behind on purpose.
    t_drift_is_protected() {
        echo '# local drift' >> "$HOME/.config/atuin/config.toml"
        ! chezmoi apply --no-tty && grep -q 'local drift' "$HOME/.config/atuin/config.toml"
    }

    step "Checks"
    check_user "home bin dir links back to the repo"    t_bin_link
    check_user "managed files are in place"               t_files_present
    check_user "per-OS rules skip lsd and wezterm"        t_os_rules
    check_user "git reads XDG config, signer path, global ignore"  t_git_xdg
    check_user "chezmoi verify is clean"                  t_verify
    check_user "second apply reports up to date"          t_idempotent
    check_user "fish greeting is exactly two lines"       t_greeting
    if [ "$mode" != config ]; then
        check_user "tools from the Archfile are installed" t_tools
    fi
    check_user "local edits are protected from apply"     t_drift_is_protected

    if [ "$fail" -eq 0 ]; then
        printf '\nAll checks passed (%s).\n' "$mode"
    else
        printf '\n%d check(s) failed (%s).\n' "$fail" "$mode"
    fi
    [ "$fail" -eq 0 ] || exit 1
}

# --------------------------------------------------------------------- host side
host() {
    local mode=$1 keep=$2 interactive=$3
    local script root engine tmp
    script="$(readlink -f "${BASH_SOURCE[0]}")"
    root="$(git -C "$(dirname "$script")" rev-parse --show-toplevel)"

    engine="${ENGINE:-$(command -v docker || command -v podman || true)}"
    [ -n "$engine" ] || { echo "Error: neither docker nor podman found" >&2; exit 1; }

    if [ -n "$(git -C "$root" status --porcelain)" ]; then
        echo "Warning: uncommitted changes are NOT tested (the container clones the branch)." >&2
    fi

    tmp="$(mktemp -d)"
    [ "$keep" = 1 ] || trap 'rm -rf "$tmp"' EXIT
    git clone -q --branch "$(git -C "$root" branch --show-current)" "$root" "$tmp/dotfiles"
    echo "Testing $(git -C "$tmp/dotfiles" log --oneline -1) in $IMAGE (mode: $mode, engine: $engine)"

    local status=0 tty_flags=()
    [ "$interactive" = 1 ] && tty_flags=(-it)
    "$engine" run --rm "${tty_flags[@]}" \
        -e PACMAN_EXTRA="${PACMAN_EXTRA:-}" \
        -e INTERACTIVE="$interactive" \
        -v "$tmp/dotfiles:/src:ro" \
        -v "$script:/test.sh:ro" \
        "$IMAGE" bash /test.sh --inside "$mode" || status=$?

    [ "$keep" = 1 ] && echo "Kept the clone at $tmp/dotfiles"
    exit "$status"
}

mode=quick keep=0 interactive=0
if [ "${1:-}" = --inside ]; then
    inside "${2:?mode}"
    exit 0
fi
while getopts "m:ki" flag; do
    case "$flag" in
        m) mode=$OPTARG ;;
        k) keep=1 ;;
        i) interactive=1 ;;
        *) echo "Usage: $0 [-m config|quick|full|workstation] [-i] [-k]" >&2; exit 1 ;;
    esac
done
case "$mode" in config | quick | full | workstation) ;; *) echo "Unknown mode: $mode" >&2; exit 1 ;; esac
host "$mode" "$keep" "$interactive"
