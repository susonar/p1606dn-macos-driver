#!/bin/bash
# Remove the HP LaserJet P1606dn printer and driver:  sudo ./uninstall.sh
set -euo pipefail
[ "$(id -u)" -eq 0 ] || { echo "Please run with sudo."; exit 1; }
lpadmin -x HP_LaserJet_P1606dn 2>/dev/null || true
rm -rf /Library/Printers/foo2zjs
echo "Removed. If you set up AirPrint, also run (without sudo): ./airprint/setup-airprint.sh --remove"
