; =============================================================================
; s3l_math.asm — Математика Fixed-Point (1024 = 1.0) и SSE2 SIMD (x86-64)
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
; s3l_mat4_identity: Заполнение матрицы 4x4 единичной через SSE2 (RDI = mat4 ptr)
; -----------------------------------------------------------------------------
s3l_mat4_identity:
    pxor xmm0, xmm0
    movdqu [rdi + 0],  xmm0
    movdqu [rdi + 16], xmm0
    movdqu [rdi + 32], xmm0
    movdqu [rdi + 48], xmm0

    mov dword [rdi + 0 * 4],  S3L_ONE
    mov dword [rdi + 5 * 4],  S3L_ONE
    mov dword [rdi + 10 * 4], S3L_ONE
    mov dword [rdi + 15 * 4], S3L_ONE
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
; s3l_transform_vec3: SSE2-поворот 3D-точки матрицей без проекции
; Вход: RDI = v_in (3 dword), RSI = mat4 (16 dword), RDX = v_out (3 dword)
; -----------------------------------------------------------------------------
s3l_transform_vec3:
    movq xmm0, [rdi]                ; [x, y]
    movd xmm1, [rdi + 8]            ; [z, 0]
    punpcklqdq xmm0, xmm1           ; [x, y, z, 0] (4 dword)
    packssdw xmm0, xmm0             ; [x, y, z, 0, x, y, z, 0] (8 word)

    movdqu xmm1, [rsi + 0]          ; row0: [m00, m01, m02, m03]
    movdqu xmm2, [rsi + 16]         ; row1: [m10, m11, m12, m13]
    movdqu xmm3, [rsi + 32]         ; row2: [m20, m21, m22, m23]

    movdqa xmm4, xmm1
    punpckldq xmm4, xmm2            ; [m00, m10, m01, m11]
    movdqa xmm5, xmm3
    pxor xmm6, xmm6
    punpckldq xmm5, xmm6            ; [m20, 0,   m21, 0]

    movdqa xmm1, xmm4
    punpcklqdq xmm1, xmm5           ; XMM1 = [m00, m10, m20, 0] (col_x)
    movdqa xmm2, xmm4
    punpckhqdq xmm2, xmm5           ; XMM2 = [m01, m11, m21, 0] (col_y)

    punpckhdq xmm3, xmm6            ; [m22, 0, m23, 0]
    movdqu xmm4, [rsi + 0]
    movdqu xmm5, [rsi + 16]
    punpckhdq xmm4, xmm5            ; [m02, m12, m03, m13]
    punpcklqdq xmm4, xmm3           ; XMM4 = [m02, m12, m22, 0] (col_z)

    packssdw xmm1, xmm1             ; col_x в 16-bit
    packssdw xmm2, xmm2             ; col_y в 16-bit
    packssdw xmm4, xmm4             ; col_z в 16-bit

    movdqa xmm3, xmm0
    pmaddwd xmm3, xmm1              ; [x*m00 + y*m10, z*m20 + 0, ...]
    pshufd xmm5, xmm3, 0x55
    paddd xmm3, xmm5                ; X_rot

    movdqa xmm1, xmm0
    pmaddwd xmm1, xmm2              ; [x*m01 + y*m11, z*m21 + 0, ...]
    pshufd xmm5, xmm1, 0x55
    paddd xmm1, xmm5                ; Y_rot

    pmaddwd xmm0, xmm4              ; [x*m02 + y*m12, z*m22 + 0, ...]
    pshufd xmm5, xmm0, 0x55
    paddd xmm0, xmm5                ; Z_rot

    punpckldq xmm3, xmm1            ; [X_rot, Y_rot, ...]
    punpcklqdq xmm3, xmm0           ; [X_rot, Y_rot, Z_rot, ...]
    psrad xmm3, S3L_SHIFT           ; Сдвиг фиксированной точки >> 10

    movdqu xmm6, [rsi + 48]         ; Вектор переноса [tx, ty, tz, tw]
    paddd xmm3, xmm6                ; Прибавляем перенос!

    movq [rdx], xmm3                ; Сохраняем X, Y
    pshufd xmm3, xmm3, 0xAA
    movd [rdx + 8], xmm3            ; Сохраняем Z
    ret

; -----------------------------------------------------------------------------
; s3l_transform_project: SSE2-трансформация и проекция одной точки (System V ABI)
; Input:  RDI = input vertex (3 x dword), RSI = mat4 (16 x dword), RDX = output (3 x dword)
; Output: EAX = 1 (passed near-plane test), EAX = 0 (clipped, output zeroed)
; -----------------------------------------------------------------------------
s3l_transform_project:
    push rbx
    sub rsp, 16                     ; 8 (ret) + 8 (rbx) + 16 = 32 -> 16-byte aligned!

    mov rbx, rdx
    mov rdx, rsp
    call s3l_transform_vec3

    movsxd r8,  dword [rsp + 0]     ; X_cam
    movsxd r9,  dword [rsp + 4]     ; Y_cam
    movsxd r10, dword [rsp + 8]     ; Z_cam
    add rsp, 16

    cmp r10, 32
    jle .clipped

    ; X projection
    mov rax, r8
    imul rax, S3L_FOV
    cqo
    idiv r10
    mov rcx, [rel scr_w]
    shr rcx, 1
    add rax, rcx
    mov [rbx + 0], eax

    ; Y projection
    mov rax, r9
    imul rax, S3L_FOV
    cqo
    idiv r10
    mov rcx, [rel scr_h]
    shr rcx, 1
    sub rcx, rax
    mov [rbx + 4], ecx

    ; Z depth
    mov [rbx + 8], r10d

    mov eax, 1
    pop rbx
    ret

.clipped:
    mov qword [rbx], 0
    mov dword [rbx + 8], 0
    xor eax, eax
    pop rbx
    ret

; -----------------------------------------------------------------------------
; s3l_transform_project_batch: Сверхбыстрая SSE2-проекция массива вершин меша
; Вход: RDI = verts_in (N*12b), RSI = mat4, RDX = proj_out (N*12b), RCX = count
; -----------------------------------------------------------------------------
s3l_transform_project_batch:
    test rcx, rcx
    jz .done

    push rbx
    push r12
    push r13
    push r14
    push r15

    mov r12, rdi
    mov r13, rdx
    mov r14, rcx

    mov r15, [rel scr_w]
    shr r15, 1
    mov rbx, [rel scr_h]
    shr rbx, 1

    movdqu xmm1, [rsi + 0]
    movdqu xmm2, [rsi + 16]
    movdqu xmm3, [rsi + 32]
    pxor xmm0, xmm0

    movdqa xmm4, xmm1
    punpckldq xmm4, xmm2
    movdqa xmm5, xmm3
    punpckldq xmm5, xmm0

    movdqa xmm6, xmm4
    punpcklqdq xmm6, xmm5
    movdqa xmm7, xmm4
    punpckhqdq xmm7, xmm5

    packssdw xmm6, xmm6
    packssdw xmm7, xmm7

    punpckhdq xmm3, xmm0
    movdqu xmm4, [rsi + 0]
    movdqu xmm5, [rsi + 16]
    punpckhdq xmm4, xmm5
    punpcklqdq xmm4, xmm3
    packssdw xmm4, xmm4

    movdqu xmm5, [rsi + 48]

.batch_loop:
    movq xmm0, [r12]
    movd xmm1, [r12 + 8]
    punpcklqdq xmm0, xmm1
    packssdw xmm0, xmm0

    movdqa xmm1, xmm0
    pmaddwd xmm1, xmm6
    pshufd xmm2, xmm1, 0x55
    paddd xmm1, xmm2

    movdqa xmm2, xmm0
    pmaddwd xmm2, xmm7
    pshufd xmm3, xmm2, 0x55
    paddd xmm2, xmm3

    pmaddwd xmm0, xmm4
    pshufd xmm3, xmm0, 0x55
    paddd xmm0, xmm3

    punpckldq xmm1, xmm2
    punpcklqdq xmm1, xmm0
    psrad xmm1, S3L_SHIFT
    paddd xmm1, xmm5

    movd r8d, xmm1
    movsxd r8, r8d
    pshufd xmm2, xmm1, 0x55
    movd r9d, xmm2
    movsxd r9, r9d
    pshufd xmm3, xmm1, 0xAA
    movd r10d, xmm3
    movsxd r10, r10d

    cmp r10, 32
    jle .clipped_vert

    mov rax, r8
    imul rax, S3L_FOV
    cqo
    idiv r10
    add rax, r15
    mov [r13 + 0], eax

    mov rax, r9
    imul rax, S3L_FOV
    cqo
    idiv r10
    mov rcx, rbx
    sub rcx, rax
    mov [r13 + 4], ecx

    mov [r13 + 8], r10d
    jmp .next_vert

.clipped_vert:
    mov qword [r13], 0
    mov dword [r13 + 8], 0

.next_vert:
    add r12, 12
    add r13, 12
    dec r14
    jnz .batch_loop

    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
.done:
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

    ; E1 = V1 - V0 (полная 64-битная знаковая разность без затирания старших бит)
    movsxd r8, dword [rsi + 0]
    movsxd rax, dword [rdi + 0]
    sub r8, rax

    movsxd r9, dword [rsi + 4]
    movsxd rax, dword [rdi + 4]
    sub r9, rax

    movsxd r10, dword [rsi + 8]
    movsxd rax, dword [rdi + 8]
    sub r10, rax

    ; E2 = V2 - V0
    movsxd r11, dword [rdx + 0]
    movsxd rax, dword [rdi + 0]
    sub r11, rax

    movsxd r12, dword [rdx + 4]
    movsxd rax, dword [rdi + 4]
    sub r12, rax

    movsxd r13, dword [rdx + 8]
    movsxd rax, dword [rdi + 8]
    sub r13, rax

    ; Внешняя нормаль N = E2 x E1 (масштабируем >> 8 для защиты от переполнения квадратов)
    mov rax, r12
    imul rax, r10
    mov rcx, r13
    imul rcx, r9
    sub rax, rcx
    sar rax, 8
    mov rbx, rax

    mov rax, r13
    imul rax, r8
    mov rcx, r11
    imul rcx, r10
    sub rax, rcx
    sar rax, 8
    mov r14, rax

    mov rax, r11
    imul rax, r9
    mov rcx, r12
    imul rcx, r8
    sub rax, rcx
    sar rax, 8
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
