; no-emulation test boot image (2 KB, loaded 4 sectors at 0:7C00). Reports on port E9h (QEMU debugcon).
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
        mov [drv], dl
        mov si, m_dl
        call puts
        mov al, dl
        call hex
        mov al, '1'             ; 41h
        mov ah, 41h
        mov bx, 55AAh
        mov dl, [drv]
        int 13h
        jc fail
        cmp bx, 0AA55h
        jne fail
        test cl, 1
        jz fail
        mov al, '2'             ; 48h
        mov si, pbuf
        mov word [si], 1Eh
        mov ah, 48h
        mov dl, [drv]
        int 13h
        jc fail
        cmp word [pbuf+18h], 2048
        jne fail
        mov al, '3'             ; 4B01h
        mov si, spec
        mov ax, 4B01h
        mov dl, [drv]
        int 13h
        mov al, '3'
        jc fail
        mov dl, [drv]
        cmp [spec+2], dl
        jne fail
        test byte [spec+1], 0Fh
        jnz fail
        mov al, '4'             ; 42h: PVD
        mov dword [dap+8], 16
        mov word [dap+2], 1
        mov word [dap+4], 9000h
        call rd
        jc fail
        mov si, 9001h
        mov di, cd001
        mov cx, 5
        repe cmpsb
        jne fail
        mov al, '5'             ; own image back through 42h
        mov eax, [spec+4]
        mov [dap+8], eax
        mov word [dap+4], 0A000h
        call rd
        mov al, '5'
        jc fail
        mov si, 7C00h           ; code part only: the variables at the end have changed since
        mov di, 0A000h
        mov cx, 256
        repe cmpsb
        jne fail
        mov al, '6'             ; 3 sectors at once: 16, 17 (El Torito BRVD), 18
        mov dword [dap+8], 16
        mov word [dap+2], 3
        mov word [dap+4], 0B000h
        call rd
        mov al, '6'
        jc fail
        mov si, 0B807h
        mov di, elt
        mov cx, 9
        repe cmpsb
        jne fail
        mov al, '7'             ; write must fail
        mov ah, 43h
        mov si, dap
        mov dl, [drv]
        int 13h
        jnc fail
        mov al, '8'             ; other drives still reach the old BIOS: the hard disk
        mov ah, 08h
        mov dl, 80h
        int 13h
        jc fail
        mov si, m_pass
        call puts
        jmp $
rd:     mov byte [dap], 10h
        mov word [dap+6], 0
        mov dword [dap+12], 0
        mov si, dap
        mov ah, 42h
        mov dl, [drv]
        int 13h
        ret
fail:   push ax
        mov si, m_fail
        call puts
        pop ax
        out 0E9h, al
        mov al, 10
        out 0E9h, al
        jmp $
puts:   lodsb
        test al, al
        jz .e
        out 0E9h, al
        jmp puts
.e:     ret
hex:    push ax
        shr al, 4
        call .d
        pop ax
.d:     and al, 15
        add al, '0'
        cmp al, '9'
        jbe .o
        add al, 7
.o:     out 0E9h, al
        ret
drv     db 0
m_dl    db "NE: DL=",0
m_pass  db 10,"NE PASS",10,0
m_fail  db 10,"NE FAIL at test ",0
cd001   db "CD001"
elt     db "EL TORITO"
align 4
dap     times 16 db 0
pbuf    times 30 db 0
spec    times 20 db 0
        times 2048-($-$$) db 0
