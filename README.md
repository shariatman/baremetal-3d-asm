# BareMetal-3D-ASM

[![Built with Gemini](https://img.shields.io/badge/Built%20with-Gemini-4285F4?style=for-the-badge&logo=google&logoColor=white)](https://gemini.google.com)

Lightweight 2D/3D software rendering engine written in pure x86-64 NASM assembly for BareMetal OS.

## Features
- **Fixed-point 3D math (`1024 = 1.0`), no FPU:** Precomputed sine/cosine lookup tables and integer square root.
- **SSE2 SIMD 3D Pipeline (`lib/s3l_math.asm`):** Vectorized dot products (`pmaddwd`) and batch mesh projection (`s3l_transform_project_batch`).
- **SSE-accelerated 2D layer (`lib/gfx2d.asm`):** Double buffering in RAM, fast frame clearing (`movdqu`), non-temporal framebuffer writes (`movntdq`), Bresenham lines, filled circles, and embedded 8x8 bitmap font.
- **Rasterizer (`lib/s3l_raster.asm`):** Backface culling, gap-free triangle rasterizer, 16-bit SSE-cleared Z-buffer, and Half-Lambert flat shading.
- **OBJ to ASM converter (`tools/obj2asm.py`):** Converts `.obj` 3D meshes into `.inc` vertex, index, and face-normal arrays.

## Examples
- `examples/demo_cube.asm` — Rotating 3D cube with Half-Lambert per-face shading.
- `examples/demo_model.asm` — Custom `.obj` 3D mesh viewer with polygon counter.
- `examples/demo_stars_sse.asm` — 2048-star parallax starfield updated in batches of 8 via SSE2 (`psubw` + `pcmpgtw`).
- `examples/bench_circles.asm` — 2D filled circle benchmark using Lemire fast range reduction.

## Build
Compile with `nasm -f bin` including `lib/`, `examples/`, and `BareMetal-Demo/src/`, then write to `bmfs.img`.
