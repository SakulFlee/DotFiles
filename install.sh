#!/bin/sh
# install.sh -- bootstrap dotfiles on a machine.
#
# Usage:
#   sh install.sh                        # defaults (see below)
#   sh install.sh <dotfiles-repo-url>    # override the DotFiles repo URL
#
# Environment overrides (e.g. to switch Git instances):
#   DOTFILES_REPO  DotFiles repo URL      (default: https://gitlab.com/SakulFlee/DotFiles.git)
#   NVIM_REPO      nvim config repo URL   (default: https://gitlab.com/SakulFlee/NeoVim-Config.git)
#   DOTFILES_DIR   where DotFiles lives   (default: $HOME/DotFiles)
#   PKGS           space-separated package list; overrides the `packages` file
#   NO_PKGS=1      skip package installation
#
# On Arch Linux, packages are installed with one `yay -S` call. The list comes
# from $PKGS, else the `packages` file in this repo, else a built-in default.
# If yay is missing it is built from the AUR (see https://github.com/Jguer/yay).
#
# Git settings are applied from git/gitconfig (one `<key> <value>` per line);
# GPG agent settings are copied from gnupg/gpg-agent.conf.
#
# Run from inside a DotFiles checkout to use it in place (no clone);
# otherwise the repo is cloned to $DOTFILES_DIR. Safe to re-run.
#
# From a fresh machine (public repo):
#   curl -sL https://gitlab.com/SakulFlee/DotFiles/-/raw/main/install.sh | sh

set -eu

DOTFILES_REPO_DEFAULT="https://gitlab.com/SakulFlee/DotFiles.git"
NVIM_REPO_DEFAULT="https://gitlab.com/SakulFlee/NeoVim-Config.git"

[ $# -ge 1 ] && DOTFILES_REPO="$1"
DOTFILES_REPO="${DOTFILES_REPO:-$DOTFILES_REPO_DEFAULT}"
NVIM_REPO="${NVIM_REPO:-$NVIM_REPO_DEFAULT}"
DOTFILES_DIR="${DOTFILES_DIR:-$HOME/DotFiles}"

log()  { printf '==> %s\n' "$*"; }
warn() { printf 'warning: %s\n' "$*" >&2; }

SUDO=""
[ "$(id -u)" -ne 0 ] && SUDO="sudo"

# --- git (hard requirement: this script clones with it) ------------------------
if ! command -v git >/dev/null 2>&1; then
    if [ -f /etc/arch-release ] && command -v pacman >/dev/null 2>&1; then
        log "git not found; installing via pacman"
        $SUDO pacman -S --needed --noconfirm git
    else
        warn "git is not installed; install it and re-run this script"
        exit 1
    fi
fi

# --- resolve source directory -------------------------------------------------
# Priority: running inside a checkout > $DOTFILES_DIR > clone into $DOTFILES_DIR
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" 2>/dev/null && pwd) || SCRIPT_DIR=""

SRC_DIR=""
if [ -n "$SCRIPT_DIR" ] && [ -f "$SCRIPT_DIR/zshrc" ] \
   && git -C "$SCRIPT_DIR" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    SRC_DIR="$SCRIPT_DIR"
    log "using in-place checkout at $SRC_DIR"
elif [ -d "$DOTFILES_DIR/.git" ]; then
    SRC_DIR="$DOTFILES_DIR"
fi

if [ -n "$SRC_DIR" ]; then
    log "updating $SRC_DIR"
    git -C "$SRC_DIR" pull --ff-only || warn "pull failed; using current state"
else
    log "cloning $DOTFILES_REPO -> $DOTFILES_DIR"
    mkdir -p "$(dirname -- "$DOTFILES_DIR")"
    git clone "$DOTFILES_REPO" "$DOTFILES_DIR"
    SRC_DIR="$DOTFILES_DIR"
fi

# --- packages (Arch only, installed via yay) -----------------------------------
# List resolution: $PKGS env var > `packages` file in this repo > default below.
# Fallback list, one package per line (unquoted expansion splits it into args).
DEFAULT_PKGS="
git
zsh
neovim
oh-my-zsh-git
zsh-autosuggestions
zsh-theme-powerlevel10k
powerline
"

install_yay() {
    # Build yay from the AUR per https://github.com/Jguer/yay
    command -v yay >/dev/null 2>&1 && return 0
    log "yay not found; building it from the AUR"
    $SUDO pacman -S --needed --noconfirm base-devel || { warn "base-devel install failed; skipping packages"; return 1; }
    yay_tmp=$(mktemp -d) || { warn "mktemp failed; skipping packages"; return 1; }
    if git clone --depth 1 https://aur.archlinux.org/yay.git "$yay_tmp/yay" &&
       (cd "$yay_tmp/yay" && makepkg -si --noconfirm); then
        rm -rf "$yay_tmp"
    else
        rm -rf "$yay_tmp"
        warn "yay build failed; skipping packages"
        return 1
    fi
    command -v yay >/dev/null 2>&1 || { warn "yay not on PATH after install"; return 1; }
}

install_arch_packages() {
    [ -f /etc/arch-release ] || { warn "not Arch Linux; skipping packages"; return; }
    command -v pacman >/dev/null 2>&1 || { warn "pacman not found; skipping packages"; return; }

    if [ -z "${PKGS:-}" ] && [ -f "$SRC_DIR/packages" ]; then
        PKGS=$(sed -e 's/#.*//' -e '/^[[:space:]]*$/d' "$SRC_DIR/packages" | tr '\n' ' ')
    fi
    PKGS="${PKGS:-$DEFAULT_PKGS}"

    install_yay || return

    log "installing packages: $PKGS"
    # Unquoted $PKGS is intentional: one big yay -S call with the whole list.
    yay -S --needed --noconfirm $PKGS || warn "yay reported failures; check the output above"
}

if [ "${NO_PKGS:-0}" = "1" ]; then
    log "NO_PKGS=1; skipping package installation"
else
    install_arch_packages
fi

# --- symlinks -----------------------------------------------------------------
# link_file <src> <dest>: symlink, backing up any existing real file.
link_file() {
    src=$1; dst=$2
    if [ -L "$dst" ]; then
        ln -sfn "$src" "$dst"
    elif [ -e "$dst" ]; then
        bak="$dst.bak.$(date +%Y%m%d%H%M%S)"
        warn "backing up $dst -> $bak"
        mv "$dst" "$bak"
        ln -s "$src" "$dst"
    else
        mkdir -p "$(dirname -- "$dst")"
        ln -s "$src" "$dst"
    fi
}

# copy_file <src> <dst> <mode>: install a managed regular file and back up any
# existing file or symlink that differs. Identical files are left in place.
# Sets COPY_CHANGED=1 when the target was (re)written.
copy_file() {
    src=$1; dst=$2; mode=${3:-600}
    COPY_CHANGED=0
    mkdir -p "$(dirname -- "$dst")"
    if [ -f "$dst" ] && cmp -s "$src" "$dst"; then
        chmod "$mode" "$dst"
        return
    fi
    if [ -e "$dst" ] || [ -L "$dst" ]; then
        bak="$dst.bak.$(date +%Y%m%d%H%M%S)"
        warn "backing up $dst -> $bak"
        mv "$dst" "$bak"
    fi
    cp "$src" "$dst"
    chmod "$mode" "$dst"
    COPY_CHANGED=1
}

link_file "$SRC_DIR/zshrc"    "$HOME/.zshrc"
link_file "$SRC_DIR/p10k.zsh" "$HOME/.p10k.zsh"

# --- GPG agent ----------------------------------------------------------------
# Reloading gpg-agent flushes its passphrase cache (SIGHUP), so only do it
# when the config actually changed.
mkdir -p "$HOME/.gnupg"
chmod 700 "$HOME/.gnupg"
copy_file "$SRC_DIR/gnupg/gpg-agent.conf" "$HOME/.gnupg/gpg-agent.conf" 600
if [ "$COPY_CHANGED" = 1 ] && command -v gpgconf >/dev/null 2>&1; then
    log "gpg-agent.conf changed; reloading gpg-agent (passphrase cache is flushed)"
    gpgconf --reload gpg-agent || warn "could not reload gpg-agent; settings apply next time it starts"
fi

# --- git config ---------------------------------------------------------------
# Applies only the keys listed in git/gitconfig; everything else in
# ~/.gitconfig is left untouched. Same value as before => no change.
GITCONF="$SRC_DIR/git/gitconfig"
git_set() {
    key=$1; val=$2
    if [ "$(git config --global --get "$key" 2>/dev/null || true)" = "$val" ]; then
        return
    fi
    log "git config --global $key = $val"
    git config --global --replace-all "$key" "$val"
}

if [ -f "$GITCONF" ]; then
    while IFS=' ' read -r key val; do
        case $key in '' | '#'*) continue ;; esac
        [ -n "$val" ] && git_set "$key" "$val"
    done < "$GITCONF"
fi

if [ "$(git config --global --get commit.gpgsign 2>/dev/null || true)" = "true" ] \
   && command -v gpg >/dev/null 2>&1; then
    signing_key=$(git config --global --get user.signingkey 2>/dev/null || true)
    if [ -n "$signing_key" ] \
       && ! gpg --list-secret-keys "$signing_key" >/dev/null 2>&1; then
        warn "commit.gpgsign is on but secret key $signing_key is not in the keyring; signed commits will fail"
    fi
fi

# --- nvim config --------------------------------------------------------------
NVIM_DIR="$HOME/.config/nvim"
if [ -d "$NVIM_DIR/.git" ]; then
    log "updating $NVIM_DIR"
    git -C "$NVIM_DIR" pull --ff-only || warn "pull failed; using current state"
elif [ -e "$NVIM_DIR" ]; then
    warn "$NVIM_DIR exists and is not a git checkout; leaving it alone"
else
    log "cloning $NVIM_REPO -> $NVIM_DIR"
    mkdir -p "$(dirname -- "$NVIM_DIR")"
    git clone "$NVIM_REPO" "$NVIM_DIR"
fi

log "done. start a new zsh shell (or run: exec zsh) to pick up the config."
