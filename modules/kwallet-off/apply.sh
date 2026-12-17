#!/usr/bin/env bash
set -euo pipefail
for group in Wallet KSecretD; do
    kwriteconfig6 --file kwalletrc --group "$group" --key Enabled --type bool false
done
# Stop only the current account's KDE providers. Leave other keyrings alone.
for daemon in kwalletd6 ksecretd; do
    if pgrep -u "$UID" -x "$daemon" >/dev/null; then
        pkill -TERM -u "$UID" -x "$daemon" || [[ $? -eq 1 ]]
    fi
done
