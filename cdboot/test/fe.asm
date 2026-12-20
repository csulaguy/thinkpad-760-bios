; floppy-emulation test: boot sector of a 1.44 MB image whose sector N starts with the dword N.
bits 16
cpu 486
org 7C00h
start:  cli
        xor ax, ax
        mov ds, ax
        mov es, ax
        mov ss, ax
        mov sp, 7C00h
        sti
        cld
        mov al, '0'
        test dl, dl
        jnz fail
        mov al, '1'             ; geometry
        mov ah, 08h
        xor dl, dl
        int 13h
        jc fail
        cmp cx, 4F12h
        jne fail
        cmp dh, 1
        jne fail
        push ds                 ; 08h returned ES:DI = diskette parameter table
        pop es
        mov al, '2'             ; last sector, CHS 79/1/18
        mov ax, 0201h
        mov cx, 4F12h
        mov dx, 0100h
        mov bx, 1000h
        int 13h
        mov al, '2'
        jc fail
        cmp dword [1000h], 2879
        jne fail
        mov al, '3'             ; a whole track: CHS 1/0/1, 18 sectors = 36..53
        mov ax, 0212h
        mov cx, 0101h
        xor dx, dx
        mov bx, 2000h
        int 13h
        mov al, '3'
        jc fail
        mov si, 2000h
        mov eax, 36
.t:     cmp [si], eax
        jne .f3
        add si, 512
        inc eax
        cmp eax, 54
        jb .t
        jmp .w
.f3:    mov al, '3'
        jmp fail
.w:     mov al, '4'             ; write protected
        mov ax, 0301h
        mov cx, 1
        xor dx, dx
        mov bx, 2000h
        int 13h
        mov al, '4'
        jnc fail
        mov al, '5'             ; the real diskette is drive 01 now: the cdboot floppy
        mov ax, 0201h
        mov cx, 1
        mov dx, 1
        mov bx, 6000h
        int 13h
        mov al, '5'
        jc fail
        cmp dword [6003h], 'CDBO'
        jne fail
        mov al, '6'             ; El Torito status
        mov si, 6000h
        mov ax, 4B01h
        xor dl, dl
        int 13h
        mov al, '6'
        jc fail
        cmp byte [6001h], 2
        jne fail
        mov si, m_pass
.p:     lodsb
        test al, al
        jz $
        out 0E9h, al
        jmp .p
fail:   mov si, m_fail
        push ax
.q:     lodsb
        test al, al
        jz .e
        out 0E9h, al
        jmp .q
.e:     pop ax
        out 0E9h, al
        mov al, 10
        out 0E9h, al
        jmp $
m_pass  db "FE PASS",10,0
m_fail  db "FE FAIL at test ",0
        times 510-($-$$) db 0
        dw 0AA55h
