#!/bin/bash
set -euo pipefail
repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [ "${1:-}" = "--uninstall" ]; then
  exec /usr/bin/python3 "$repo/scripts/renew-ios.py" --uninstall-agent
fi
exec /usr/bin/python3 "$repo/scripts/renew-ios.py" --install-agent
