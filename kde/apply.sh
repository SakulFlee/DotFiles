# Sourced by install.sh. Applies managed KDE Plasma settings key-by-key so
# unrelated KDE configuration is left untouched.

kde_set() {
    kde_file=$1
    kde_group=$2
    kde_subgroup=$3
    kde_key=$4
    kde_val=$5

    if [ -n "$kde_subgroup" ]; then
        kde_current=$(kreadconfig6 --file "$XDG_CONFIG_HOME/$kde_file" \
            --group "$kde_group" --group "$kde_subgroup" --key "$kde_key" 2>/dev/null || true)
    else
        kde_current=$(kreadconfig6 --file "$XDG_CONFIG_HOME/$kde_file" \
            --group "$kde_group" --key "$kde_key" 2>/dev/null || true)
    fi

    if [ "$kde_current" = "$kde_val" ]; then
        return 0
    fi

    log "KDE: $kde_file [$kde_group${kde_subgroup:+][$kde_subgroup}] $kde_key = $kde_val"

    # KGlobalAccel reacts to KConfig change notifications by saving its
    # in-memory state, which would clobber external edits. Shortcuts are
    # applied live through KGlobalAccel's D-Bus API instead.
    kde_notify="--notify"
    if [ "$kde_file" = "kglobalshortcutsrc" ]; then
        kde_notify=""
    fi

    if [ -n "$kde_subgroup" ]; then
        kwriteconfig6 --file "$XDG_CONFIG_HOME/$kde_file" \
            --group "$kde_group" --group "$kde_subgroup" --key "$kde_key" \
            $kde_notify "$kde_val" \
            || warn "KDE: could not write $kde_file [$kde_group][$kde_subgroup] $kde_key"
    else
        kwriteconfig6 --file "$XDG_CONFIG_HOME/$kde_file" \
            --group "$kde_group" --key "$kde_key" $kde_notify "$kde_val" \
            || warn "KDE: could not write $kde_file [$kde_group] $kde_key"
    fi
}

# Apply the managed global shortcuts to the running KGlobalAccel instance.
# Key codes are Qt key sequences: Ctrl+Alt+T = Ctrl|Alt|Key_T,
# Meta+# = Meta|Key_NumberSign, and the hardware/default mic-mute keys.
kde_apply_live_shortcuts() {
    command -v busctl >/dev/null 2>&1 || return 0
    busctl --user status org.kde.kglobalaccel >/dev/null 2>&1 || return 0

    # Unbind kitty's launch shortcut if its component is active.
    if command -v qdbus6 >/dev/null 2>&1 \
       && qdbus6 org.kde.kglobalaccel /component/kitty_desktop >/dev/null 2>&1; then
        busctl --user call org.kde.kglobalaccel /kglobalaccel org.kde.KGlobalAccel \
            setForeignShortcut asai 4 kitty.desktop _launch kitty kitty 0 \
            >/dev/null 2>&1 || true
    fi

    # Register and bind Alacritty's launch shortcut.
    if command -v qdbus6 >/dev/null 2>&1 \
       && qdbus6 org.kde.kglobalaccel /kglobalaccel >/dev/null 2>&1; then
        busctl --user call org.kde.kglobalaccel /kglobalaccel org.kde.KGlobalAccel \
            doRegister as 4 Alacritty.desktop _launch Alacritty Alacritty \
            >/dev/null 2>&1 || true
        busctl --user call org.kde.kglobalaccel /kglobalaccel org.kde.KGlobalAccel \
            setForeignShortcut asai 4 Alacritty.desktop _launch Alacritty Alacritty \
            1 201326676 >/dev/null 2>&1 || true
    fi

    # Apply the microphone toggle shortcuts on the active kmix component.
    if command -v qdbus6 >/dev/null 2>&1 \
       && qdbus6 org.kde.kglobalaccel /component/kmix >/dev/null 2>&1; then
        busctl --user call org.kde.kglobalaccel /kglobalaccel org.kde.KGlobalAccel \
            setForeignShortcut asai 4 kmix mic_mute "Audio Volume" "Mute Microphone" \
            3 268435491 285212785 16777491 >/dev/null 2>&1 || true
    fi
}

install_kde() {
    if ! command -v kwriteconfig6 >/dev/null 2>&1 \
       || ! command -v kreadconfig6 >/dev/null 2>&1; then
        warn "KDE config tools (kwriteconfig6/kreadconfig6) not found; skipping KDE settings"
        return 0
    fi

    # Default terminal.
    kde_set kdeglobals General "" TerminalApplication /usr/bin/alacritty
    kde_set kdeglobals General "" TerminalService Alacritty.desktop

    # Shortcuts: Ctrl+Alt+T launches Alacritty; drop the old kitty binding.
    kde_set kglobalshortcutsrc services Alacritty.desktop _launch Ctrl+Alt+T
    kitty_launch=$(kreadconfig6 --file "$XDG_CONFIG_HOME/kglobalshortcutsrc" \
        --group services --group kitty.desktop --key _launch 2>/dev/null || true)
    if [ -n "$kitty_launch" ] && [ "$kitty_launch" != "none" ]; then
        kde_set kglobalshortcutsrc services kitty.desktop _launch none
    fi

    # Shortcuts: Meta+# toggles the microphone, keeping the default mic-mute
    # shortcuts as well.
    mic_mute=$(printf 'Microphone Mute\tMeta+#\tMeta+Volume Mute,Microphone Mute\tMeta+Volume Mute,Mute Microphone')
    kde_set kglobalshortcutsrc kmix "" mic_mute "$mic_mute"

    kde_apply_live_shortcuts

    # Hot corners: remove the top-right "Show Desktop" action only.
    kde_set kwinrc ElectricBorders "" TopRight None

    if command -v qdbus6 >/dev/null 2>&1 \
       && qdbus6 org.kde.KWin /KWin >/dev/null 2>&1; then
        qdbus6 org.kde.KWin /KWin org.kde.KWin.reconfigure >/dev/null 2>&1 \
            || warn "KDE: could not reload KWin configuration"
    fi

    # Plasma panel layout.
    if [ ! -f "$SRC_DIR/kde/plasma-layout.js" ]; then
        return 0
    fi
    if ! command -v qdbus6 >/dev/null 2>&1 \
       || ! qdbus6 org.kde.plasmashell /PlasmaShell >/dev/null 2>&1; then
        warn "Plasma session not reachable; skipping panel layout"
        return 0
    fi

    # Set the default dock favourites only on the first run (or when explicitly
    # requested); otherwise preserve whatever the user has configured.
    kde_favorites_marker="${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/kde-layout.applied"
    if [ "${REPLACE_FAVORITES:-0}" = "1" ] || [ ! -f "$kde_favorites_marker" ]; then
        replace_favorites=true
    else
        replace_favorites=false
    fi

    log "KDE: applying Plasma panel layout"
    plasma_layout=$(sed "s/__REPLACE_FAVORITES__/$replace_favorites/" \
        "$SRC_DIR/kde/plasma-layout.js")
    if ! plasma_layout_out=$(qdbus6 org.kde.plasmashell /PlasmaShell \
        org.kde.PlasmaShell.evaluateScript "$plasma_layout" 2>&1); then
        warn "KDE: failed to apply Plasma panel layout: $plasma_layout_out"
    else
        mkdir -p "$(dirname -- "$kde_favorites_marker")"
        : > "$kde_favorites_marker"
        if [ -n "$plasma_layout_out" ]; then
            log "KDE: $plasma_layout_out"
        fi
    fi
}
