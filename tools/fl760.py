#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Build a modified ThinkPad 760E/ED/EL BIOS image ($001D000 / $001E000 SVGA, $0022000 XGA; 512 KB, IBM 1999).

  fl760.py IBM.FL1 OUT.FL1 --setup tpsetup_rom760.elf --date MM/DD/YY [--fast blobA_fast.bin]

The image format is the 755CE's (tools/fl1.py): blob A (Easy-Setup) at 00000, blob B (boot logo) at 20000, each
region headed by a directory of two 8-byte entries (dd far pointer to [dd packed, dd unpacked, lh5 stream],
dd packed+8). IBM uses only the first entry of each. IBM's launcher (runtime F000:6323, copied to 6000:0000)
takes AL = window (3 = flash 00000, 2 = flash 20000), AH bit 0 = use the second entry, ES:DI = destination.

What this does:
  * blob A: IBM's Easy-Setup with the animation delays removed (patch_fastsetup.py), recompressed.
  * tpsetup (ROM build rom760, no Easy-Setup inside) as an lh5 stream right behind blob A in region 00000,
    registered as that directory's second entry (window 3, AH = 1). Region 20000 has no room: 30000-3CBFF
    holds a raw program of IBM's ("We Love ThinkPad ! ... Daikoku"), outside any directory entry.
  * POST hooks in the runtime F000 bank (bank5), in IBM's CC padding at F000:0384..0443:
      45EB  xor bx,bx / jmp ret (no F1, no errors)  -> boot stub: "TPBS" at 0:04F0, run tpsetup, bx=0, ret
      4618  call 6308 (Easy-Setup, F1 or errors)      -> F1 stub: run tpsetup, call AFAD as IBM does, then boot
    tpsetup is started like IBM starts Easy-Setup (ES:DI = 1000:0000, push cs + near call, RETF back);
    its EASY-SETUP item restores POST's stack and jumps to F000:6308, IBM's own Easy-Setup path.
  * date (both copies, bank5 and bank7 FFF5), every region checksum.
The boot block (flash 7C570-7FFFF, IBM's factory programmer) is never written by UPDTFLSH; not touched here.
"""
import argparse, os, struct, subprocess, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import lh5, fl1

B5 = 0x50000                      # runtime F000 bank
SVGA_SITES = dict(boot=0x45EB, f1=0x4618, after=0xAFAD, setup=0x6308, launcher=0x6323)   # $001D000/$001E000
SETUP_SIG = bytes.fromhex('b800108ec0bf0000b800e08ed833f6b0')
SITES = dict(SVGA_SITES)
STUB_AT = 0x0390                  # SVGA: inside the CC padding 0384..0443
PAD_END = 0x0444


def find_sites(img):
    """The XGA file ($0022000) is the same code shifted: find IBM's Easy-Setup path (6308 on the SVGA) by its
    first 16 bytes and move every site by the same amount; hooks() then checks each one. The XGA's CC padding
    is shorter (0384..03D3), so the stubs start at its first byte there."""
    global STUB_AT, PAD_END
    b5 = img[B5:B5 + 0x10000]
    assert b5.count(SETUP_SIG) == 1, "IBM's Easy-Setup path not found"
    d = b5.find(SETUP_SIG) - SVGA_SITES['setup']
    for k, v in SVGA_SITES.items():
        SITES[k] = v + d
    i = 0x384
    assert b5[i] == 0xCC and b5[i - 1] != 0xCC, "CC padding does not start at 0384"
    while b5[i] == 0xCC:
        i += 1
    PAD_END = i
    STUB_AT = 0x390 if PAD_END >= 0x444 else 0x384
    return d


def rel(frm, to):
    return ((to - frm) & 0xFFFF).to_bytes(2, 'little')


def program(elf, setup):
    syms = {}
    for line in subprocess.run(['nm', elf], capture_output=True, text=True, check=True).stdout.splitlines():
        p = line.split()
        if len(p) == 3:
            syms[p[2]] = int(p[0], 16)
    binf = elf[:-4] + '.bin'
    img = bytearray(open(binf, 'rb').read())
    end = syms['_end_image']
    assert len(img) <= end and end + 0x1800 <= 0xFFF0, hex(end)
    img += bytes(end - len(img))                  # bss as zeros, payload_len = 0 (nothing nested)
    assert struct.unpack_from('<I', img, syms['payload_len'])[0] == 0
    img[syms['payload_pn']:syms['payload_pn'] + 8] = b'xxxxxxx\0'   # this ROM's Easy-Setup is the 760's own
    j = bytes.fromhex('ea0863' '00f0')             # crt0: ljmp F000:6308 (CHAIN_ROM, the SVGA address)
    assert img.count(j) == 1, "tpsetup's jump to IBM's Easy-Setup path not found"
    i = img.find(j)
    img[i + 1:i + 3] = setup.to_bytes(2, 'little')   # this file's address (XGA: 62F8)
    return bytes(img)


def hooks(img):
    b = lambda o: B5 + o
    s = SITES
    assert img[b(s['boot']):b(s['boot']) + 3] == bytes.fromhex('33dbeb'), "boot point not as expected"
    assert img[b(s['boot']) + 4 + img[b(s['boot']) + 3]] == 0xC3, "boot jmp does not go to a ret"
    assert img[b(s['f1']):b(s['f1']) + 3] == b'\xe8' + rel(s['f1'] + 3, s['setup']), "4618 is not call 6308"
    assert img[b(s['f1']) + 3:b(s['f1']) + 6] == b'\xe8' + rel(s['f1'] + 6, s['after']), "461B is not call AFAD"
    assert img[b(s['setup']):b(s['setup']) + 16] == bytes.fromhex('b800108ec0bf0000b800e08ed833f6b0'), "6308 changed"
    assert all(c == 0xCC for c in img[b(0x384):b(PAD_END)]), "padding not free"
    # run tpsetup: ES:DI = 1000:0000, DS:SI = E000:0000, AL = 3 (flash 00000 window), AH = 1 (second entry)
    run_at = STUB_AT
    run = bytearray(bytes.fromhex('b800108ec031ffb800e08ed831f6b80301e8'))
    run += rel(run_at + len(run) + 2, s['launcher'])
    run += bytes.fromhex('ea00000010')            # jmp 1000:0000 (as IBM's 6308 does)
    boot_at = run_at + len(run)
    # pusha, push ds, push es, ds = 0, "TPBS" at 0:04F0, push cs, call run (far frame for tpsetup's RETF)
    boot = bytearray(bytes.fromhex('601e0631c08ed8c706f0045450c706f2044253' '0ee8'))
    boot += rel(boot_at + len(boot) + 2, run_at)
    if PAD_END >= 0x444:
        boot += bytes.fromhex('31c08ed8a3f004a3f204071f6131dbc3')   # clear TPBS, pop es/ds, popa, bx = 0, ret
    else:                                         # short padding (XGA): tpsetup clears TPBS itself on entry
        boot += bytes.fromhex('071f6131dbc3')     # pop es/ds, popa, bx = 0, ret
    f1_at = boot_at + len(boot)
    f1 = bytearray(bytes.fromhex('601e060ee8')); f1 += rel(f1_at + len(f1) + 2, run_at)
    f1 += bytes.fromhex('071f61e8'); f1 += rel(f1_at + len(f1) + 2, s['after'])   # pop es/ds, popa, call AFAD
    f1 += bytes.fromhex('83c40231dbc3')           # drop the return to 461B, bx = 0 -> boot (as the 755C stub)
    stubs = run + boot + f1
    assert STUB_AT + len(stubs) <= min(PAD_END, 0x440), len(stubs)
    img[b(STUB_AT):b(STUB_AT) + len(stubs)] = stubs
    img[b(s['boot']):b(s['boot']) + 4] = b'\xe8' + rel(s['boot'] + 3, boot_at) + b'\xc3'
    img[b(s['f1']):b(s['f1']) + 3] = b'\xe8' + rel(s['f1'] + 3, f1_at)
    print(f"POST hooks: run F000:{run_at:04X}, boot F000:{boot_at:04X}, F1 F000:{f1_at:04X} ({len(stubs)} bytes)")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('ibm'); ap.add_argument('out')
    ap.add_argument('--setup', required=True, help='tpsetup_rom760.elf (the .bin next to it is used)')
    ap.add_argument('--date', required=True)
    ap.add_argument('--fast', help='blob A with the delays removed (patch_fastsetup.py)')
    a = ap.parse_args()
    img = bytearray(open(a.ibm, 'rb').read())
    assert len(img) == 0x80000 and img[0x40000:0x40007] == b'xxxxxxx', "not an IBM 760 image"
    assert img[0x5FFF5:0x5FFFD] == img[0x7FFF5:0x7FFFD], "dates differ"
    if a.fast:                                    # blob A: same header, new stream
        raw = open(a.fast, 'rb').read()
        st = lh5.encode(raw)
        assert 0x18 + len(st) <= 0x1FFFF, "blob A does not fit"
        img[0x00000:0x20000] = bytes(0x20000)
        struct.pack_into('<IIIII', img, 0, 0xE0000010, len(st) + 8, 0, 0, 0)
        struct.pack_into('<II', img, 0x10, len(st), len(raw))
        img[0x18:0x18 + len(st)] = st
        print(f"blob A: fast Easy-Setup, packed 0x{len(st):x}, free {0x1FFFF - 0x18 - len(st)}")
    # tpsetup right behind blob A, 16-byte aligned so its far pointer is SEG:0000 (no 64K wrap while decoding)
    end_a = 0x18 + struct.unpack_from('<I', img, 0x10)[0]
    tp_at = (end_a + 15) & ~15
    assert not any(img[0x08:0x10]), "second entry of 00000 already used"
    assert not any(img[end_a:0x1FFFF]), "region 00000 not empty after blob A"
    d = find_sites(img)
    print(f"IBM's Easy-Setup path at F000:{SITES['setup']:04X} ({'SVGA layout' if d == 0 else f'shifted {d:+#x} from the SVGA'})")
    prog = program(a.setup, SITES['setup'])
    st = lh5.encode(prog)
    assert lh5.decode(st, len(prog)) == prog
    assert tp_at + 8 + len(st) <= 0x1FFFF, f"tpsetup does not fit: {tp_at + 8 + len(st) - 0x1FFFF} bytes too many"
    struct.pack_into('<II', img, tp_at, len(st), len(prog))
    img[tp_at + 8:tp_at + 8 + len(st)] = st
    struct.pack_into('<HHI', img, 0x08, 0x0000, 0xE000 + (tp_at >> 4), len(st) + 8)
    print(f"tpsetup: 0x{len(prog):x} -> 0x{len(st):x} at flash {tp_at:05X} ({0xE000 + (tp_at >> 4):04X}:0000 in "
          f"window 3), free {0x1FFFF - tp_at - 8 - len(st)}")
    hooks(img)
    d = a.date.encode()
    assert len(d) == 8 and d[2:3] == b'/' and d[5:6] == b'/'
    for o in (0x5FFF5, 0x7FFF5):
        img[o:o + 8] = d
    fl1.fix_sums(img)
    fl1.check(img)
    open(a.out, 'wb').write(img)


if __name__ == '__main__':
    main()
