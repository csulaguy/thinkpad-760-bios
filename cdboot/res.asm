; SPDX-License-Identifier: GPL-2.0-only
; Copyright (C) 2026 csulaguy
; cdboot resident part: ATAPI CD-ROM driver + El Torito INT 13h emulation.
; Copied to the top of conventional memory (40:13 lowered by RESKB) and entered through INT 13h.
; Same code goes into the flash later; the floppy loader (main.asm) only sets it up.
bits 16
cpu 486
org 0

RESBUF  equ 0800h               ; 2 KB sector buffer: resident block is 4 KB
RESKB   equ 4

; ---- header: main.asm fills it in (offsets fixed) ----
h_int13 dw int13                ; 00
h_svc   dw svc                  ; 02
h_old   dd 0                    ; 04 previous INT 13h
h_mode  db 0                    ; 08 0 = off, 1 = no emulation, 2 = floppy emulation
h_drive db 0E0h                 ; 09 BIOS drive number of the CD
h_base  dw 170h                 ; 0A IDE command block
h_ctrl  dw 376h                 ; 0C IDE control block
h_slave db 0                    ; 0E 00 master, 10h slave
h_media db 0                    ; 0F catalog media type (low nibble)
h_lba   dd 0                    ; 10 boot image start, CD sector
h_lseg  dw 07C0h                ; 14 load segment
h_count dw 0                    ; 16 load count (512-byte sectors)
h_spt   db 18                   ; 18 floppy emulation geometry
h_cyls  db 80                   ; 19
h_flop  db 0                    ; 1A 1 = physical floppy moved from drive 0 to drive 1
h_cache dd -1                   ; 1B CD sector now in RESBUF
h_last  db 0                    ; 1F last status
pkt     times 12 db 0           ; 20 ATAPI packet
tmpah   db 0
tick0   dd 0

; ---------------------------------------------------------------- low level
delay400:                       ; ~400 ns: four reads of alternate status
        push ax
        push dx
        mov dx, [h_ctrl]
        in al, dx
        in al, dx
        in al, dx
        in al, dx
        pop dx
        pop ax
        ret

ticks:                          ; EAX = BIOS tick count
        push es
        push word 0
        pop es
        mov eax, [es:046Ch]
        pop es
        ret

; wait until BSY = 0, BX = timeout in ticks. AL = status. CF on timeout.
wait_nbsy:
        push ecx
        push dx
        push eax
        call ticks
        mov ecx, eax
        pop eax
.l:     mov dx, [h_ctrl]
        in al, dx
        test al, 80h
        jz .ok
        push eax
        call ticks
        sub eax, ecx
        cmp eax, 0
        jl .wrap                ; midnight rollover: restart the count
        movzx edx, bx
        cmp eax, edx
        pop eax
        jb .l
        stc
        jmp .out
.wrap:  call ticks
        mov ecx, eax
        pop eax
        jmp .l
.ok:    mov dx, [h_base]
        add dx, 7
        in al, dx               ; status (clears a pending interrupt)
        clc
.out:   pop dx
        pop ecx
        ret

select: push ax
        push dx
        mov dx, [h_ctrl]
        mov al, 0Ah             ; nIEN: we poll, no IRQ
        out dx, al
        mov dx, [h_base]
        add dx, 6
        mov al, [h_slave]
        or al, 0A0h
        out dx, al
        call delay400
        pop dx
        pop ax
        ret

; send the packet in pkt; data goes to ES:DI (at most one 2 KB sector). CF on error.
atapi:  pushad
        mov bx, 36
        call wait_nbsy
        jc .f
        call select
        mov bx, 18
        call wait_nbsy
        jc .f
        mov dx, [h_base]
        inc dx
        xor al, al
        out dx, al              ; features: PIO
        add dx, 3
        out dx, al              ; byte count limit 0800h
        inc dx
        mov al, 08h
        out dx, al
        add dx, 2
        mov al, 0A0h            ; PACKET
        out dx, al
        call delay400
        mov bx, 18
        call wait_nbsy
        jc .f
        test al, 1
        jnz .f
        test al, 8
        jz .f
        mov dx, [h_base]
        mov si, pkt
        mov cx, 6
        rep outsw
.data:  call delay400
        mov bx, 364             ; 20 s: spin-up
        call wait_nbsy
        jc .f
        test al, 1
        jnz .f
        test al, 8
        jz .done
        mov dx, [h_base]
        add dx, 4
        in al, dx
        mov cl, al
        inc dx
        in al, dx
        mov ch, al
        inc cx
        shr cx, 1
        cmp cx, 1024            ; never more than our 2 KB
        jbe .n
        mov cx, 1024
.n:     mov dx, [h_base]
        rep insw
        jmp .data
.done:  popad
        clc
        ret
.f:     popad
        stc
        ret

clrpkt: push di
        push es
        push cs
        pop es
        mov di, pkt
        push ax
        push cx
        xor ax, ax
        mov cx, 6
        rep stosw
        pop cx
        pop ax
        pop es
        pop di
        ret

; read CX CD sectors from EAX to ES:DI. CF on error.
read_cd:
        pushad
        push es
.rd:    mov bx, di              ; normalize ES:DI
        shr bx, 4
        mov dx, es
        add dx, bx
        mov es, dx
        and di, 15
        call clrpkt
        mov byte [pkt], 28h     ; READ(10)
        mov edx, eax
        bswap edx
        mov [pkt+2], edx
        mov byte [pkt+8], 1
        mov si, 4
.try:   call atapi
        jnc .ok
        dec si
        jnz .try
        pop es
        popad
        stc
        ret
.ok:    mov dx, es
        add dx, 80h
        mov es, dx
        inc eax
        loop .rd
        pop es
        popad
        clc
        ret

; ---------------------------------------------------------------- services for the loader (far call, BL = function)
svc:    push ds
        push cs
        pop ds
        cmp bl, 1
        je .read
        cmp bl, 2
        je .ready
        call probe
        pop ds
        retf
.read:  call read_cd
        pop ds
        retf
.ready: call ready
        pop ds
        retf

; find an ATAPI CD-ROM, trying from candidate AL on: 0 secondary master, 1 secondary slave, 2 primary slave.
; CF if none; AL = the one found.
probe:  push es
        movzx ax, al
        cmp ax, 3
        jae .none
.next:  push ax
        mov bx, ax
        shl bx, 2
        mov dx, [cand+bx]
        mov [h_base], dx
        add dx, 206h
        mov [h_ctrl], dx
        mov dl, [cand+bx+2]
        mov [h_slave], dl
        call probe1
        pop ax
        jnc .ok
        inc ax
        cmp ax, 3
        jb .next
.none:  pop es
        stc
        ret
.ok:    pop es
        clc
        ret
cand    dw 170h, 00h, 170h, 10h, 1F0h, 10h

probe1: mov dx, [h_base]
        add dx, 7
        in al, dx
        cmp al, 0FFh            ; nothing on this channel
        je .no
        call select
        mov dx, [h_base]
        add dx, 2
        mov al, 55h
        out dx, al
        inc dx
        mov al, 0AAh
        out dx, al
        dec dx
        in al, dx
        cmp al, 55h
        jne .no
        inc dx
        in al, dx
        cmp al, 0AAh
        jne .no
        mov bx, 54              ; 3 s
        call wait_nbsy
        jc .no
        mov dx, [h_base]
        add dx, 7
        mov al, 0A1h            ; IDENTIFY PACKET DEVICE
        out dx, al
        call delay400
        mov bx, 54
        call wait_nbsy
        jc .no
        test al, 1
        jnz .no
        test al, 8
        jz .no
        push cs
        pop es
        mov di, RESBUF
        mov cx, 256
        mov dx, [h_base]
        rep insw
        mov ax, [RESBUF]
        and ax, 0C000h
        cmp ax, 8000h           ; ATAPI
        jne .no
        mov al, [RESBUF+1]
        and al, 1Fh
        cmp al, 5               ; CD-ROM (DVD drives say the same)
        jne .no
        clc
        ret
.no:    stc
        ret

; wait for a disc: TEST UNIT READY until it answers (30 s), or give up after 5 s when the drive says
; "medium not present". CF if no disc.
ready:  push es
        call ticks
        mov [tick0], eax
.l:     call clrpkt             ; TEST UNIT READY
        push cs
        pop es
        mov di, RESBUF
        call atapi
        jnc .ok
        call clrpkt
        mov byte [pkt], 03h     ; REQUEST SENSE
        mov byte [pkt+4], 18
        mov byte [RESBUF+12], 0
        call atapi
        call ticks
        sub eax, [tick0]
        cmp eax, 546
        ja .no
        cmp byte [RESBUF+12], 3Ah
        jne .w
        cmp eax, 91
        ja .no
.w:     call ticks              ; 0.5 s between tries
        mov edx, eax
.w2:    sti
        hlt
        call ticks
        sub eax, edx
        cmp eax, 9
        jb .w2
        jmp .l
.ok:    pop es
        clc
        ret
.no:    pop es
        stc
        ret

; ---------------------------------------------------------------- INT 13h
int13:  cmp ah, 4Bh
        je .el
        cmp dl, [cs:h_drive]
        je ours
        cmp byte [cs:h_flop], 0
        je .chain
        cmp dl, 1
        je .remap
.chain: jmp far [cs:h_old]
.remap: mov [cs:tmpah], ah      ; the physical floppy answers as drive 1
        mov dl, 0
        pushf
        call far [cs:h_old]
        pushf
        cmp byte [cs:tmpah], 8
        je .r8
        mov dl, 1
        popf
        retf 2
.r8:    mov dl, 2
        popf
        retf 2
.el:    cmp dl, [cs:h_drive]    ; El Torito: only for our drive (7Fh = any, terminate)
        je ours
        cmp dl, 7Fh
        jne .chain
        jmp ours

ours:   sti
        push ds
        push es
        pushad                  ; [bp+28] eax, +29 ah, +16 ebx, +24 ecx, +20 edx, +4 esi, +0 edi, +32 es, +34 ds, +40 flags
        mov bp, sp
        push cs
        pop ds
        cld
        mov ah, [bp+29]
        mov al, [h_mode]
        cmp ah, 0
        je ok
        cmp ah, 1
        je f01
        cmp ah, 4
        je ok
        cmp ah, 3
        je wprot
        cmp ah, 5
        je wprot
        cmp ah, 43h
        je wprot
        cmp ah, 4Bh
        je f4b
        cmp al, 2
        je .flop
        cmp ah, 41h
        je f41
        cmp ah, 42h
        je f42
        cmp ah, 44h
        je ok
        cmp ah, 47h
        je ok
        cmp ah, 48h
        je f48
        jmp bad
.flop:  cmp ah, 2
        je f02
        cmp ah, 8
        je f08
        cmp ah, 15h
        je f15
        cmp ah, 16h
        je ok
        cmp ah, 17h
        je ok
        cmp ah, 18h
        je ok
        jmp bad

wprot:  mov al, 03h
        jmp err
bad:    mov al, 01h
err:    mov [bp+29], al
        mov [h_last], al
        or word [bp+40], 1
        jmp exit
ok:     mov byte [bp+29], 0
        mov byte [h_last], 0
okah:   and word [bp+40], 0FFFEh
exit:   popad
        pop es
        pop ds
        iret

f01:    mov al, [h_last]
        mov [bp+29], al
        jmp okah

f15:    mov byte [bp+29], 1     ; floppy, no change line
        jmp okah

f41:    cmp word [bp+16], 55AAh
        jne bad
        mov word [bp+16], 0AA55h
        mov byte [bp+29], 21h   ; EDD 1.1
        mov word [bp+24], 1     ; packet calls
        jmp okah

f42:    mov es, [bp+34]         ; DS:SI = disk address packet
        mov si, [bp+4]
        mov cx, [es:si+2]
        mov di, [es:si+4]
        mov ax, [es:si+6]
        mov edx, [es:si+8]
        cmp ax, 0FFFFh
        jne .go
        cmp di, 0FFFFh
        je bad                  ; 64-bit flat address: no
.go:    push es
        push si
        mov es, ax
        mov eax, edx
        xor bx, bx
.l:     jcxz .done
        push cx
        mov cx, 1
        call read_cd
        pop cx
        jc .f
        inc bx
        inc eax
        mov dx, es
        add dx, 80h
        mov es, dx
        dec cx
        jmp .l
.done:  pop si
        pop es
        jmp ok
.f:     pop si
        pop es
        mov [es:si+2], bx       ; sectors read
        mov al, 20h
        jmp err

f48:    mov es, [bp+34]
        mov di, [bp+4]
        cmp word [es:di], 1Ah
        jb bad
        mov word [es:di], 1Ah
        mov word [es:di+2], 0074h       ; removable, change line, lockable, CHS invalid
        xor eax, eax
        mov [es:di+4], eax
        mov [es:di+8], eax
        mov [es:di+12], eax
        dec eax
        mov [es:di+16], eax
        inc eax
        mov [es:di+20], eax
        mov word [es:di+24], 2048
        jmp ok

f4b:    mov al, [bp+28]
        cmp al, 1
        ja bad
        mov es, [bp+34]
        mov di, [bp+4]
        mov byte [es:di], 13h
        mov al, [h_media]
        mov [es:di+1], al
        mov al, [h_drive]
        mov [es:di+2], al
        mov al, 1               ; controller: secondary = 1
        cmp word [h_base], 170h
        je .c
        dec al
.c:     mov [es:di+3], al
        mov eax, [h_lba]
        mov [es:di+4], eax
        xor ax, ax
        cmp byte [h_slave], 0
        je .m
        inc ax
.m:     mov [es:di+8], ax
        mov word [es:di+10], 0
        mov ax, [h_lseg]
        mov [es:di+12], ax
        mov ax, [h_count]
        mov [es:di+14], ax
        xor ax, ax
        mov [es:di+16], al
        mov [es:di+17], al
        mov [es:di+18], al
        cmp byte [h_mode], 2
        jne .ne
        mov al, [h_cyls]
        dec al
        mov [es:di+16], al
        mov al, [h_spt]
        mov [es:di+17], al
        mov byte [es:di+18], 1
.ne:    jmp ok

; floppy emulation: CHS read
f02:    mov al, [bp+24]         ; CL
        and al, 3Fh
        jz .bad
        cmp al, [h_spt]
        ja .bad
        movzx ecx, al
        dec cx
        movzx ax, byte [bp+25]  ; CH
        mov dl, [bp+24]
        and dx, 0C0h
        shl dx, 2
        or ax, dx               ; cylinder
        movzx bx, byte [h_cyls]
        cmp ax, bx
        jae .bad
        mov dh, [bp+21]         ; head
        cmp dh, 1
        ja .bad
        shl ax, 1
        or al, dh
        movzx eax, ax
        movzx edx, byte [h_spt]
        imul eax, edx
        add eax, ecx            ; 512-byte sector number
        movzx cx, byte [bp+28]  ; count
        mov es, [bp+32]
        mov di, [bp+16]         ; BX
.l:     jcxz .done
        call vread
        jc .rf
        inc eax
        mov dx, es
        add dx, 20h
        mov es, dx
        dec cx
        jmp .l
.done:  jmp ok
.rf:    mov al, 20h
        sub [bp+28], cl         ; AL = sectors read
        jmp err
.bad:   mov byte [bp+28], 0
        mov al, 04h
        jmp err

; EAX = 512-byte sector of the image -> ES:DI (512 bytes)
vread:  pushad
        movzx edx, byte [h_spt]
        shl edx, 1
        movzx ebx, byte [h_cyls]
        imul edx, ebx
        cmp eax, edx
        jae .f
        mov ebx, eax
        shr eax, 2
        add eax, [h_lba]
        cmp eax, [h_cache]
        je .hit
        mov dword [h_cache], -1
        push es
        push di
        push cs
        pop es
        mov di, RESBUF
        mov cx, 1
        call read_cd
        pop di
        pop es
        jc .f
        mov [h_cache], eax
.hit:   and bx, 3
        shl bx, 9
        lea si, [RESBUF+bx]
        mov cx, 256
        rep movsw
        popad
        clc
        ret
.f:     popad
        stc
        ret

f08:    mov al, [h_cyls]
        dec al
        mov [bp+25], al         ; CH
        mov al, [h_spt]
        mov [bp+24], al         ; CL
        mov byte [bp+21], 1     ; DH: heads - 1
        mov al, 1
        add al, [h_flop]
        mov [bp+20], al         ; DL: floppy drives
        mov al, 4               ; BL: 1.44 MB
        cmp byte [h_spt], 15
        jne .n15
        mov al, 2
.n15:   cmp byte [h_spt], 36
        jne .n36
        mov al, 6
.n36:   mov [bp+16], al
        xor ax, ax              ; ES:DI = diskette parameter table (INT 1Eh)
        mov es, ax
        mov ax, [es:78h]
        mov [bp+0], ax
        mov ax, [es:7Ah]
        mov [bp+32], ax
        mov byte [bp+28], 0
        jmp ok

end_code:
        times RESBUF - ($ - $$) db 0    ; fails to assemble if the code outgrows its 2 KB
