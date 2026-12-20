; SPDX-License-Identifier: GPL-2.0-only
; Copyright (C) 2026 csulaguy
; cdboot floppy boot sector: a valid (empty) FAT12 1.44 MB diskette whose reserved sectors hold
; main.bin; loads it to 2000:0000 and jumps there.
bits 16
org 7C00h
        jmp short start
        nop
        db "CDBOOT  "
        dw 512
        db 1
        dw RESV                 ; reserved sectors: boot + main.bin
        db 2
        dw 224
        dw 2880
        db 0F0h
        dw 9
        dw 18
        dw 2
        dd 0, 0
        db 0, 0, 29h
        dd 07600CDh
        db "CD BOOT    "
        db "FAT12   "
start:  cli
        xor ax, ax
        mov ds, ax
        mov ss, ax
        mov sp, 7C00h
        sti
        mov [drv], dl
        mov ax, 2000h
        mov es, ax
        mov si, 1
.l:     mov ax, si
        xor dx, dx
        mov cx, 18
        div cx
        mov cl, dl
        inc cl                  ; sector
        mov dh, al
        and dh, 1               ; head
        shr ax, 1
        mov ch, al              ; cylinder
        mov dl, [drv]
        mov di, 5
.r:     xor bx, bx
        mov ax, 0201h
        int 13h
        jnc .ok
        xor ah, ah
        int 13h
        dec di
        jnz .r
        mov si, msg
.p:     lodsb
        test al, al
        jz $
        mov ah, 0Eh
        mov bx, 7
        int 10h
        jmp .p
.ok:    mov ax, es
        add ax, 20h
        mov es, ax
        inc si
        cmp si, RESV
        jb .l
        mov dl, [drv]
        jmp 2000h:0000h
drv     db 0
msg     db "Disk error",0
        times 510-($-$$) db 0
        dw 0AA55h
