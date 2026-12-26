# Culture Energy Grid — Roadmap

Notes for future sessions on expanding the native C++ `culture-grid` visualization first, then porting it to the browser for other *Culture* fans to check out.

Everything stays **pure procedural shader math + synthesized audio** (no heavy 3D mesh loaders or tiled textures) so the infinite, mathematical feel stays intact and the later browser port stays simple.

---

## 1. Native C++ (`culture-grid`) Features

Total ballpark: ~3–4 hours across 2–3 short sessions so we can tune the look as we go.

### Phase 1A — Quick visual wins *(toggled via `Q`, OFF by default for A/B comparison)*
- [x] **Chromatic gravitational lensing** (~10–15 min)
  - Subtle RGB dispersion along the Einstein ring during singularity entry/exit breach in `shaders/grid.slang` and `shaders/stars.slang`.
- [x] **Real star catalog + galactic plane** (~20–30 min)
  - Swap the random Realspace stars for 9,096 real bright stars from Yale Bright Star Catalog (V/50, `src/bsc5_stars.h` via `scripts/gen_bsc5.py`) and align the subtle Milky Way band + Great Rift dust lanes to the real Galactic plane.
- [x] **Top-down Hyperspace Galactic Map** *(tied to `Q`)*
  - Analytical Milky Way flyover on the overhead Hyperspace ceiling (both 2D Sheet and 3D Parallax Slab): 4-arm logarithmic spiral, Orion Spur, tilted 27° Central Bar & Core, trailing inner-edge dust lanes, star-density & spectral-tint geography, and arm-aligned H-II nebulae & globular/open star clusters. Tiled seamlessly across 6M super-cells (~75 min full-galaxy crossing at default cruise speed).
- [x] **Upgraded Energy Grid power** *(tied to `Q`)*
  - Bottomless 3-stratum abyssal reactor parallax (`depth 420 / 880 / 1480`), rare mile-wide slow-breathing subsurface plasma surges energizing surface glitter above them, sparse actinic cyan-white Cherenkov plasma cores, far-horizon glitter octaves (`240 / 520`), subtle quantum/caustic interference webs, Realspace-rate gravity-well contours, distant fog-veiled horizon lightning discharges, and surge-reactive horizon boundary mist.

### Phase 1B — Gridfire
- [ ] **Gridfire trigger (`G`)** (~25–40 min)
  - Blinding emerald-white eruption of raw Energy Grid tearing upward into Realspace with surface ripple, localized lensing, and HDR bloom flare.

### Phase 2 — Big Culture phenomena
- [ ] **Black hole Grid waterspout** (~45–60 min + tuning)
  - *Todo first: look up the exact Culture book description before tuning the silhouette and motion.*
  - Visual concept: colossal, terrifyingly vast vortex of tortured Energy Grid twisted and dragged upward into Realspace on one side (Infraspace or Ultraspace).
  - Pieces:
    - Swirling emerald maelstrom distorting the sea currents & glitter around the base.
    - Ray-bounded volumetric twisted column (only raymarched for pixels hitting the bounding cone) connecting the Grid floor to the Realspace ceiling.
    - Light-devouring pitch-black event-horizon core with background star/sea lensing.
    - Ultra-mode particle updraft spiraling into the funnel.
- [ ] **Excession Easter egg** (~20–30 min)
  - Rare, completely unannounced spawn with zero HUD callout.
  - Utterly smooth, featureless, matte-black sphere that uniquely bridges **both** Infraspace and Ultraspace simultaneously (visible on both sides if you transect while it's present).
- [ ] **Engine-field traction wake & distant Culture ship** (~30–45 min)
  - Speed-coupled traction wake disturbing the emerald Grid and wake particles beneath the camera.
  - Occasional distant dark/mirror field-ellipsoid (GSV/ROU) trailing shimmering traction tendrils gripping the Grid for a staggering sense of scale.

- **Future tweaks:** Decouple overhead Realspace/galaxy scroll speed from Energy Grid cruise speed (so ships feel true Culture *Sleeping Service*–era speed vs. galaxy scale), and make `Q` the default once everything is dialed in.

### Phase 3 — Procedural soundscape
- [ ] **Reactive SDL3 synth** (~30–45 min)
  - `SDL3::SDL3` is already linked in `CMakeLists.txt` — synthesize directly into an SDL3 audio stream (zero external audio files, muteable).
  - Elements: near-silent Realspace void, sub-bass gravitational pinch + resonant snap on singularity breach, speed-reactive Energy Grid thrum, eerie phase sweep during transects, and Gridfire roar.

---

## 2. Future Browser Port (Shareable Link)

Once the C++ version has everything dialed in, port to a **single-file, zero-dependency WebGL2 `.html`** (or WebGPU if we want direct compute shaders) and host for free on **GitHub Pages** or **Cloudflare Pages**.

- Keep it approachable and focused — **no `1`–`4` GPU stress benchmarks**.
- Include:
  - **Both Base and Ultra modes** (`U` toggle, smooth `ultra_mix` crossfade; browser-friendly particle count via WebGL2 Transform Feedback in Ultra).
  - Core controls: Jump (`H` / `Enter`), Transect (`T`), Speed (`[` / `]`), Gridfire (`G`), Audio toggle, Mouse/Touch drag to look, Scroll/Pinch to zoom.
  - Minimal auto-fading mobile-friendly UI controls.
  - All C++ phenomena above + Web Audio port of the procedural soundscape.
