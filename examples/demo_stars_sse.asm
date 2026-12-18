; =============================================================================
; demo_stars_sse.asm — 2048 звёзд на 16-битных координатах (SSE psubw + pcmpgtw)
; =============================================================================
[BITS 64]
DEFAULT ABS

%INCLUDE "libBareMetal.asm"

NUM_STARS equ 2048                  ; Кратно 8 для пачек SSE (256 итераций)

start:
    call gfx_init
    call calibrate_tsc
    call init_sse_stars

    xor rax, rax
    mov [rel frame_count], rax
    mov [rel current_fps], rax

    rdtsc
    shl rdx, 32
    or rax, rdx
    mov [rel last_fps_tsc], rax

.main_loop:
    ; 1. Очищаем задний буфер через SSE
    xor eax, eax
    call gfx_clear

    ; 2. Векторное обновление координат X пачками по 8 звёзд (16-битные Word!)
    lea rsi, [rel stars_x]
    lea rdx, [rel stars_vx]
    pxor xmm4, xmm4                 ; XMM4 = нули (8 штук по 16 бит)
    movdqa xmm5, [rel vec_scr_w]    ; XMM5 = [scr_w, scr_w, ... 8 раз]

    mov rcx, NUM_STARS / 8          ; 256 пачек по 8 звёзд
.update_sse_loop:
    movdqa xmm0, [rsi]              ; Загружаем 8 координат X (16 байт)
    movdqa xmm1, [rdx]              ; Загружаем 8 скоростей VX (16 байт)
    psubw  xmm0, xmm1               ; Сдвигаем ВСЕ 8 звёзд влево одной командой!

    ; Векторный wrap-around без единого ветвления: если X < 0, прибавляем scr_w
    movdqa xmm2, xmm4
    pcmpgtw xmm2, xmm0              ; XMM2 = 0xFFFF там, где 0 > X (звезда ушла за левый край)
    pand   xmm2, xmm5               ; Оставляем scr_w только для вылетевших звёзд
    paddw  xmm0, xmm2               ; Возвращаем их в правый край экрана!

    movdqa [rsi], xmm0              ; Сохраняем 8 обновлённых координат
    add rsi, 16
    add rdx, 16
    dec rcx
    jnz .update_sse_loop

    ; 3. Отрисовка 2048 звёзд в back_buffer
    lea rsi, [rel stars_x]
    lea rdi, [rel stars_y_off]      ; Предвычисленные смещения строк (Y * scr_stride)
    lea r8,  [rel stars_col]
    lea r9,  [rel back_buffer]
    xor rcx, rcx

.draw_loop:
    movzx eax, word [rsi + rcx * 2] ; X (2 байта)
    mov rdx, [rdi + rcx * 8]        ; Смещение строки Y в байтах
    add rdx, r9
    mov r10d, [r8 + rcx * 4]        ; Цвет звезды
    mov [rdx + rax * 4], r10d       ; Ставим пиксель напрямую в back_buffer

    inc rcx
    cmp rcx, NUM_STARS
    jl .draw_loop

    ; 4. Подсчёт и вывод чистого FPS (без DELAY!)
    inc qword [rel frame_count]
    rdtsc
    shl rdx, 32
    or rax, rdx
    mov rbx, rax
    sub rax, [rel last_fps_tsc]
    cmp rax, [rel tsc_per_sec]
    jl .draw_hud

    mov [rel last_fps_tsc], rbx
    mov rax, [rel frame_count]
    mov [rel current_fps], rax
    mov qword [rel frame_count], 0

.draw_hud:
    mov rdi, 10
    mov rsi, 10
    mov rdx, 145
    mov rcx, 18
    mov r8d, 0x00101010
    call fill_rect

    mov rdi, 16
    mov rsi, 15
    lea rdx, [rel str_fps]
    mov ecx, 0x0000FF88
    call draw_string

    mov rdi, 60
    mov rsi, 15
    mov rdx, [rel current_fps]
    mov ecx, 0x00FFFFFF
    call draw_uint

    call gfx_flip

    mov rcx, DELAY
    mov rax, 16666
    call [b_system]

    call [b_input]
    cmp al, 0
    je .main_loop
    ret

; Инициализация 2048 звёзд и вектора ширины экрана
init_sse_stars:
    ; Заполняем вектор vec_scr_w восемью копиями 16-битной ширины экрана
    mov ax, [rel scr_w]
    lea rdi, [rel vec_scr_w]
    mov rcx, 8
    rep stosw

    rdtsc
    shl rdx, 32
    or rax, rdx
    or rax, 1
    mov r8, rax                      ; Seed для Xorshift64

    xor r10, r10                     ; Индекс звезды 0..2047
.gen_loop:
    ; Случайный X в [0 .. scr_w - 1]
    call next_rand
    xor edx, edx
    div qword [rel scr_w]
    lea rdi, [rel stars_x]
    mov [rdi + r10 * 2], dx

    ; Случайный Y в [0 .. scr_h - 1] -> сразу считаем смещение Y * scr_stride
    call next_rand
    xor edx, edx
    div qword [rel scr_h]
    mov rax, rdx
    mul qword [rel scr_stride]
    lea rdi, [rel stars_y_off]
    mov [rdi + r10 * 8], rax

    ; Слой параллакса (индекс % 3): скорость (3, 2, 1) и соответствующий цвет
    mov rax, r10
    xor edx, edx
    mov ecx, 3
    div ecx                          ; RDX = 0, 1 или 2

    mov ecx, 3
    sub ecx, edx                     ; Скорость 3, 2 или 1
    lea rdi, [rel stars_vx]
    mov [rdi + r10 * 2], cx

    lea rsi, [rel layer_colors]
    mov eax, [rsi + rdx * 4]
    lea rdi, [rel stars_col]
    mov [rdi + r10 * 4], eax

    inc r10
    cmp r10, NUM_STARS
    jl .gen_loop
    ret

next_rand:
    mov rax, r8
    mov rdx, rax
    shl rdx, 13
    xor rax, rdx
    mov rdx, rax
    shr rdx, 7
    xor rax, rdx
    mov rdx, rax
    shl rdx, 17
    xor rax, rdx
    mov r8, rax
    ret

calibrate_tsc:
    rdtsc
    shl rdx, 32
    or rax, rdx
    mov r12, rax

    mov rcx, DELAY
    mov rax, 100000
    call [b_system]

    rdtsc
    shl rdx, 32
    or rax, rdx
    sub rax, r12
    imul rax, 10
    mov [rel tsc_per_sec], rax
    ret

align 16
vec_scr_w:      times 8 dw 0
layer_colors:   dd 0x00FFFFFF, 0x0099AACC, 0x00445566
tsc_per_sec:    dq 0
last_fps_tsc:   dq 0
frame_count:    dq 0
current_fps:    dq 0
str_fps:        db "FPS:", 0

align 64
stars_x:        times NUM_STARS dw 0
stars_vx:       times NUM_STARS dw 0
stars_col:      times NUM_STARS dd 0
stars_y_off:    times NUM_STARS dq 0

%INCLUDE "gfx2d.asm"
