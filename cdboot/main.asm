; SPDX-License-Identifier: GPL-2.0-only
; Copyright (C) 2026 csulaguy
; cdboot loader: find the ATAPI CD-ROM, read the El Torito boot catalog, install the resident INT 13h
; driver (res.asm) at the top of conventional memory and start the CD's boot image.
; Loaded at 2000:0000 by boot.asm (floppy). DL = boot drive.
bits 16
cpu 486
org 0

RESKB   equ 4

start:  cli
        mov ax, cs
        mov ds, ax
        mov es, ax
        mov ss, ax
        mov sp, 0FFFEh
        sti
        cld
        mov si, s_hello
        call puts

        push word 40h           ; resident block: below the current top of memory
        pop es
        mov ax, [es:13h]
        sub ax, RESKB
        mov [newkb], ax
        shl ax, 6
        mov [resseg], ax
        mov es, ax
        xor di, di
        mov si, resbin
        mov cx, resend - resbin
        rep movsb
        mov ax, [resbin+2]
        mov [svcvec], ax
        mov ax, [resseg]
        mov [svcvec+2], ax

        mov byte [cand], 0
.probe: mov al, [cand]          ; find a drive (the next one, after an empty drive)
        mov bl, 0
        call far [svcvec]
        jnc .found
        mov si, s_nodrv
        cmp byte [cand], 0
        je hdd
        mov si, s_nodisc
        jmp hdd
.found: mov [cand], al
        inc byte [cand]
        movzx bx, al
        shl bx, 1
        mov si, s_where
        call puts
        mov si, [where+bx]
        call puts
        mov es, [resseg]        ; model, words 27-46 of IDENTIFY, byte-swapped
        mov si, 0800h + 54
        mov cx, 20
.mod:   mov ax, [es:si]
        xchg al, ah
        mov [model], ax
        mov al, [model]
        call putc
        mov al, [model+1]
        call putc
        add si, 2
        loop .mod
        call crlf

        mov si, s_wait
        call puts
        mov bl, 2
        call far [svcvec]
        jnc .disc
        mov si, s_empty
        call puts
        jmp .probe

.disc:  mov eax, 17             ; boot record volume descriptor
        call rd1
        jc rerr
        cmp byte [sect], 0
        jne .nb
        mov si, sect+1
        mov di, s_cd001
        mov cx, 6
        repe cmpsb
        jne .nb
        mov si, sect+7
        mov di, s_elt
        mov cx, 23
        repe cmpsb
        jne .nb
        mov eax, [sect+47h]     ; boot catalog
        call rd1
        jc rerr
        cmp byte [sect], 1      ; validation entry
        jne .nb
        cmp word [sect+1Eh], 0AA55h
        jne .nb
        xor ax, ax
        mov si, sect
        mov cx, 16
.sum:   add ax, [si]
        add si, 2
        loop .sum
        test ax, ax
        jnz .nb
        cmp byte [sect+20h], 88h        ; initial entry: bootable
        je .boot
.nb:    mov si, s_notboot
        jmp hdd

.boot:  mov es, [resseg]
        mov al, [sect+21h]
        and al, 0Fh
        mov [es:0Fh], al        ; h_media
        mov eax, [sect+28h]
        mov [es:10h], eax       ; h_lba
        mov ax, [sect+22h]
        test ax, ax
        jnz .ls
        mov ax, 07C0h
.ls:    mov [es:14h], ax        ; h_lseg
        mov [lseg], ax
        mov cx, [sect+26h]
        test cx, cx
        jnz .lc
        inc cx
.lc:    mov [es:16h], cx        ; h_count
        mov [lcount], cx
        mov al, [es:0Fh]
        cmp al, 0
        je .noemu
        cmp al, 4
        jae .hdemu
        mov bl, 15              ; 1 = 1.2 MB, 2 = 1.44 MB, 3 = 2.88 MB
        cmp al, 1
        je .g
        mov bl, 18
        cmp al, 2
        je .g
        mov bl, 36
.g:     mov [es:18h], bl        ; h_spt
        mov byte [es:19h], 80
        mov byte [es:08h], 2    ; floppy emulation, drive 00
        mov byte [es:09h], 0
        mov byte [es:1Ah], 1    ; physical floppy becomes drive 01
        mov si, s_flop
        call puts
        jmp .inst
.hdemu: mov si, s_hd
        jmp hdd
.noemu: mov byte [es:08h], 1
        mov byte [es:09h], 0E0h
        mov si, s_noemu
        call puts

.inst:  push word 0             ; hook INT 13h, lower the memory size
        pop fs
        cli
        mov eax, [fs:4Ch]
        mov [es:04h], eax
        mov ax, [es:0]
        mov [fs:4Ch], ax
        mov ax, [resseg]
        mov [fs:4Eh], ax
        mov ax, [newkb]
        mov [fs:413h], ax
        sti
        cmp byte [es:08h], 2
        jne .ld
        mov al, [fs:410h]       ; equipment: one more floppy drive
        test al, 1
        jz .e0
        test al, 0C0h
        jnz .ld
        or al, 40h
        jmp .e1
.e0:    or al, 1
.e1:    mov [fs:410h], al

.ld:    mov si, s_go            ; load the boot image through our own INT 13h
        call puts
        cmp byte [es:08h], 2
        je .ldf
        mov eax, [es:10h]       ; no emulation: count 512-byte sectors from the image start
        mov cx, [lcount]
        add cx, 3
        shr cx, 2
        mov es, [lseg]
        xor di, di
        mov bl, 1
        call far [svcvec]
        jc rerr2
        mov dl, 0E0h
        jmp .jmp
.ldf:   mov es, [lseg]          ; floppy emulation: CHS reads from drive 00
        xor bx, bx
        mov ax, [lcount]
        mov ah, 02h
        mov cx, 0001h
        xor dx, dx
        int 13h
        jc rerr2
        xor dl, dl
.jmp:   mov ax, [lseg]
        xor bx, bx
        mov ds, bx
        mov es, bx
        cli
        mov ss, bx
        mov sp, 7C00h
        sti
        cmp ax, 07C0h
        jne .other
        jmp 0:7C00h
.other: push ax
        push bx
        retf

rerr2:  mov si, s_rerr          ; too late to back out cleanly: stop here
        call puts
.h:     hlt
        jmp .h

rerr:   mov si, s_rerr
hdd:    call puts               ; nothing installed: boot the hard disk
        mov si, s_hdd
        call puts
        xor ah, ah              ; wait for a key, at most 5 s
        int 1Ah
        mov bx, dx
.k:     mov ah, 1
        int 16h
        jnz .key
        xor ah, ah
        int 1Ah
        sub dx, bx
        cmp dx, 91
        jb .k
        jmp .mbr
.key:   xor ah, ah
        int 16h
.mbr:   xor ax, ax
        mov es, ax
        mov bx, 7C00h
        mov si, 3
.try:   mov ax, 0201h
        mov cx, 1
        mov dx, 80h
        int 13h
        jnc .ok
        xor ah, ah
        int 13h
        dec si
        jnz .try
        jmp .none
.ok:    cmp word [es:7DFEh], 0AA55h
        jne .none
        xor ax, ax
        mov ds, ax
        mov dl, 80h
        jmp 0:7C00h
.none:  mov si, s_nohd
        call puts
        int 18h

rd1:    mov cx, 1               ; read one CD sector EAX to sect
        push ds
        pop es
        mov di, sect
        mov bl, 1
        call far [svcvec]
        ret

puts:   lodsb
        test al, al
        jz .e
        call putc
        jmp puts
.e:     ret
crlf:   mov al, 13
        call putc
        mov al, 10
putc:   pusha
%ifdef DEBUGCON
        out 0E9h, al
%endif
        mov ah, 0Eh
        mov bx, 7
        int 10h
        popa
        ret

s_hello db 13,10,"CD-ROM boot (El Torito)",13,10,0
s_where db "CD-ROM drive: ",0
where   dw w0, w1, w2
w0      db "secondary master, ",0
w1      db "secondary slave, ",0
w2      db "primary slave, ",0
s_wait  db "Waiting for the disc...",13,10,0
s_nodrv db "No ATAPI CD-ROM drive found.",13,10,0
s_nodisc db "No disc found.",13,10,0
s_empty db "No disc in this drive.",13,10,0
s_notboot db "This disc is not bootable.",13,10,0
s_hd    db "Hard disk emulation CDs are not supported yet.",13,10,0
s_rerr  db "CD-ROM read error.",13,10,0
s_flop  db "Boot image: diskette (drive A:, the real drive becomes B:)",13,10,0
s_noemu db "Boot image: no emulation (drive E0h)",13,10,0
s_go    db "Starting the CD...",13,10,0
s_hdd   db "Press a key (or wait 5 seconds) to boot the hard disk.",13,10,0
s_nohd  db "No bootable hard disk.",13,10,0
s_cd001 db "CD001",1
s_elt   db "EL TORITO SPECIFICATION"

align 4
svcvec  dd 0
resseg  dw 0
newkb   dw 0
lseg    dw 0
lcount  dw 0
model   dw 0
cand    db 0
resbin: incbin "out/res.bin"
resend:
align 16
sect:   ; 2 KB buffer (not stored)
