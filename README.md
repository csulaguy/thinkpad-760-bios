# thinkpad-760-bios

Custom BIOS work for the IBM ThinkPad 760E/ED/EL. This is the sister project of
[thinkpad-755c-bios](https://github.com/csulaguy/thinkpad-755c-bios), and it uses the same **tpsetup** (a text-mode
BIOS setup that goes into the flash, with IBM's graphical Easy-Setup kept inside it). The tpsetup source lives in that
repository. This one holds the 760-specific tools, the TPSHELL/PS2 diskette sources and the notes
([docs/760.md](docs/760.md)).

Images go into `releases/` only after they have been flashed and checked on a real machine. The release diskette is
built from IBM's own BIOS update diskette, so it contains IBM's BIOS, IBM's flasher and IBM's DOS boot files, with our
changes. That IBM material is IBM's property, not covered by this project's license; it's included only so this old
hardware can still be used. Rights holders who want it removed: open an issue and it will be taken down.

## Release

| image | what | tested |
|---|---|---|
| [`760-svga-id11-tpsetup-120499.img`](https://github.com/csulaguy/thinkpad-760-bios/raw/main/releases/760-svga-id11-tpsetup-120499.img) | **760 SVGA, system ID 11h only** (`$001D000`). BIOS date 12/04/99: tpsetup in ROM (F1) with boot summary screen and countdown, writable Advanced Setup (two-column menu, settings grouped), parallel port settings, Easy Setup without its animation delays, POST errors and pending configuration changes straight to Easy Setup, memory counted above 64 MB, BIOS FRU part number shown. No-battery flasher (the AC check stays) | **flashed and working** on a 760EL SVGA |

Write it to a 1.44 MB floppy with RawWrite for Windows (or `dd`), check the SHA-256 against
[releases/SHA256SUMS](releases/SHA256SUMS), boot it and pick "Update system program". It holds only the ID 11h BIOS
file: on any other 760 the flasher finds nothing to flash. IBM's part numbers, copyright strings and model bytes are never changed, because some
software checks them. The only change to IBM's own BIOS data is the BIOS date, which IBM's flasher requires.


## CD-ROM boot (in progress)

The 760's BIOS can't boot from a CD; IBM never added El Torito. [cdboot/](cdboot/) is our ATAPI CD-ROM driver plus El
Torito support, first as a boot diskette and later in the flash with an F2 key on the summary screen. It handles both
boot types that period CDs use: no emulation (Windows NT 4, Windows 2000, Linux) and diskette emulation (Windows 98).
It passes its tests in QEMU, including a full Linux boot through ISOLINUX, but hasn't been tried on a real 760 yet.
## SVGA only, so far

**All the work so far is on the SVGA 760 (IBM's SVGA BIOS diskette, file `$001D000.FL1`, SMAPI system ID 11h).**
The test machine is a 760EL SVGA with a Pentium 120.

The XGA 760 models are a separate BIOS, not just a different setting:

- **A different BIOS file and diskette.** IBM ships the XGA BIOS (`$0022000.fl1`, system ID 21h) on its own update
  diskette. IBM's flasher picks the file by the SMAPI system ID, so an SVGA image never goes onto an XGA machine.
- **Different code inside.** Easy-Setup (flash 00000) and the POST error bank (40000) are the same in all three of
  IBM's 760 files. The runtime F000 bank (50000), the video BIOS (60000), the boot logo blob (20000) and the top bank
  (70000) all differ on the XGA. The POST hooks in tpsetup are at fixed addresses in the runtime bank, so they have to be
  found again for the XGA file.
- **A different flasher.** The XGA diskette's `UPDTFLSH.EXE` is different code. The no-battery patch doesn't find its
  site there, and `patch_nobattery.py` refuses to touch it.
- **No XGA machine to test on.**

The SVGA diskette also carries `$001E000.FL1` (system ID 18h, nearly identical to 11h: it differs in the video BIOS and
a few bytes). Our builds and diskettes are for ID 11h only until an ID 18h machine turns up.

## Status (2026-12-20)

| | 760 SVGA, ID 11h (`$001D000`) | 760 XGA, ID 21h (`$0022000`) |
|---|---|---|
| Unpack/repack flash image, region checksums | done | done (same format) |
| BIOS dump from a boot floppy (tpsetup DUMP) | **done on the machine**, matches IBM's file | not started |
| tpsetup in ROM (F1) with boot summary screen and countdown | **flashed and working** (12/01/99 build) | not started |
| Easy-Setup without animation delays | **flashed and working** | patch matches (same blob), not built |
| Flashing without a battery pack (AC only) | **flashed and working** | no (different flasher) |
| Writable Advanced Setup, two-column menu (tpsetup 1.31) | **flashed and working** (12/04/99) | not started |
| CMOS map | **mapped with PS2 4.15a on the machine** ([docs/760.md](docs/760.md)) | not started |
| Parallel port in Advanced Setup (CMOS 22h, encoding confirmed with PS2 on the machine) | **flashed and working** (12/04/99) | not started |
| PS2 on the flash diskette (TPSHELL, logs to `A:\PS2LOG.TXT`) | **working on the machine** | not started |
| CD-ROM boot (El Torito) | planned: IBM's 760 BIOS has none | planned |

## What's here

| path | what |
|---|---|
| `tools/fl760.py` | builds the modified 760 BIOS: tpsetup as a second lh5 stream behind Easy-Setup, POST hooks in IBM's padding, date, checksums |
| `tools/fl1.py`, `tools/lh5.py` | unpack/repack IBM's 512 KB flash image format, and the lh5 coder IBM's decoder reads |
| `tools/patch_fastsetup.py` | removes Easy-Setup's animation delays |
| `tools/patch_nobattery.py` | removes the battery check from IBM's flasher (755C/355/360 and 760 SVGA; the AC check stays) |
| `tpshell/` | TPSHELL (a tiny shell that runs PS2 and logs its output plus a CMOS dump to A:) and TPRAM (RAM disk) |
| `docs/760.md` | the reverse-engineering notes: image layout, launcher, POST hooks, flasher checks, CMOS map |

**Keep the AC adapter plugged in for the whole flash.** With the battery check gone nothing else checks power, and a
power cut halfway through bricks the machine.

## License

GPL-2.0-only (see [LICENSE](LICENSE)). The IBM material on the release diskette (BIOS, flasher, DOS boot files) is IBM's and not covered by this license.
