; =============================================================================
; gfx2d.asm (v2) — 2D-библиотека с двойной буферизацией, System V ABI и клиппингом
; Для BareMetal OS (x86-64 NASM)
; =============================================================================

; -----------------------------------------------------------------------------
; gfx_init: Инициализация параметров видеорежима и двойного буфера в RAM
; Input:    нет (читает таблицу параметров видеорежима Pure64 по 0x5080)
; Clobbers: RAX, RCX, RDX, FLAGS
; Preserves: RBX, RBP, RSI, RDI, R8-R15
; -----------------------------------------------------------------------------
gfx_init:
    mov rax, [0x5080]
    test rax, rax
    jz .init_fail                   ; VRAM не инициализирована
    mov [rel real_lfb], rax

    movzx rax, word [0x5088]
    test rax, rax
    jz .init_fail
    cmp rax, 3840
    ja .init_fail                   ; Защита от некорректной ширины
    mov [rel scr_w], rax
    mov rcx, rax
    shl rcx, 2
    mov [rel scr_stride], rcx

    movzx rdx, word [0x508A]
    test rdx, rdx
    jz .init_fail
    cmp rdx, 2160
    ja .init_fail                   ; Защита от некорректной высоты
    mov [rel scr_h], rdx

    imul rcx, rdx
    cmp rcx, 16777216               ; Лимит 16 МиБ на кадровый буфер (до 2560x1440)
    ja .init_fail
    mov [rel screen_bytes], rcx

    lea rax, [rel back_buffer]
    mov [rel lfb_addr], rax
    mov eax, 1                      ; Успех
    ret

.init_fail:
    xor eax, eax                    ; Ошибка инициализации видеорежима
    ret

; -----------------------------------------------------------------------------
; gfx_clear: Быстрая очистка скрытого буфера через SSE2 (unrolled 64B)
; Input:    EAX = цвет BGRA
; Clobbers: RAX, RCX, RDX, RDI, XMM0, FLAGS
; Preserves: RBX, RBP, RSI, R8-R15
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
; gfx_flip: Переброс кадра из RAM в VRAM мимо кэша (Non-Temporal SSE2)
; Input:    нет
; Clobbers: RAX, RCX, RDX, RSI, RDI, XMM0-XMM3, FLAGS
; Preserves: RBX, RBP, R8-R15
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
; put_pixel: Вывод пикселя с отсечением границ экрана
; Input:    RDI = x, RSI = y, EDX = цвет BGRA
; Clobbers: RSI, RDI, FLAGS
; Preserves: RAX, RBX, RCX, RDX, RBP, R8-R15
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
; draw_hline: Горизонтальная линия 64-bit с клиппингом
; Input:    RDI = x1, RSI = x2, RDX = y, ECX = цвет BGRA
; Clobbers: RAX, RCX, RDX, RSI, RDI, R8, FLAGS
; Preserves: RBX, RBP, R9-R15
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
; draw_vline: Вертикальная линия с клиппингом
; Input:    RDI = x, RSI = y1, RDX = y2, ECX = цвет BGRA
; Clobbers: RAX, RDX, RSI, RDI, R8, R9, FLAGS
; Preserves: RBX, RCX, RBP, R10-R15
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
; draw_line: Линия с отсечением Коэна-Сазерленда и шаговым Брезенхэмом (без imul в цикле)
; Input:    RDI = x1, RSI = y1, RDX = x2, RCX = y2, R8D = цвет BGRA
; Clobbers: RAX, RCX, RDX, RSI, RDI, R8-R11, FLAGS
; Preserves: RBX, RBP, R12-R15 (стек выровнен по 16 байтам)
; -----------------------------------------------------------------------------
draw_line:
    ; Быстрые пути для горизонтальных и вертикальных отрезков
    cmp rsi, rcx
    jne .check_v
    mov rsi, rdx
    mov rdx, rcx
    mov ecx, r8d
    jmp draw_hline

.check_v:
    cmp rdi, rdx
    jne .clip_and_draw
    mov rdx, rcx
    mov ecx, r8d
    jmp draw_vline

.clip_and_draw:
    ; Нечётное число push (5 регистров = 40 байт) -> стек выровнен по 16 байтам!
    push rbx
    push r12
    push r13
    push r14
    push r15

    mov r10, rdi                    ; x1
    mov r11, rsi                    ; y1
    mov r12, rdx                    ; x2
    mov r13, rcx                    ; y2
    mov r15d, r8d                   ; color

    mov r8, [rel scr_w]
    dec r8                          ; r8 = max_x (scr_w - 1)
    mov r9, [rel scr_h]
    dec r9                          ; r9 = max_y (scr_h - 1)

    ; --- Цикл геометрического отсечения Коэна-Сазерленда ---
    ; Коды границ: 1=LEFT (x<0), 2=RIGHT (x>max_x), 4=TOP (y<0), 8=BOTTOM (y>max_y)
.cs_loop:
    ; Вычисляем outcode1 (EAX) для (r10, r11)
    xor eax, eax
    cmp r10, 0
    jge .c1_r
    or eax, 1
.c1_r:
    cmp r10, r8
    jle .c1_t
    or eax, 2
.c1_t:
    cmp r11, 0
    jge .c1_b
    or eax, 4
.c1_b:
    cmp r11, r9
    jle .c2_start
    or eax, 8

.c2_start:
    ; Вычисляем outcode2 (EBX) для (r12, r13)
    xor ebx, ebx
    cmp r12, 0
    jge .c2_r
    or ebx, 1
.c2_r:
    cmp r12, r8
    jle .c2_t
    or ebx, 2
.c2_t:
    cmp r13, 0
    jge .c2_b
    or ebx, 4
.c2_b:
    cmp r13, r9
    jle .cs_check
    or ebx, 8

.cs_check:
    mov ecx, eax
    or ecx, ebx
    jz .cs_accept                   ; Оба конца внутри экрана -> рисуем без проверок!

    mov ecx, eax
    and ecx, ebx
    jnz .line_done                  ; Оба конца за одной границей -> отрезок невидим!

    ; Выбираем точку вне экрана (ECX = outcode_out)
    mov ecx, eax
    test ecx, ecx
    jnz .clip_p1
    mov ecx, ebx

.clip_p1:
    ; Дельта отрезка: RDI = dx = x2 - x1, RSI = dy = y2 - y1
    mov rdi, r12
    sub rdi, r10
    mov rsi, r13
    sub rsi, r11

    test ecx, 8                     ; BOTTOM (y > max_y)
    jz .try_top
    test rsi, rsi
    jz .line_done                   ; Защита от деления на 0 (dy == 0)
    mov rax, r9
    sub rax, r11
    imul rax, rdi
    cqo
    idiv rsi
    add rax, r10
    mov rdx, r9
    jmp .apply_clip

.try_top:
    test ecx, 4                     ; TOP (y < 0)
    jz .try_right
    test rsi, rsi
    jz .line_done                   ; Защита от деления на 0 (dy == 0)
    mov rax, r11
    neg rax
    imul rax, rdi
    cqo
    idiv rsi
    add rax, r10
    xor rdx, rdx
    jmp .apply_clip

.try_right:
    test ecx, 2                     ; RIGHT (x > max_x)
    jz .try_left
    test rdi, rdi
    jz .line_done                   ; Защита от деления на 0 (dx == 0)
    mov rax, r8
    sub rax, r10
    imul rax, rsi
    cqo
    idiv rdi
    add rax, r11
    mov rdx, rax
    mov rax, r8
    jmp .apply_clip

.try_left:
    test rdi, rdi
    jz .line_done                   ; Защита от деления на 0 (dx == 0)
    mov rax, r10
    neg rax
    imul rax, rsi
    cqo
    idiv rdi
    add rax, r11
    mov rdx, rax
    xor rax, rax

.apply_clip:
    ; RAX = новый X, RDX = новый Y
    test ecx, eax                   ; Проверяем, P1 или P2 обрезали
    ; Сравниваем ecx с исходным outcode1 (сохранён в старших битах? Проще проверить P1 != 0)
    cmp ecx, ebx
    je .update_p2
    ; Если outcode1 != 0, мы всегда брали outcode1 первым
    mov r10, rax
    mov r11, rdx
    jmp .cs_loop
.update_p2:
mov r12, rax
mov r13, rdx
jmp .cs_loop
; --- Шаговый цикл Брезенхэма (0 умножений и 0 проверок границ внутри!) ---
.cs_accept:
; Начальный адрес пикселя в RDI: back_buffer + y1 * scr_stride + x1 * 4
mov rdi, r11
imul rdi, [rel scr_stride]
lea rdi, [rdi + r10 * 4]
add rdi, [rel lfb_addr]
; Шаг по X в байтах (RSI = +4 или -4) и abs(dx) в RCX
mov rax, r12
sub rax, r10
mov rsi, 4
jge .dx_ok
neg rax
mov rsi, -4
.dx_ok:
mov rcx, rax                    ; RCX = dx
; Шаг по Y в байтах (R14 = +stride или -stride) и -abs(dy) в RBX
mov r14, [rel scr_stride]
mov rax, r13
sub rax, r11
jge .dy_ok
neg rax
neg r14
.dy_ok:
neg rax
mov rbx, rax                    ; RBX = -dy
; Количество шагов = max(dx, dy) + 1 в R8
mov r8, rcx
mov rax, rbx
neg rax
cmp r8, rax
jge .steps_ok
mov r8, rax
.steps_ok:
inc r8                          ; R8 = общее число пикселей отрезка
mov r9, rcx
add r9, rbx                     ; R9 = err = dx - dy
.bres_loop:
mov [rdi], r15d                 ; Прямая запись пикселя без вычисления адреса!
dec r8
jz .line_done
mov rax, r9
shl rax, 1                      ; e2 = 2 * err
cmp rax, rbx
jl .step_y
add r9, rbx
add rdi, rsi                    ; Шаг адреса по X (+4 или -4)
.step_y:
cmp rax, rcx
jg .bres_loop
add r9, rcx
add rdi, r14                    ; Шаг адреса по Y (+stride или -stride)
jmp .bres_loop
.line_done:
pop r15
pop r14
pop r13
pop r12
pop rbx
ret
; -----------------------------------------------------------------------------
; draw_rect: Контур прямоугольника (System V ABI, 16-byte aligned stack)
; Input:    RDI = x, RSI = y, RDX = w, RCX = h, R8D = color
; Clobbers: RAX, RCX, RDX, RSI, RDI, R8, R9, FLAGS
; Preserves: RBX, RBP, R12-R15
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
push rbx                        ; 5 pushes -> стек выровнен по 16 байтам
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
; fill_rect: Закрашенный прямоугольник 64-bit
; Input:    RDI = x, RSI = y, RDX = w, RCX = h, R8D = color
; Clobbers: RAX, RCX, RDX, RSI, RDI, R8-R10, FLAGS
; Preserves: RBX, RBP, R11-R15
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
; draw_circle: Контур круга по Брезенхэму (System V ABI, callee-saved регистры)
; Input:    RDI = cx, RSI = cy, RDX = R, ECX = color
; Clobbers: RAX, RCX, RDX, RSI, RDI, FLAGS
; Preserves: RBX, RBP, R8-R15
; -----------------------------------------------------------------------------
draw_circle:
cmp rdx, 0
jl .skip
push rbp
push rbx
push r12
push r13
push r14
push r15
sub rsp, 8                      ; 6 pushes + 8b = 56b + 8b ret = 64b (16-byte aligned!)
mov r12, rdi                    ; cx
mov r13, rsi                    ; cy
mov r14d, ecx                   ; color
xor r15, r15                    ; x = 0
mov rbx, rdx                    ; y = R
mov rbp, 3
mov rax, rdx
shl rax, 1
sub rbp, rax                    ; d = 3 - 2*R
.cloop:
cmp r15, rbx
jg .cdone
lea rdi, [r12 + r15]
lea rsi, [r13 + rbx]
mov edx, r14d
call put_pixel
mov rdi, r12
sub rdi, r15
lea rsi, [r13 + rbx]
mov edx, r14d
call put_pixel
lea rdi, [r12 + r15]
mov rsi, r13
sub rsi, rbx
mov edx, r14d
call put_pixel
mov rdi, r12
sub rdi, r15
mov rsi, r13
sub rsi, rbx
mov edx, r14d
call put_pixel
lea rdi, [r12 + rbx]
lea rsi, [r13 + r15]
mov edx, r14d
call put_pixel
mov rdi, r12
sub rdi, rbx
lea rsi, [r13 + r15]
mov edx, r14d
call put_pixel
lea rdi, [r12 + rbx]
mov rsi, r13
sub rsi, r15
mov edx, r14d
call put_pixel
mov rdi, r12
sub rdi, rbx
mov rsi, r13
sub rsi, r15
mov edx, r14d
call put_pixel
cmp rbp, 0
jge .cdiag
lea rax, [r15 * 4 + 6]
add rbp, rax
inc r15
jmp .cloop
.cdiag:
mov rax, r15
sub rax, rbx
lea rax, [rax * 4 + 10]
add rbp, rax
inc r15
dec rbx
jmp .cloop
.cdone:
add rsp, 8
pop r15
pop r14
pop r13
pop r12
pop rbx
pop rbp
.skip:
ret
; -----------------------------------------------------------------------------
; fill_circle: Закрашенный круг 64-bit (System V ABI, 16-byte aligned stack)
; Input:    RDI = cx, RSI = cy, RDX = R, ECX = color
; Clobbers: RAX, RCX, RDX, RSI, RDI, R8, FLAGS
; Preserves: RBX, RBP, R9-R15
; -----------------------------------------------------------------------------
fill_circle:
cmp rdx, 0
jl .skip
push rbp
push rbx
push r12
push r13
push r14
push r15
sub rsp, 8                      ; 6 pushes + 8b -> 16-byte aligned stack!
mov r12, rdi                    ; cx
mov r13, rsi                    ; cy
mov r14d, ecx                   ; color
xor rbx, rbx                    ; x = 0
mov r15, rdx                    ; y = R
mov rbp, 3
mov rax, rdx
shl rax, 1
sub rbp, rax                    ; d = 3 - 2*R
.floop:
cmp rbx, r15
jg .fdone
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
cmp rbp, 0
jge .fdiag
lea rax, [rbx * 4 + 6]
add rbp, rax
inc rbx
jmp .floop
.fdiag:
mov rax, rbx
sub rax, r15
lea rax, [rax * 4 + 10]
add rbp, rax
inc rbx
dec r15
jmp .floop
.fdone:
add rsp, 8
pop r15
pop r14
pop r13
pop r12
pop rbx
pop rbp
.skip:
ret
; =============================================================================
; Вывод текста и чисел (шрифт 8x8, System V ABI & Thread-Safe)
; =============================================================================
; -----------------------------------------------------------------------------
; draw_char: Вывод символа 8x8 (callee-saved регистры, 16-byte aligned stack)
; Input:    RDI = x, RSI = y, DL = ASCII char, ECX = color
; Clobbers: RAX, RCX, RDX, RSI, RDI, FLAGS
; Preserves: RBX, RBP, R8-R15
; -----------------------------------------------------------------------------
draw_char:
push rbp
push rbx
push r12
push r13
push r14
push r15
sub rsp, 8                      ; 16-byte aligned stack
call get_glyph_ptr
test rax, rax
jz .done
mov r12, rdi                    ; x
mov r13, rsi                    ; y
mov r14, rax                    ; glyph ptr
mov ebx, ecx                    ; color
xor r15, r15                    ; row = 0
.row_loop:
movzx ebp, byte [r14 + r15]
xor ecx, ecx                    ; col = 0
.col_loop:
bt ebp, 0
jnc .next_px
push rcx                        ; Сохраняем col (стек будет кратен 8, ок для put_pixel)
lea rdi, [r12 + rcx]
lea rsi, [r13 + r15]
mov edx, ebx
call put_pixel
pop rcx
.next_px:
shr ebp, 1
inc ecx
cmp ecx, 8
jl .col_loop
inc r15
cmp r15, 8
jl .row_loop
.done:
add rsp, 8
pop r15
pop r14
pop r13
pop r12
pop rbx
pop rbp
ret
; -----------------------------------------------------------------------------
; draw_string: Вывод ASCIIZ-строки (System V ABI, 16-byte aligned stack)
; Input:    RDI = x, RSI = y, RDX = ptr на строку, ECX = color
; Clobbers: RAX, RCX, RDX, RSI, RDI, FLAGS
; Preserves: RBX, RBP, R8-R15
; -----------------------------------------------------------------------------
draw_string:
push rbx
push r12
push r13
push r14
push r15                        ; 5 pushes -> 16-byte aligned stack!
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
; -----------------------------------------------------------------------------
; draw_uint: Потокобезопасный вывод uint64 на стеке (без статического буфера)
; Input:    RDI = x, RSI = y, RDX = unsigned 64-bit value, ECX = color
; Clobbers: RAX, RCX, RDX, R8-R10, FLAGS
; Preserves: RBX, RBP, RSI, RDI, R11-R15
; -----------------------------------------------------------------------------
draw_uint:
sub rsp, 40                     ; 40 + 8 (ret) = 48 байт -> стек выровнен по 16 байтам!
mov r8d, ecx
mov rax, rdx
lea r9, [rsp + 31]
mov byte [r9], 0
mov r10d, 10
.div_loop:
xor edx, edx
div r10
add dl, '0'
dec r9
mov [r9], dl
test rax, rax
jnz .div_loop
mov rdx, r9
mov ecx, r8d
call draw_string
add rsp, 40
ret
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
