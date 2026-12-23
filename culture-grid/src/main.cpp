// Standalone Iain M. Banks Culture Energy Grid (NoGraphicsAPI + C++20 + Slang + SDL3).
//
// Zero wormhole code, zero radial blue blur, zero tunnel rotation:
//   - Infinite pitch-black vault above, speckled with 60,000 crisp stars
//   - Endless organic emerald-green energy sea below, lapping with white wave crests

#include "grid_shared.h"

#include <NoGraphicsAPI/NoGraphicsAPI.hpp>
#include <NoGraphicsAPIUtility/bump_allocator.hpp>
#include <NoGraphicsAPIUtility/math.hpp>
#include <NoGraphicsAPIUtility/texture_allocator.hpp>

#include <SDL3/SDL.h>

#include <math.h>
#include <stdio.h>
#include <stdlib.h>

using namespace gpu;

namespace {

constexpr uint32 kInitialWidth = 1280;
constexpr uint32 kInitialHeight = 720;
constexpr uint32 kStarCount = 60000;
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

void generate_upper_vault_stars(Star* out, uint32 count)
{
    Rng rng;
    for (uint32 i = 0; i < count; ++i)
    {
        const float y = rng.range(-0.02f, 1.0f);
        const float phi = rng.range(0.0f, 2.0f * kPi);
        const float rxy = sqrtf(fmaxf(0.0f, 1.0f - y * y));
        const float3 dir = v3_norm(v3(rxy * cosf(phi), y, rxy * sinf(phi)));

        const float t = rng.next_float();
        const float bright = 0.14f + powf(t, 5.6f) * 5.2f;
        const float radius = clampf(0.95f + bright * 0.45f, 0.95f, 4.2f);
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

} // namespace

int main()
{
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

    printf("Culture Energy Grid on %s (%u stars)\n", get_device_caps(device).device_name, kStarCount);
    printf("Controls: Left-drag / WASD look | Scroll/+/- zoom | [ / ] speed | M sky | U ultra | P particles | 1-4 tier | F full | R reset | Esc quit\n");

    PSO* grid_pso         = create_pso(device, GRID_VERT_PATH,  GRID_FRAG_PATH,       0, Format::bgra8_srgb,   "fragmentMain");
    PSO* grid_hdr_pso     = create_pso(device, GRID_VERT_PATH,  GRID_FRAG_PATH,       0, Format::rgba16_float, "fragmentMain");
    PSO* bloom_down_pso   = create_pso(device, BLOOM_VERT_PATH, BLOOM_DOWN_FRAG_PATH, 0, Format::rgba16_float, "downsampleMain");
    PSO* bloom_up_pso     = create_pso(device, BLOOM_VERT_PATH, BLOOM_UP_FRAG_PATH,   1, Format::rgba16_float, "upsampleMain");
    PSO* bloom_comp_pso   = create_pso(device, BLOOM_VERT_PATH, BLOOM_COMP_FRAG_PATH, 0, Format::bgra8_srgb,   "compositeMain");
    PSO* stars_pso        = create_pso(device, STARS_VERT_PATH, STARS_FRAG_PATH,      1, Format::bgra8_srgb,   "fragmentMain");
    PSO* particle_cs_pso  = create_comp_pso(device, PART_COMP_PATH, "computeMain");
    PSO* particle_gfx_pso = create_pso(device, PART_VERT_PATH,  PART_FRAG_PATH,       1, Format::rgba16_float, "fragmentMain");
    if (!grid_pso || !grid_hdr_pso || !bloom_down_pso || !bloom_up_pso || !bloom_comp_pso || !stars_pso || !particle_cs_pso || !particle_gfx_pso)
    {
        destroy_pso(particle_gfx_pso); destroy_pso(particle_cs_pso);
        destroy_pso(stars_pso); destroy_pso(bloom_comp_pso); destroy_pso(bloom_up_pso);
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

    GpuHeap data_heap = create_gpu_heap(device, kDataHeapSize);
    BumpAllocator data_alloc(data_heap.range);
    const GpuCpuRange<byte> frame_ranges[2] = { data_alloc.allocate(16384), data_alloc.allocate(16384) };
    const GpuCpuRange<Star> star_mem = data_alloc.allocate<Star>(kStarCount);
    generate_upper_vault_stars(star_mem.cpu, kStarCount);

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
    bool launch_ramp = true;
    float travel_z = 0.0f;
    bool sky_3d_slab = false;
    bool ultra_mode = true;
    int stress_tier = 0;
    int particle_style = 0;
    float ultra_mix = 1.0f;
    bool dragging = false;
    bool fullscreen = true;

    SDL_ShowWindow(window);
    Uint64 prev_ticks = SDL_GetTicks();
    const Uint64 start_ticks = prev_ticks;
    bool running = true;

    while (running)
    {
        const Uint64 now_ticks = SDL_GetTicks();
        const float dt = clampf(float(now_ticks - prev_ticks) * 0.001f, 0.0f, 0.05f);
        const float elapsed = float(now_ticks - start_ticks) * 0.001f;
        prev_ticks = now_ticks;

        SDL_Event event;
        while (SDL_PollEvent(&event))
        {
            switch (event.type)
            {
            case SDL_EVENT_QUIT:
                running = false;
                break;
            case SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED:
                native_window.extent = {
                    .x = uint32(event.window.data1 > 0 ? event.window.data1 : 1),
                    .y = uint32(event.window.data2 > 0 ? event.window.data2 : 1),
                };
                break;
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
                else if (event.key.key == SDLK_LEFTBRACKET) { launch_ramp = false; speed = clampf(speed - 100.0f, 60.0f, 2400.0f); }
                else if (event.key.key == SDLK_RIGHTBRACKET) { launch_ramp = false; speed = clampf(speed + 100.0f, 60.0f, 2400.0f); }
                else if (event.key.key == SDLK_EQUALS || event.key.key == SDLK_KP_PLUS) target_fov_deg = clampf(target_fov_deg - 5.0f, 20.0f, 110.0f);
                else if (event.key.key == SDLK_MINUS || event.key.key == SDLK_KP_MINUS) target_fov_deg = clampf(target_fov_deg + 5.0f, 20.0f, 110.0f);
                else if (event.key.key == SDLK_R) { yaw = 0.0f; pitch = 0.0f; yaw_vel = 0.0f; pitch_vel = 0.0f; target_fov_deg = 90.0f; speed = 1200.0f; launch_ramp = false; }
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
                else if (event.key.key == SDLK_F || event.key.key == SDLK_F11) { fullscreen = !fullscreen; SDL_SetWindowFullscreen(window, fullscreen); }
                break;
            default:
                break;
            }
        }
        if (!running) break;

        const bool* keys = SDL_GetKeyboardState(nullptr);
        const float key_speed = 0.90f * (fov_deg / 62.0f);
        if (keys[SDL_SCANCODE_A] || keys[SDL_SCANCODE_LEFT])  yaw_vel   -= key_speed * dt * 8.0f;
        if (keys[SDL_SCANCODE_D] || keys[SDL_SCANCODE_RIGHT]) yaw_vel   += key_speed * dt * 8.0f;
        if (keys[SDL_SCANCODE_W] || keys[SDL_SCANCODE_UP])    pitch_vel += key_speed * dt * 8.0f;
        if (keys[SDL_SCANCODE_S] || keys[SDL_SCANCODE_DOWN])  pitch_vel -= key_speed * dt * 8.0f;

        yaw += yaw_vel * dt;
        pitch = clampf(pitch + pitch_vel * dt, -1.25f, 1.35f);
        const float damp = expf(-dt * 5.5f);
        yaw_vel *= damp;
        pitch_vel *= damp;
        fov_deg += (target_fov_deg - fov_deg) * (1.0f - expf(-dt * 8.0f));

        // Smooth ~2s ramp between lightweight Base mode and GPU-heavy Ultra mode.
        const float target_ultra = ultra_mode ? 1.0f : 0.0f;
        ultra_mix += (target_ultra - ultra_mix) * (1.0f - expf(-dt * 1.8f));
        if (!ultra_mode && ultra_mix < 0.001f)
            ultra_mix = 0.0f;

        // Smooth 5-second launch acceleration from a slow glide (65) up to cruise speed (440).
        float current_speed = speed;
        if (launch_ramp)
        {
            const float r = clampf((elapsed - 0.6f) / 5.0f, 0.0f, 1.0f);
            const float ease = r * r * (3.0f - 2.0f * r);
            current_speed = 65.0f + (speed - 65.0f) * ease;
            if (r >= 1.0f)
                launch_ramp = false;
        }

        // Hurtling steadily forward high above the vast, glittering emerald energy sea (zero roll!).
        travel_z += dt * current_speed;
        const float altitude = 380.0f + sinf(elapsed * 0.35f) * 2.0f;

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

        const float view_w = float(frame.extent.x);
        const float view_h = float(frame.extent.y);
        const GpuCpuRange<GridRoot> root = frame_data.allocate_root<GridRoot>();
        *root.cpu = {
            .stars        = star_mem.gpu,
            .star_count   = kStarCount,
            .tan_half_fov = tanf(fov_deg * 0.5f * kDegToRad),
            .cam_right    = {.x = cam_right.x,   .y = cam_right.y,   .z = cam_right.z,   .w = view_w / view_h},
            .cam_up       = {.x = cam_up.x,      .y = cam_up.y,      .z = cam_up.z,      .w = view_w},
            .cam_forward  = {.x = cam_forward.x, .y = cam_forward.y, .z = cam_forward.z, .w = view_h},
            .sim_params   = {.x = travel_z,      .y = elapsed,                  .z = altitude,                 .w = fade},
            .gal_up       = {.x = ultra_mix,     .y = kTiers[stress_tier].grid_steps, .z = kTiers[stress_tier].neb_steps, .w = sky_3d_slab ? 1.0f : 0.0f},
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
            const uint32 active_particles = kTiers[stress_tier].particles;
            const uint32 dispatch_particles = particles_initialized ? active_particles : kMaxParticleCount;
            const GpuCpuRange<ParticleRoot> p_root = frame_data.allocate_root<ParticleRoot>();
            *p_root.cpu = {
                .particles      = reinterpret_cast<Particle*>(particle_heap.range.gpu),
                .particle_count = dispatch_particles,
                .tan_half_fov   = tanf(fov_deg * 0.5f * kDegToRad),
                .cam_right      = {.x = cam_right.x,   .y = cam_right.y,   .z = cam_right.z,   .w = view_w / view_h},
                .cam_up         = {.x = cam_up.x,      .y = cam_up.y,      .z = cam_up.z,      .w = view_w},
                .cam_forward    = {.x = cam_forward.x, .y = cam_forward.y, .z = cam_forward.z, .w = view_h},
                .sim            = {.x = dt,            .y = elapsed,       .z = current_speed, .w = particles_initialized ? 0.0f : 1.0f},
                .params         = {.x = altitude,      .y = ultra_mix,     .z = travel_z,      .w = float(particle_style)},
            };
            particles_initialized = true;

            barrier(cmd, Stage::vertex, Access::shader_read, Stage::compute, Access::shader_write);
            bind_pso(cmd, particle_cs_pso);
            dispatch(cmd, p_root.gpu, {.x = dispatch_particles / 256, .y = 1, .z = 1});
            barrier(cmd, Stage::compute, Access::shader_write, Stage::vertex, Access::shader_read);

            // Pass 1: HDR scene render (volumetric grid depth + active additive HDR sparks).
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
            bind_pso(cmd, particle_gfx_pso);
            draw(cmd, p_root.gpu, active_particles * 6);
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
