# HP LaserJet Professional P1606dn driver for modern macOS

Print to an **HP LaserJet Professional P1606dn** from current macOS, from the normal Print menu, including **two-sided printing**. Optionally share it to **iPhone and iPad (AirPrint)** through your Mac.

HP and Apple don't supply a working driver for this printer on current macOS. Apple's last HP driver package (v5.1.1) says "not compatible with macOS v12 and newer". The P1606dn isn't an AirPrint printer and only understands HP's ZjStream language. This project connects macOS's printing system to the open-source [foo2zjs](https://packages.debian.org/source/sid/foo2zjs) driver, which supports ZjStream.

> **Unofficial.** Not made or supported by HP or Apple. No warranty (see [LICENSE](LICENSE)).

## Tested with

- HP LaserJet Professional P1606dn, connected by Ethernet
- macOS 27.2 on Apple silicon (Mac mini)
- US Letter paper, single- and two-sided; printing from macOS apps and from iPhone through AirPrint sharing

Other ZjStream printers in the same family (P1102, P1566) may work with small changes, but they haven't been tested.

## How it works

```
App → macOS (PDF → 8-bit gray raster) → rastertozjs → foo2zjs → printer (port 9100)
```

- `src/rastertozjs.c` is a small CUPS filter. It takes the page images macOS produces, dithers them to black and white, places them on the full sheet at the exact position (with optional calibration), and pipes them to foo2zjs. It also passes the two-sided setting on.
- `ppd/HP-LaserJet-P1606dn-foo2zjs.ppd` tells macOS about the printer: paper sizes, 1200×600 / 600 dpi, two-sided options, and a 0.25 in (6.35 mm) printable margin on every side.
- `install.sh` downloads foo2zjs's source from Debian, checks its SHA-256, builds it and the filter, installs them in `/Library/Printers/foo2zjs`, and adds the printer.

No prebuilt programs are included. Everything is built from source on your Mac.

## Install

1. Install Apple's command line tools if you don't have them:
   ```
   xcode-select --install
   ```
2. Find your printer's network name or IP address. You can see it on the printer's configuration page, or run:
   ```
   dns-sd -B _pdl-datastream._tcp
   ```
   then `dns-sd -L "<name shown>" _pdl-datastream._tcp`. Look for something like `NPIxxxxxx.local`. The name is better than an IP address because it keeps working if the address changes.
3. Run the installer:
   ```
   sudo ./install.sh --printer NPIxxxxxx.local
   ```
   Options:
   - `--paper A4` makes A4 the default paper size (otherwise Letter).
   - `--share` shares the printer with other devices on your network.
   - `--shift-up MM` and `--shift-right MM` add a position correction (see Calibrate).

The printer then appears as **HP LaserJet P1606dn** in every app's Print menu. Choose **Two-Sided → Long-Edge Binding** for duplex.

When printing pages designed to an exact size, set **Scale to 100%** in the Print window, not "Scale to Fit".

## Calibrate the position (optional)

Printers place the page slightly differently, often by 1–3 mm. To correct yours:

1. Print the measurement sheet (`tools/measurement-sheet.pdf`, made from the `.ps` source next to it) at 100%:
   ```
   lp -d HP_LaserJet_P1606dn -o Duplex=None tools/measurement-sheet.pdf
   ```
2. With a ruler, measure the gaps from each paper edge to the border line at the labelled ticks (A–H). The target is 6.4 mm each. Also measure the sizes S1, S2, W and T.
3. Work out the shifts:
   - **shift-up** = (top gap − bottom gap) / 2. For example, top 9 mm and bottom 3 mm gives `--shift-up 3`.
   - **shift-right** = (right gap − left gap) / 2. For example, left 5 mm and right 6.5 mm gives `--shift-right 0.75`. A negative result moves the page left.
4. Reinstall with the values:
   ```
   sudo ./install.sh --printer NPIxxxxxx.local --shift-up 3 --shift-right 0.75
   ```

The driver can only shift the page, not rotate it. A slight tilt comes from the paper feed. Snug the tray's paper guides against the stack and fan the paper before loading.

## iPhone and iPad (AirPrint)

macOS printer sharing doesn't announce this printer as AirPrint. After installing with `--share`, run this as your normal user (without sudo):

```
./airprint/setup-airprint.sh
```

This adds a small background task that announces **"HP LaserJet P1606dn (AirPrint)"** on your network. iPhone and iPad print jobs go to your Mac, which converts them for the printer. The Mac must be on. Sleep is fine if *Wake for network access* is enabled in Energy settings. To remove it, run `./airprint/setup-airprint.sh --remove`.

## Limitations

- Black and white only. Grey areas and photos print as fine dots (ordered dither).
- No toner-level or status reporting in macOS. Open the printer's own web page (its IP address in a browser) for that.
- Not true edge-to-edge printing: the printable area stops 0.25 in from each edge.
- PPD-based drivers are deprecated in CUPS (you'll see a warning when the printer is added). They still work in current macOS, but a future macOS may drop them.

## Uninstall

```
./airprint/setup-airprint.sh --remove    # only if you set up AirPrint
sudo ./uninstall.sh
```

## Credits and license

- **foo2zjs** by Rick Richardson and contributors, GPL-2.0-or-later. It's downloaded from Debian's source package (`foo2zjs_20200505dfsg0`), which has the non-free printer firmware files removed. This printer doesn't need them.
- The CUPS filter, PPD, scripts and measurement sheet in this repository are released under the **GNU General Public License v2 or later**. See [LICENSE](LICENSE).
