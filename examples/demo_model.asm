[BITS 64]
DEFAULT ABS

%INCLUDE "libBareMetal.asm"

jmp start
%include "model.inc"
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
    mov eax, 0x0010121A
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

    ; Сдвиг модели от камеры по оси Z (4.2 единицы = 4300)
    mov dword [rel mat_mvp + 14 * 4], 4300

    ; 3. Проекция всех вершин модели (MODEL_VERT_COUNT)
    xor rbx, rbx
.project_loop:
    mov rax, rbx
    imul rax, 12

    lea rdi, [rel model_verts]
    add rdi, rax
    lea rsi, [rel mat_mvp]
    lea rdx, [rel proj_verts]
    add rdx, rax
    call s3l_transform_project

    inc rbx
    cmp rbx, MODEL_VERT_COUNT
    jl .project_loop

    ; 4. Отрисовка всех треугольников модели (MODEL_FACE_COUNT)
    xor rbx, rbx
.draw_tris_loop:
    mov rax, rbx
    imul rax, 12

    ; Расчёт освещения по предвычисленной нормали треугольника
    lea rdi, [rel model_normals]
    add rdi, rax
    lea rsi, [rel mat_mvp]
    lea rdx, [rel light_dir]
    call s3l_calc_normal_light  ; EAX = яркость 56..256

    ; Применяем яркость к цвету модели (например, золотисто-оранжевый или бирюзовый)
    mov edi, [rel model_color]
    mov esi, eax
    call s3l_shade_color
    mov ecx, eax                ; ECX = затенённый цвет

    ; Берём 3 индекса вершин треугольника
    mov rax, rbx
    imul rax, 12
    lea r8, [rel model_indices]
    add r8, rax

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

    call s3l_draw_triangle

    inc rbx
    cmp rbx, MODEL_FACE_COUNT
    jl .draw_tris_loop

    ; 5. Подсчёт и вывод FPS и количества полигонов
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

    mov rdi, 16
    mov rsi, 30
    lea rdx, [rel str_tris]
    mov ecx, 0x00AAAAAA
    call draw_string

    mov rdi, 68
    mov rsi, 30
    mov rdx, MODEL_FACE_COUNT
    mov ecx, 0x00FFCC00
    call draw_uint

    ; 6. Вывод кадра и обновление углов
    call gfx_flip

    mov eax, [rel angle_x]
    add eax, 3
    and eax, 1023
    mov [rel angle_x], eax

    mov eax, [rel angle_y]
    add eax, 4
    and eax, 1023
    mov [rel angle_y], eax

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
light_dir:      dd 350, 500, -820
model_color:    dd 0x002EC4B6   ; Бирюзовый (можно поменять на 0x00FF9F1C — золотой)

mat_rx:         times 16 dd 0
mat_ry:         times 16 dd 0
mat_mvp:        times 16 dd 0
angle_x:        dd 120
angle_y:        dd 0

tsc_per_sec:    dq 0
last_fps_tsc:   dq 0
frame_count:    dq 0
current_fps:    dq 0
str_fps:        db "FPS:", 0
str_tris:       db "TRIS:", 0

; Подключаем сгенерированную модель и модули движка

%include "s3l_math.asm"
%include "s3l_raster.asm"
%include "gfx2d.asm"
