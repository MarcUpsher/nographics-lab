# Spinning Cube (NoGraphicsAPI Starter)

A minimal, beginner-friendly C++20 + Slang demo built on Sebastian Aaltonen's [NoGraphicsAPI](../NoGraphicsAPI).

## Files

- [`src/cube_shared.h`](src/cube_shared.h) — Structs shared between C++ and the GPU shader (`CubeVertex` and `CubeRootArguments`).
- [`shaders/cube.slang`](shaders/cube.slang) — The GPU shader. Reads vertices via a 64-bit GPU pointer (`root.vertices[vertex_id]`) and shades each face with directional light + rim highlight.
- [`src/main.cpp`](src/main.cpp) — Opens a resizable SDL3 window (Wayland or X11), sets up `NoGraphicsAPI`, uploads the 36 cube corners into GPU memory, and runs the animation loop.
- [`CMakeLists.txt`](CMakeLists.txt) — Builds the executable and compiles/validates the Slang shaders.

## Build & Run

```bash
cd /home/marcupsher/Projects/nographics-lab/spinning-cube
cmake -B build -G Ninja -DCMAKE_BUILD_TYPE=Release
cmake --build build
./build/spinning_cube
```

Press **Esc** or close the window to quit.

## Fun Things to Tweak First

1. **Spin speed:** In `src/main.cpp`, change `t * 0.9f` and `t * 0.55f`.
2. **Colors:** In `src/main.cpp`, edit the `r, g, b` values in `kCubeVertices` (each face is 6 lines).
3. **Lighting / background:** In `shaders/cube.slang`, tweak `light_dir`, `ambient`, or the rim tint. In `src/main.cpp`, tweak `clear = {.x = 0.04f, .y = 0.05f, .z = 0.10f, .w = 1.0f}`.
