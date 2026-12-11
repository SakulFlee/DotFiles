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
#   NO_CONFLICT_RESOLVE=1
#                  fail on package conflicts instead of removing the old package
#   NO_RUSTUP_TOOLCHAIN=1
#                  leave rustup without a default toolchain
#
# On Arch Linux, packages are installed with `yay -S`. The list comes from
# $PKGS, else the `packages` file in this repo, else a built-in default.
# If yay is missing it is built from the AUR (see https://github.com/Jguer/yay).
#
# If pacman reports a package conflict (e.g. rust -> rustup), the conflicting
# installed package is removed with `pacman -Rdd` and the install is retried.
#
# Git settings are applied from git/gitconfig (one `<key> <value>` per line);
# GPG agent settings are copied from gnupg/gpg-agent.conf. User units from
# systemd/user/ are linked into ~/.config/systemd/user and enabled.
#
# Tailscale is installed with tailscaled enabled and running. Its systray
# starts with the graphical session; MagicDNS acceptance is enabled for the
# local client. Logging in (`tailscale up`) and enabling MagicDNS for the
# tailnet are interactive/admin-console steps and are only reported.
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
XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"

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
tailscale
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

# install_packages <pkgs>
# Install the whole list with yay. Pacman aborts the transaction when a
# requested package conflicts with an installed one (rust -> rustup is the
# classic case). With --noconfirm pacman still prints the conflict prompt:
#   "... are in conflict. Remove rust? [y/N]"
# so we remove the package it offered to remove (-dd skips reverse deps, like
# the manual migration) and retry. This is generic: no package names are
# hardcoded, and versioned conflicts/provides/AUR packages are handled by
# pacman itself.
install_packages() {
    pkgs=$1
    attempt=0

    while [ "$attempt" -lt 10 ]; do
        attempt=$((attempt + 1))
        out=$(mktemp) || { warn "mktemp failed"; return 1; }
        rcfile=$(mktemp) || { rm -f "$out"; warn "mktemp failed"; return 1; }

        log "installing packages (attempt $attempt): $pkgs"
        # LC_ALL=C keeps pacman's conflict messages parseable.
        ( if LC_ALL=C yay -S --needed --noconfirm $pkgs 2>&1; then
              echo 0 >"$rcfile"
          else
              echo $? >"$rcfile"
          fi ) | tee "$out"

        rc=$(cat "$rcfile")
        rm -f "$rcfile"
        if [ "$rc" -eq 0 ]; then
            rm -f "$out"
            return 0
        fi

        # Pull out the package from "Remove <pkg>? [y/N]"; pacman picks the
        # side that has to go, so we do not have to reason about direction.
        remove=$(sed -n 's/.* are in conflict.* Remove \([^ ?]*\)[?].*/\1/p' "$out" | sort -u)
        if [ -z "$remove" ]; then
            rm -f "$out"
            warn "package installation failed; see output above"
            return 1
        fi

        for p in $remove; do
            case " $pkgs " in
                *" $p "*)
                    warn "cannot resolve: $p is both requested and conflicting"
                    rm -f "$out"
                    return 1
                    ;;
            esac
        done

        if [ "${NO_CONFLICT_RESOLVE:-0}" = "1" ]; then
            warn "conflict with:$remove (NO_CONFLICT_RESOLVE=1; not removing)"
            rm -f "$out"
            return 1
        fi

        warn "removing conflicting package(s):$remove"
        $SUDO pacman -Rdd --noconfirm $remove || { rm -f "$out"; return 1; }
        rm -f "$out"
    done

    warn "could not resolve package conflicts after $attempt attempts"
    return 1
}

# The Arch rustup package provides rustc/cargo but no toolchain. After a
# rust -> rustup migration this is the second half of the manual fix.
ensure_rustup_toolchain() {
    case " $PKGS " in
        *" rustup "*) ;;
        *) return 0 ;;
    esac
    command -v rustup >/dev/null 2>&1 || return 0
    rustup show active-toolchain >/dev/null 2>&1 && return 0

    if [ "${NO_RUSTUP_TOOLCHAIN:-0}" = "1" ]; then
        warn "rustup has no default toolchain; run: rustup default stable"
        return 0
    fi

    # No default set. Reuse an installed toolchain if there is one (no
    # download); otherwise install stable.
    toolchain=$(rustup toolchain list 2>/dev/null | awk 'NR == 1 && $1 != "no" { print $1 }')
    if [ -n "$toolchain" ]; then
        log "setting default Rust toolchain to $toolchain"
        rustup default "$toolchain" || warn "could not set default toolchain to $toolchain"
        return 0
    fi

    log "no Rust toolchain installed; installing stable"
    rustup default stable || warn "could not install stable toolchain; run: rustup default stable"
}

install_arch_packages() {
    [ -f /etc/arch-release ] || { warn "not Arch Linux; skipping packages"; return; }
    command -v pacman >/dev/null 2>&1 || { warn "pacman not found; skipping packages"; return; }

    if [ -z "${PKGS:-}" ] && [ -f "$SRC_DIR/packages" ]; then
        PKGS=$(sed -e 's/#.*//' -e '/^[[:space:]]*$/d' "$SRC_DIR/packages" | tr '\n' ' ')
    fi
    PKGS="${PKGS:-$DEFAULT_PKGS}"

    install_yay || return

    install_packages "$PKGS" || { warn "yay reported failures; check the output above"; return; }
    ensure_rustup_toolchain
}

# Set up as much of Tailscale as possible without the interactive login.
# tailscaled is a system service; the systray is a user unit. MagicDNS is a
# tailnet-wide setting, so only the local "accept DNS" preference is enforced.
install_tailscale() {
    if ! command -v tailscale >/dev/null 2>&1; then
        warn "tailscale is not installed; skipping Tailscale setup"
        return 0
    fi
    if ! command -v systemctl >/dev/null 2>&1; then
        warn "systemctl not found; skipping Tailscale setup"
        return 0
    fi

    if ! systemctl is-enabled --quiet tailscaled.service 2>/dev/null; then
        log "enabling tailscaled.service"
        $SUDO systemctl enable tailscaled.service \
            || { warn "could not enable tailscaled.service"; return; }
    fi
    if ! systemctl is-active --quiet tailscaled.service 2>/dev/null; then
        log "starting tailscaled.service"
        $SUDO systemctl start tailscaled.service \
            || { warn "could not start tailscaled.service; run: sudo systemctl status tailscaled"; return; }
    else
        log "tailscaled.service is already running"
    fi

    # Let the desktop user control tailscaled without sudo. The systray needs
    # this for actions beyond simply displaying the current state. Older
    # Tailscale versions clear this preference during login, so the login
    # command below also carries --operator.
    $SUDO tailscale set --operator="$(id -un)" >/dev/null 2>&1 \
        || warn "could not set the Tailscale operator; run: sudo tailscale set --operator=$(id -un)"

    if tailscale status --json 2>/dev/null | grep -q '"BackendState": *"Running"'; then
        tailscale set --accept-dns=true >/dev/null 2>&1 \
            || warn "could not enable Tailscale DNS acceptance"
        if tailscale dns status 2>/dev/null | grep -q 'MagicDNS: enabled'; then
            log "MagicDNS is enabled"
        else
            warn "MagicDNS is not enabled tailnet-wide; enable it at https://login.tailscale.com/admin/dns"
        fi
    else
        warn "Tailscale is not logged in; finish setup with:"
        warn "  sudo tailscale up --operator=$(id -un) --accept-dns=true"
        warn "MagicDNS is used automatically once it is enabled in the tailnet admin console."
    fi
}

if [ "${NO_PKGS:-0}" = "1" ]; then
    log "NO_PKGS=1; skipping package installation"
else
    # A failed package transaction should not prevent the rest of the setup
    # (Tailscale, units, GPG, git, nvim) from being applied.
    install_arch_packages || warn "package installation failed; continuing with the existing packages"
fi

install_tailscale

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

# --- systemd user units -------------------------------------------------------
# Units live in systemd/user/ and are symlinked into the user unit directory.
for unit in "$SRC_DIR"/systemd/user/*.service; do
    [ -e "$unit" ] || continue
    link_file "$unit" "$XDG_CONFIG_HOME/systemd/user/$(basename "$unit")"
done

# LAN Mouse runs as a headless user service inside the graphical session. Its
# config is machine-specific and stays local; see lan-mouse/config.example.toml.
if command -v systemctl >/dev/null 2>&1; then
    systemctl --user daemon-reload || warn "could not reload user systemd units"

    if [ -f "$SRC_DIR/systemd/user/lan-mouse.service" ]; then
        systemctl --user enable lan-mouse.service || warn "could not enable lan-mouse.service"

        if [ ! -f "$XDG_CONFIG_HOME/lan-mouse/config.toml" ]; then
            warn "no LAN Mouse config; see $SRC_DIR/lan-mouse/config.example.toml"
        elif systemctl --user is-active --quiet lan-mouse.service; then
            log "lan-mouse.service is already running"
        elif command -v pgrep >/dev/null 2>&1 && pgrep -u "$(id -u)" -x lan-mouse >/dev/null 2>&1; then
            warn "lan-mouse is already running (probably the GUI); close it, then run:"
            warn "  systemctl --user restart lan-mouse.service"
        elif systemctl --user is-active --quiet graphical-session.target; then
            systemctl --user start lan-mouse.service || warn "could not start lan-mouse.service"
        fi
    fi

    # The systray unit is managed here instead of by
    # `tailscale configure systray`, whose generated unit starts from
    # default.target and can run before the desktop's tray is ready.
    if [ -f "$SRC_DIR/systemd/user/tailscale-systray.service" ] \
       && command -v tailscale >/dev/null 2>&1; then
        # Drop links from an older `tailscale configure systray` run, then
        # enable the graphical-session unit.
        systemctl --user disable tailscale-systray.service >/dev/null 2>&1 || true
        systemctl --user enable tailscale-systray.service \
            || warn "could not enable tailscale-systray.service"

        if systemctl --user is-active --quiet tailscale-systray.service; then
            systemctl --user restart tailscale-systray.service \
                || warn "could not restart tailscale-systray.service"
        elif systemctl --user is-active --quiet graphical-session.target; then
            systemctl --user start tailscale-systray.service \
                || warn "could not start tailscale-systray.service"
        fi
    fi
fi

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
