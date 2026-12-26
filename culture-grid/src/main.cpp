// Standalone Iain M. Banks Culture Energy Grid (NoGraphicsAPI + C++20 + Slang + SDL3).
//
// Zero wormhole code, zero radial blue blur, zero tunnel rotation:
//   - Infinite pitch-black vault above, speckled with 60,000 crisp stars
//   - Endless organic emerald-green energy sea below, lapping with white wave crests

#include "bsc5_stars.h"
#include "grid_shared.h"

#include <NoGraphicsAPI/NoGraphicsAPI.hpp>
#include <NoGraphicsAPIUtility/bump_allocator.hpp>
#include <NoGraphicsAPIUtility/math.hpp>
#include <NoGraphicsAPIUtility/texture_allocator.hpp>

#include <SDL3/SDL.h>

#include <math.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

using namespace gpu;

namespace {

constexpr uint32 kInitialWidth = 1280;
constexpr uint32 kInitialHeight = 720;
constexpr uint32 kStarCount = 9000;
constexpr uint32 kMaxParticleCount = 8388608; // Up to 8M GPU compute particles (256 MB pure VRAM)
constexpr uint64 kDataHeapSize = 8 * 1024 * 1024;
constexpr uint64 kTextureHeapSize = 160 * 1024 * 1024;
constexpr uint32 kBloomMips = 5;

struct StressTier
{
    const char* name;
    uint32 particles;
    float  grid_steps;
    float  neb_steps;
};

constexpr const char* kParticleStyleNames[3] = {
    "Luminous Diamond Mist",
    "Low Surface Shimmer",
    "Coherent Aurora Currents",
};

constexpr StressTier kTiers[4] = {
    {"ULTRA",      524288u, 24.0f, 28.0f}, // 512K particles,  3.1M verts/frame
    {"EXTREME",   2097152u, 40.0f, 44.0f}, //   2M particles, 12.6M verts/frame
    {"OVERDRIVE", 4194304u, 56.0f, 64.0f}, //   4M particles, 25.2M verts/frame
    {"MELTDOWN",  8388608u, 80.0f, 96.0f}, //   8M particles, 50.3M verts/frame
};

constexpr float kPi = 3.14159265358979323846f;
constexpr float kDegToRad = kPi / 180.0f;

struct Rng
{
    uint32 state = 0x19871996u;
    uint32 next_u32()
    {
        uint32 x = state;
        x ^= x << 13;
        x ^= x >> 17;
        x ^= x << 5;
        state = x;
        return x;
    }
    float next_float() { return float(next_u32() & 0x00FFFFFFu) / float(0x01000000u); }
    float range(float lo, float hi) { return lo + (hi - lo) * next_float(); }
};

float3 v3(float x, float y, float z) { return {.x = x, .y = y, .z = z}; }
float3 v3_scale(float3 a, float s) { return v3(a.x * s, a.y * s, a.z * s); }
float  v3_dot(float3 a, float3 b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
float3 v3_cross(float3 a, float3 b)
{
    return v3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x);
}
float3 v3_norm(float3 a)
{
    const float len = sqrtf(v3_dot(a, a));
    return (len > 1e-6f) ? v3_scale(a, 1.0f / len) : v3(0, 0, 1);
}
float clampf(float x, float lo, float hi) { return x < lo ? lo : (x > hi ? hi : x); }

float3 sample_spectral_color(Rng& rng)
{
    const float p = rng.next_float();
    if (p < 0.05f)      return v3(0.62f, 0.78f, 1.00f);
    else if (p < 0.25f) return v3(0.80f, 0.89f, 1.00f);
    else if (p < 0.50f) return v3(0.94f, 0.97f, 1.00f);
    else if (p < 0.72f) return v3(1.00f, 0.96f, 0.89f);
    else if (p < 0.88f) return v3(1.00f, 0.86f, 0.71f);
    else                return v3(1.00f, 0.72f, 0.54f);
}

float3 bv_to_linear_rgb(float bv)
{
    // Ballesteros (2012) B-V -> effective temperature (K) formula.
    const float bvc = clampf(bv, -0.4f, 2.0f);
    const float temp = 4600.0f * (1.0f / (0.92f * bvc + 1.7f) + 1.0f / (0.92f * bvc + 0.62f));
    const float t = temp * 0.01f;

    // Tanner Helland blackbody approximation in sRGB [0..1], then linearized.
    float r, g, b;
    if (t <= 66.0f)
    {
        r = 1.0f;
        g = clampf((99.4708025861f * logf(fmaxf(t, 1.0f)) - 161.1195681661f) / 255.0f, 0.0f, 1.0f);
    }
    else
    {
        r = clampf((329.698727446f * powf(t - 60.0f, -0.1332047592f)) / 255.0f, 0.0f, 1.0f);
        g = clampf((288.1221695283f * powf(t - 60.0f, -0.0755148492f)) / 255.0f, 0.0f, 1.0f);
    }

    if (t >= 66.0f)
        b = 1.0f;
    else if (t <= 19.0f)
        b = 0.0f;
    else
        b = clampf((138.5177312231f * logf(t - 10.0f) - 305.0447927307f) / 255.0f, 0.0f, 1.0f);

    // Restrained naturalistic saturation blended toward crisp starlight white, linearized for HDR.
    const float sat = 0.72f;
    r = powf(clampf(1.0f + (r - 1.0f) * sat, 0.0f, 1.0f), 2.2f);
    g = powf(clampf(1.0f + (g - 1.0f) * sat, 0.0f, 1.0f), 2.2f);
    b = powf(clampf(1.0f + (b - 1.0f) * sat, 0.0f, 1.0f), 2.2f);
    return v3(r, g, b);
}

void generate_real_catalog_stars(Star* out, float3 gal_center, float3 gal_l90, float3 gal_north)
{
    constexpr float kInvQ = 1.0f / 32767.0f;
    for (uint32 i = 0; i < kBsc5StarCount; ++i)
    {
        const Bsc5Star& s = kBsc5Stars[i];
        const float gx = float(s.gx) * kInvQ;
        const float gy = float(s.gy) * kInvQ;
        const float gz = float(s.gz) * kInvQ;
        const float3 dir = v3_norm(v3(
            gal_center.x * gx + gal_l90.x * gy + gal_north.x * gz,
            gal_center.y * gx + gal_l90.y * gy + gal_north.y * gz,
            gal_center.z * gx + gal_l90.z * gy + gal_north.z * gz));

        const float vmag = float(s.vmag_c) * 0.01f;
        const float flux = powf(2.5118864f, 1.8f - vmag);
        const float bright = clampf(0.10f + 0.58f * powf(flux, 0.56f), 0.08f, 9.5f);
        const float radius = clampf(0.95f + powf(bright, 0.52f) * 0.55f, 0.95f, 4.2f);

        const float bv = (s.bv_m == 32767) ? 0.35f : (float(s.bv_m) * 0.001f);
        const float3 col = bv_to_linear_rgb(bv);

        out[i].direction_and_size   = {.x = dir.x, .y = dir.y, .z = dir.z, .w = radius};
        out[i].color_and_brightness = {.x = col.x, .y = col.y, .z = col.z, .w = bright};
    }
}

void generate_upper_vault_stars(Star* out, uint32 count)
{
    Rng rng;
    for (uint32 i = 0; i < count; ++i)
    {
        // Full 360° sparse Realspace sphere matching the starkness of the 2D Realspace sheet.
        const float y = rng.range(-1.0f, 1.0f);
        const float phi = rng.range(0.0f, 2.0f * kPi);
        const float rxy = sqrtf(fmaxf(0.0f, 1.0f - y * y));
        const float3 dir = v3_norm(v3(rxy * cosf(phi), y, rxy * sinf(phi)));

        const float t = rng.next_float();
        const float bright = 0.14f + powf(t, 6.2f) * 4.2f;
        const float radius = clampf(0.95f + bright * 0.42f, 0.95f, 3.6f);
        const float3 col = sample_spectral_color(rng);

        out[i].direction_and_size   = {.x = dir.x, .y = dir.y, .z = dir.z, .w = radius};
        out[i].color_and_brightness = {.x = col.x, .y = col.y, .z = col.z, .w = bright};
    }
}

Span<byte> read_file(const char* path)
{
    FILE* file = fopen(path, "rb");
    if (!file) { fprintf(stderr, "Failed to open shader: %s\n", path); return {}; }
    fseek(file, 0, SEEK_END);
    const long size = ftell(file);
    fseek(file, 0, SEEK_SET);
    if (size <= 0) { fclose(file); return {}; }
    byte* data = static_cast<byte*>(malloc(static_cast<size_t>(size)));
    if (!data || fread(data, 1, static_cast<size_t>(size), file) != static_cast<size_t>(size))
    {
        free(data); fclose(file); return {};
    }
    fclose(file);
    return {data, static_cast<size_t>(size)};
}

bool get_linux_window(SDL_Window* sdl_window, LinuxWindow& out)
{
    const SDL_PropertiesID props = SDL_GetWindowProperties(sdl_window);
    int w = 0, h = 0;
    SDL_GetWindowSizeInPixels(sdl_window, &w, &h);
    out = {};
    out.extent = {.x = uint32(w > 0 ? w : 1), .y = uint32(h > 0 ? h : 1)};
    if (void* wl_display = SDL_GetPointerProperty(props, SDL_PROP_WINDOW_WAYLAND_DISPLAY_POINTER, nullptr))
    {
        out.display = wl_display;
        out.wayland_surface = SDL_GetPointerProperty(props, SDL_PROP_WINDOW_WAYLAND_SURFACE_POINTER, nullptr);
        return out.wayland_surface != nullptr;
    }
    if (void* x11_display = SDL_GetPointerProperty(props, SDL_PROP_WINDOW_X11_DISPLAY_POINTER, nullptr))
    {
        out.display = x11_display;
        out.x11_window = static_cast<unsigned long>(SDL_GetNumberProperty(props, SDL_PROP_WINDOW_X11_WINDOW_NUMBER, 0));
        return out.x11_window != 0;
    }
    return false;
}

void log_gpu_error(const char* message, bool /*is_warning*/) noexcept
{
    fprintf(stderr, "[NoGraphicsAPI] %s\n", message);
}

PSO* create_pso(Device* device, const char* vert_path, const char* frag_path, int blend_mode,
                Format target_format = Format::bgra8_srgb, const char* frag_entry = "fragmentMain")
{
    const Span<byte> vert = read_file(vert_path);
    const Span<byte> frag = read_file(frag_path);
    if (!vert.data || !frag.data) { free(vert.data); free(frag.data); return nullptr; }

    BlendState blend{};
    if (blend_mode == 1)
    {
        blend.enabled = true;
        blend.color = {.source = BlendFactor::one, .destination = BlendFactor::one, .operation = BlendOp::add};
        blend.alpha = {.source = BlendFactor::one, .destination = BlendFactor::one, .operation = BlendOp::add};
    }
    else if (blend_mode == 2)
    {
        blend.enabled = true;
        blend.color = {.source = BlendFactor::source_alpha, .destination = BlendFactor::one_minus_source_alpha, .operation = BlendOp::add};
        blend.alpha = {.source = BlendFactor::one,          .destination = BlendFactor::one_minus_source_alpha, .operation = BlendOp::add};
    }

    PSO* pso = create_graphics_pso(device, {
        .vertex = {.code = {vert.data, vert.size}, .entry_point = "vertexMain"},
        .fragment = {.code = {frag.data, frag.size}, .entry_point = frag_entry},
        .color_targets = {{.format = target_format, .blend = blend}},
        .rasterization = {.cull = CullMode::none},
    });
    free(frag.data);
    free(vert.data);
    return pso;
}

PSO* create_comp_pso(Device* device, const char* comp_path, const char* entry_point = "computeMain")
{
    const Span<byte> comp = read_file(comp_path);
    if (!comp.data) return nullptr;
    PSO* pso = create_compute_pso(device, {.code = {comp.data, comp.size}, .entry_point = entry_point});
    free(comp.data);
    return pso;
}

volatile sig_atomic_t g_signal_quit = 0;

void on_signal(int) noexcept
{
    g_signal_quit = 1;
}

} // namespace

int main(int argc, char** argv)
{
    bool screensaver_mode = false;
    for (int i = 1; i < argc; ++i)
    {
        if (strcmp(argv[i], "--screensaver") == 0)
            screensaver_mode = true;
    }

    signal(SIGTERM, on_signal);
    signal(SIGINT, on_signal);

    if (screensaver_mode)
        SDL_SetHint(SDL_HINT_VIDEO_ALLOW_SCREENSAVER, "1");

    if (!SDL_Init(SDL_INIT_VIDEO)) { fprintf(stderr, "SDL_Init failed: %s\n", SDL_GetError()); return 1; }

    SDL_Window* window = SDL_CreateWindow(
        "Culture Energy Grid",
        int(kInitialWidth), int(kInitialHeight),
        SDL_WINDOW_HIDDEN | SDL_WINDOW_FULLSCREEN | SDL_WINDOW_RESIZABLE | SDL_WINDOW_HIGH_PIXEL_DENSITY);
    if (!window) { fprintf(stderr, "SDL_CreateWindow failed: %s\n", SDL_GetError()); SDL_Quit(); return 1; }
    SDL_HideCursor();

    LinuxWindow native_window{};
    if (!get_linux_window(window, native_window)) { SDL_DestroyWindow(window); SDL_Quit(); return 1; }

    set_error_callback(log_gpu_error);
    Device* device = create_device({.window = &native_window, .swapchain_format = Format::bgra8_srgb}).device;
    if (!device) { SDL_DestroyWindow(window); SDL_Quit(); return 1; }

    printf("Culture Energy Grid on %s (%u procedural / %u real BSC5 stars)\n", get_device_caps(device).device_name, kStarCount, kBsc5StarCount);
    printf("Controls: H/Enter jump | T transect | O auto-cycle | Q phase1 | Drag/WASD look | Scroll/+/- zoom | [ / ] speed | M sky | U ultra | P particles | 1-4 tier | F full | R reset | Esc quit\n");

    PSO* grid_pso         = create_pso(device, GRID_VERT_PATH,  GRID_FRAG_PATH,       0, Format::bgra8_srgb,   "fragmentMain");
    PSO* grid_hdr_pso     = create_pso(device, GRID_VERT_PATH,  GRID_FRAG_PATH,       0, Format::rgba16_float, "fragmentMain");
    PSO* bloom_down_pso   = create_pso(device, BLOOM_VERT_PATH, BLOOM_DOWN_FRAG_PATH, 0, Format::rgba16_float, "downsampleMain");
    PSO* bloom_up_pso     = create_pso(device, BLOOM_VERT_PATH, BLOOM_UP_FRAG_PATH,   1, Format::rgba16_float, "upsampleMain");
    PSO* bloom_comp_pso   = create_pso(device, BLOOM_VERT_PATH, BLOOM_COMP_FRAG_PATH, 0, Format::bgra8_srgb,   "compositeMain");
    PSO* stars_pso        = create_pso(device, STARS_VERT_PATH, STARS_FRAG_PATH,      1, Format::bgra8_srgb,   "fragmentMain");
    PSO* stars_hdr_pso    = create_pso(device, STARS_VERT_PATH, STARS_FRAG_PATH,      1, Format::rgba16_float, "fragmentMain");
    PSO* particle_cs_pso  = create_comp_pso(device, PART_COMP_PATH, "computeMain");
    PSO* particle_gfx_pso = create_pso(device, PART_VERT_PATH,  PART_FRAG_PATH,       1, Format::rgba16_float, "fragmentMain");
    if (!grid_pso || !grid_hdr_pso || !bloom_down_pso || !bloom_up_pso || !bloom_comp_pso || !stars_pso || !stars_hdr_pso || !particle_cs_pso || !particle_gfx_pso)
    {
        destroy_pso(particle_gfx_pso); destroy_pso(particle_cs_pso);
        destroy_pso(stars_hdr_pso); destroy_pso(stars_pso); destroy_pso(bloom_comp_pso); destroy_pso(bloom_up_pso);
        destroy_pso(bloom_down_pso); destroy_pso(grid_hdr_pso); destroy_pso(grid_pso);
        destroy_device(device); SDL_DestroyWindow(window); SDL_Quit();
        return 1;
    }

    // Bindless descriptor heaps + offscreen HDR / bloom texture allocator (used when Ultra mode is active).
    TextureDescriptorHeap* tex_desc_heap = create_texture_descriptor_heap(device, 1 + kBloomMips);
    SamplerDescriptorHeap* samp_desc_heap = create_sampler_descriptor_heap(device, 1);
    write_sampler_descriptor(samp_desc_heap, 0, {
        .min_filter = Filter::linear,
        .mag_filter = Filter::linear,
        .address_u = AddressMode::clamp_to_edge,
        .address_v = AddressMode::clamp_to_edge,
    });
    TextureHeap texture_heap = create_texture_heap(device, kTextureHeapSize);
    TextureAllocator texture_alloc(device, texture_heap, 16);
    PlacedTexture scene_tex{};
    RenderView* scene_view = nullptr;
    PlacedTexture bloom_tex[kBloomMips]{};
    RenderView* bloom_view[kBloomMips]{};
    uint32x2 bloom_ext[kBloomMips]{};
    uint32x2 scene_extent{};

    // Orthonormal Galactic basis with exact un-mirrored astronomical chirality.
    // Looking toward l=12° with North up (+l goes left = +X) and a 32° roll around +Z so the band sweeps diagonally.
    const float l0_rad = 12.0f * kDegToRad;
    const float tilt_rad = 32.0f * kDegToRad;
    const float cl0 = cosf(l0_rad), sl0 = sinf(l0_rad);
    const float ct  = cosf(tilt_rad), st  = sinf(tilt_rad);
    auto rot_z = [ct, st](float3 v) {
        return v3_norm(v3(v.x * ct - v.y * st, v.x * st + v.y * ct, v.z));
    };
    const float3 gal_center = rot_z(v3(-sl0, 0.0f, cl0));
    const float3 gal_l90    = rot_z(v3( cl0, 0.0f, sl0));
    const float3 gal_north  = rot_z(v3(0.0f, 1.0f, 0.0f));

    GpuHeap data_heap = create_gpu_heap(device, kDataHeapSize);
    BumpAllocator data_alloc(data_heap.range);
    const GpuCpuRange<byte> frame_ranges[2] = { data_alloc.allocate(16384), data_alloc.allocate(16384) };
    const GpuCpuRange<Star> star_mem_proc = data_alloc.allocate<Star>(kStarCount);
    generate_upper_vault_stars(star_mem_proc.cpu, kStarCount);
    const GpuCpuRange<Star> star_mem_real = data_alloc.allocate<Star>(kBsc5StarCount);
    generate_real_catalog_stars(star_mem_real.cpu, gal_center, gal_l90, gal_north);

    // Dedicated GPU-only VRAM buffer for up to 8M compute-simulated Energy Grid wake particles.
    GpuHeap particle_heap = create_gpu_heap(device, uint64(kMaxParticleCount) * sizeof(Particle), MemoryType::gpu_only);
    bool particles_initialized = false;

    const DeviceCaps& caps = get_device_caps(device);
    TimelinePoint completion{.semaphore = create_timeline_semaphore(device)};
    CommandPool* pools[2] = {create_command_pool(device), create_command_pool(device)};

    // Dead-level horizon camera sandwiched between the 2D Realspace plane above
    // and the 2D emerald Energy Grid sea below, both converging on the horizon.
    float yaw = 0.0f;
    float pitch = 0.0f;
    float yaw_vel = 0.0f;
    float pitch_vel = 0.0f;
    float fov_deg = 90.0f;
    float target_fov_deg = 90.0f;
    float speed = 1200.0f;
    float travel_z = 0.0f;
    bool sky_3d_slab = false;
    bool ultra_mode = true;
    bool phase1_fx = false;
    int stress_tier = 0;
    int particle_style = 0;
    float ultra_mix = 1.0f;
    bool dragging = false;
    bool fullscreen = true;

    // 6-phase Culture transition: start in sparse 3D Realspace, auto-jump after a random 5-14s delay.
    enum class HyperPhase { Realspace, Singularity, Descending, Hyperspace, Ascending, Transecting };
    HyperPhase phase = HyperPhase::Realspace;
    float phase_time = 0.0f;
    float drift_pause = 0.0f;
    float ascend_start_pitch = 0.0f;
    bool in_ultraspace = false;
    float transect_start_pitch = 0.0f;
    float transect_dir = 1.0f;
    bool transect_flipped = false;
    Rng auto_rng{.state = uint32(SDL_GetTicksNS() ^ 0x9E3779B9u) | 1u};
    const float auto_jump_delay = 1.8f + auto_rng.range(5.0f, 14.0f);
    bool auto_jump_pending = true;
    bool auto_cycle = screensaver_mode;
    float next_auto_time = auto_rng.range(22.0f, 42.0f);
    int transects_since_realspace = 0;
    float mouse_motion_accum = 0.0f;

    SDL_ShowWindow(window);
    Uint64 prev_ticks = SDL_GetTicks();
    const Uint64 start_ticks = prev_ticks;
    bool running = true;

    while (running)
    {
        if (g_signal_quit)
            break;

        const Uint64 now_ticks = SDL_GetTicks();
        const float dt = clampf(float(now_ticks - prev_ticks) * 0.001f, 0.0f, 0.05f);
        const float elapsed = float(now_ticks - start_ticks) * 0.001f;
        prev_ticks = now_ticks;

        SDL_Event event;
        while (SDL_PollEvent(&event))
        {
            if (event.type == SDL_EVENT_QUIT)
            {
                running = false;
                break;
            }
            if (event.type == SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED)
            {
                native_window.extent = {
                    .x = uint32(event.window.data1 > 0 ? event.window.data1 : 1),
                    .y = uint32(event.window.data2 > 0 ? event.window.data2 : 1),
                };
                continue;
            }

            if (screensaver_mode)
            {
                if (elapsed >= 1.5f)
                {
                    if (event.type == SDL_EVENT_KEY_DOWN ||
                        event.type == SDL_EVENT_MOUSE_BUTTON_DOWN ||
                        event.type == SDL_EVENT_MOUSE_WHEEL)
                    {
                        running = false;
                    }
                    else if (event.type == SDL_EVENT_MOUSE_MOTION)
                    {
                        mouse_motion_accum += fabsf(event.motion.xrel) + fabsf(event.motion.yrel);
                        if (mouse_motion_accum > 16.0f)
                            running = false;
                    }
                }
                continue;
            }

            switch (event.type)
            {
            case SDL_EVENT_MOUSE_BUTTON_DOWN:
                if (event.button.button == SDL_BUTTON_LEFT) dragging = true;
                break;
            case SDL_EVENT_MOUSE_BUTTON_UP:
                if (event.button.button == SDL_BUTTON_LEFT) dragging = false;
                break;
            case SDL_EVENT_MOUSE_MOTION:
                if (dragging)
                {
                    const float sens = 0.0028f * (fov_deg / 62.0f);
                    yaw_vel   -= event.motion.xrel * sens * 22.0f;
                    pitch_vel -= event.motion.yrel * sens * 22.0f;
                }
                break;
            case SDL_EVENT_MOUSE_WHEEL:
                target_fov_deg = clampf(target_fov_deg - event.wheel.y * 5.0f, 20.0f, 110.0f);
                break;
            case SDL_EVENT_KEY_DOWN:
                if (event.key.key == SDLK_ESCAPE) running = false;
                else if (event.key.key == SDLK_LEFTBRACKET) speed = clampf(speed - 100.0f, 60.0f, 2400.0f);
                else if (event.key.key == SDLK_RIGHTBRACKET) speed = clampf(speed + 100.0f, 60.0f, 2400.0f);
                else if (event.key.key == SDLK_EQUALS || event.key.key == SDLK_KP_PLUS) target_fov_deg = clampf(target_fov_deg - 5.0f, 20.0f, 110.0f);
                else if (event.key.key == SDLK_MINUS || event.key.key == SDLK_KP_MINUS) target_fov_deg = clampf(target_fov_deg + 5.0f, 20.0f, 110.0f);
                else if (event.key.key == SDLK_R) { yaw = 0.0f; pitch = 0.0f; yaw_vel = 0.0f; pitch_vel = 0.0f; target_fov_deg = 90.0f; speed = 1200.0f; }
                else if (event.key.key == SDLK_Q)
                {
                    phase1_fx = !phase1_fx;
                    printf("Phase 1 effects (Real Sky + Galactic Map + Chromatic Lensing): %s\n", phase1_fx ? "ON" : "OFF");
                }
                else if (event.key.key == SDLK_M)
                {
                    sky_3d_slab = !sky_3d_slab;
                    printf("Sky mode: %s\n", sky_3d_slab ? "3D Parallax Slab" : "2D Realspace Sheet");
                }
                else if (event.key.key == SDLK_U)
                {
                    ultra_mode = !ultra_mode;
                    const StressTier& tier = kTiers[stress_tier];
                    if (ultra_mode)
                        printf("Render mode: %s (%.1fM particles, %.1fM verts/frame, %d grid / %d neb steps)\n",
                               tier.name, double(tier.particles) / 1e6, double(tier.particles) * 6.0 / 1e6,
                               int(tier.grid_steps), int(tier.neb_steps));
                    else
                        printf("Render mode: BASE\n");
                }
                else if (event.key.key == SDLK_P)
                {
                    particle_style = (particle_style + 1) % 3;
                    ultra_mode = true;
                    particles_initialized = false;
                    printf("Particle style %d/3: %s\n", particle_style + 1, kParticleStyleNames[particle_style]);
                }
                else if (event.key.key == SDLK_1 || event.key.key == SDLK_2 || event.key.key == SDLK_3 || event.key.key == SDLK_4)
                {
                    if (event.key.key == SDLK_1)      stress_tier = 0;
                    else if (event.key.key == SDLK_2) stress_tier = 1;
                    else if (event.key.key == SDLK_3) stress_tier = 2;
                    else                              stress_tier = 3;
                    ultra_mode = true;
                    const StressTier& tier = kTiers[stress_tier];
                    printf("Stress tier %d: %s (%.1fM particles, %.1fM verts/frame, %d grid / %d neb steps)\n",
                           stress_tier + 1, tier.name, double(tier.particles) / 1e6, double(tier.particles) * 6.0 / 1e6,
                           int(tier.grid_steps), int(tier.neb_steps));
                }
                else if (event.key.key == SDLK_H || event.key.key == SDLK_RETURN || event.key.key == SDLK_KP_ENTER)
                {
                    if (phase == HyperPhase::Realspace)
                    {
                        auto_jump_pending = false;
                        phase = HyperPhase::Singularity;
                        phase_time = 0.0f;
                        printf("Entering hyperspace...\n");
                    }
                    else if (phase == HyperPhase::Hyperspace || phase == HyperPhase::Descending)
                    {
                        ascend_start_pitch = pitch;
                        phase = HyperPhase::Ascending;
                        phase_time = 0.0f;
                        printf("Ascending to Realspace...\n");
                    }
                }
                else if (event.key.key == SDLK_T)
                {
                    if (phase == HyperPhase::Hyperspace || phase == HyperPhase::Descending)
                    {
                        transect_start_pitch = pitch;
                        transect_dir = in_ultraspace ? -1.0f : 1.0f;
                        transect_flipped = false;
                        phase = HyperPhase::Transecting;
                        phase_time = 0.0f;
                        printf("Transecting through Realspace to %s...\n", in_ultraspace ? "Infraspace" : "Ultraspace");
                    }
                }
                else if (event.key.key == SDLK_O)
                {
                    auto_cycle = !auto_cycle;
                    if (auto_cycle)
                        next_auto_time = phase_time + auto_rng.range(22.0f, 42.0f);
                    printf("Auto-cycle: %s\n", auto_cycle ? "ON" : "OFF");
                }
                else if (event.key.key == SDLK_F || event.key.key == SDLK_F11) { fullscreen = !fullscreen; SDL_SetWindowFullscreen(window, fullscreen); }
                break;
            default:
                break;
            }
        }
        if (!running) break;

        if (!screensaver_mode)
        {
            const bool* keys = SDL_GetKeyboardState(nullptr);
            const float key_speed = 0.90f * (fov_deg / 62.0f);
            if (keys[SDL_SCANCODE_A] || keys[SDL_SCANCODE_LEFT])  yaw_vel   -= key_speed * dt * 8.0f;
            if (keys[SDL_SCANCODE_D] || keys[SDL_SCANCODE_RIGHT]) yaw_vel   += key_speed * dt * 8.0f;
            if (keys[SDL_SCANCODE_W] || keys[SDL_SCANCODE_UP])    pitch_vel += key_speed * dt * 8.0f;
            if (keys[SDL_SCANCODE_S] || keys[SDL_SCANCODE_DOWN])  pitch_vel -= key_speed * dt * 8.0f;
        }

        yaw += yaw_vel * dt;
        pitch = clampf(pitch + pitch_vel * dt, -1.25f, 1.35f);
        const float damp = expf(-dt * 5.5f);
        yaw_vel *= damp;
        pitch_vel *= damp;
        fov_deg += (target_fov_deg - fov_deg) * (1.0f - expf(-dt * 8.0f));

        // Serene slow drift while idle in 3D Realspace (with a calm pause after ascending).
        if (drift_pause > 0.0f)
            drift_pause = fmaxf(0.0f, drift_pause - dt);
        if (!dragging && phase == HyperPhase::Realspace && drift_pause < 1.5f)
        {
            const float dg = clampf((1.5f - drift_pause) / 1.5f, 0.0f, 1.0f);
            const float ease = dg * dg * (3.0f - 2.0f * dg);
            yaw += dt * 0.018f * ease;
            pitch += sinf(elapsed * 0.06f) * dt * 0.006f * ease;
        }

        // One-shot randomized auto-jump from Realspace into Infraspace.
        if (auto_jump_pending && phase == HyperPhase::Realspace && elapsed >= auto_jump_delay)
        {
            auto_jump_pending = false;
            phase = HyperPhase::Singularity;
            phase_time = 0.0f;
            printf("Entering hyperspace...\n");
        }
        else if (auto_cycle && !auto_jump_pending && phase == HyperPhase::Realspace && phase_time >= next_auto_time)
        {
            in_ultraspace = false;
            phase = HyperPhase::Singularity;
            phase_time = 0.0f;
            printf("Entering hyperspace...\n");
        }

        // Smooth ~2s ramp between lightweight Base mode and GPU-heavy Ultra mode.
        const float target_ultra = ultra_mode ? 1.0f : 0.0f;
        ultra_mix += (target_ultra - ultra_mix) * (1.0f - expf(-dt * 1.8f));
        if (!ultra_mode && ultra_mix < 0.001f)
            ultra_mix = 0.0f;

        // 5-phase Culture transition state machine.
        auto smoothstepf = [](float e0, float e1, float x) {
            const float t = clampf((x - e0) / (e1 - e0), 0.0f, 1.0f);
            return t * t * (3.0f - 2.0f * t);
        };
        phase_time += dt;
        float current_speed = speed;
        float altitude = 380.0f;
        float sky_dist = 380.0f;
        float realspace_mix = 0.0f;
        float singularity_p = 0.0f;
        float sea_reveal = 1.0f;
        float particle_vis = 1.0f;
        float fov_kick = 0.0f;

        if (phase == HyperPhase::Realspace)
        {
            altitude = 1150.0f;
            sky_dist = 110.0f;
            realspace_mix = 1.0f;
            singularity_p = 0.0f;
            sea_reveal = 0.0f;
            current_speed = 0.0f;
            particle_vis = 0.0f;
        }
        else if (phase == HyperPhase::Singularity)
        {
            const float kSingDur = 1.95f;
            const float kNucleateEnd = 0.36f;
            singularity_p = clampf(phase_time / kSingDur, 0.0f, 1.0f);
            pitch *= expf(-dt * 5.5f);
            pitch_vel = 0.0f;
            particle_vis = 0.0f;

            if (singularity_p <= kNucleateEnd)
            {
                const float nuc_t = singularity_p / kNucleateEnd;
                altitude = 1150.0f;
                sky_dist = 110.0f;
                realspace_mix = 1.0f;
                sea_reveal = 0.30f * smoothstepf(0.40f, 1.0f, nuc_t);
                current_speed = 0.0f;
                fov_kick = -4.0f * sinf(nuc_t * kPi * 0.5f);
            }
            else
            {
                const float breach_p = clampf((singularity_p - kNucleateEnd) / (1.0f - kNucleateEnd), 0.0f, 1.0f);
                realspace_mix = 1.0f - smoothstepf(0.75f, 1.0f, breach_p);
                sea_reveal = 0.30f + 0.48f * smoothstepf(0.0f, 0.72f, breach_p);
                current_speed = 520.0f * powf(breach_p, 1.35f);
                const float early_drop = breach_p * breach_p;
                altitude = 1150.0f - 190.0f * early_drop;
                sky_dist = 110.0f + 50.0f * early_drop;
                fov_kick = -4.0f + 18.0f * smoothstepf(0.0f, 0.85f, breach_p);
            }

            if (phase_time >= kSingDur)
            {
                phase = HyperPhase::Descending;
                phase_time = 0.0f;
            }
        }
        else if (phase == HyperPhase::Descending)
        {
            const float p = clampf(phase_time / 3.50f, 0.0f, 1.0f);
            const float ease = 1.0f - powf(1.0f - p, 2.2f);
            altitude = 960.0f + (380.0f - 960.0f) * ease;
            sky_dist = 160.0f + (380.0f - 160.0f) * ease;
            realspace_mix = 0.0f;
            singularity_p = 0.0f;
            sea_reveal = 0.78f + 0.22f * smoothstepf(0.0f, 0.30f, p);
            current_speed = 520.0f + (speed - 520.0f) * powf(p, 1.05f);
            fov_kick = 14.0f * (1.0f - smoothstepf(0.0f, 0.55f, p));
            particle_vis = smoothstepf(0.15f, 0.75f, p);
            if (p >= 1.0f)
            {
                phase = HyperPhase::Hyperspace;
                phase_time = 0.0f;
                next_auto_time = auto_rng.range(22.0f, 42.0f);
            }
        }
        else if (phase == HyperPhase::Hyperspace)
        {
            altitude = 380.0f + sinf(elapsed * 0.35f) * 2.0f;
            sky_dist = 380.0f;
            realspace_mix = 0.0f;
            singularity_p = 0.0f;
            sea_reveal = 1.0f;
            current_speed = speed;
            particle_vis = 1.0f;

            if (auto_cycle && phase_time >= next_auto_time)
            {
                if (transects_since_realspace < 1 || (transects_since_realspace == 1 && auto_rng.next_float() < 0.55f))
                {
                    transect_start_pitch = pitch;
                    transect_dir = in_ultraspace ? -1.0f : 1.0f;
                    transect_flipped = false;
                    phase = HyperPhase::Transecting;
                    phase_time = 0.0f;
                    transects_since_realspace++;
                    next_auto_time = auto_rng.range(22.0f, 42.0f);
                    printf("Transecting through Realspace to %s...\n", in_ultraspace ? "Infraspace" : "Ultraspace");
                }
                else
                {
                    ascend_start_pitch = pitch;
                    phase = HyperPhase::Ascending;
                    phase_time = 0.0f;
                    transects_since_realspace = 0;
                    next_auto_time = auto_rng.range(8.0f, 16.0f);
                    printf("Ascending to Realspace...\n");
                }
            }
        }
        else if (phase == HyperPhase::Ascending)
        {
            const float p = clampf(phase_time / 3.6f, 0.0f, 1.0f);
            const float ease = p * p * (3.0f - 2.0f * p);
            const float cur_flip = in_ultraspace ? -1.0f : 1.0f;
            const float pitch_t = smoothstepf(0.0f, 0.50f, p);
            pitch = ascend_start_pitch + (0.58f * cur_flip - ascend_start_pitch) * pitch_t;
            pitch_vel = 0.0f;

            altitude = 380.0f + (1150.0f - 380.0f) * ease;
            sky_dist = 380.0f + (155.0f - 380.0f) * ease;
            sea_reveal = 1.0f - smoothstepf(0.18f, 0.72f, p);
            particle_vis = 1.0f - smoothstepf(0.0f, 0.38f, p);
            current_speed = 40.0f + (speed - 40.0f) * powf(1.0f - p, 2.2f);

            const float kNucleateEnd = 0.36f;
            const float es = clampf((p - 0.42f) / 0.58f, 0.0f, 1.0f);
            singularity_p = (es > 0.001f) ? -es : 0.0f;
            realspace_mix = (es > 0.001f) ? 1.0f : 0.0f;

            if (es > 0.001f)
            {
                if (es <= kNucleateEnd)
                {
                    const float nuc_t = es / kNucleateEnd;
                    fov_kick = -3.5f * sinf(nuc_t * kPi * 0.5f);
                }
                else
                {
                    const float breach_p = clampf((es - kNucleateEnd) / (1.0f - kNucleateEnd), 0.0f, 1.0f);
                    fov_kick = -3.5f * (1.0f - smoothstepf(0.0f, 0.25f, breach_p))
                             + 10.0f * sinf(breach_p * kPi) * (1.0f - 0.25f * breach_p);
                }
            }

            if (p >= 1.0f)
            {
                phase = HyperPhase::Realspace;
                phase_time = 0.0f;
                singularity_p = 0.0f;
                realspace_mix = 1.0f;
                in_ultraspace = false;
                drift_pause = 3.5f;
                next_auto_time = auto_rng.range(8.0f, 16.0f);
            }
        }
        else // HyperPhase::Transecting: slice continuously through the single 2D Realspace plane between Infraspace and Ultraspace!
        {
            const float p = clampf(phase_time / 5.0f, 0.0f, 1.0f);
            const float s = p * p * (3.0f - 2.0f * p);
            const float signed_y = -380.0f + 760.0f * s;
            sky_dist = fmaxf(fabsf(signed_y), 2.5f);

            const float pitch_wave = sinf(p * 2.0f * kPi);
            pitch = transect_start_pitch * (1.0f - smoothstepf(0.0f, 0.30f, p)) + (0.16f * transect_dir) * pitch_wave;
            pitch_vel = 0.0f;

            current_speed = speed;
            singularity_p = 0.0f;
            realspace_mix = 0.0f;

            if (p < 0.50f)
            {
                const float u = p * 2.0f;
                altitude = 380.0f + (1050.0f - 380.0f) * smoothstepf(0.0f, 1.0f, u);
                sea_reveal = 1.0f - smoothstepf(0.30f, 0.94f, u);
                particle_vis = 1.0f - smoothstepf(0.0f, 0.60f, u);
            }
            else
            {
                if (!transect_flipped)
                {
                    in_ultraspace = !in_ultraspace;
                    transect_flipped = true;
                }
                const float d = (p - 0.50f) * 2.0f;
                altitude = 1050.0f + (380.0f - 1050.0f) * smoothstepf(0.0f, 1.0f, d);
                sea_reveal = smoothstepf(0.06f, 0.70f, d);
                particle_vis = smoothstepf(0.35f, 0.90f, d);
            }

            if (p >= 1.0f)
            {
                phase = HyperPhase::Hyperspace;
                phase_time = 0.0f;
                next_auto_time = auto_rng.range(22.0f, 42.0f);
            }
        }

        // Hurtling steadily forward high above the vast, glittering emerald energy sea (zero roll!).
        travel_z += dt * current_speed;

        // Smooth 1.8s launch fade-in from pure black.
        const float f = clampf((elapsed - 0.15f) / 1.8f, 0.0f, 1.0f);
        const float fade = f * f * (3.0f - 2.0f * f);

        const float cp = cosf(pitch), sp = sinf(pitch);
        const float cy = cosf(yaw),   sy = sinf(yaw);
        const float3 cam_forward = v3_norm(v3(cp * sy, sp, cp * cy));
        const float3 cam_right   = v3_norm(v3_cross(cam_forward, v3(0.0f, 1.0f, 0.0f)));
        const float3 cam_up      = v3_norm(v3_cross(cam_right, cam_forward));

        if (completion.value >= 2)
            wait_timeline({.semaphore = completion.semaphore, .value = completion.value - 1});

        const uint64 slot = completion.value % 2;
        BumpAllocator frame_data(frame_ranges[slot], caps.root_alignment);
        CommandPool* pool = pools[slot];
        reset_command_pool(pool);
        CommandBuffer* cmd = begin_commands(pool);

        const SwapchainFrame frame = acquire(cmd);
        if (!frame.render_view) { end_commands(cmd); continue; }

        const float grid_flip = in_ultraspace ? -1.0f : 1.0f;
        const float render_tan_half_fov = tanf(clampf(fov_deg + fov_kick, 20.0f, 125.0f) * 0.5f * kDegToRad);
        const float view_w = float(frame.extent.x);
        const float view_h = float(frame.extent.y);
        const uint32 active_star_count = phase1_fx ? kBsc5StarCount : kStarCount;
        const GpuCpuRange<GridRoot> root = frame_data.allocate_root<GridRoot>();
        *root.cpu = {
            .stars        = phase1_fx ? star_mem_real.gpu : star_mem_proc.gpu,
            .star_count   = active_star_count,
            .tan_half_fov = render_tan_half_fov,
            .cam_right    = {.x = cam_right.x,   .y = cam_right.y,   .z = cam_right.z,   .w = view_w / view_h},
            .cam_up       = {.x = cam_up.x,      .y = cam_up.y,      .z = cam_up.z,      .w = view_w},
            .cam_forward  = {.x = cam_forward.x, .y = cam_forward.y, .z = cam_forward.z, .w = view_h},
            .sim_params   = {.x = travel_z,      .y = elapsed,                  .z = altitude,                 .w = fade},
            .gal_up       = {.x = ultra_mix,     .y = kTiers[stress_tier].grid_steps, .z = kTiers[stress_tier].neb_steps, .w = sky_3d_slab ? 1.0f : 0.0f},
            .transition   = {.x = realspace_mix, .y = singularity_p,                  .z = sea_reveal,                     .w = sky_dist * grid_flip},
            .gal_center   = {.x = gal_center.x,  .y = gal_center.y,  .z = gal_center.z,  .w = phase1_fx ? 1.0f : 0.0f},
            .gal_l90      = {.x = gal_l90.x,     .y = gal_l90.y,     .z = gal_l90.z,     .w = 0.0f},
            .gal_north    = {.x = gal_north.x,   .y = gal_north.y,   .z = gal_north.z,   .w = 0.0f},
        };

        if (ultra_mix <= 0.001f)
        {
            // Base mode: single ultra-fast pass straight to swapchain (zero offscreen/bloom overhead).
            begin_render_pass(cmd, {
                .colors = {{
                    .render_view = frame.render_view,
                    .load = LoadOp::clear,
                    .clear = {.x = 0.0f, .y = 0.0f, .z = 0.0f, .w = 1.0f},
                }},
            });
            bind_pso(cmd, grid_pso);
            draw(cmd, root.gpu, 3);
            if (realspace_mix > 0.001f)
            {
                bind_pso(cmd, stars_pso);
                draw(cmd, root.gpu, active_star_count * 6);
            }
            end_render_pass(cmd);
        }
        else
        {
            // Ultra mode: HDR scene -> 5-mip bloom downsample -> 4 additive upsamples -> ACES composite.
            if (frame.extent.x != scene_extent.x || frame.extent.y != scene_extent.y)
            {
                if (scene_tex.texture)
                    wait_timeline(completion);

                destroy_render_view(scene_view);
                texture_alloc.free(scene_tex);
                for (uint32 m = 0; m < kBloomMips; ++m)
                {
                    destroy_render_view(bloom_view[m]);
                    texture_alloc.free(bloom_tex[m]);
                }

                scene_tex = texture_alloc.allocate({
                    .extent = {.x = frame.extent.x, .y = frame.extent.y, .z = 1},
                    .format = Format::rgba16_float,
                    .usage = TextureUsage::color_attachment | TextureUsage::sampled,
                });
                initialize_texture(cmd, scene_tex.texture);
                scene_view = create_render_view(scene_tex.texture);
                write_texture_descriptor(tex_desc_heap, 0, scene_tex.texture, TextureDescriptorType::sampled);

                uint32 mw = frame.extent.x;
                uint32 mh = frame.extent.y;
                for (uint32 m = 0; m < kBloomMips; ++m)
                {
                    mw = mw > 2 ? (mw / 2) : 1;
                    mh = mh > 2 ? (mh / 2) : 1;
                    bloom_ext[m] = {.x = mw, .y = mh};
                    bloom_tex[m] = texture_alloc.allocate({
                        .extent = {.x = mw, .y = mh, .z = 1},
                        .format = Format::rgba16_float,
                        .usage = TextureUsage::color_attachment | TextureUsage::sampled,
                    });
                    initialize_texture(cmd, bloom_tex[m].texture);
                    bloom_view[m] = create_render_view(bloom_tex[m].texture);
                    write_texture_descriptor(tex_desc_heap, 1 + m, bloom_tex[m].texture, TextureDescriptorType::sampled);
                }
                scene_extent = frame.extent;
            }

            // Dispatch GPU compute update in pure VRAM (initializes all 8M once so tier bumps never hitch).
            const float active_part_mix = ultra_mix * particle_vis;
            const uint32 active_particles = kTiers[stress_tier].particles;
            const GpuCpuRange<ParticleRoot> p_root = frame_data.allocate_root<ParticleRoot>();
            if (active_part_mix > 0.001f)
            {
                const uint32 dispatch_particles = particles_initialized ? active_particles : kMaxParticleCount;
                *p_root.cpu = {
                    .particles      = reinterpret_cast<Particle*>(particle_heap.range.gpu),
                    .particle_count = dispatch_particles,
                    .tan_half_fov   = render_tan_half_fov,
                    .cam_right      = {.x = cam_right.x,   .y = cam_right.y,   .z = cam_right.z,   .w = view_w / view_h},
                    .cam_up         = {.x = cam_up.x,      .y = cam_up.y,      .z = cam_up.z,      .w = view_w},
                    .cam_forward    = {.x = cam_forward.x, .y = cam_forward.y, .z = cam_forward.z, .w = view_h},
                    .sim            = {.x = dt,            .y = elapsed,       .z = current_speed, .w = particles_initialized ? 0.0f : 1.0f},
                    .params         = {.x = altitude * grid_flip, .y = active_part_mix, .z = travel_z, .w = float(particle_style)},
                };
                particles_initialized = true;

                barrier(cmd, Stage::vertex, Access::shader_read, Stage::compute, Access::shader_write);
                bind_pso(cmd, particle_cs_pso);
                dispatch(cmd, p_root.gpu, {.x = dispatch_particles / 256, .y = 1, .z = 1});
                barrier(cmd, Stage::compute, Access::shader_write, Stage::vertex, Access::shader_read);
            }

            // Pass 1: HDR scene render (volumetric grid depth + Realspace stars + active additive HDR sparks).
            barrier(cmd, Stage::fragment, Access::shader_read, Stage::color_output, Access::color_write);
            begin_render_pass(cmd, {
                .colors = {{
                    .render_view = scene_view,
                    .load = LoadOp::clear,
                    .clear = {.x = 0.0f, .y = 0.0f, .z = 0.0f, .w = 1.0f},
                }},
            });
            bind_pso(cmd, grid_hdr_pso);
            draw(cmd, root.gpu, 3);
            if (realspace_mix > 0.001f)
            {
                bind_pso(cmd, stars_hdr_pso);
                draw(cmd, root.gpu, active_star_count * 6);
            }
            if (active_part_mix > 0.001f)
            {
                bind_pso(cmd, particle_gfx_pso);
                draw(cmd, p_root.gpu, active_particles * 6);
            }
            end_render_pass(cmd);

            set_texture_descriptor_heap(cmd, tex_desc_heap);
            set_sampler_descriptor_heap(cmd, samp_desc_heap);

            // Passes 2..6: 5-mip energy-preserving downsample pyramid.
            for (uint32 m = 0; m < kBloomMips; ++m)
            {
                barrier(cmd, Stage::color_output, Access::color_write, Stage::fragment, Access::shader_read);
                const uint32 src_slot = (m == 0) ? 0u : m;
                const uint32 src_w = (m == 0) ? frame.extent.x : bloom_ext[m - 1].x;
                const uint32 src_h = (m == 0) ? frame.extent.y : bloom_ext[m - 1].y;
                const GpuCpuRange<BloomRoot> b_root = frame_data.allocate_root<BloomRoot>();
                *b_root.cpu = {
                    .src_tex_idx = src_slot,
                    .inv_src_w   = 1.0f / float(src_w),
                    .inv_src_h   = 1.0f / float(src_h),
                    .param0      = (m == 0) ? 0.75f : 0.0f,
                    .param1      = 0.0f,
                    .param2      = 0.0f,
                    .pad0        = 0.0f,
                    .pad1        = 0.0f,
                };
                begin_render_pass(cmd, {
                    .colors = {{
                        .render_view = bloom_view[m],
                        .load = LoadOp::clear,
                        .clear = {.x = 0.0f, .y = 0.0f, .z = 0.0f, .w = 1.0f},
                    }},
                });
                set_texture_descriptor_heap(cmd, tex_desc_heap);
                set_sampler_descriptor_heap(cmd, samp_desc_heap);
                bind_pso(cmd, bloom_down_pso);
                draw(cmd, b_root.gpu, 3);
                end_render_pass(cmd);
            }

            // Passes 7..10: 4 additive tent upsample passes (4 -> 3 -> 2 -> 1 -> 0).
            for (int m = int(kBloomMips) - 2; m >= 0; --m)
            {
                barrier(cmd, Stage::color_output, Access::color_write, Stage::fragment, Access::shader_read);
                const uint32 src_slot = uint32(m + 2);
                const GpuCpuRange<BloomRoot> b_root = frame_data.allocate_root<BloomRoot>();
                *b_root.cpu = {
                    .src_tex_idx = src_slot,
                    .inv_src_w   = 1.0f / float(bloom_ext[m + 1].x),
                    .inv_src_h   = 1.0f / float(bloom_ext[m + 1].y),
                    .param0      = 1.35f,
                    .param1      = 0.0f,
                    .param2      = 0.0f,
                    .pad0        = 0.0f,
                    .pad1        = 0.0f,
                };
                begin_render_pass(cmd, {
                    .colors = {{
                        .render_view = bloom_view[m],
                        .load = LoadOp::load,
                        .clear = {.x = 0.0f, .y = 0.0f, .z = 0.0f, .w = 1.0f},
                    }},
                });
                set_texture_descriptor_heap(cmd, tex_desc_heap);
                set_sampler_descriptor_heap(cmd, samp_desc_heap);
                bind_pso(cmd, bloom_up_pso);
                draw(cmd, b_root.gpu, 3);
                end_render_pass(cmd);
            }

            // Pass 11: Final HDR composite + ACES filmic tonemapping to swapchain.
            barrier(cmd, Stage::color_output, Access::color_write, Stage::fragment, Access::shader_read);
            const GpuCpuRange<BloomRoot> c_root = frame_data.allocate_root<BloomRoot>();
            *c_root.cpu = {
                .src_tex_idx = 0u,
                .inv_src_w   = 0.0f,
                .inv_src_h   = 0.0f,
                .param0      = ultra_mix,
                .param1      = 0.34f,
                .param2      = fade,
                .pad0        = 0.0f,
                .pad1        = 0.0f,
            };
            begin_render_pass(cmd, {
                .colors = {{
                    .render_view = frame.render_view,
                    .load = LoadOp::clear,
                    .clear = {.x = 0.0f, .y = 0.0f, .z = 0.0f, .w = 1.0f},
                }},
            });
            set_texture_descriptor_heap(cmd, tex_desc_heap);
            set_sampler_descriptor_heap(cmd, samp_desc_heap);
            bind_pso(cmd, bloom_comp_pso);
            draw(cmd, c_root.gpu, 3);
            end_render_pass(cmd);
        }

        end_commands(cmd);

        completion.value++;
        submit_and_present(device, {.commands = {cmd}, .completion = completion});
    }

    wait_idle(device);
    destroy_command_pool(pools[1]);
    destroy_command_pool(pools[0]);
    destroy_timeline_semaphore(completion.semaphore);
    destroy_pso(particle_gfx_pso);
    destroy_pso(particle_cs_pso);
    destroy_pso(stars_hdr_pso);
    destroy_pso(stars_pso);
    destroy_pso(bloom_comp_pso);
    destroy_pso(bloom_up_pso);
    destroy_pso(bloom_down_pso);
    destroy_pso(grid_hdr_pso);
    destroy_pso(grid_pso);
    destroy_gpu_heap(particle_heap);
    for (uint32 m = 0; m < kBloomMips; ++m)
    {
        destroy_render_view(bloom_view[m]);
        texture_alloc.free(bloom_tex[m]);
    }
    destroy_render_view(scene_view);
    texture_alloc.free(scene_tex);
    destroy_texture_heap(texture_heap);
    destroy_sampler_descriptor_heap(samp_desc_heap);
    destroy_texture_descriptor_heap(tex_desc_heap);
    destroy_gpu_heap(data_heap);
    destroy_device(device);
    SDL_DestroyWindow(window);
    SDL_Quit();
    return 0;
}
