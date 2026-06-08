#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

if [ "$(id -u)" -ne 0 ]; then
  echo "Run with sudo: sudo scripts/install-linux-systemd.sh" >&2
  exit 1
fi

if [ ! -x dist/owntracks-dawarich-bridge ]; then
  echo "Build dist/owntracks-dawarich-bridge first with scripts/build.sh." >&2
  exit 1
fi

install -d -m 0755 /etc/owntracks-dawarich-bridge
install -d -m 0755 /usr/local/bin
install -m 0755 dist/owntracks-dawarich-bridge /usr/local/bin/owntracks-dawarich-bridge

if [ ! -f /etc/owntracks-dawarich-bridge/owntracks-dawarich-bridge.env ]; then
  install -m 0600 packaging/systemd/owntracks-dawarich-bridge.env.example \
    /etc/owntracks-dawarich-bridge/owntracks-dawarich-bridge.env
  echo "Installed env example. Edit it before starting the service."
else
  echo "Existing env file preserved."
fi

install -m 0644 packaging/systemd/owntracks-dawarich-bridge.service \
  /etc/systemd/system/owntracks-dawarich-bridge.service

systemctl daemon-reload

echo "Next steps:"
echo "  sudoedit /etc/owntracks-dawarich-bridge/owntracks-dawarich-bridge.env"
echo "  sudo systemctl enable --now owntracks-dawarich-bridge.service"
echo "  sudo systemctl status owntracks-dawarich-bridge.service"
