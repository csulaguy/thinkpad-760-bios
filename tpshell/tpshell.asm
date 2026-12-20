; TPSHELL.COM - minimal DOS shell for mapping ThinkPad settings (SPDX-License-Identifier: GPL-2.0-only)
; CONFIG.SYS: SHELL=A:\TPSHELL.COM
; Each line typed is passed to A:\PS2.EXE as its command tail. PS2's output goes to A:\PS2LOG.TXT and is then
; shown on screen; after every command the CMOS (00-7Fh) is appended to the log too.
; Built-in commands: CMOS (dump CMOS only), FLASH (run IBM's BIOS update menu, A:\COMMAND.COM of an IBM flash
; diskette), REBOOT. An empty line does nothing.
; The PS2 files (PS2.EXE, and PS2MAIN.EXE + PS2.MSG of the newer DOS ThinkPad Configuration) go to the TPRAM disk
; at the first PS2 command, not at start-up: FLASH typed first runs with nothing else touched.
; While PS2 runs, INT 21h AH=30h answers DOS 6.00: the newer PS2 (4.15a) takes DOS 5.00, the version NT's DOS box
; reports, for Windows NT and calls PS2VDD.DLL with the NT BOP opcode (C4 C4): invalid opcode under the real
; PC DOS 5.00 of IBM's diskettes.
; nasm -f bin -o TPSHELL.COM tpshell.asm
        org 100h
start:
        mov sp, stack_top
        mov bx, (prog_end - start + 100h + 15) / 16
        mov ah, 4Ah                     ; shrink to our own size so EXEC has memory
        int 21h
        mov dx, banner
        call puts
        mov dx, hdr_start
        call log_str
        call log_cmos
main:
        mov dx, prompt
        call puts
        mov byte [inbuf], 120
        mov dx, inbuf
        mov ah, 0Ah
        int 21h
        mov dx, crlf
        call puts
        mov cl, [inbuf+1]
        xor ch, ch
        jcxz main
        ; upper-case copy for built-in compare
        mov si, inbuf+2
        mov di, ucbuf
        push cx
.uc:    lodsb
        cmp al, 'a'
        jb .k
        cmp al, 'z'
        ja .k
        sub al, 20h
.k:     stosb
        loop .uc
        mov byte [di], 0
        pop cx
        mov si, ucbuf
        mov di, s_cmos
        call streq
        je do_cmos
        mov si, ucbuf
        mov di, s_reboot
        call streq
        je do_reboot
        mov si, ucbuf
        mov di, s_flash
        call streq
        je do_flash
        cmp byte [ramtried], 0          ; first PS2 command: PS2 files to the RAM disk
        jne .ram
        mov byte [ramtried], 1
        push cx
        call setup_ram
        pop cx
.ram:   mov dl, [ps2path]               ; current drive = where PS2 runs from (FLASH may have changed it)
        sub dl, 'A'
        mov ah, 0Eh
        int 21h
        ; build command tail: " " + line + CR
        mov [tail], cl
        inc byte [tail]
        mov byte [tail+1], ' '
        mov si, inbuf+2
        mov di, tail+2
        rep movsb
        mov byte [di], 13
        ; log "> ps2 <line>"
        mov dx, s_cmdmark
        call log_str
        mov si, inbuf+2
        mov cl, [inbuf+1]
        call log_mem
        mov dx, crlf
        call log_str
        ; remember log size, redirect stdout to the log, run PS2
        call log_open                   ; BX = handle at end, DX:AX = old size
        jc main
        mov [logh], bx
        mov [oldsz], ax
        mov [oldsz+2], dx
        mov bx, 1
        mov ah, 45h                     ; dup stdout
        int 21h
        mov [savout], ax
        mov bx, [logh]
        mov cx, 1
        mov ah, 46h                     ; force stdout -> log
        int 21h
        mov ax, envblk                  ; our own environment: the first shell may have none (PSP:2C = 0)
        shr ax, 4
        mov bx, cs
        add ax, bx
        mov [pblock], ax
        mov word [pb_tail], tail
        mov [pb_tail+2], cs
        mov word [pb_fcb1], fcb
        mov [pb_fcb1+2], cs
        mov word [pb_fcb2], fcb
        mov [pb_fcb2+2], cs
        mov ax, 3521h                   ; DOS version 6.00 for PS2 only (see top)
        int 21h
        mov [old21], bx
        mov [old21+2], es
        push cs
        pop es
        mov dx, int21_ver
        mov ax, 2521h
        int 21h
        mov dx, ps2path
        mov bx, pblock
        mov ax, 4B00h
        int 21h
        mov [execerr], ax
        sbb ax, ax
        mov [execcf], ax
        push ds
        lds dx, [cs:old21]
        mov ax, 2521h
        int 21h
        pop ds
        push cs
        pop es
        mov bx, [savout]
        mov cx, 1
        mov ah, 46h                     ; restore stdout
        int 21h
        mov bx, [savout]
        mov ah, 3Eh
        int 21h
        mov bx, [logh]
        mov ah, 3Eh
        int 21h
        cmp word [execcf], 0
        je .ok
        mov dx, s_execfail
        call puts
        jmp .show
.ok:    mov ah, 4Dh                     ; exit code of PS2
        int 21h
        mov [retcode], al
.show:  call show_new                   ; print what PS2 wrote
        call log_cmos
        jmp main

; ---- find the TPRAM drive (volume label TPRAMDISK), copy PS2.EXE and PS2.MSG there, run PS2 from it
setup_ram:
        mov byte [drv], 'C'
.try:   mov al, [drv]
        mov [spec], al
        mov dx, 80h                     ; DTA = PSP:80
        mov ah, 1Ah
        int 21h
        mov dx, spec
        mov cx, 08h
        mov ah, 4Eh
        int 21h
        jc .next
        mov si, 80h + 1Eh
        mov di, s_label
        mov cx, 8
        repe cmpsb
        je .found
.next:  inc byte [drv]
        cmp byte [drv], 'J'
        jbe .try
        mov dx, s_noram
        call puts
        ret
.found: mov ah, 48h                     ; 32 KB copy buffer
        mov bx, 800h
        int 21h
        jc .fail
        mov [bufseg], ax
        mov si, n_exe
        call copy1
        jc .free
        mov si, n_main                  ; newer PS2: PS2.EXE is a launcher for PS2MAIN.EXE (absent on the old one)
        call exists
        jc .nomain
        call copy1
        jc .free
.nomain:
        mov si, n_msg
        call copy1
        jc .free
        mov al, [drv]
        mov [ps2path], al
        mov dl, al
        sub dl, 'A'
        mov ah, 0Eh                     ; current drive = RAM disk (PS2 finds \PS2.MSG there)
        int 21h
        mov al, [drv]
        mov [s_ramok+18], al
        mov dx, s_ramok
        call puts
.free:  mov es, [bufseg]
        mov ah, 49h
        int 21h
        push cs
        pop es
        ret
.fail:  mov dx, s_noram
        call puts
        ret

; copy A:\<name> to <drv>:\<name>; SI = name (ASCIIZ, after the "X:\")
copy1:  mov di, srcn+3
        call strcpy
        mov di, dstn+3
        call strcpy
        mov al, [drv]
        mov [dstn], al
        mov dx, s_copy
        call puts
        mov dx, srcn
        mov ax, 3D00h
        int 21h
        jc .r
        mov [hs], ax
        mov dx, dstn
        xor cx, cx
        mov ah, 3Ch
        int 21h
        jc .cls
        mov [hd], ax
.lp:    push ds
        mov bx, [hs]
        mov cx, 8000h
        xor dx, dx
        mov ds, [cs:bufseg]
        mov ah, 3Fh
        int 21h
        pop ds
        jc .both
        or ax, ax
        jz .both
        mov cx, ax
        push ds
        mov bx, [hd]
        xor dx, dx
        mov ds, [cs:bufseg]
        mov ah, 40h
        int 21h
        pop ds
        jc .both
        mov dl, '.'
        mov ah, 2
        int 21h
        jmp .lp
.both:  pushf
        mov bx, [hd]
        mov ah, 3Eh
        int 21h
        popf
.cls:   pushf
        mov bx, [hs]
        mov ah, 3Eh
        int 21h
        mov dx, crlf
        call puts
        popf
.r:     ret

strcpy: push si
.l:     lodsb
        stosb
        or al, al
        jnz .l
        pop si
        ret

do_cmos:
        mov dx, s_cmdmark
        call log_str
        mov dx, s_cmosln
        call log_str
        call log_open
        jc main
        mov [oldsz], ax
        mov [oldsz+2], dx
        mov ah, 3Eh
        int 21h
        call log_cmos
        call show_new
        jmp main

; ---- FLASH: IBM's flash diskette front end (its own COMMAND.COM) from drive A:, as when it is the shell
do_flash:
        mov dl, 0
        mov ah, 0Eh                     ; current drive A: (the flasher looks for its .FL1 files there)
        int 21h
        mov ax, envblk
        shr ax, 4
        mov bx, cs
        add ax, bx
        mov [pblock], ax
        mov word [pb_tail], notail
        mov [pb_tail+2], cs
        mov word [pb_fcb1], fcb
        mov [pb_fcb1+2], cs
        mov word [pb_fcb2], fcb
        mov [pb_fcb2+2], cs
        mov dx, flashpath
        mov bx, pblock
        mov ax, 4B00h
        int 21h
        jnc .back
        mov dx, s_noflash
        call puts
.back:  mov dx, crlf
        call puts
        jmp main

; CF clear if A:\<name at SI> exists
exists: push si
        mov di, srcn+3
        call strcpy
        mov dx, 80h
        mov ah, 1Ah
        int 21h
        mov dx, srcn
        xor cx, cx
        mov ah, 4Eh
        int 21h
        pop si
        ret

int21_ver:
        cmp ah, 30h
        je .v
        jmp far [cs:old21]
.v:     mov ax, 0006h                   ; AL = 6, AH = 0: DOS 6.00
        xor bx, bx                      ; BH = 0: IBM PC DOS
        xor cx, cx
        iret

do_reboot:
        mov al, 0FEh
        out 64h, al
        jmp $

; ---- show the bytes appended to the log since [oldsz]
show_new:
        mov dx, logname
        mov ax, 3D00h
        int 21h
        jc .r
        mov bx, ax
        mov dx, [oldsz]
        mov cx, [oldsz+2]
        mov ax, 4200h
        int 21h
.rd:    mov dx, iobuf
        mov cx, 512
        mov ah, 3Fh
        int 21h
        jc .c
        or ax, ax
        jz .c
        mov cx, ax
        push bx
        mov bx, 2                       ; stderr = console, not redirected
        mov ah, 40h
        int 21h
        pop bx
        jmp .rd
.c:     mov ah, 3Eh
        int 21h
.r:     ret

; ---- open log for append (create if missing): BX = handle, DX:AX = size before, CF on error
log_open:
        mov dx, logname
        mov ax, 3D02h
        int 21h
        jnc .have
        mov dx, logname
        xor cx, cx
        mov ah, 3Ch
        int 21h
        jc .r
.have:  mov bx, ax
        xor cx, cx
        xor dx, dx
        mov ax, 4202h
        int 21h                         ; DX:AX = end
        clc
.r:     ret

; ---- append ASCIIZ-free '$'-terminated string at DX to the log
log_str:
        mov si, dx
        xor cx, cx
.l:     cmp byte [si], '$'
        je .w
        inc si
        inc cx
        jmp .l
.w:     mov si, dx
; append CX bytes at SI
log_mem:
        push cx
        push si
        call log_open
        pop dx
        pop cx
        jc .r
        mov ah, 40h
        int 21h
        mov ah, 3Eh
        int 21h
.r:     ret

; ---- append CMOS 00-7Fh hex dump
log_cmos:
        mov di, iobuf
        xor bl, bl
.row:   test bl, 0Fh
        jnz .b
        mov al, bl
        call hex2
        mov al, ':'
        stosb
.b:     mov al, ' '
        stosb
        mov al, bl
        or al, 80h                      ; NMI stays off while indexing
        cli
        out 70h, al
        jmp short $+2
        in al, 71h
        sti
        call hex2
        inc bl
        test bl, 0Fh
        jnz .n
        mov ax, 0A0Dh
        stosw
.n:     cmp bl, 80h
        jb .row
        mov al, 0Dh                     ; leave NMI enabled again
        out 70h, al
        in al, 71h
        mov ax, 0A0Dh
        stosw
        mov cx, di
        sub cx, iobuf
        mov si, s_cmoshdr
        push cx
        mov dx, s_cmoshdr
        call log_str
        pop cx
        mov si, iobuf
        jmp log_mem

hex2:   push ax
        shr al, 4
        call .d
        pop ax
        and al, 0Fh
.d:     add al, '0'
        cmp al, '9'
        jbe .s
        add al, 7
.s:     stosb
        ret

streq:  ; SI, DI zero/'$'-terminated; ZF=1 if equal
.l:     mov al, [si]
        mov ah, [di]
        cmp ah, '$'
        jne .c
        xor ah, ah
.c:     cmp al, ah
        jne .r
        or al, al
        jz .r
        inc si
        inc di
        jmp .l
.r:     ret

puts:   mov ah, 09h
        int 21h
        ret

banner  db 13,10,'TPSHELL - type PS2 arguments (e.g. ? or PMODE AC HIGH), CMOS, FLASH or REBOOT.',13,10
        db 'Everything goes to A:\PS2LOG.TXT, with a CMOS dump after each command.',13,10,'$'
prompt  db 'PS2 $'
crlf    db 13,10,'$'
hdr_start db 13,10,'==== TPSHELL started ====',13,10,'$'
s_cmdmark db '> ps2 $'
s_cmosln db '(cmos)',13,10,'$'
s_cmoshdr db 'CMOS:',13,10,'$'
s_execfail db 'Could not start A:\PS2.EXE',13,10,'$'
s_cmos  db 'CMOS$'
s_reboot db 'REBOOT$'
s_flash db 'FLASH$'
flashpath db 'A:\COMMAND.COM',0
notail  db 0, 13
s_noflash db 'Could not start A:\COMMAND.COM (IBM flash diskette front end)',13,10,'$'
ramtried db 0
old21   dw 0, 0
n_main  db 'PS2MAIN.EXE',0
ps2path db 'A:\PS2.EXE',0
spec    db 'C:\*.*',0
drv     db 'C'
bufseg  dw 0
hs      dw 0
hd      dw 0
srcn    db 'A:\', 0
        times 13 db 0
dstn    db 'C:\', 0
        times 13 db 0
n_exe   db 'PS2.EXE',0
n_msg   db 'PS2.MSG',0
s_label db 'TPRAMDIS'
s_copy  db 'Copying to RAM disk $'
s_ramok db 'PS2 now runs from X: (RAM disk).',13,10,'$'
s_noram db 'No RAM disk found: PS2 runs from the floppy.',13,10,'$'
logname db 'A:\PS2LOG.TXT',0
fcb     times 16 db 0
pblock  dw 0
pb_tail dw 0, 0
pb_fcb1 dw 0, 0
pb_fcb2 dw 0, 0
logh    dw 0
savout  dw 0
oldsz   dw 0, 0
execerr dw 0
execcf  dw 0
retcode db 0
        align 16
envblk  db 'PATH=A:\',0,'COMSPEC=A:\TPSHELL.COM',0,0
        times 16 db 0
inbuf   times 124 db 0
ucbuf   times 124 db 0
tail    times 130 db 0
iobuf   times 1100 db 0
        times 256 db 0
stack_top:
prog_end:
