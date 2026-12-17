#!/usr/bin/env bash
set -euo pipefail
systemctl is-enabled --quiet waveshare-standby.socket
systemctl is-active --quiet waveshare-standby.socket
[[ -S /run/waveshare-standby/control && -w /run/waveshare-standby/control ]]
