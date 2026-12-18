# BareMetal-3D-ASM

[![Built with Gemini](https://img.shields.io/badge/Built%20with-Gemini-4285F4?style=for-the-badge&logo=google&logoColor=white)](https://gemini.google.com)

2D/3D software rendering engine in x86-64 NASM assembly for BareMetal OS.

## Features
- Fixed-point 3D math (1024 = 1.0), no FPU
- SSE double-buffered 2D layer & 16-bit Z-buffer
- Backface culling & Half-Lambert flat shading
- OBJ to ASM converter (`tools/obj2asm.py`)

## Build
Compile with `nasm -f bin` including `lib/`, `examples/`, and `BareMetal-Demo/src/`, then write to `bmfs.img`.
