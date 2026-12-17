#!/usr/bin/env bash
set -euo pipefail
[[ $(hostname) == "$STANDBY_HOST" ]]
dir="$HOME/.local/libexec"
mkdir -p "$dir"
tmp=$(mktemp "$dir/waveshare-idle.XXXXXX")
trap 'rm -f -- "$tmp"' EXIT
g++ -fPIC -std=c++20 -Wall -Wextra -O2 -I/usr/include/KF6/KIdleTime \
    "$HOME/.local/share/waveshare-standby/standby.cpp" -o "$tmp" \
    -lKF6IdleTime $(pkg-config --cflags --libs Qt6Gui Qt6DBus Qt6Network)
chmod 755 "$tmp"
mv -f "$tmp" "$dir/waveshare-idle"
cfg=(--file powerdevilrc --group AC --group Display)
kwriteconfig6 "${cfg[@]}" --key TurnOffDisplayWhenIdle --type bool true
kwriteconfig6 "${cfg[@]}" --key TurnOffDisplayIdleTimeoutSec 300
systemctl --user daemon-reload
systemctl --user enable waveshare-idle.service
systemctl --user restart waveshare-idle.service
