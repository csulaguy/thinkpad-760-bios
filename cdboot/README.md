# cdboot: CD-ROM boot (El Torito) for the ThinkPad 760

IBM's 760 BIOS can't boot from a CD. cdboot adds that: an ATAPI CD-ROM driver and El Torito support, so a
bootable CD starts the way it would on a later machine. It works in two steps:

1. **Now: a boot diskette** (`out/cdboot.img`, 1.44 MB). Put the CD in, boot the diskette, and it starts the CD.
   Nothing gets flashed.
2. **Later: in the BIOS.** The same code goes into the 13 KB of free flash at the end of the second 128 KB region
   (flash 3CBDA-3FFFE), with an F2 "Boot CD-ROM" key on the tpsetup summary screen.

## What it does

- Looks for an ATAPI CD-ROM drive in this order: secondary master, secondary slave, primary slave. The primary
  master is the hard disk. If a drive has no disc, it tries the next one.
- Reads the El Torito boot catalog and starts the boot image:
  - **No emulation** (Windows NT 4, Windows 2000, ISOLINUX/Linux CDs): the CD is BIOS drive E0h, with 2048-byte
    sectors through the INT 13h extensions (41h, 42h, 48h) and the El Torito status call (4B01h).
  - **Diskette emulation** (Windows 98 and other DOS-based CDs): the 1.2, 1.44 or 2.88 MB boot image becomes drive
    A:, read only, and the real diskette drive becomes B:.
  - **Hard disk emulation** (rare): not supported yet.
- If there's no drive, no disc or no bootable disc, it says so and boots the hard disk.
- The driver stays resident in 4 KB at the top of conventional memory (the memory size at 40:13 goes down by 4 KB),
  as with other CD-booting BIOSes. Once Windows or Linux loads its own CD driver, it no longer uses it.

Windows 95 retail CDs and OS/2 Warp 3/4 CDs aren't bootable at all, on any machine: boot their setup diskettes.

## Status

| test | result |
|---|---|
| QEMU, no-emulation test CD (`test/ne.asm`: 41h, 48h, 4B01h, 42h single and multi-sector, write refused, hard disk untouched) | pass |
| QEMU, diskette-emulation test CD (`test/fe.asm`: geometry, last sector, a whole track, write protect, real diskette as B:, 4B01h) | pass |
| QEMU, CD drive as secondary master, secondary slave, primary slave; no drive; empty drive first | pass |
| QEMU, ISOLINUX loading a Linux kernel and a 52 MB initrd from the CD | boots |
| QEMU, IBM DOS diskette as a diskette-emulation CD | boots, runs its AUTOEXEC |
| real ThinkPad 760 with its CD-ROM drive | **not tested yet** |

Because it hasn't run on the 760 yet, there's no image in `releases/`.

## Build

    ./build.sh                 # out/cdboot.img (needs nasm, python3); -DDEBUGCON copies messages to QEMU's port E9h
    test/mkiso.sh              # the two test CDs (needs genisoimage)
    cd test && python3 run.py ne.iso       # boots out/cdboot.img in QEMU with ne.iso as the secondary master
