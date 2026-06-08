#!/usr/bin/env bash
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
  echo "Run with sudo: sudo scripts/uninstall-linux-systemd.sh" >&2
  exit 1
fi

systemctl disable --now owntracks-dawarich-bridge.service 2>/dev/null || true
rm -f /etc/systemd/system/owntracks-dawarich-bridge.service
rm -f /usr/local/bin/owntracks-dawarich-bridge
systemctl daemon-reload

echo "Removed service and binary."
echo "Preserved /etc/owntracks-dawarich-bridge in case it contains secrets."
