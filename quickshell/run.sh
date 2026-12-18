#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

build() (
    git submodule update --init qml-niri
    cd qml-niri
    mkdir -p build
    cd build && cmake ..
    make
)

debug() {
    build
    QS_ICON_THEME=breeze-dark \
    QT_LOGGING_RULES="qml.debug=true" \
    QML_IMPORT_PATH="$PWD/qml-niri/build:${QML_IMPORT_PATH:-}" \
    quickshell --path shell "$@"
}

run() {
    QS_ICON_THEME=breeze-dark \
    QML_IMPORT_PATH="$PWD/qml-niri/build:${QML_IMPORT_PATH:-}" \
    quickshell --path "$PWD/shell" "$@"
}

ipc() {
    quickshell --path "$PWD/shell" ipc --any-display "$@"
}

# Isolated test session: headless niri (no input devices, own sockets) running this shell
# with a private D-Bus session bus. Its shell id differs from the real one (path-derived), so
# IPC from keybinds/lockscreen never reaches it. Source "$NESTED/env" to target it with
# `niri msg` / `nested-ipc`; extra outputs: `niri msg create-virtual-output --name X`.
NESTED="${QS_NESTED_DIR:-${XDG_RUNTIME_DIR:-/run/user/$UID}/qs-nested}"

nested() {
    nested-stop
    mkdir -p "$NESTED/shell"
    for f in "$PWD"/shell/*; do ln -s "$f" "$NESTED/shell/"; done
    touch "$NESTED/outputs.kdl"
    cat >"$NESTED/config.kdl" <<EOF
include "$HOME/.config/niri/config.kdl"
include optional=true "$NESTED/outputs.kdl"
screenshot-path "$NESTED/screenshot-%H%M%S.png"
xwayland-satellite { off; }
EOF
    # Private session bus for niri and the shell (notifications, tray, portals), so
    # nothing reaches the real session; reachable via the env file for testing.
    local bus busaddr
    bus=$(dbus-daemon --session --fork --print-address=1 --print-pid=1)
    busaddr=$(head -1 <<<"$bus")
    sed -n 2p <<<"$bus" >"$NESTED/pids"
    DBUS_SESSION_BUS_ADDRESS="$busaddr" NIRI_BACKEND=headless XDG_SEAT=qs-nested \
        setsid niri -c "$NESTED/config.kdl" >"$NESTED/niri.log" 2>&1 &
    local pid=$! sock=""
    for _ in $(seq 50); do
        sock=$(ls "${XDG_RUNTIME_DIR}"/niri.wayland-*."$pid".sock 2>/dev/null) && break
        sleep 0.1
    done
    [[ -n "$sock" ]] || { echo "nested niri failed, see $NESTED/niri.log" >&2; nested-stop; return 1; }
    local wl
    wl=$(basename "$sock" | cut -d. -f2)
    echo "$pid" >>"$NESTED/pids"
    printf 'export WAYLAND_DISPLAY=%s NIRI_SOCKET=%s DBUS_SESSION_BUS_ADDRESS=%s\n' \
        "$wl" "$sock" "$busaddr" >"$NESTED/env"
    (
        # shellcheck disable=SC1091
        source "$NESTED/env"
        QS_NESTED=1 QS_NIRI_OUTPUTS="$NESTED/outputs.kdl" QS_ICON_THEME=breeze-dark \
        QML_IMPORT_PATH="$PWD/qml-niri/build:${QML_IMPORT_PATH:-}" \
            setsid quickshell --path "$NESTED/shell" >"$NESTED/quickshell.log" 2>&1 &
        echo "$!" >>"$NESTED/pids"
    )
    echo "nested session up: source $NESTED/env (logs in $NESTED)"
}

nested-stop() {
    # Each process was started with setsid, so its pid is also its process group.
    if [[ -f "$NESTED/pids" ]]; then
        while read -r pid; do kill -- "-$pid" 2>/dev/null || kill "$pid" 2>/dev/null || true; done <"$NESTED/pids"
    fi
    rm -rf "$NESTED"
}

nested-ipc() {
    # shellcheck disable=SC1091
    source "$NESTED/env"
    quickshell --path "$NESTED/shell" ipc "$@"
}

cmd="${1:-run}"
shift || true
"$cmd" "$@"
