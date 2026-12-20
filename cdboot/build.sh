#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# build the cdboot floppy: out/cdboot.img (1.44 MB). Extra nasm flags (e.g. -DDEBUGCON) as arguments.
set -e
cd "$(dirname "$0")"
mkdir -p out
nasm -f bin -o out/res.bin res.asm
nasm -f bin "$@" -o out/main.bin main.asm
N=$(( ($(stat -c%s out/main.bin) + 2047 + 511) / 512 ))     # + the 2 KB buffer at its end
RESV=$((N + 1))
nasm -f bin -DRESV=$RESV -o out/boot.bin boot.asm
python3 - "$RESV" <<'PY'
import sys
resv = int(sys.argv[1])
img = bytearray(1474560)
b = open('out/boot.bin', 'rb').read(); img[0:512] = b
m = open('out/main.bin', 'rb').read(); img[512:512 + len(m)] = m
for f in (0, 1):                                # FAT12: media F0, two empty FATs
    o = (resv + f * 9) * 512
    img[o:o + 3] = b'\xf0\xff\xff'
open('out/cdboot.img', 'wb').write(img)
PY
echo "out/cdboot.img: main.bin $(stat -c%s out/main.bin) bytes, resident $(stat -c%s out/res.bin) bytes"
