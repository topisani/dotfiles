#!/bin/sh
# Switch the monitor to a laptop-friendly mode while VNC clients are connected.
OUT=DP-4
VNC_MODE=2560x1440@120.000
HOME_MODE=3440x1440@175.001

wayvncctl --wait --reconnect -j event-receive | while read -r line; do
    n=$(printf "%s" "$line" | jq -r ".params.connection_count // empty")
    [ -z "$n" ] && continue
    if [ "$n" -gt 0 ]; then
        niri msg output "$OUT" mode "$VNC_MODE"
    else
        niri msg output "$OUT" mode "$HOME_MODE"
    fi
done
