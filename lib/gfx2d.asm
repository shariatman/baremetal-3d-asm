; =============================================================================
; gfx2d.asm — Оптимизированная 2D-библиотека + двойная буферизация SSE (x86-64)
; Для BareMetal OS
; =============================================================================

; -----------------------------------------------------------------------------
; gfx_init: Инициализация SSE, видеорежима и скрытого буфера в RAM
; -----------------------------------------------------------------------------
gfx_init:
    mov rax, cr0
    and ax, 0xFFFB              ; Сброс EM
    or ax, 0x0002               ; Установка MP
    mov cr0, rax

    mov rax, cr4
    or ax, 3 << 9               ; Установка OSFXSR и OSXMMEXCPT
    mov cr4, rax

    mov rax, [0x5080]
    mov [rel real_lfb], rax     ; Физический адрес VRAM

    movzx rax, word [0x5088]
    mov [rel scr_w], rax
    mov rcx, rax
    shl rcx, 2
    mov [rel scr_stride], rcx   ; Длина одной строки в байтах (scr_w * 4)

    movzx rdx, word [0x508A]
    mov [rel scr_h], rdx

    imul rcx, rdx
    mov [rel screen_bytes], rcx

    lea rax, [rel back_buffer]
    mov [rel lfb_addr], rax
    ret

; -----------------------------------------------------------------------------
; gfx_clear: Сверхбыстрая очистка скрытого буфера на SSE (EAX = цвет BGRA)
; -----------------------------------------------------------------------------
gfx_clear:
    movd xmm0, eax
    pshufd xmm0, xmm0, 0x00

    mov rdi, [rel lfb_addr]
    mov rcx, [rel screen_bytes]
    mov rdx, rcx

    shr rcx, 6
    jz .tail
.clear_loop:
    movdqu [rdi], xmm0
    movdqu [rdi + 16], xmm0
    movdqu [rdi + 32], xmm0
    movdqu [rdi + 48], xmm0
    add rdi, 64
    dec rcx
    jnz .clear_loop

.tail:
    and rdx, 63
    shr rdx, 2
    jz .done
    mov rcx, rdx
    cld
    rep stosd
.done:
    ret

; -----------------------------------------------------------------------------
; gfx_flip: Переброс кадра из RAM в VRAM мимо кэша (Non-Temporal SSE)
; -----------------------------------------------------------------------------
gfx_flip:
    mov rsi, [rel lfb_addr]
    mov rdi, [rel real_lfb]
    mov rcx, [rel screen_bytes]
    mov rdx, rcx

    test rdi, 15
    jnz .unaligned_fallback

    shr rcx, 6
    jz .flip_tail
.flip_loop:
    prefetchnta [rsi + 256]
    movdqu xmm0, [rsi]
    movdqu xmm1, [rsi + 16]
    movdqu xmm2, [rsi + 32]
    movdqu xmm3, [rsi + 48]

    movntdq [rdi], xmm0
    movntdq [rdi + 16], xmm1
    movntdq [rdi + 32], xmm2
    movntdq [rdi + 48], xmm3

    add rsi, 64
    add rdi, 64
    dec rcx
    jnz .flip_loop

.flip_tail:
    and rdx, 63
    shr rdx, 2
    jz .flip_sync
    mov rcx, rdx
    cld
    rep movsd

.flip_sync:
    sfence
    ret

.unaligned_fallback:
    mov rcx, rdx
    shr rcx, 3
    cld
    rep movsq
    test rdx, 4
    jz .fb_done
    movsd
.fb_done:
    ret

; -----------------------------------------------------------------------------
; put_pixel: Точка с отсечением границ (RDI=x, RSI=y, EDX=color)
; -----------------------------------------------------------------------------
put_pixel:
    cmp rdi, [rel scr_w]
    jae .skip
    cmp rsi, [rel scr_h]
    jae .skip

    imul rsi, [rel scr_stride]
    shl rdi, 2
    add rsi, rdi
    add rsi, [rel lfb_addr]
    mov [rsi], edx
.skip:
    ret

; -----------------------------------------------------------------------------
; draw_hline: Горизонтальная линия 64-bit (RDI=x1, RSI=x2, RDX=y, ECX=color)
; -----------------------------------------------------------------------------
draw_hline:
    cmp rdx, [rel scr_h]
    jae .skip

    cmp rdi, rsi
    jle .ordered
    xchg rdi, rsi
.ordered:
    cmp rdi, 0
    jge .x1_ok
    xor rdi, rdi
.x1_ok:
    mov rax, [rel scr_w]
    dec rax
    cmp rsi, rax
    jle .x2_ok
    mov rsi, rax
.x2_ok:
    cmp rdi, rsi
    jg .skip

    mov eax, ecx
    mov r8, rax
    shl r8, 32
    or r8, rax

    mov rcx, rsi
    sub rcx, rdi
    inc rcx

    imul rdx, [rel scr_stride]
    shl rdi, 2
    add rdi, rdx
    add rdi, [rel lfb_addr]

    mov rax, r8
    cld
    test rcx, 1
    jz .even
    stosd
    dec rcx
.even:
    shr rcx, 1
    rep stosq
.skip:
    ret

; -----------------------------------------------------------------------------
; draw_vline: Вертикальная линия (RDI=x, RSI=y1, RDX=y2, ECX=color)
; -----------------------------------------------------------------------------
draw_vline:
    cmp rdi, [rel scr_w]
    jae .skip

    cmp rsi, rdx
    jle .ordered
    xchg rsi, rdx
.ordered:
    cmp rsi, 0
    jge .y1_ok
    xor rsi, rsi
.y1_ok:
    mov rax, [rel scr_h]
    dec rax
    cmp rdx, rax
    jle .y2_ok
    mov rdx, rax
.y2_ok:
    cmp rsi, rdx
    jg .skip

    mov r8, [rel scr_stride]
    mov r9, rdx
    sub r9, rsi
    inc r9

    imul rsi, r8
    shl rdi, 2
    add rdi, rsi
    add rdi, [rel lfb_addr]

.vloop:
    mov [rdi], ecx
    add rdi, r8
    dec r9
    jnz .vloop
.skip:
    ret

; -----------------------------------------------------------------------------
; draw_line: Линия Брезенхэма (RDI=x1, RSI=y1, RDX=x2, RCX=y2, R8D=color)
; -----------------------------------------------------------------------------
draw_line:
    cmp rsi, rcx
    jne .check_v
    mov rsi, rdx
    mov rdx, rcx
    mov ecx, r8d
    jmp draw_hline

.check_v:
    cmp rdi, rdx
    jne .general_line
    mov rdx, rcx
    mov ecx, r8d
    jmp draw_vline

.general_line:
    push rbx
    push r12
    push r13

    mov r10, rdi
    mov r11, rsi
    mov r12, rdx
    mov r13, rcx

    mov rax, r12
    sub rax, r10
    mov rdi, 1
    jge .dx_pos
    neg rax
    mov rdi, -1
.dx_pos:
    mov rcx, rax

    mov rax, r13
    sub rax, r11
    mov rsi, 1
    jge .dy_pos
    neg rax
    mov rsi, -1
.dy_pos:
    neg rax
    mov rbx, rax

    mov r9, rcx
    add r9, rbx

.bres_loop:
    cmp r10, [rel scr_w]
    jae .skip_px
    cmp r11, [rel scr_h]
    jae .skip_px
    mov rax, r11
    imul rax, [rel scr_stride]
    lea rdx, [rax + r10 * 4]
    add rdx, [rel lfb_addr]
    mov [rdx], r8d
.skip_px:

    cmp r10, r12
    jne .cont
    cmp r11, r13
    je .bres_done
.cont:
    mov rax, r9
    shl rax, 1
    cmp rax, rbx
    jl .check_dx
    add r9, rbx
    add r10, rdi
.check_dx:
    cmp rax, rcx
    jg .bres_loop
    add r9, rcx
    add r11, rsi
    jmp .bres_loop

.bres_done:
    pop r13
    pop r12
    pop rbx
    ret

; -----------------------------------------------------------------------------
; draw_rect: Контур прямоугольника (RDI=x, RSI=y, RDX=w, RCX=h, R8D=color)
; -----------------------------------------------------------------------------
draw_rect:
    cmp rdx, 0
    jle .skip
    cmp rcx, 0
    jle .skip

    push r12
    push r13
    push r14
    push r15
    push rbx

    mov r12, rdi
    mov r13, rsi
    lea r14, [rdi + rdx - 1]
    lea r15, [rsi + rcx - 1]
    mov ebx, r8d

    mov rdi, r12
    mov rsi, r14
    mov rdx, r13
    mov ecx, ebx
    call draw_hline

    mov rdi, r12
    mov rsi, r14
    mov rdx, r15
    mov ecx, ebx
    call draw_hline

    mov rdi, r12
    mov rsi, r13
    mov rdx, r15
    mov ecx, ebx
    call draw_vline

    mov rdi, r14
    mov rsi, r13
    mov rdx, r15
    mov ecx, ebx
    call draw_vline

    pop rbx
    pop r15
    pop r14
    pop r13
    pop r12
.skip:
    ret

; -----------------------------------------------------------------------------
; fill_rect: Закрашенный прямоугольник (RDI=x, RSI=y, RDX=w, RCX=h, R8D=color)
; -----------------------------------------------------------------------------
fill_rect:
    cmp rdx, 0
    jle .skip
    cmp rcx, 0
    jle .skip

    add rdx, rdi
    add rcx, rsi

    cmp rdi, 0
    jge .x1_ok
    xor rdi, rdi
.x1_ok:
    cmp rsi, 0
    jge .y1_ok
    xor rsi, rsi
.y1_ok:
    cmp rdx, [rel scr_w]
    jle .x2_ok
    mov rdx, [rel scr_w]
.x2_ok:
    cmp rcx, [rel scr_h]
    jle .y2_ok
    mov rcx, [rel scr_h]
.y2_ok:

    sub rdx, rdi
    jle .skip
    sub rcx, rsi
    jle .skip

    mov eax, r8d
    mov r9, rax
    shl r9, 32
    or r9, rax

    mov r10, [rel scr_stride]
    imul rsi, r10
    shl rdi, 2
    add rsi, rdi
    add rsi, [rel lfb_addr]

    mov r8, rcx
    cld

.row_loop:
    mov rdi, rsi
    mov rcx, rdx
    mov rax, r9

    test rcx, 1
    jz .even
    stosd
    dec rcx
.even:
    shr rcx, 1
    rep stosq

    add rsi, r10
    dec r8
    jnz .row_loop

.skip:
    ret

; -----------------------------------------------------------------------------
; draw_circle: Контур круга по Брезенхэму (RDI=cx, RSI=cy, RDX=R, ECX=color)
; -----------------------------------------------------------------------------
draw_circle:
    cmp rdx, 0
    jl .skip

    push rbx
    push r12
    push r13
    push r14

    mov r12, rdi
    mov r13, rsi
    mov r14d, ecx
    xor r8, r8
    mov r9, rdx

    mov r10, 3
    mov rax, rdx
    shl rax, 1
    sub r10, rax

.cloop:
    cmp r8, r9
    jg .cdone

    lea rdi, [r12 + r8]
    lea rsi, [r13 + r9]
    mov edx, r14d
    call put_pixel

    mov rdi, r12
    sub rdi, r8
    lea rsi, [r13 + r9]
    mov edx, r14d
    call put_pixel

    lea rdi, [r12 + r8]
    mov rsi, r13
    sub rsi, r9
    mov edx, r14d
    call put_pixel

    mov rdi, r12
    sub rdi, r8
    mov rsi, r13
    sub rsi, r9
    mov edx, r14d
    call put_pixel

    lea rdi, [r12 + r9]
    lea rsi, [r13 + r8]
    mov edx, r14d
    call put_pixel

    mov rdi, r12
    sub rdi, r9
    lea rsi, [r13 + r8]
    mov edx, r14d
    call put_pixel

    lea rdi, [r12 + r9]
    mov rsi, r13
    sub rsi, r8
    mov edx, r14d
    call put_pixel

    mov rdi, r12
    sub rdi, r9
    mov rsi, r13
    sub rsi, r8
    mov edx, r14d
    call put_pixel

    cmp r10, 0
    jge .cdiag
    lea rax, [r8 * 4 + 6]
    add r10, rax
    inc r8
    jmp .cloop

.cdiag:
    mov rax, r8
    sub rax, r9
    lea rax, [rax * 4 + 10]
    add r10, rax
    inc r8
    dec r9
    jmp .cloop

.cdone:
    pop r14
    pop r13
    pop r12
    pop rbx
.skip:
    ret

; -----------------------------------------------------------------------------
; fill_circle: Закрашенный круг 64-bit (RDI=cx, RSI=cy, RDX=R, ECX=color)
; -----------------------------------------------------------------------------
fill_circle:
cmp rdx, 0
jl .skip
push rbx
push r12
push r13
push r14
push r15
mov r12, rdi
mov r13, rsi
mov r14d, ecx
xor rbx, rbx
mov r15, rdx
mov r11, 3
mov rax, rdx
shl rax, 1
sub r11, rax
.floop:
cmp rbx, r15
jg .fdone
push r11
mov rdi, r12
sub rdi, rbx
lea rsi, [r12 + rbx]
lea rdx, [r13 + r15]
mov ecx, r14d
call draw_hline
mov rdi, r12
sub rdi, rbx
lea rsi, [r12 + rbx]
mov rdx, r13
sub rdx, r15
mov ecx, r14d
call draw_hline
mov rdi, r12
sub rdi, r15
lea rsi, [r12 + r15]
lea rdx, [r13 + rbx]
mov ecx, r14d
call draw_hline
mov rdi, r12
sub rdi, r15
lea rsi, [r12 + r15]
mov rdx, r13
sub rdx, rbx
mov ecx, r14d
call draw_hline
pop r11
cmp r11, 0
jge .fdiag
lea rax, [rbx * 4 + 6]
add r11, rax
inc rbx
jmp .floop
.fdiag:
mov rax, rbx
sub rax, r15
lea rax, [rax * 4 + 10]
add r11, rax
inc rbx
dec r15
jmp .floop
.fdone:
pop r15
pop r14
pop r13
pop r12
pop rbx
.skip:
ret
; =============================================================================
; Вывод текста и чисел (шрифт 8x8)
; =============================================================================
draw_char:
push rbx
push r12
push r13
push r14
call get_glyph_ptr
test rax, rax
jz .done
mov r12, rdi
mov r13, rsi
mov r14, rax
mov ebx, ecx
xor r8, r8
.row_loop:
movzx r9d, byte [r14 + r8]
xor r10, r10
.col_loop:
bt r9d, 0
jnc .next_px
lea rdi, [r12 + r10]
lea rsi, [r13 + r8]
mov edx, ebx
call put_pixel
.next_px:
shr r9d, 1
inc r10
cmp r10, 8
jl .col_loop
inc r8
cmp r8, 8
jl .row_loop
.done:
pop r14
pop r13
pop r12
pop rbx
ret
draw_string:
push rbx
push r12
push r13
push r14
push r15
mov r12, rdi
mov r13, rsi
mov r14, rdx
mov r15d, ecx
.str_loop:
movzx edx, byte [r14]
test dl, dl
jz .str_done
mov rdi, r12
mov rsi, r13
mov ecx, r15d
call draw_char
add r12, 9
inc r14
jmp .str_loop
.str_done:
pop r15
pop r14
pop r13
pop r12
pop rbx
ret
draw_uint:
    push rbx
    push r12
    push r13
    push r14

    mov r12, rdi                ; X
    mov r13, rsi                ; Y
    mov r14d, ecx               ; Color
    mov rax, rdx                ; Value

    lea rbx, [rel num_buf + 22]
    mov byte [rbx + 1], 0
    mov rcx, 10

.div_loop:
    xor rdx, rdx
    div rcx
    add dl, '0'
    mov [rbx], dl
    dec rbx
    test rax, rax
    jnz .div_loop

    inc rbx
    mov rdi, r12                ; X
    mov rsi, r13                ; Y
    mov rdx, rbx                ; Pointer to static buffer
    mov ecx, r14d               ; Color
    call draw_string

    pop r14
    pop r13
    pop r12
    pop rbx
    ret

num_buf: times 24 db 0

get_glyph_ptr:
    movzx eax, dl
    cmp al, 32
    jl .invalid
    cmp al, 126
    jg .invalid
    sub eax, 32
    shl rax, 3
    lea rdx, [rel font_ascii_8x8]
    add rax, rdx
    ret
.invalid:
    xor eax, eax
    ret

; =============================================================================
; Полный растровый шрифт ASCII 8x8 (коды 32..126, 95 символов = 760 байт)
; =============================================================================
font_ascii_8x8:
    db 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ; 32 ' '
    db 0x18, 0x3C, 0x3C, 0x18, 0x18, 0x00, 0x18, 0x00 ; 33 '!'
    db 0x36, 0x36, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ; 34 '"'
    db 0x36, 0x36, 0x7F, 0x36, 0x7F, 0x36, 0x36, 0x00 ; 35 '#'
    db 0x0C, 0x3E, 0x03, 0x1E, 0x30, 0x1F, 0x0C, 0x00 ; 36 '$'
    db 0x00, 0x63, 0x33, 0x18, 0x0C, 0x66, 0x63, 0x00 ; 37 '%'
    db 0x1C, 0x36, 0x1C, 0x6E, 0x3B, 0x33, 0x6E, 0x00 ; 38 '&'
    db 0x06, 0x06, 0x03, 0x00, 0x00, 0x00, 0x00, 0x00 ; 39 '''
    db 0x18, 0x0C, 0x06, 0x06, 0x06, 0x0C, 0x18, 0x00 ; 40 '('
    db 0x06, 0x0C, 0x18, 0x18, 0x18, 0x0C, 0x06, 0x00 ; 41 ')'
    db 0x00, 0x66, 0x3C, 0xFF, 0x3C, 0x66, 0x00, 0x00 ; 42 '*'
    db 0x00, 0x0C, 0x0C, 0x3F, 0x0C, 0x0C, 0x00, 0x00 ; 43 '+'
    db 0x00, 0x00, 0x00, 0x00, 0x00, 0x0C, 0x0C, 0x06 ; 44 ','
    db 0x00, 0x00, 0x00, 0x3F, 0x00, 0x00, 0x00, 0x00 ; 45 '-'
    db 0x00, 0x00, 0x00, 0x00, 0x00, 0x0C, 0x0C, 0x00 ; 46 '.'
    db 0x60, 0x30, 0x18, 0x0C, 0x06, 0x03, 0x01, 0x00 ; 47 '/'
    db 0x3E, 0x63, 0x73, 0x7B, 0x6F, 0x67, 0x3E, 0x00 ; 48 '0'
    db 0x0C, 0x0E, 0x0C, 0x0C, 0x0C, 0x0C, 0x3F, 0x00 ; 49 '1'
    db 0x1E, 0x33, 0x30, 0x1C, 0x06, 0x33, 0x3F, 0x00 ; 50 '2'
    db 0x1E, 0x33, 0x30, 0x1C, 0x30, 0x33, 0x1E, 0x00 ; 51 '3'
    db 0x38, 0x3C, 0x36, 0x33, 0x7F, 0x30, 0x78, 0x00 ; 52 '4'
    db 0x3F, 0x03, 0x1F, 0x30, 0x30, 0x33, 0x1E, 0x00 ; 53 '5'
    db 0x1C, 0x06, 0x03, 0x1F, 0x33, 0x33, 0x1E, 0x00 ; 54 '6'
    db 0x3F, 0x33, 0x30, 0x18, 0x0C, 0x0C, 0x0C, 0x00 ; 55 '7'
    db 0x1E, 0x33, 0x33, 0x1E, 0x33, 0x33, 0x1E, 0x00 ; 56 '8'
    db 0x1E, 0x33, 0x33, 0x3E, 0x30, 0x18, 0x0E, 0x00 ; 57 '9'
    db 0x00, 0x0C, 0x0C, 0x00, 0x00, 0x0C, 0x0C, 0x00 ; 58 ':'
    db 0x00, 0x0C, 0x0C, 0x00, 0x00, 0x0C, 0x0C, 0x06 ; 59 ';'
    db 0x18, 0x0C, 0x06, 0x03, 0x06, 0x0C, 0x18, 0x00 ; 60 '<'
    db 0x00, 0x00, 0x3F, 0x00, 0x00, 0x3F, 0x00, 0x00 ; 61 '='
    db 0x06, 0x0C, 0x18, 0x30, 0x18, 0x0C, 0x06, 0x00 ; 62 '>'
    db 0x1E, 0x33, 0x30, 0x18, 0x0C, 0x00, 0x0C, 0x00 ; 63 '?'
    db 0x3E, 0x63, 0x7B, 0x7B, 0x7B, 0x03, 0x1E, 0x00 ; 64 '@'
    db 0x0C, 0x1E, 0x33, 0x33, 0x3F, 0x33, 0x33, 0x00 ; 65 'A'
    db 0x3F, 0x66, 0x66, 0x3E, 0x66, 0x66, 0x3F, 0x00 ; 66 'B'
    db 0x3C, 0x66, 0x03, 0x03, 0x03, 0x66, 0x3C, 0x00 ; 67 'C'
    db 0x1F, 0x36, 0x66, 0x66, 0x66, 0x36, 0x1F, 0x00 ; 68 'D'
    db 0x7F, 0x46, 0x16, 0x1E, 0x16, 0x46, 0x7F, 0x00 ; 69 'E'
    db 0x7F, 0x46, 0x16, 0x1E, 0x16, 0x06, 0x0F, 0x00 ; 70 'F'
    db 0x3C, 0x66, 0x03, 0x03, 0x73, 0x66, 0x7C, 0x00 ; 71 'G'
    db 0x33, 0x33, 0x33, 0x3F, 0x33, 0x33, 0x33, 0x00 ; 72 'H'
    db 0x1E, 0x0C, 0x0C, 0x0C, 0x0C, 0x0C, 0x1E, 0x00 ; 73 'I'
    db 0x78, 0x30, 0x30, 0x30, 0x33, 0x33, 0x1E, 0x00 ; 74 'J'
    db 0x67, 0x66, 0x36, 0x1E, 0x36, 0x66, 0x67, 0x00 ; 75 'K'
    db 0x0F, 0x06, 0x06, 0x06, 0x46, 0x66, 0x7F, 0x00 ; 76 'L'
    db 0x63, 0x77, 0x7F, 0x7F, 0x6B, 0x63, 0x63, 0x00 ; 77 'M'
    db 0x63, 0x67, 0x6F, 0x7B, 0x73, 0x63, 0x63, 0x00 ; 78 'N'
    db 0x1C, 0x36, 0x63, 0x63, 0x63, 0x36, 0x1C, 0x00 ; 79 'O'
    db 0x3F, 0x66, 0x66, 0x3E, 0x06, 0x06, 0x0F, 0x00 ; 80 'P'
    db 0x1E, 0x33, 0x33, 0x33, 0x3B, 0x1E, 0x38, 0x00 ; 81 'Q'
    db 0x3F, 0x66, 0x66, 0x3E, 0x36, 0x66, 0x67, 0x00 ; 82 'R'
    db 0x1E, 0x33, 0x07, 0x0E, 0x38, 0x33, 0x1E, 0x00 ; 83 'S'
    db 0x3F, 0x2D, 0x0C, 0x0C, 0x0C, 0x0C, 0x1E, 0x00 ; 84 'T'
    db 0x33, 0x33, 0x33, 0x33, 0x33, 0x33, 0x3F, 0x00 ; 85 'U'
    db 0x33, 0x33, 0x33, 0x33, 0x33, 0x1E, 0x0C, 0x00 ; 86 'V'
    db 0x63, 0x63, 0x63, 0x6B, 0x7F, 0x77, 0x63, 0x00 ; 87 'W'
    db 0x63, 0x63, 0x36, 0x1C, 0x1C, 0x36, 0x63, 0x00 ; 88 'X'
    db 0x33, 0x33, 0x33, 0x1E, 0x0C, 0x0C, 0x1E, 0x00 ; 89 'Y'
    db 0x7F, 0x63, 0x31, 0x18, 0x4C, 0x66, 0x7F, 0x00 ; 90 'Z'
    db 0x1E, 0x06, 0x06, 0x06, 0x06, 0x06, 0x1E, 0x00 ; 91 '['
    db 0x03, 0x06, 0x0C, 0x18, 0x30, 0x60, 0x40, 0x00 ; 92 ''
    db 0x1E, 0x18, 0x18, 0x18, 0x18, 0x18, 0x1E, 0x00 ; 93 ']'
    db 0x08, 0x1C, 0x36, 0x63, 0x00, 0x00, 0x00, 0x00 ; 94 '^'
    db 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xFF ; 95 '_'
    db 0x0C, 0x0C, 0x18, 0x00, 0x00, 0x00, 0x00, 0x00 ; 96 '`'
    db 0x00, 0x00, 0x1E, 0x30, 0x3E, 0x33, 0x6E, 0x00 ; 97 'a'
    db 0x07, 0x06, 0x06, 0x3E, 0x66, 0x66, 0x3B, 0x00 ; 98 'b'
    db 0x00, 0x00, 0x1E, 0x33, 0x03, 0x33, 0x1E, 0x00 ; 99 'c'
    db 0x38, 0x30, 0x30, 0x3E, 0x33, 0x33, 0x6E, 0x00 ; 100 'd'
    db 0x00, 0x00, 0x1E, 0x33, 0x3F, 0x03, 0x1E, 0x00 ; 101 'e'
    db 0x1C, 0x36, 0x06, 0x0F, 0x06, 0x06, 0x0F, 0x00 ; 102 'f'
    db 0x00, 0x00, 0x6E, 0x33, 0x33, 0x3E, 0x30, 0x1F ; 103 'g'
    db 0x07, 0x06, 0x36, 0x6E, 0x66, 0x66, 0x67, 0x00 ; 104 'h'
    db 0x0C, 0x00, 0x0E, 0x0C, 0x0C, 0x0C, 0x1E, 0x00 ; 105 'i'
    db 0x30, 0x00, 0x30, 0x30, 0x30, 0x33, 0x33, 0x1E ; 106 'j'
    db 0x07, 0x06, 0x66, 0x36, 0x1E, 0x36, 0x67, 0x00 ; 107 'k'
    db 0x0E, 0x0C, 0x0C, 0x0C, 0x0C, 0x0C, 0x1E, 0x00 ; 108 'l'
    db 0x00, 0x00, 0x33, 0x7F, 0x7F, 0x6B, 0x63, 0x00 ; 109 'm'
    db 0x00, 0x00, 0x1F, 0x33, 0x33, 0x33, 0x33, 0x00 ; 110 'n'
    db 0x00, 0x00, 0x1E, 0x33, 0x33, 0x33, 0x1E, 0x00 ; 111 'o'
    db 0x00, 0x00, 0x3B, 0x66, 0x66, 0x3E, 0x06, 0x0F ; 112 'p'
    db 0x00, 0x00, 0x6E, 0x33, 0x33, 0x3E, 0x30, 0x78 ; 113 'q'
    db 0x00, 0x00, 0x3B, 0x6E, 0x66, 0x06, 0x0F, 0x00 ; 114 'r'
    db 0x00, 0x00, 0x3E, 0x03, 0x1E, 0x30, 0x1F, 0x00 ; 115 's'
    db 0x08, 0x0C, 0x3E, 0x0C, 0x0C, 0x2C, 0x18, 0x00 ; 116 't'
    db 0x00, 0x00, 0x33, 0x33, 0x33, 0x33, 0x6E, 0x00 ; 117 'u'
    db 0x00, 0x00, 0x33, 0x33, 0x33, 0x1E, 0x0C, 0x00 ; 118 'v'
    db 0x00, 0x00, 0x63, 0x6B, 0x7F, 0x7F, 0x36, 0x00 ; 119 'w'
    db 0x00, 0x00, 0x63, 0x36, 0x1C, 0x36, 0x63, 0x00 ; 120 'x'
    db 0x00, 0x00, 0x33, 0x33, 0x33, 0x3E, 0x30, 0x1F ; 121 'y'
    db 0x00, 0x00, 0x3F, 0x19, 0x0C, 0x26, 0x3F, 0x00 ; 122 'z'
    db 0x38, 0x0C, 0x0C, 0x07, 0x0C, 0x0C, 0x38, 0x00 ; 123 '{'
    db 0x18, 0x18, 0x18, 0x00, 0x18, 0x18, 0x18, 0x00 ; 124 '|'
    db 0x07, 0x0C, 0x0C, 0x38, 0x0C, 0x0C, 0x07, 0x00 ; 125 '}'
    db 0x6E, 0x3B, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 ; 126 '~'

; =============================================================================
; Системные переменные библиотеки (включать gfx2d.asm в самом конце файла!)
; =============================================================================
real_lfb:       dq 0
screen_bytes:   dq 0
lfb_addr:       dq 0
scr_w:          dq 0
scr_h:          dq 0
scr_stride:     dq 0
align 4096
back_buffer:
