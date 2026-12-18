#!/bin/bash
# Make the shared P1606dn visible to iPhones and iPads (AirPrint).
# Run as your normal user (not sudo), after: sudo ./install.sh ... --share
#
#   ./airprint/setup-airprint.sh           set up and start
#   ./airprint/setup-airprint.sh --remove  stop and remove
#
# macOS printer sharing does not announce this printer as AirPrint, so this
# adds a Bonjour (dns-sd) record with the _universal subtype that points at
# this Mac's printing system (port 631). The Mac must be on (sleep is fine if
# "Wake for network access" is enabled).
set -euo pipefail
LABEL=local.printer.airprint-p1606dn
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
QUEUE=HP_LaserJet_P1606dn

[ "$(id -u)" -ne 0 ] || { echo "Run this without sudo."; exit 1; }

if [ "${1:-}" = "--remove" ]; then
  launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
  rm -f "$PLIST"
  echo "AirPrint announcement removed."
  exit 0
fi

lpstat -p "$QUEUE" >/dev/null 2>&1 || { echo "Printer $QUEUE not found. Run install.sh first."; exit 1; }

mkdir -p "$HOME/Library/LaunchAgents"
cat > "$PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array>
    <string>/usr/bin/dns-sd</string><string>-R</string>
    <string>HP LaserJet P1606dn (AirPrint)</string>
    <string>_ipp._tcp,_universal</string><string>local</string><string>631</string>
    <string>txtvers=1</string><string>qtotal=1</string>
    <string>rp=printers/$QUEUE</string>
    <string>ty=HP LaserJet P1606dn</string>
    <string>product=(HP LaserJet P1606dn)</string>
    <string>pdl=application/pdf,image/urf,image/jpeg,image/png</string>
    <string>URF=W8,SRGB24,CP1,RS600,DM1</string>
    <string>Color=F</string><string>Duplex=T</string>
    <string>Transparent=T</string><string>Binary=T</string>
    <string>kind=document</string>
  </array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
</dict>
</plist>
PLIST
plutil -lint "$PLIST" >/dev/null
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$PLIST"
echo "AirPrint announcement started: \"HP LaserJet P1606dn (AirPrint)\"."
