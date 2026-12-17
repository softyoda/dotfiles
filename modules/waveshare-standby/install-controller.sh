#!/usr/bin/env bash
set -euo pipefail
source "$DOTFILES_LIB"
[[ $(hostname) == "$STANDBY_HOST" && $(id -un) == "$STANDBY_USER" ]]
as_root systemctl daemon-reload
as_root systemctl stop waveshare-standby.service
as_root systemctl enable waveshare-standby.socket
as_root systemctl restart waveshare-standby.socket
"$HOME/.local/libexec/waveshare-idle" --probe
