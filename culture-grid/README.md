# Culture Energy Grid (Standalone NoGraphicsAPI Visualization)

An Iain M. Banks *Culture*-inspired standalone visualization — completely separate from the wormhole/hyperspace app (zero radial blur, zero tunnel rotation, zero literal square grid lines).

- **Above:** infinite overhead Realspace ceiling — sparse 2D star sheet by default, or press **`M`** for the 3-layer staggered-depth 3D Parallax Slab.
- **Below:** vast, glittering emerald Energy Grid ocean seen from a great height, receding into pitch black.

## Build & Run

```bash
cd /home/marcupsher/Projects/nographics-lab/culture-grid
cmake -B build -G Ninja -DCMAKE_BUILD_TYPE=Release
cmake --build build
./build/culture_grid
./build/culture_grid --screensaver   # continuous auto-cycle; exits on input or SIGTERM
```

## Controls

| Input | Action |
| --- | --- |
| **`H` / `Enter`** | Jump between 3D Realspace and Hyperspace (singularity breach + descent / ascent) |
| **`T`** | Transect straight through Realspace between **Infraspace** (grid below) and **Ultraspace** (grid overhead) |
| **`O`** | Toggle continuous auto-cycle mode (always ON in `--screensaver`) |
| **`Q`** | Toggle Phase 1 effects (OFF by default): Yale BSC5 real star catalog + aligned Milky Way + top-down Hyperspace Galactic Map (`0.15×` scroll) + chromatic singularity lensing + deep Abyssal Grid parallax, rare subsurface surges, sparse actinic plasma cores, far-horizon glitter, abyssal caustics, Realspace gravity-well contours, distant fog-veiled horizon lightning & surge-reactive boundary mist |
| **Left-drag / WASD / Arrows** | Look around freely |
| **Scroll / `+` / `-`** | Zoom FOV (`20°` – `110°`, default `90°`) |
| **`[` / `]`** | Decrease / increase cruise speed (`60` – `2400`, default `1200`) |
| **`M`** | Toggle sky mode (`2D Realspace Sheet` / `3D Parallax Slab`) |
| **`U`** | Toggle Ultra mode (HDR bloom + volumetric grid depth + GPU compute particles + rare nebulae & star clusters) |
| **`P`** | Cycle particle style (auto-enables Ultra): `Luminous Diamond Mist` / `Low Surface Shimmer` / `Coherent Aurora Currents` |
| **`1` – `4`** | Stress tiers (auto-enables Ultra): `1` 512K / `2` 2M / `3` 4M / `4` 8M particles + deeper raymarch steps |
| **F / F11** | Toggle fullscreen |
| **R** | Reset view, FOV (`90°`), and speed (`1200`) |
| **Esc** | Quit |
