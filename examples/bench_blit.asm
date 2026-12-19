; =============================================================================
; bench_blit.asm — Бенчмарк блиттинга (rep movsb / movsq / movdqu / movntdq)
; и инспекция регистра IA32_PAT (UC / WC / WB) в BareMetal OS
; =============================================================================
[BITS 64]
DEFAULT ABS

%INCLUDE "libBareMetal.asm"

ITERATIONS equ 200

start:
    call gfx_init
    call calibrate_tsc

    ; Читаем MSR IA32_PAT (0x277)
    mov ecx, 0x277
    rdmsr
    shl rdx, 32
    or rax, rdx
    mov [rel pat_msr], rax

    mov eax, 0x00182232
    call gfx_clear

    ; --- Тест 1: rep movsb (ERMS) ---
    rdtsc
    shl rdx, 32
    or rax, rdx
    mov r12, rax

    mov r8, ITERATIONS
.t1_loop:
    mov rsi, [rel lfb_addr]
    mov rdi, [rel real_lfb]
    mov rcx, [rel screen_bytes]
    cld
    rep movsb
    dec r8
    jnz .t1_loop

    rdtsc
    shl rdx, 32
    or rax, rdx
    sub rax, r12
    call calc_mbps
    mov [rel mbps_movsb], rax

    ; --- Тест 2: rep movsq (64-bit) ---
    rdtsc
    shl rdx, 32
    or rax, rdx
    mov r12, rax

    mov r8, ITERATIONS
.t2_loop:
    mov rsi, [rel lfb_addr]
    mov rdi, [rel real_lfb]
    mov rcx, [rel screen_bytes]
    shr rcx, 3
    cld
    rep movsq
    dec r8
    jnz .t2_loop

    rdtsc
    shl rdx, 32
    or rax, rdx
    sub rax, r12
    call calc_mbps
    mov [rel mbps_movsq], rax

    ; --- Тест 3: SSE2 movdqu (128-bit cached) ---
    rdtsc
    shl rdx, 32
    or rax, rdx
    mov r12, rax

    mov r8, ITERATIONS
.t3_loop:
    mov rsi, [rel lfb_addr]
    mov rdi, [rel real_lfb]
    mov rcx, [rel screen_bytes]
    shr rcx, 6
.t3_inner:
    movdqu xmm0, [rsi]
    movdqu xmm1, [rsi + 16]
    movdqu xmm2, [rsi + 32]
    movdqu xmm3, [rsi + 48]
    movdqu [rdi], xmm0
    movdqu [rdi + 16], xmm1
    movdqu [rdi + 32], xmm2
    movdqu [rdi + 48], xmm3
    add rsi, 64
    add rdi, 64
    dec rcx
    jnz .t3_inner
    dec r8
    jnz .t3_loop

    rdtsc
    shl rdx, 32
    or rax, rdx
    sub rax, r12
    call calc_mbps
    mov [rel mbps_movdqu], rax

    ; --- Тест 4: SSE2 movntdq (128-bit Non-Temporal + sfence) ---
    rdtsc
    shl rdx, 32
    or rax, rdx
    mov r12, rax

    mov r8, ITERATIONS
.t4_loop:
    call gfx_flip
    dec r8
    jnz .t4_loop

    rdtsc
    shl rdx, 32
    or rax, rdx
    sub rax, r12
    call calc_mbps
    mov [rel mbps_movntdq], rax

    ; --- Отрисовка результатов и проверка нового draw_line с клиппингом ---
    mov eax, 0x0010141E
    call gfx_clear

    mov rdi, -500000
    mov rsi, -500000
    mov rdx, 500000
    mov rcx, 500000
    mov r8d, 0x00334466
    call draw_line

    mov rdi, 30
    mov rsi, 30
    mov rdx, 560
    mov rcx, 230
    mov r8d, 0x0000FF88
    call draw_rect

    mov rdi, 50
    mov rsi, 48
    lea rdx, [rel str_title]
    mov ecx, 0x0000FF88
    call draw_string

    mov rdi, 50
    mov rsi, 80
    lea rdx, [rel str_res]
    mov ecx, 0x00AAAAAA
    call draw_string
    mov rdi, 175
    mov rsi, 80
    mov rdx, [rel scr_w]
    mov ecx, 0x00FFFFFF
    call draw_uint
    mov rdi, 225
    mov rsi, 80
    mov rdx, [rel scr_h]
    mov ecx, 0x00FFFFFF
    call draw_uint

    mov rdi, 50
    mov rsi, 100
    lea rdx, [rel str_pat]
    mov ecx, 0x00AAAAAA
    call draw_string
    mov rdi, 175
    mov rsi, 100
    mov rdx, [rel pat_msr]
    mov ecx, 0x00FFCC00
    call draw_uint

    mov rdi, 50
    mov rsi, 135
    lea rdx, [rel str_t1]
    mov ecx, 0x00FFFFFF
    call draw_string
    mov rdi, 260
    mov rsi, 135
    mov rdx, [rel mbps_movsb]
    mov ecx, 0x0000FF88
    call draw_uint

    mov rdi, 50
    mov rsi, 155
    lea rdx, [rel str_t2]
    mov ecx, 0x00FFFFFF
    call draw_string
    mov rdi, 260
    mov rsi, 155
    mov rdx, [rel mbps_movsq]
    mov ecx, 0x0000FF88
    call draw_uint

    mov rdi, 50
    mov rsi, 175
    lea rdx, [rel str_t3]
    mov ecx, 0x00FFFFFF
    call draw_string
    mov rdi, 260
    mov rsi, 175
    mov rdx, [rel mbps_movdqu]
    mov ecx, 0x0000FF88
    call draw_uint

    mov rdi, 50
    mov rsi, 195
    lea rdx, [rel str_t4]
    mov ecx, 0x00FFFFFF
    call draw_string
    mov rdi, 260
    mov rsi, 195
    mov rdx, [rel mbps_movntdq]
    mov ecx, 0x0000FF88
    call draw_uint

    mov rdi, 50
    mov rsi, 230
    lea rdx, [rel str_exit]
    mov ecx, 0x00888888
    call draw_string

    call gfx_flip

.wait_key:
    call [b_input]
    cmp al, 0
    je .wait_key
    ret

calc_mbps:
    mov rcx, rax
    test rcx, rcx
    jz .zero

    mov rax, [rel screen_bytes]
    imul rax, ITERATIONS
    shr rax, 20
    imul rax, [rel tsc_per_sec]
    xor edx, edx
    div rcx
    ret
.zero:
    xor eax, eax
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

tsc_per_sec:    dq 0
pat_msr:        dq 0
mbps_movsb:     dq 0
mbps_movsq:     dq 0
mbps_movdqu:    dq 0
mbps_movntdq:   dq 0

str_title:      db "BLIT BANDWIDTH BENCHMARK (MiB/s)", 0
str_res:        db "Resolution:", 0
str_pat:        db "IA32_PAT:", 0
str_t1:         db "1. rep movsb (ERMS):", 0
str_t2:         db "2. rep movsq (64b):", 0
str_t3:         db "3. SSE2 movdqu:", 0
str_t4:         db "4. SSE2 movntdq:", 0
str_exit:       db "Press any key to exit...", 0

%INCLUDE "gfx2d.asm"
