# BareMetal-3D-ASM

Лёгкий программный 2D/3D графический движок на чистом ассемблере **x86-64 (NASM)** для операционной системы **[BareMetal OS](https://github.com)**.

## Особенности
* **Ноль внешних зависимостей и FPU:** вся 3D-математика построена на целочисленной арифметике с фиксированной точкой (`1024 = 1.0`) и таблицах синусов/косинусов.
* **Быстрый 2D-слой (`lib/gfx2d.asm`):** двойная буферизация в RAM, очистка кадра на 128-битных **SSE** инструкциях (`movdqu`), вывод в видеопамять мимо кэша (`movntdq`), линии Брезенхэма, окружности и встроенный растровый шрифт 8×8.
* **3D-конвейер (`lib/s3l_math.asm`, `lib/s3l_raster.asm`):**
  * Матрицы поворота и перспективная проекция.
  * Отсечение задних граней (Backface Culling).
  * Монолитный растеризатор треугольников без дыр на стыках граней.
  * 16-битный **Z-буфер** с очисткой через SSE (`pcmpeqd` + `movdqa`).
  * Мягкое плоское освещение (**Half-Lambert Flat Shading**) по нормалям.
* **Конвертер моделей (`tools/obj2asm.py`):** переводит стандартные `.obj` файлы в `.inc` массивы вершин, индексов и предвычисленных нормалей.

## Сборка примеров (на примере `demo_cube.asm`)

Убедитесь, что у вас установлен `nasm` и склонирован репозиторий `BareMetal-OS`:

```bash
cd ~/BareMetal-OS
nasm -f bin -O1 -w-label-redef-late \
  -I ~/baremetal-3d-asm/lib \
  -I ~/baremetal-3d-asm/examples \
  -I src/BareMetal-Demo/src/ \
  ~/baremetal-3d-asm/examples/demo_cube.asm -o sys/cube.app

cd sys
./bmfs bmfs.img create cube.app 2
./bmfs bmfs.img write cube.app
cat fat32.img bmfs.img > baremetal_os.img
cd ~/BareMetal-OS
./baremetal.sh run
```

В консоли BareMetal OS введите `cube.app` (выход по `ESC`).
