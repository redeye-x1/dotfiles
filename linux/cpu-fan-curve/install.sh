#!/bin/sh
# Linux only (not stowed): applies the fan curve now and on every boot.
set -eu
cd "$(dirname "$0")"
sudo install -m 755 cpu-fan-curve.sh /usr/local/bin/cpu-fan-curve
sudo install -m 644 cpu-fan-curve.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now cpu-fan-curve.service
