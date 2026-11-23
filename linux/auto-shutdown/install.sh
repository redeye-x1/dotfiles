#!/bin/sh
# Linux only (not stowed): installs the night-time idle shutdown as a system timer.
set -eu
cd "$(dirname "$0")"
sudo install -m 755 auto-shutdown.py /usr/local/bin/auto-shutdown
sudo install -m 644 auto-shutdown.service auto-shutdown.timer /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now auto-shutdown.timer
echo "Installed. Logs: journalctl -u auto-shutdown.service"
