[BITS 64]
DEFAULT ABS

%INCLUDE "libBareMetal.asm"

start:
    call gfx_init
    call s3l_init
    call calibrate_tsc

    xor rax, rax
    mov [rel frame_count], rax
    mov [rel current_fps], rax

    rdtsc
    shl rdx, 32
    or rax, rdx
    mov [rel last_fps_tsc], rax

main_loop:
    call [b_input]
    cmp al, 0x1B
    je .exit_app

    ; 1. Очистка экрана и Z-буфера
    mov eax, 0x0012141D
    call gfx_clear
    call s3l_zbuffer_clear

    ; 2. Матрица поворота
    lea rdi, [rel mat_rx]
    mov esi, [rel angle_x]
    call s3l_mat4_rotate_x

    lea rdi, [rel mat_ry]
    mov esi, [rel angle_y]
    call s3l_mat4_rotate_y

    lea rdi, [rel mat_mvp]
    lea rsi, [rel mat_rx]
    lea rdx, [rel mat_ry]
    call s3l_mat4_mul

    mov dword [rel mat_mvp + 14 * 4], 4096

    ; 3. Проекция всех 8 вершин на экран
    xor rbx, rbx
.project_loop:
    mov rax, rbx
    imul rax, 12
    lea rdi, [rel cube_verts]
    add rdi, rax
    lea rsi, [rel mat_mvp]
    lea rdx, [rel proj_verts]
    add rdx, rax
    call s3l_transform_project

    inc rbx
    cmp rbx, 8
    jl .project_loop

    ; 4. Отрисовка 6 квадратных граней (по 2 треугольника с единым освещением!)
    xor rbx, rbx                ; face_idx = 0..5
.draw_faces_loop:
    ; Считаем яркость 1 раз для всей грани по её нормали
    mov rax, rbx
    imul rax, 12
    lea rdi, [rel cube_normals]
    add rdi, rax
    lea rsi, [rel mat_mvp]
    lea rdx, [rel light_dir]
    call s3l_calc_normal_light  ; EAX = яркость 56..256

    ; Затеняем цвет грани
    lea r9, [rel face_colors]
    mov edi, [r9 + rbx * 4]
    mov esi, eax
    call s3l_shade_color
    mov r15d, eax               ; R15D = единый цвет для обоих треугольников грани!

    ; Указатель на 6 индексов текущей грани (2 треугольника * 3 индекса * 4 байта = 24 байта)
    mov rax, rbx
    imul rax, 24
    lea r8, [rel cube_indices]
    add r8, rax
    push r8

    ; --- Первый треугольник грани ---
    mov eax, [r8 + 0]
    imul eax, 12
    lea rdi, [rel proj_verts]
    add rdi, rax

    mov eax, [r8 + 4]
    imul eax, 12
    lea rsi, [rel proj_verts]
    add rsi, rax

    mov eax, [r8 + 8]
    imul eax, 12
    lea rdx, [rel proj_verts]
    add rdx, rax

    mov ecx, r15d
    call s3l_draw_triangle

    ; --- Второй треугольник грани (того же самого цвета R15D!) ---
    pop r8
    mov eax, [r8 + 12]
    imul eax, 12
    lea rdi, [rel proj_verts]
    add rdi, rax

    mov eax, [r8 + 16]
    imul eax, 12
    lea rsi, [rel proj_verts]
    add rsi, rax

    mov eax, [r8 + 20]
    imul eax, 12
    lea rdx, [rel proj_verts]
    add rdx, rax

    mov ecx, r15d
    call s3l_draw_triangle

    inc rbx
    cmp rbx, 6
    jl .draw_faces_loop

    ; 5. Подсчёт и вывод FPS
    inc qword [rel frame_count]
    rdtsc
    shl rdx, 32
    or rax, rdx
    mov rcx, rax
    sub rcx, [rel last_fps_tsc]
    cmp rcx, [rel tsc_per_sec]
    jl .draw_hud

    mov [rel last_fps_tsc], rax
    mov rax, [rel frame_count]
    mov [rel current_fps], rax
    mov qword [rel frame_count], 0

.draw_hud:
    mov rdi, 16
    mov rsi, 16
    lea rdx, [rel str_fps]
    mov ecx, 0x00FFFFFF
    call draw_string

    mov rdi, 60
    mov rsi, 16
    mov rdx, [rel current_fps]
    mov ecx, 0x0000FF88
    call draw_uint

    ; 6. Вывод кадра и обновление углов
    call gfx_flip

    mov eax, [rel angle_x]
    add eax, 3
    and eax, 1023
    mov [rel angle_x], eax

    mov eax, [rel angle_y]
    add eax, 5
    and eax, 1023
    mov [rel angle_y], eax

    ; 7. Ограничение ~60 FPS (задержка ~16.6 мс на кадр для плавности в QEMU)
    mov rcx, DELAY
    mov rax, 16666
    call [b_system]

    jmp main_loop

.exit_app:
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
light_dir:      dd 500, 600, -624

cube_verts:
    dd -1024, -1024, -1024
    dd  1024, -1024, -1024
    dd  1024,  1024, -1024
    dd -1024,  1024, -1024
    dd -1024, -1024,  1024
    dd  1024, -1024,  1024
    dd  1024,  1024,  1024
    dd -1024,  1024,  1024

; Точные нормали для каждой из 6 граней куба
cube_normals:
    dd     0,     0, -1024      ; Передняя
    dd     0,     0,  1024      ; Задняя
    dd -1024,     0,     0      ; Левая
    dd  1024,     0,     0      ; Правая
    dd     0,  1024,     0      ; Верхняя
    dd     0, -1024,     0      ; Нижняя

cube_indices:
    dd 0, 2, 1,  0, 3, 2        ; Передняя
    dd 5, 7, 4,  5, 6, 7        ; Задняя
    dd 4, 3, 0,  4, 7, 3        ; Левая
    dd 1, 6, 5,  1, 2, 6        ; Правая
    dd 3, 6, 2,  3, 7, 6        ; Верхняя
    dd 4, 1, 5,  4, 0, 1        ; Нижняя

face_colors:
    dd 0x00FF4D6D               ; Кораллово-красный
    dd 0x002EC4B6               ; Бирюзовый
    dd 0x00FFBE0B               ; Золотисто-жёлтый
    dd 0x003A86FF               ; Небесно-синий
    dd 0x008AC926               ; Лаймово-зелёный
    dd 0x009B5DE5               ; Фиолетовый

proj_verts:     times 8 * 3 dd 0
mat_rx:         times 16 dd 0
mat_ry:         times 16 dd 0
mat_mvp:        times 16 dd 0
angle_x:        dd 0
angle_y:        dd 0

tsc_per_sec:    dq 0
last_fps_tsc:   dq 0
frame_count:    dq 0
current_fps:    dq 0
str_fps:        db "FPS:", 0

%include "s3l_math.asm"
%include "s3l_raster.asm"
%include "gfx2d.asm"
