# thinkpad-760-bios

Custom BIOS work for the IBM ThinkPad 760E/ED/EL. This is the sister project of
[thinkpad-755c-bios](https://github.com/csulaguy/thinkpad-755c-bios), and it uses the same **tpsetup** (a text-mode
BIOS setup that goes into the flash, with IBM's graphical Easy-Setup kept inside it). The tpsetup source lives in that
repository. This one holds the 760-specific tools, the TPSHELL/PS2 diskette sources and the notes
([docs/760.md](docs/760.md)).

There are no IBM files here and no release images yet. Images go into `releases/` only after they have been flashed
and checked on a real machine. IBM's part numbers, copyright strings and model bytes are never changed, because some
software checks them. The only change to IBM's own BIOS data is the BIOS date, which IBM's flasher requires.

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
| Writable Advanced Setup, two-column menu (tpsetup 1.31) | built (12/03/99), waiting for a flash | not started |
| CMOS map | **mapped with PS2 4.15a on the machine** ([docs/760.md](docs/760.md)) | not started |
| Parallel port in Advanced Setup (CMOS 22h, encoding confirmed with PS2 on the machine) | built (12/03/99), waiting for a flash | not started |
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

GPL-2.0-only (see [LICENSE](LICENSE)). IBM's BIOS, flasher and utilities are IBM's and aren't distributed here.
