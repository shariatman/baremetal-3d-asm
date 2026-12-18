; =============================================================================
; s3l_math.asm — Математика Fixed-Point (1024 = 1.0) и Flat Shading (x86-64)
; =============================================================================

%define S3L_ONE         1024
%define S3L_SHIFT       10
%define S3L_FOV         512

; -----------------------------------------------------------------------------
; s3l_sin: Целочисленный синус (EDI = угол 0..1023 -> EAX = -1024..1024)
; -----------------------------------------------------------------------------
s3l_sin:
    and edi, 1023
    lea rcx, [rel s3l_sin_qtable]
    cmp edi, 512
    jl .upper_half

    sub edi, 512
    cmp edi, 256
    jle .q3
    mov eax, 512
    sub eax, edi
    mov edi, eax
.q3:
    movzx eax, word [rcx + rdi * 2]
    neg eax
    ret

.upper_half:
    cmp edi, 256
    jle .q1
    mov eax, 512
    sub eax, edi
    mov edi, eax
.q1:
    movzx eax, word [rcx + rdi * 2]
    ret

; -----------------------------------------------------------------------------
; s3l_cos: Целочисленный косинус (EDI = угол 0..1023 -> EAX = -1024..1024)
; -----------------------------------------------------------------------------
s3l_cos:
    add edi, 256
    jmp s3l_sin

; -----------------------------------------------------------------------------
; s3l_mat4_identity: Заполнение матрицы 4x4 единичной (RDI = ptr на 16 dword)
; -----------------------------------------------------------------------------
s3l_mat4_identity:
    xor eax, eax
    mov rcx, 16
    mov rsi, rdi
    cld
    rep stosd

    mov dword [rsi + 0 * 4], S3L_ONE
    mov dword [rsi + 5 * 4], S3L_ONE
    mov dword [rsi + 10 * 4], S3L_ONE
    mov dword [rsi + 15 * 4], S3L_ONE
    ret

; -----------------------------------------------------------------------------
; s3l_mat4_mul: Умножение матриц C = A * B (RDI = C, RSI = A, RDX = B)
; -----------------------------------------------------------------------------
s3l_mat4_mul:
    push rbx
    push r12
    push r13
    push r14
    push r15

    xor r8, r8
.row_loop:
    xor r9, r9
.col_loop:
    xor r10d, r10d
    xor r11, r11
.k_loop:
    mov rax, r8
    shl rax, 2
    add rax, r11
    movsxd r12, dword [rsi + rax * 4]

    mov rax, r11
    shl rax, 2
    add rax, r9
    movsxd r13, dword [rdx + rax * 4]

    imul r12, r13
    add r10, r12

    inc r11
    cmp r11, 4
    jl .k_loop

    sar r10, S3L_SHIFT

    mov rax, r8
    shl rax, 2
    add rax, r9
    mov [rdi + rax * 4], r10d

    inc r9
    cmp r9, 4
    jl .col_loop

    inc r8
    cmp r8, 4
    jl .row_loop

    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; -----------------------------------------------------------------------------
; s3l_mat4_rotate_y: Матрица поворота вокруг оси Y (RDI = mat4 ptr, ESI = угол)
; -----------------------------------------------------------------------------
s3l_mat4_rotate_y:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12d, esi

    call s3l_mat4_identity

    mov edi, r12d
    call s3l_sin
    mov r13d, eax

    mov edi, r12d
    call s3l_cos

    mov [rbx + 0 * 4], eax
    mov [rbx + 2 * 4], r13d
    neg r13d
    mov [rbx + 8 * 4], r13d
    mov [rbx + 10 * 4], eax

    pop r13
    pop r12
    pop rbx
    ret

; -----------------------------------------------------------------------------
; s3l_mat4_rotate_x: Матрица поворота вокруг оси X (RDI = mat4 ptr, ESI = угол)
; -----------------------------------------------------------------------------
s3l_mat4_rotate_x:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12d, esi

    call s3l_mat4_identity

    mov edi, r12d
    call s3l_sin
    mov r13d, eax

    mov edi, r12d
    call s3l_cos

    mov [rbx + 5 * 4], eax
    mov [rbx + 9 * 4], r13d
    neg r13d
    mov [rbx + 6 * 4], r13d
    mov [rbx + 10 * 4], eax

    pop r13
    pop r12
    pop rbx
    ret

; -----------------------------------------------------------------------------
; s3l_transform_vec3: Поворот 3D-точки матрицей без проекции (RDI=v_in, RSI=mat4, RDX=v_out)
; -----------------------------------------------------------------------------
s3l_transform_vec3:
    movsxd r8, dword [rdi + 0]
    movsxd r9, dword [rdi + 4]
    movsxd r10, dword [rdi + 8]

    ; X
    movsxd rax, dword [rsi + 0 * 4]
    imul rax, r8
    movsxd rcx, dword [rsi + 4 * 4]
    imul rcx, r9
    add rax, rcx
    movsxd rcx, dword [rsi + 8 * 4]
    imul rcx, r10
    add rax, rcx
    sar rax, S3L_SHIFT
    add eax, [rsi + 12 * 4]
    mov [rdx + 0], eax

    ; Y
    movsxd rax, dword [rsi + 1 * 4]
    imul rax, r8
    movsxd rcx, dword [rsi + 5 * 4]
    imul rcx, r9
    add rax, rcx
    movsxd rcx, dword [rsi + 9 * 4]
    imul rcx, r10
    add rax, rcx
    sar rax, S3L_SHIFT
    add eax, [rsi + 13 * 4]
    mov [rdx + 4], eax

    ; Z
    movsxd rax, dword [rsi + 2 * 4]
    imul rax, r8
    movsxd rcx, dword [rsi + 6 * 4]
    imul rcx, r9
    add rax, rcx
    movsxd rcx, dword [rsi + 10 * 4]
    imul rcx, r10
    add rax, rcx
    sar rax, S3L_SHIFT
    add eax, [rsi + 14 * 4]
    mov [rdx + 8], eax
    ret

; -----------------------------------------------------------------------------
; s3l_transform_project: Умножение точки на матрицу + проекция на экран
; -----------------------------------------------------------------------------
s3l_transform_project:
    push rbx
    push r12
    push r13
    push r14

    mov r14, rdx

    movsxd r8, dword [rdi + 0]
    movsxd r9, dword [rdi + 4]
    movsxd r10, dword [rdi + 8]

    ; X_cam
    movsxd rax, dword [rsi + 0 * 4]
    imul rax, r8
    movsxd rcx, dword [rsi + 4 * 4]
    imul rcx, r9
    add rax, rcx
    movsxd rcx, dword [rsi + 8 * 4]
    imul rcx, r10
    add rax, rcx
    sar rax, S3L_SHIFT
    movsxd rcx, dword [rsi + 12 * 4]
    add rax, rcx
    mov r11, rax

    ; Y_cam
    movsxd rax, dword [rsi + 1 * 4]
    imul rax, r8
    movsxd rcx, dword [rsi + 5 * 4]
    imul rcx, r9
    add rax, rcx
    movsxd rcx, dword [rsi + 9 * 4]
    imul rcx, r10
    add rax, rcx
    sar rax, S3L_SHIFT
    movsxd rcx, dword [rsi + 13 * 4]
    add rax, rcx
    mov r12, rax

    ; Z_cam
    movsxd rax, dword [rsi + 2 * 4]
    imul rax, r8
    movsxd rcx, dword [rsi + 6 * 4]
    imul rcx, r9
    add rax, rcx
    movsxd rcx, dword [rsi + 10 * 4]
    imul rcx, r10
    add rax, rcx
    sar rax, S3L_SHIFT
    movsxd rcx, dword [rsi + 14 * 4]
    add rax, rcx
    mov r13, rax

    cmp r13, 32
    jle .clipped

    ; scr_x = (X_cam * FOV) / Z_cam + scr_w / 2
    mov rax, r11
    imul rax, S3L_FOV
    cqo
    idiv r13
    mov rcx, [rel scr_w]
    shr rcx, 1
    add rax, rcx
    mov [r14 + 0], eax

    ; scr_y = scr_h / 2 - (Y_cam * FOV) / Z_cam
    mov rax, r12
    imul rax, S3L_FOV
    cqo
    idiv r13
    mov rcx, [rel scr_h]
    shr rcx, 1
    sub rcx, rax
    mov [r14 + 4], ecx

    ; z_depth
    mov [r14 + 8], r13d

    mov eax, 1
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

.clipped:
    xor eax, eax
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; -----------------------------------------------------------------------------
; s3l_isqrt: Быстрый целочисленный квадратный корень (RDI = uint64 -> EAX = uint32)
; -----------------------------------------------------------------------------
s3l_isqrt:
    xor eax, eax
    mov rdx, 0x4000000000000000
.find_bit:
    cmp rdx, rdi
    jbe .loop
    shr rdx, 2
    jnz .find_bit
    ret

.loop:
    mov rcx, rax
    add rcx, rdx
    cmp rdi, rcx
    jl .next_bit
    sub rdi, rcx
    shr rax, 1
    add rax, rdx
    jmp .shift_bit
.next_bit:
    shr rax, 1
.shift_bit:
    shr rdx, 2
    jnz .loop
    ret

; -----------------------------------------------------------------------------
; s3l_calc_face_light: Вычисляет яркость грани (56..256) по 3D-вершинам
; -----------------------------------------------------------------------------
s3l_calc_face_light:
    push rbx
    push r12
    push r13
    push r14
    push r15

    mov r15, rcx

    ; E1 = V1 - V0
    movsxd r8, dword [rsi + 0]
    sub r8d, [rdi + 0]
    movsxd r9, dword [rsi + 4]
    sub r9d, [rdi + 4]
    movsxd r10, dword [rsi + 8]
    sub r10d, [rdi + 8]

    ; E2 = V2 - V0
    movsxd r11, dword [rdx + 0]
    sub r11d, [rdi + 0]
    movsxd r12, dword [rdx + 4]
    sub r12d, [rdi + 4]
    movsxd r13, dword [rdx + 8]
    sub r13d, [rdi + 8]

    ; Внешняя нормаль N = E2 x E1 (полная 64-битная точность)
    mov rax, r12
    imul rax, r10
    mov rcx, r13
    imul rcx, r9
    sub rax, rcx
    mov rbx, rax

    mov rax, r13
    imul rax, r8
    mov rcx, r11
    imul rcx, r10
    sub rax, rcx
    mov r14, rax

    mov rax, r11
    imul rax, r9
    mov rcx, r12
    imul rcx, r8
    sub rax, rcx
    mov r8, rax

    ; len = isqrt(nx^2 + ny^2 + nz^2)
    mov rax, rbx
    imul rax, rax
    mov rdi, rax

    mov rax, r14
    imul rax, rax
    add rdi, rax

    mov rax, r8
    imul rax, r8
    add rdi, rax

    test rdi, rdi
    jz .ambient_only
    call s3l_isqrt
    test eax, eax
    jz .ambient_only
    mov r9d, eax

    ; dot = nx*lx + ny*ly + nz*lz
    movsxd rax, dword [r15 + 0]
    imul rax, rbx
    movsxd rcx, dword [r15 + 4]
    imul rcx, r14
    add rax, rcx
    movsxd rcx, dword [r15 + 8]
    imul rcx, r8
    add rax, rcx

    neg rax
    imul rax, 200
    cqo
    idiv r9
    sar rax, S3L_SHIFT

    cmp rax, 0
    jg .add_ambient
.ambient_only:
    xor eax, eax
.add_ambient:
    add eax, 56
    cmp eax, 256
    jle .done
    mov eax, 256
.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; -----------------------------------------------------------------------------
; s3l_shade_color: Умножение цвета BGRA на яркость (EDI = color, ESI = light 0..256)
; -----------------------------------------------------------------------------
s3l_shade_color:
    mov eax, edi
    and eax, 0xFF
    imul eax, esi
    shr eax, 8
    mov ecx, eax

    mov eax, edi
    shr eax, 8
    and eax, 0xFF
    imul eax, esi
    shr eax, 8
shl eax, 8
or ecx, eax
mov eax, edi
shr eax, 16
and eax, 0xFF
imul eax, esi
shr eax, 8
shl eax, 16
or ecx, eax
mov eax, ecx
ret
align 16
s3l_sin_qtable:
    dw    0,    6,   13,   19,   25,   31,   38,   44,   50,   57,   63,   69,   75,   82,   88,   94
    dw  100,  107,  113,  119,  125,  132,  138,  144,  150,  156,  163,  169,  175,  181,  187,  194
    dw  200,  206,  212,  218,  224,  230,  237,  243,  249,  255,  261,  267,  273,  279,  285,  291
    dw  297,  303,  309,  315,  321,  327,  333,  339,  345,  351,  357,  363,  369,  374,  380,  386
    dw  392,  398,  403,  409,  415,  421,  426,  432,  438,  443,  449,  455,  460,  466,  472,  477
    dw  483,  488,  494,  499,  505,  510,  516,  521,  526,  532,  537,  543,  548,  553,  558,  564
    dw  569,  574,  579,  584,  590,  595,  600,  605,  610,  615,  620,  625,  630,  635,  640,  645
    dw  650,  654,  659,  664,  669,  674,  678,  683,  688,  692,  697,  702,  706,  711,  715,  720
    dw  724,  729,  733,  737,  742,  746,  750,  755,  759,  763,  767,  771,  775,  779,  784,  788
    dw  792,  796,  799,  803,  807,  811,  815,  819,  822,  826,  830,  834,  837,  841,  844,  848
    dw  851,  855,  858,  862,  865,  868,  872,  875,  878,  882,  885,  888,  891,  894,  897,  900
    dw  903,  906,  909,  912,  915,  917,  920,  923,  926,  928,  931,  934,  936,  939,  941,  944
    dw  946,  948,  951,  953,  955,  958,  960,  962,  964,  966,  968,  970,  972,  974,  976,  978
    dw  980,  982,  983,  985,  987,  989,  990,  992,  993,  995,  996,  998,  999, 1000, 1002, 1003
    dw 1004, 1006, 1007, 1008, 1009, 1010, 1011, 1012, 1013, 1014, 1015, 1016, 1016, 1017, 1018, 1018
    dw 1019, 1020, 1020, 1021, 1021, 1022, 1022, 1022, 1023, 1023, 1023, 1024, 1024, 1024, 1024, 1024
    dw 1024

; -----------------------------------------------------------------------------
; s3l_calc_normal_light:
    movsxd r8, dword [rdi + 0]
    movsxd r9, dword [rdi + 4]
    movsxd r10, dword [rdi + 8]

    movsxd rax, dword [rsi + 0 * 4]
    imul rax, r8
    movsxd rcx, dword [rsi + 4 * 4]
    imul rcx, r9
    add rax, rcx
    movsxd rcx, dword [rsi + 8 * 4]
    imul rcx, r10
    add rax, rcx
    sar rax, S3L_SHIFT
    mov r11, rax

    movsxd rax, dword [rsi + 1 * 4]
    imul rax, r8
    movsxd rcx, dword [rsi + 5 * 4]
    imul rcx, r9
    add rax, rcx
    movsxd rcx, dword [rsi + 9 * 4]
    imul rcx, r10
    add rax, rcx
    sar rax, S3L_SHIFT
    mov r12, rax

    movsxd rax, dword [rsi + 2 * 4]
    imul rax, r8
    movsxd rcx, dword [rsi + 6 * 4]
    imul rcx, r9
    add rax, rcx
    movsxd rcx, dword [rsi + 10 * 4]
    imul rcx, r10
    add rax, rcx
    sar rax, S3L_SHIFT
    mov r13, rax

    movsxd rax, dword [rdx + 0]
    imul rax, r11
    movsxd rcx, dword [rdx + 4]
    imul rcx, r12
    add rax, rcx
    movsxd rcx, dword [rdx + 8]
    imul rcx, r13
    add rax, rcx
    sar rax, S3L_SHIFT

    add rax, 1024
    shr rax, 1
    cmp rax, 0
    jge .ok_min
    xor eax, eax
.ok_min:
    imul rax, 176
    sar rax, S3L_SHIFT
    add eax, 80
    cmp eax, 256
    jle .done
    mov eax, 256
.done:
    ret

s3l_calc_normal_light:
    movsxd r8, dword [rdi + 0]
    movsxd r9, dword [rdi + 4]
    movsxd r10, dword [rdi + 8]

    movsxd rax, dword [rsi + 0 * 4]
    imul rax, r8
    movsxd rcx, dword [rsi + 4 * 4]
    imul rcx, r9
    add rax, rcx
    movsxd rcx, dword [rsi + 8 * 4]
    imul rcx, r10
    add rax, rcx
    sar rax, S3L_SHIFT
    mov r11, rax

    movsxd rax, dword [rsi + 1 * 4]
    imul rax, r8
    movsxd rcx, dword [rsi + 5 * 4]
    imul rcx, r9
    add rax, rcx
    movsxd rcx, dword [rsi + 9 * 4]
    imul rcx, r10
    add rax, rcx
    sar rax, S3L_SHIFT
    mov r12, rax

    movsxd rax, dword [rsi + 2 * 4]
    imul rax, r8
    movsxd rcx, dword [rsi + 6 * 4]
    imul rcx, r9
    add rax, rcx
    movsxd rcx, dword [rsi + 10 * 4]
    imul rcx, r10
    add rax, rcx
    sar rax, S3L_SHIFT
    mov r13, rax

    movsxd rax, dword [rdx + 0]
    imul rax, r11
    movsxd rcx, dword [rdx + 4]
    imul rcx, r12
    add rax, rcx
    movsxd rcx, dword [rdx + 8]
    imul rcx, r13
    add rax, rcx
    sar rax, S3L_SHIFT

    add rax, 1024
    shr rax, 1
    cmp rax, 0
    jge .ok_min
    xor eax, eax
.ok_min:
    imul rax, 176
    sar rax, S3L_SHIFT
    add eax, 80
    cmp eax, 256
    jle .done
    mov eax, 256
.done:
    ret
