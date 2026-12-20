#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# build the two QEMU test CDs (ne.iso: no emulation, fe.iso: 1.44 MB floppy emulation); then: python3 run.py ne.iso
set -e
cd "$(dirname "$0")"
nasm -f bin -o ne.bin ne.asm
nasm -f bin -o fe.bin fe.asm
mkdir -p ne_root fe_root
cp ne.bin ne_root/
python3 -c "
import struct
img = bytearray(1474560)
for n in range(1, 2880): img[n*512:n*512+4] = struct.pack('<I', n)
img[0:512] = open('fe.bin', 'rb').read()
open('fe_root/fe.img', 'wb').write(img)"
genisoimage -quiet -o ne.iso -b ne.bin -c boot.cat -no-emul-boot -boot-load-size 4 ne_root
genisoimage -quiet -o fe.iso -b fe.img -c boot.cat fe_root
