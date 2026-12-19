; =============================================================================
; s3l_raster.asm — Монолитный растеризатор без дыр с инкрементальным Z (x86-64)
; =============================================================================

s3l_init:
    mov rax, [rel lfb_addr]
    add rax, [rel screen_bytes]
    add rax, 15
    and rax, ~15
    mov [rel zbuffer_addr], rax

    mov rax, [rel screen_bytes]
    shr rax, 1
    mov [rel zbuffer_bytes], rax
    ret

s3l_zbuffer_clear:
    pcmpeqd xmm0, xmm0
    mov rdi, [rel zbuffer_addr]
    mov rcx, [rel zbuffer_bytes]
    mov rdx, rcx
    shr rcx, 6
    jz .tail
.clear_loop:
    movdqa [rdi], xmm0
    movdqa [rdi + 16], xmm0
    movdqa [rdi + 32], xmm0
    movdqa [rdi + 48], xmm0
    add rdi, 64
    dec rcx
    jnz .clear_loop
.tail:
    and rdx, 63
    shr rdx, 1
    jz .done
    mov rcx, rdx
    mov ax, 0xFFFF
    cld
    rep stosw
.done:
    ret

s3l_draw_triangle:
    cmp dword [rdi + 8], 32
    jle .reject
    cmp dword [rsi + 8], 32
    jle .reject
    cmp dword [rdx + 8], 32
    jle .reject

    push rbx
    push rbp
    push r12
    push r13
    push r14
    push r15

    mov [rel tri_color], ecx

    movsxd r8, dword [rdi + 0]
    movsxd r9, dword [rdi + 4]
    movsxd rax, dword [rdi + 8]
    mov [rel z0], rax

    movsxd r10, dword [rsi + 0]
    movsxd r11, dword [rsi + 4]
    movsxd rax, dword [rsi + 8]
    mov [rel z1], rax

    movsxd r12, dword [rdx + 0]
    movsxd r13, dword [rdx + 4]
    movsxd rax, dword [rdx + 8]
    mov [rel z2], rax

    ; 1. Backface Culling (area <= 0 отсекаем)
    mov rax, r10
    sub rax, r8
    mov rcx, r13
    sub rcx, r9
    imul rax, rcx

    mov rbx, r11
    sub rbx, r9
    mov rdx, r12
    sub rdx, r8
    imul rbx, rdx

    sub rax, rbx
    jle .done
    mov [rel tri_area], rax

    ; 2. Bounding Box
    mov rax, r8
    cmp r10, rax
    cmovl rax, r10
    cmp r12, rax
    cmovl rax, r12
    cmp rax, 0
    jge .minx_ok
    xor rax, rax
.minx_ok:
    mov [rel bb_min_x], rax

    mov rax, r8
    cmp r10, rax
    cmovg rax, r10
    cmp r12, rax
    cmovg rax, r12
    mov rcx, [rel scr_w]
    dec rcx
    cmp rax, rcx
    cmovg rax, rcx
    mov [rel bb_max_x], rax

    mov rax, r9
    cmp r11, rax
    cmovl rax, r11
    cmp r13, rax
    cmovl rax, r13
    cmp rax, 0
    jge .miny_ok
    xor rax, rax
.miny_ok:
    mov [rel bb_min_y], rax

    mov rax, r9
    cmp r11, rax
    cmovg rax, r11
    cmp r13, rax
    cmovg rax, r13
    mov rcx, [rel scr_h]
    dec rcx
    cmp rax, rcx
    cmovg rax, rcx
    mov [rel bb_max_y], rax

    mov rax, [rel bb_min_x]
    cmp rax, [rel bb_max_x]
    jg .done
    mov rax, [rel bb_min_y]
    cmp rax, [rel bb_max_y]
    jg .done

    ; 3. Приращения рёбер
    mov rax, r11
    sub rax, r13
    mov [rel e0_dx], rax
    mov rax, r12
    sub rax, r10
    mov [rel e0_dy], rax

    mov rax, r13
    sub rax, r9
    mov [rel e1_dx], rax
    mov rax, r8
    sub rax, r12
    mov [rel e1_dy], rax

    mov rax, r9
    sub rax, r11
    mov [rel e2_dx], rax
    mov rax, r10
    sub rax, r8
    mov [rel e2_dy], rax

    mov r14, [rel bb_min_x]
    mov r15, [rel bb_min_y]

    mov rax, r14
    sub rax, r10
    imul rax, [rel e0_dx]
    mov rcx, r15
    sub rcx, r11
    imul rcx, [rel e0_dy]
    add rax, rcx
    mov [rel w0_row], rax

    mov rax, r14
    sub rax, r12
    imul rax, [rel e1_dx]
    mov rcx, r15
    sub rcx, r13
    imul rcx, [rel e1_dy]
    add rax, rcx
    mov [rel w1_row], rax

    mov rax, r14
    sub rax, r8
    imul rax, [rel e2_dx]
    mov rcx, r15
    sub rcx, r9
    imul rcx, [rel e2_dy]
    add rax, rcx
    mov [rel w2_row], rax

    ; 4. Предвычисление инкрементальной глубины в формате 48.16 (всего 3 деления на треугольник!)
    mov rbp, [rel tri_area]

    ; z_row = ((w0_row*z0 + w1_row*z1 + w2_row*z2) << 16) / tri_area
    mov rax, [rel w0_row]
    imul rax, [rel z0]
    mov rcx, [rel w1_row]
    imul rcx, [rel z1]
    add rax, rcx
    mov rcx, [rel w2_row]
    imul rcx, [rel z2]
    add rax, rcx
    cqo
    shld rdx, rax, 16
    shl rax, 16
    idiv rbp
    mov [rel z_row], rax

    ; dz_dx = ((e0_dx*z0 + e1_dx*z1 + e2_dx*z2) << 16) / tri_area
    mov rax, [rel e0_dx]
    imul rax, [rel z0]
    mov rcx, [rel e1_dx]
    imul rcx, [rel z1]
    add rax, rcx
    mov rcx, [rel e2_dx]
    imul rcx, [rel z2]
    add rax, rcx
    cqo
    shld rdx, rax, 16
    shl rax, 16
    idiv rbp
    mov [rel dz_dx], rax

    ; dz_dy = ((e0_dy*z0 + e1_dy*z1 + e2_dy*z2) << 16) / tri_area
    mov rax, [rel e0_dy]
    imul rax, [rel z0]
    mov rcx, [rel e1_dy]
    imul rcx, [rel z1]
    add rax, rcx
    mov rcx, [rel e2_dy]
    imul rcx, [rel z2]
    add rax, rcx
    cqo
    shld rdx, rax, 16
    shl rax, 16
    idiv rbp
    mov [rel dz_dy], rax

    ; 5. Начальные указатели на буферы кадра и Z
    mov rax, r15
    imul rax, [rel scr_stride]
    lea rdi, [rax + r14 * 4]
    add rdi, [rel lfb_addr]
    mov [rel row_fb_ptr], rdi

    mov rax, r15
    imul rax, [rel scr_w]
    add rax, r14
    shl rax, 1
    add rax, [rel zbuffer_addr]
    mov [rel row_zb_ptr], rax

.y_loop:
    mov r8,  [rel w0_row]
    mov r9,  [rel w1_row]
    mov r10, [rel w2_row]
    mov r11, [rel z_row]            ; Текущая глубина Z (формат 48.16)
    mov r12, [rel dz_dx]            ; Шаг глубины по X
    mov r13d, [rel tri_color]       ; Цвет треугольника в регистре

    mov rdi, [rel row_fb_ptr]
    mov rsi, [rel row_zb_ptr]
    mov r14, [rel bb_min_x]

.x_loop:
    cmp r8, 0
    jl .next_px
    cmp r9, 0
    jl .next_px
    cmp r10, 0
    jl .next_px

    mov rax, r11
    sar rax, 16                     ; Целая глубина Z за 1 такт (без imul и idiv!)
    cmp rax, 0xFFFF
    jae .next_px
    cmp ax, [rsi]
    jae .next_px

    mov [rsi], ax
    mov [rdi], r13d

.next_px:
    add r8,  [rel e0_dx]
    add r9,  [rel e1_dx]
    add r10, [rel e2_dx]
    add r11, r12                    ; z_curr += dz_dx за 1 такт!
    add rdi, 4
    add rsi, 2
    inc r14
    cmp r14, [rel bb_max_x]
    jle .x_loop

    mov rax, [rel e0_dy]
    add [rel w0_row], rax
    mov rax, [rel e1_dy]
    add [rel w1_row], rax
    mov rax, [rel e2_dy]
    add [rel w2_row], rax
    mov rax, [rel dz_dy]
    add [rel z_row], rax

    mov rax, [rel scr_stride]
    add [rel row_fb_ptr], rax
    mov rax, [rel scr_w]
    shl rax, 1
    add [rel row_zb_ptr], rax

    inc r15
    cmp r15, [rel bb_max_y]
    jle .y_loop

.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbp
    pop rbx
    ret

.reject:
    ret

zbuffer_addr:   dq 0
zbuffer_bytes:  dq 0
tri_color:      dd 0
tri_area:       dq 0

z0: dq 0
z1: dq 0
z2: dq 0

bb_min_x: dq 0
bb_max_x: dq 0
bb_min_y: dq 0
bb_max_y: dq 0

e0_dx: dq 0
e0_dy: dq 0
e1_dx: dq 0
e1_dy: dq 0
e2_dx: dq 0
e2_dy: dq 0

w0_row: dq 0
w1_row: dq 0
w2_row: dq 0

z_row:  dq 0
dz_dx:  dq 0
dz_dy:  dq 0

row_fb_ptr: dq 0
row_zb_ptr: dq 0
