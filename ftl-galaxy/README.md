# FTL Galaxy

Standalone true-3D barred spiral galaxy flight simulation built with C++20, Slang, SDL3, and Vulkan 1.4 (`NoGraphicsAPI`).

Starts at a **~55,600 ly oblique overlook** above the entire galaxy and dives seamlessly down into individual stars anywhere in the disk:
- **Two-layer star architecture (effectively billions of unique stars):**
  - **1,048,576 (1M) macro-galaxy stars** in pure VRAM (4-arm logarithmic spiral disk with rose-pink H-II knots & blue O/B ridges, elongated golden galactic bar & bulge, 36 halo globular clusters)
  - **262,144 sliding 3D procedural local stars** (two nested `32×32×32×4` cubic lattices hashing permanent world-space stars weighted by the barred spiral density profile)
- **Fast 22-step 3D volumetric raymarched spiral disk** with sculpted golden core, icy-blue arms, and dark silhouetted dust lanes
- **Distance-adaptive exposure**, true `1 / r²` inverse-square HDR flux, soft-knee core compression, 5-mip bloom, and ACES tonemapping
- **Optical velocity motion-blur streaks** oriented along each star's true 3D screen-space displacement

## Controls
- **`G` / `Enter`**: Smooth auto-dive into the spiral arm (press again to pull back out to the 55,600 ly overlook)
- **`E`**: Cycle exposure mode (**Balanced** default / **Naked Human Eye** / **Long-Exposure Camera**)
- **Drag / Arrow keys / A / D**: Steer pitch & yaw
- **W / S** or **`]` / `[`**: Logarithmic throttle (`0 → 50,000 ly/s`)
- **`1`–`6`**: Speed presets (`0`, `10`, `100`, `1,000`, `5,000`, `15,000 ly/s`)
- **`Space`**: Pause / resume motion
- **`M`**: Toggle optical motion-blur streaks (default ON)
- **Scroll / `+` / `-`**: Adjust FOV (`25°–110°`)
- **`R`**: Reset to the 55,600 ly overlook
- **`F` / `F11`**: Toggle fullscreen
- **`Esc`**: Quit

## Build & Run
```bash
cmake -S /home/marcupsher/Projects/nographics-lab/ftl-galaxy -B /home/marcupsher/Projects/nographics-lab/ftl-galaxy/build -G Ninja -DCMAKE_BUILD_TYPE=Release
cmake --build /home/marcupsher/Projects/nographics-lab/ftl-galaxy/build --parallel
mangohud /home/marcupsher/Projects/nographics-lab/ftl-galaxy/build/ftl_galaxy
```
