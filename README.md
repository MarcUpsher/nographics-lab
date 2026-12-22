# nographics-lab

Real-time GPU visual experiments built with C++20, Slang, SDL3, and Vulkan 1.4 on top of Sebastian Aaltonen's [`NoGraphicsAPI`](https://github.com/sebbbi/NoGraphicsAPI).

## Projects

- [`spinning-cube/`](spinning-cube/) — Minimal starter demo verifying the toolchain and rendering pipeline.
- [`starfield/`](starfield/) — 80,000-star field with hyperspace tunnel transitions, presets, fractal tunnel mode, and `--screensaver` support.
- [`culture-grid/`](culture-grid/) — Standalone Iain M. Banks *Culture* Energy Grid visualization: an infinite overhead Realspace star ceiling (2D sheet or 3D parallax slab) above a vast, glittering emerald ocean receding into pitch black.

## Prerequisites

Each project expects `NoGraphicsAPI` built and installed into `./install` (see `NoGraphicsAPI/` cloned alongside these folders, ignored by git).

Required tools/libraries: CMake, Ninja, a C++20 compiler, Slang (`shader-slang`), Vulkan headers/driver (`vulkan-headers`), and SDL3.
