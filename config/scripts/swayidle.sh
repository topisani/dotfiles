#!/bin/sh

# The idle lock gets a grace period (see Config.lock in quickshell); locks before
# sleep and via loginctl lock-session require the password immediately.
swayidle -w \
    timeout 300 'brightnessctl -s 10' resume 'brightnessctl -r' \
    timeout 600 "$HOME/.bin/lockscreen --idle" \
    timeout 660 'niri msg action power-off-monitors' \
    timeout 1800 'systemctl suspend' \
    before-sleep "$HOME/.bin/lockscreen" \
    lock "$HOME/.bin/lockscreen"
