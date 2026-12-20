# run.py ISO [index] [seconds]: boot the cdboot floppy in QEMU with ISO as an IDE CD (index 2 = secondary master)
import subprocess, sys, time, os
iso = sys.argv[1]; idx = sys.argv[2] if len(sys.argv) > 2 else '2'; secs = float(sys.argv[3]) if len(sys.argv) > 3 else 8
out = '/tmp/cdboot-dcon.txt'
if os.path.exists(out): os.unlink(out)
hd = '/tmp/cdboot-hd.img'
if not os.path.exists(hd): open(hd, 'wb').truncate(10 << 20)
args = ['qemu-system-i386', '-cpu', 'pentium', '-m', '32', '-display', 'none', '-boot', 'a',
        '-drive', 'file=../out/cdboot.img,if=floppy,format=raw,index=0',
        '-drive', 'file=%s,if=ide,index=0,format=raw' % hd,
        '-debugcon', 'file:' + out]
if iso == 'none': args += ['-nodefaults']
if iso != 'none': args += ['-drive', 'file=%s,if=ide,index=%s,media=cdrom' % (iso, idx)]
q = subprocess.Popen(args); time.sleep(secs); q.kill(); q.wait()
print(open(out, errors='replace').read())
