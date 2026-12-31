#!/bin/bash
set -euo pipefail
repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [ "${1:-}" = "--request" ]; then
  exec /usr/bin/python3 "$repo/scripts/renew-ios.py" "$@"
fi
log="$HOME/Library/Logs/scan-and-open-renew.log"
mkdir -p "$(dirname "$log")"
if [ -t 1 ]; then
  /usr/bin/python3 "$repo/scripts/renew-ios.py" "$@" 2>&1 | tee -a "$log"
else
  exec /usr/bin/python3 "$repo/scripts/renew-ios.py" "$@" >>"$log" 2>&1
fi
