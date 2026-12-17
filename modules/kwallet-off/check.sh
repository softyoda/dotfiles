#!/usr/bin/env bash
set -euo pipefail
for group in Wallet KSecretD; do
    [[ $(kreadconfig6 --file kwalletrc --group "$group" --key Enabled --default true) == false ]]
done
