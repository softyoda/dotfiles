#!/usr/bin/env bash
set -euo pipefail
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*)
    script="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/Repair-BlendAssociation.ps1"
    exec powershell.exe -NoProfile -File "$(cygpath -w "$script")" -Check
    ;;
  *) echo 'Association Windows : vérification PowerShell nécessaire, sans objet sous Linux.' >&2; exit 1 ;;
esac
