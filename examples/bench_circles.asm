; =============================================================================
; bench_circles.asm — Оптимизированный бенчмарк (Lemire Fast Range + SSE)
; =============================================================================
[BITS 64]
DEFAULT ABS

%INCLUDE "libBareMetal.asm"

start:
    call gfx_init

    xor eax, eax
    call gfx_clear
    call gfx_flip

    call init_rng
    call calibrate_tsc

    xor rax, rax
    mov [rel frame_count], rax
    mov [rel current_fps], rax

    rdtsc
    shl rdx, 32
    or rax, rdx
    mov [rel last_fps_tsc], rax

.main_loop:
    ; --- 1. Координата X через быстрое умножение Лемира (без div!) ---
    call rand_64
    mul qword [rel scr_w]       ; RDX:RAX = rand64 * scr_w -> RDX в [0 .. scr_w-1]
    mov r12, rdx

    ; --- 2. Координата Y через быстрое умножение Лемира ---
    call rand_64
    mul qword [rel scr_h]       ; RDX:RAX = rand64 * scr_h -> RDX в [0 .. scr_h-1]
    mov r13, rdx

    ; --- 3. Радиус (7 бит) и Цвет (24 бита) из ОДНОГО случайного числа ---
    call rand_64
    mov ecx, eax
    and ecx, 0x00FFFFFF         ; ECX = 24-битный цвет (BGRA)

    shr rax, 57                 ; Берём старшие 7 бит (0..127)
    add rax, 10                 ; R = 10..137
    mov rdx, rax                ; RDX = радиус R (сразу в нужный регистр!)

    ; --- 4. Рисуем круг ---
    mov rdi, r12                ; RDI = cx
    mov rsi, r13                ; RSI = cy
    call fill_circle

    ; --- 5. Подсчёт FPS ---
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
    xor rax, rax
    mov [rel frame_count], rax

.draw_hud:
    mov rdi, 10
    mov rsi, 10
    mov rdx, 130
    mov rcx, 18
    mov r8d, 0x00101010
    call fill_rect

    mov rdi, 10
    mov rsi, 10
    mov rdx, 130
    mov rcx, 18
    mov r8d, 0x0000FF00
    call draw_rect

    mov rdi, 16
    mov rsi, 15
    lea rdx, [rel str_fps]
    mov ecx, 0x0000FF00
    call draw_string

    mov rdi, 56
    mov rsi, 15
    mov rdx, [rel current_fps]
    mov ecx, 0x00FFFFFF
    call draw_uint

    call gfx_flip

    ; Ограничение ~60 FPS для комфортного отображения в QEMU
    mov rcx, DELAY
    mov rax, 16666
    call [b_system]

    call [b_input]
    cmp al, 0
    je .main_loop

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

init_rng:
    rdtsc
    shl rdx, 32
    or rax, rdx
    or rax, 1
    mov [rel rng_seed], rax
    ret

rand_64:
    mov rax, [rel rng_seed]
    mov rdx, rax
    shl rdx, 13
    xor rax, rdx
    mov rdx, rax
    shr rdx, 7
    xor rax, rdx
    mov rdx, rax
    shl rdx, 17
    xor rax, rdx
    mov [rel rng_seed], rax
    ret

rng_seed:       dq 0
tsc_per_sec:    dq 0
last_fps_tsc:   dq 0
frame_count:    dq 0
current_fps:    dq 0
str_fps:        db "FPS:", 0

%INCLUDE "gfx2d.asm"
