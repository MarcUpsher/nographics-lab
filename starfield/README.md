# Interstellar Starfield (NoGraphicsAPI)

Places you midway between **the Sun** and **Alpha / Proxima Centauri**, surrounded by 80,000 cold, crisp points of distant starlight and a subtle Milky Way band.

## Build & Run

```bash
cd /home/marcupsher/Projects/nographics-lab/starfield
cmake -B build -G Ninja -DCMAKE_BUILD_TYPE=Release
cmake --build build
./build/starfield
```

Or in screensaver mode (exits cleanly on any key, click, scroll, mouse movement after 1.5 s, or `SIGTERM`):

```bash
./build/starfield --screensaver
```

Or with MangoHud:

```bash
mangohud ./build/starfield
```

## Controls

| Input | Action |
| --- | --- |
| **Tab** | Show / hide the live **Tunnel Controls** slider panel (13 sliders including **BG STARS**, **STAR WARP**, **RADIAL BLUR**) |
| **1–5** | Load presets: **Default** (`1`), **Star Whip** (`2`), **Vortex** (`3`), **Hyperwhip** (`4`), **Maelstrom** (`5`) |
| **H / Enter** | **Jump to Hyperspace!** (press again to drop out into a new sector) |
| **G** | Toggle **Culture Energy Grid** (emerald sea, white wave crests, black starry sky, black-hole waterspouts) |
| **J** | Toggle jump style: **Gravitational Fold** (default) / **Star Wars Starlines** |
| **T** | Morph between the **3D Cloud Tunnel** and the **Mandelbox Fractal Tunnel** (jumps in if in realspace) |
| **`[` / `]`** | Decrease / increase tunnel flight speed (`0.4×` – `2.5×`) |
| **Left-drag** | Look around 360° (with smooth zero-G inertia) |
| **WASD / Arrows** | Pan camera |
| **Mouse wheel / `+` / `-`** | Zoom (15° telephoto to 95° wide — zoom in on Alpha Centauri to split A & B!) |
| **Space** | Pause / resume gentle auto-drift |
| **F / F11** | Toggle fullscreen |
| **R** | Reset view & zoom |
| **Esc** | Quit |

## Files

- [`src/starfield_shared.h`](src/starfield_shared.h) — Shared C++ / Slang structs (`Star`, `StarfieldRoot`).
- [`shaders/sky.slang`](shaders/sky.slang) — Deep-space void and procedural Milky Way mist with dark dust rift.
- [`shaders/stars.slang`](shaders/stars.slang) — Renders all 80,000 stars straight from a 64-bit GPU pointer with Gaussian cores, soft optical halos, and subtle 4-point diffraction spikes on the brightest stars.
- [`src/main.cpp`](src/main.cpp) — Generates the star catalog (including the Sun, Alpha Centauri A/B, and Proxima Centauri), manages the camera, and drives the two render passes.
