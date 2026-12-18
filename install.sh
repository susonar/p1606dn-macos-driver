#!/bin/bash
# Install the HP LaserJet Professional P1606dn driver (foo2zjs) on macOS and
# add the printer.
#
#   sudo ./install.sh --printer HOST [--paper A4] [--shift-up MM] [--shift-right MM] [--share]
#
#   --printer HOST     the printer's network name or IP address (required),
#                      e.g. NPIxxxxxx.local or 192.168.1.50
#   --shift-up MM      move the printout up by MM millimetres (negative = down)
#   --shift-right MM   move the printout right by MM millimetres (negative = left)
#   --paper SIZE       default paper size: Letter (default) or A4
#   --share            share the printer with other devices on the network
#
# Needs the Xcode Command Line Tools (xcode-select --install) and curl.
set -euo pipefail

FOO2ZJS_VERSION=20200505dfsg0
FOO2ZJS_TARBALL=foo2zjs_${FOO2ZJS_VERSION}.orig.tar.xz
FOO2ZJS_URL=https://deb.debian.org/debian/pool/main/f/foo2zjs/${FOO2ZJS_TARBALL}
FOO2ZJS_SHA256=87465e6a31f8501b90508d50e97901d2cce8b5b3de5418cc156e66d5c500421b

DEST=/Library/Printers/foo2zjs
QUEUE=HP_LaserJet_P1606dn
PRINTER="" SHIFT_UP=0 SHIFT_RIGHT=0 SHARE=false PAPER=Letter

usage() { sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'; exit 1; }
is_number() { [[ "$1" =~ ^-?[0-9]+([.][0-9]+)?$ ]]; }

while [ $# -gt 0 ]; do
  case "$1" in
    --printer)     PRINTER="${2:-}"; shift 2 ;;
    --shift-up)    SHIFT_UP="${2:-}"; shift 2 ;;
    --shift-right) SHIFT_RIGHT="${2:-}"; shift 2 ;;
    --paper)       PAPER="${2:-}"; shift 2 ;;
    --share)       SHARE=true; shift ;;
    -h|--help)     usage ;;
    *) echo "Unknown option: $1"; usage ;;
  esac
done

[ -n "$PRINTER" ] || { echo "Missing --printer HOST"; usage; }
[[ "$PRINTER" =~ ^[A-Za-z0-9.:-]+$ ]] || { echo "Invalid printer address: $PRINTER"; exit 1; }
case "$PAPER" in Letter|A4) ;; *) echo "Paper must be Letter or A4"; exit 1 ;; esac
is_number "$SHIFT_UP" && is_number "$SHIFT_RIGHT" || { echo "Shifts must be numbers (mm)"; exit 1; }
[ "$(id -u)" -eq 0 ] || { echo "Please run with sudo."; exit 1; }
command -v cc >/dev/null || { echo "Install the Command Line Tools first: xcode-select --install"; exit 1; }

HERE="$(cd "$(dirname "$0")" && pwd)"
BUILD="$(mktemp -d)"
trap 'rm -rf "$BUILD"' EXIT

echo "1/4  Downloading and checking foo2zjs source from Debian"
curl -fsSL -o "$BUILD/$FOO2ZJS_TARBALL" "$FOO2ZJS_URL"
echo "$FOO2ZJS_SHA256  $BUILD/$FOO2ZJS_TARBALL" | shasum -a 256 -c -

echo "2/4  Building"
tar -xf "$BUILD/$FOO2ZJS_TARBALL" -C "$BUILD"
make -s -C "$BUILD/foo2zjs-$FOO2ZJS_VERSION" foo2zjs
cc -O2 -Wall -Wno-deprecated-declarations \
  -DSHIFT_UP_MM="$SHIFT_UP" -DSHIFT_RIGHT_MM="$SHIFT_RIGHT" \
  -o "$BUILD/rastertozjs" "$HERE/src/rastertozjs.c" -lcups

echo "3/4  Installing to $DEST"
mkdir -p "$DEST/bin" "$DEST/filter"
install -o root -g wheel -m 755 "$BUILD/foo2zjs-$FOO2ZJS_VERSION/foo2zjs" "$DEST/bin/foo2zjs"
install -o root -g wheel -m 755 "$BUILD/rastertozjs" "$DEST/filter/rastertozjs"
install -o root -g wheel -m 644 "$HERE/ppd/HP-LaserJet-P1606dn-foo2zjs.ppd" "$DEST/HP-LaserJet-P1606dn-foo2zjs.ppd"

echo "4/4  Adding the printer"
lpadmin -p "$QUEUE" -E \
  -D "HP LaserJet P1606dn" \
  -v "socket://$PRINTER:9100" \
  -P "$DEST/HP-LaserJet-P1606dn-foo2zjs.ppd" \
  -o printer-is-shared="$SHARE" \
  -o PageSize="$PAPER" 2> >(grep -v -i deprecated >&2)
if [ "$SHARE" = true ]; then
  cupsctl --share-printers
fi

lpstat -p "$QUEUE" -v "$QUEUE"
echo "Done. Shift up ${SHIFT_UP} mm, right ${SHIFT_RIGHT} mm, shared: ${SHARE}."
echo "Print a test:  lp -d $QUEUE /path/to/file.pdf"
