#!/usr/bin/env bash
set -euo pipefail
[[ $(hostname) == "$STANDBY_HOST" && -x "$HOME/.local/libexec/waveshare-idle" ]]
cfg=(--file powerdevilrc --group AC --group Display)
[[ $(kreadconfig6 "${cfg[@]}" --key TurnOffDisplayIdleTimeoutSec) == 300 ]]
[[ $(kreadconfig6 "${cfg[@]}" --key TurnOffDisplayWhenIdle) == true ]]
systemctl --user is-enabled --quiet waveshare-idle.service
systemctl --user is-active --quiet waveshare-idle.service
