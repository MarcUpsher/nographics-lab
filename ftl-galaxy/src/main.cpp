// Standalone True-3D FTL Galaxy flight simulation (NoGraphicsAPI + C++20 + Slang + SDL3).
//
// Starts at a ~55,600 ly oblique overlook of the entire barred spiral galaxy (3.1M 3D stars +
// 44-step volumetric dust/spiral disk), with a continuous dive (G/Enter) right into a spiral arm.

#include "ftl_shared.h"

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
constexpr uint32 kStarCount = 1048576u;     // 1M macro-galaxy VRAM stars (32 MB pure VRAM)
constexpr uint32 kLocalStarCount = 262144u; // 262K sliding 3D procedural local star lattice (zero VRAM)
constexpr uint64 kDataHeapSize = 4 * 1024 * 1024;
constexpr uint64 kTextureHeapSize = 160 * 1024 * 1024;
constexpr uint32 kBloomMips = 5;

constexpr float kPi = 3.14159265358979323846f;
constexpr float kDegToRad = kPi / 180.0f;
constexpr float kMaxSpeed = 50000.0f;

constexpr float kOverlookX = 0.0f;
constexpr float kOverlookY = 34000.0f;
constexpr float kOverlookZ = -44000.0f;
constexpr float kOverlookPitch = -0.66f;
constexpr float kDiveTargetZ = -11000.0f;

constexpr float kSpeedPresets[6] = {
    0.0f,
    10.0f,
    100.0f,
    1000.0f,
    5000.0f,
    15000.0f,
};

struct ExposurePreset
{
    const char* name;
    float vol_gain;
    float desat;
    float star_exp_scale;
    float bloom_strength;
};

constexpr ExposurePreset kExposurePresets[3] = {
    {"Balanced",             0.58f, 0.30f, 0.72f, 0.30f},
    {"Naked Human Eye",      0.22f, 0.78f, 0.42f, 0.16f},
    {"Long-Exposure Camera", 1.00f, 0.00f, 1.00f, 0.42f},
};

float clampf(float x, float lo, float hi) { return x < lo ? lo : (x > hi ? hi : x); }
float smoothstepf(float e0, float e1, float x)
{
    const float t = clampf((x - e0) / (e1 - e0), 0.0f, 1.0f);
    return t * t * (3.0f - 2.0f * t);
}
float3 v3(float x, float y, float z) { return {.x = x, .y = y, .z = z}; }
float3 v3_add(float3 a, float3 b) { return v3(a.x + b.x, a.y + b.y, a.z + b.z); }
float3 v3_sub(float3 a, float3 b) { return v3(a.x - b.x, a.y - b.y, a.z - b.z); }
float3 v3_scale(float3 a, float s) { return v3(a.x * s, a.y * s, a.z * s); }
float  v3_dot(float3 a, float3 b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
float3 v3_cross(float3 a, float3 b)
{
    return v3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x);
}
float3 v3_norm(float3 a)
{
    const float len = sqrtf(v3_dot(a, a));
    return (len > 1e-6f) ? v3_scale(a, 1.0f / len) : v3(0.0f, 0.0f, 1.0f);
}
float3 v3_lerp(float3 a, float3 b, float t)
{
    return v3(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, a.z + (b.z - a.z) * t);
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
        "FTL Galaxy",
        int(kInitialWidth), int(kInitialHeight),
        SDL_WINDOW_HIDDEN | SDL_WINDOW_FULLSCREEN | SDL_WINDOW_RESIZABLE | SDL_WINDOW_HIGH_PIXEL_DENSITY);
    if (!window) { fprintf(stderr, "SDL_CreateWindow failed: %s\n", SDL_GetError()); SDL_Quit(); return 1; }
    SDL_HideCursor();

    LinuxWindow native_window{};
    if (!get_linux_window(window, native_window)) { SDL_DestroyWindow(window); SDL_Quit(); return 1; }

    set_error_callback(log_gpu_error);
    Device* device = create_device({.window = &native_window, .swapchain_format = Format::bgra8_srgb}).device;
    if (!device) { SDL_DestroyWindow(window); SDL_Quit(); return 1; }

    printf("FTL Galaxy on %s (%u macro + %u sliding local 3D stars)\n", get_device_caps(device).device_name, kStarCount, kLocalStarCount);
    printf("Controls: G/Enter auto-dive | E exposure | Drag/Arrows steer | W/S or ]/[ throttle | 1-6 speed (0..15000 ly/s) | Space stop | M streaks | Scroll/+/- FOV | R reset | F full | Esc quit\n");

    PSO* gen_cs_pso     = create_comp_pso(device, GEN_COMP_PATH, "computeMain");
    PSO* bg_pso         = create_pso(device, BG_VERT_PATH,    BG_FRAG_PATH,         0, Format::rgba16_float, "fragmentMain");
    PSO* stars_pso      = create_pso(device, STARS_VERT_PATH, STARS_FRAG_PATH,      1, Format::rgba16_float, "fragmentMain");
    PSO* local_stars_pso = create_pso(device, LOCAL_VERT_PATH, LOCAL_FRAG_PATH,     1, Format::rgba16_float, "fragmentMain");
    PSO* bloom_down_pso = create_pso(device, BLOOM_VERT_PATH, BLOOM_DOWN_FRAG_PATH, 0, Format::rgba16_float, "downsampleMain");
    PSO* bloom_up_pso   = create_pso(device, BLOOM_VERT_PATH, BLOOM_UP_FRAG_PATH,   1, Format::rgba16_float, "upsampleMain");
    PSO* bloom_comp_pso = create_pso(device, BLOOM_VERT_PATH, BLOOM_COMP_FRAG_PATH, 0, Format::bgra8_srgb,   "compositeMain");
    if (!gen_cs_pso || !bg_pso || !stars_pso || !local_stars_pso || !bloom_down_pso || !bloom_up_pso || !bloom_comp_pso)
    {
        destroy_pso(bloom_comp_pso); destroy_pso(bloom_up_pso); destroy_pso(bloom_down_pso);
        destroy_pso(local_stars_pso); destroy_pso(stars_pso); destroy_pso(bg_pso); destroy_pso(gen_cs_pso);
        destroy_device(device); SDL_DestroyWindow(window); SDL_Quit();
        return 1;
    }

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
    const GpuCpuRange<byte> frame_ranges[2] = {data_alloc.allocate(16384), data_alloc.allocate(16384)};

    // Pure GPU-only VRAM buffer for 3,145,728 3D stars (96 MB).
    GpuHeap star_heap = create_gpu_heap(device, uint64(kStarCount) * sizeof(Star3D), MemoryType::gpu_only);
    bool stars_generated = false;

    const DeviceCaps& caps = get_device_caps(device);
    TimelinePoint completion{.semaphore = create_timeline_semaphore(device)};
    CommandPool* pools[2] = {create_command_pool(device), create_command_pool(device)};

    enum class DiveMode { Manual, DivingIn, PullingOut };
    DiveMode dive_mode = DiveMode::Manual;
    float dive_time = 0.0f;
    float3 dive_start_pos = v3(kOverlookX, kOverlookY, kOverlookZ);
    float dive_start_yaw = 0.0f;
    float dive_start_pitch = kOverlookPitch;

    // Start at the ~55,600 ly oblique overlook facing the entire barred spiral galaxy below.
    float3 cam_pos = v3(kOverlookX, kOverlookY, kOverlookZ);
    float yaw = 0.0f;
    float pitch = kOverlookPitch;
    float yaw_vel = 0.0f;
    float pitch_vel = 0.0f;
    float fov_deg = 70.0f;
    float target_fov_deg = 70.0f;
    float target_speed = 0.0f;
    float speed = 0.0f;
    bool paused = false;
    bool streaks_enabled = true;
    int exposure_mode = 0; // Default: Balanced (between Naked Human Eye and Long-Exposure Camera)
    float cur_vol_gain = kExposurePresets[0].vol_gain;
    float cur_desat = kExposurePresets[0].desat;
    float cur_star_exp_scale = kExposurePresets[0].star_exp_scale;
    float cur_bloom_strength = kExposurePresets[0].bloom_strength;
    bool overlook_orbit = true;
    float orbit_angle = 0.0f;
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
                if (event.button.button == SDL_BUTTON_LEFT)
                {
                    dragging = true;
                    overlook_orbit = false;
                    dive_mode = DiveMode::Manual;
                }
                break;
            case SDL_EVENT_MOUSE_BUTTON_UP:
                if (event.button.button == SDL_BUTTON_LEFT) dragging = false;
                break;
            case SDL_EVENT_MOUSE_MOTION:
                if (dragging)
                {
                    const float sens = 0.0028f * (fov_deg / 68.0f);
                    yaw_vel   -= event.motion.xrel * sens * 20.0f;
                    pitch_vel -= event.motion.yrel * sens * 20.0f;
                }
                break;
            case SDL_EVENT_MOUSE_WHEEL:
                target_fov_deg = clampf(target_fov_deg - event.wheel.y * 5.0f, 25.0f, 110.0f);
                break;
            case SDL_EVENT_KEY_DOWN:
                if (event.key.key == SDLK_ESCAPE) running = false;
                else if (event.key.key == SDLK_EQUALS || event.key.key == SDLK_KP_PLUS)  target_fov_deg = clampf(target_fov_deg - 5.0f, 25.0f, 110.0f);
                else if (event.key.key == SDLK_MINUS  || event.key.key == SDLK_KP_MINUS) target_fov_deg = clampf(target_fov_deg + 5.0f, 25.0f, 110.0f);
                else if (event.key.key == SDLK_G || event.key.key == SDLK_RETURN || event.key.key == SDLK_KP_ENTER)
                {
                    const float dist_origin = sqrtf(v3_dot(cam_pos, cam_pos));
                    dive_start_pos = cam_pos;
                    dive_start_yaw = yaw;
                    dive_start_pitch = pitch;
                    dive_time = 0.0f;
                    overlook_orbit = false;
                    paused = false;
                    yaw_vel = 0.0f;
                    pitch_vel = 0.0f;
                    if (dive_mode == DiveMode::DivingIn || dist_origin < 26000.0f)
                    {
                        dive_mode = DiveMode::PullingOut;
                        printf("Pulling back to 55,600 ly overlook...\n");
                    }
                    else
                    {
                        dive_mode = DiveMode::DivingIn;
                        printf("Diving into spiral arm (0, 0, -11000 ly)...\n");
                    }
                }
                else if (event.key.key == SDLK_RIGHTBRACKET)
                {
                    paused = false; overlook_orbit = false; dive_mode = DiveMode::Manual;
                    target_speed = (target_speed < 1.0f) ? 1.0f : clampf(target_speed * 2.0f, 1.0f, kMaxSpeed);
                    printf("Target speed: %.1f ly/s\n", target_speed);
                }
                else if (event.key.key == SDLK_LEFTBRACKET)
                {
                    overlook_orbit = false; dive_mode = DiveMode::Manual;
                    target_speed = (target_speed <= 1.2f) ? 0.0f : target_speed * 0.5f;
                    printf("Target speed: %.1f ly/s\n", target_speed);
                }
                else if (event.key.key == SDLK_SPACE)
                {
                    paused = !paused;
                    if (paused) dive_mode = DiveMode::Manual;
                    printf("%s (speed: %.1f ly/s)\n", paused ? "Stopped" : "Resumed", paused ? 0.0f : target_speed);
                }
                else if (event.key.key == SDLK_M)
                {
                    streaks_enabled = !streaks_enabled;
                    printf("Motion streaks: %s\n", streaks_enabled ? "ON" : "OFF");
                }
                else if (event.key.key == SDLK_E)
                {
                    exposure_mode = (exposure_mode + 1) % 3;
                    printf("Exposure mode %d/3: %s\n", exposure_mode + 1, kExposurePresets[exposure_mode].name);
                }
                else if (event.key.key >= SDLK_1 && event.key.key <= SDLK_6)
                {
                    const int idx = int(event.key.key - SDLK_1);
                    paused = false; overlook_orbit = false; dive_mode = DiveMode::Manual;
                    target_speed = kSpeedPresets[idx];
                    printf("Speed preset %d: %.1f ly/s\n", idx + 1, target_speed);
                }
                else if (event.key.key == SDLK_R)
                {
                    cam_pos = v3(kOverlookX, kOverlookY, kOverlookZ);
                    yaw = 0.0f; pitch = kOverlookPitch;
                    yaw_vel = 0.0f; pitch_vel = 0.0f;
                    target_fov_deg = 70.0f;
                    target_speed = 0.0f; speed = 0.0f;
                    paused = false;
                    dive_mode = DiveMode::Manual;
                    overlook_orbit = true;
                    orbit_angle = 0.0f;
                    printf("Reset to 55,600 ly galactic overlook\n");
                }
                else if (event.key.key == SDLK_F || event.key.key == SDLK_F11)
                {
                    fullscreen = !fullscreen;
                    SDL_SetWindowFullscreen(window, fullscreen);
                }
                break;
            default:
                break;
            }
        }
        if (!running) break;

        // Smooth continuous steering & logarithmic throttle.
        const bool* keys = SDL_GetKeyboardState(nullptr);
        const float key_speed = 0.95f * (fov_deg / 68.0f);
        if (keys[SDL_SCANCODE_LEFT]  || keys[SDL_SCANCODE_A]) { yaw_vel   -= key_speed * dt * 8.0f; overlook_orbit = false; dive_mode = DiveMode::Manual; }
        if (keys[SDL_SCANCODE_RIGHT] || keys[SDL_SCANCODE_D]) { yaw_vel   += key_speed * dt * 8.0f; overlook_orbit = false; dive_mode = DiveMode::Manual; }
        if (keys[SDL_SCANCODE_UP])                            { pitch_vel += key_speed * dt * 8.0f; overlook_orbit = false; dive_mode = DiveMode::Manual; }
        if (keys[SDL_SCANCODE_DOWN])                          { pitch_vel -= key_speed * dt * 8.0f; overlook_orbit = false; dive_mode = DiveMode::Manual; }

        if (keys[SDL_SCANCODE_W])
        {
            paused = false; overlook_orbit = false; dive_mode = DiveMode::Manual;
            if (target_speed < 1.0f) target_speed = 1.0f;
            else target_speed = clampf(target_speed * expf(dt * 1.45f), 1.0f, kMaxSpeed);
        }
        if (keys[SDL_SCANCODE_S])
        {
            overlook_orbit = false; dive_mode = DiveMode::Manual;
            target_speed *= expf(-dt * 1.8f);
            if (target_speed < 0.35f) target_speed = 0.0f;
        }

        const float3 prev_pos = cam_pos;
        float3 cam_vel = v3(0.0f, 0.0f, 0.0f);

        if (dive_mode == DiveMode::DivingIn)
        {
            dive_time += dt;
            const float p = clampf(dive_time / 14.0f, 0.0f, 1.0f);
            const float e = 1.0f - powf(1.0f - p, 2.35f);
            const float3 target_pos = v3(0.0f, 0.0f, kDiveTargetZ);
            cam_pos = v3_lerp(dive_start_pos, target_pos, e);
            yaw = dive_start_yaw * (1.0f - smoothstepf(0.0f, 0.65f, p));
            pitch = dive_start_pitch * (1.0f - smoothstepf(0.35f, 0.98f, p));
            if (dt > 1e-5f) cam_vel = v3_scale(v3_sub(cam_pos, prev_pos), 1.0f / dt);
            speed = sqrtf(v3_dot(cam_vel, cam_vel));
            if (p >= 1.0f)
            {
                dive_mode = DiveMode::Manual;
                target_speed = 40.0f;
                speed = 40.0f;
            }
        }
        else if (dive_mode == DiveMode::PullingOut)
        {
            dive_time += dt;
            const float p = clampf(dive_time / 10.0f, 0.0f, 1.0f);
            const float e = p * p * (3.0f - 2.0f * p);
            const float3 target_pos = v3(kOverlookX, kOverlookY, kOverlookZ);
            cam_pos = v3_lerp(dive_start_pos, target_pos, e);
            yaw = dive_start_yaw * (1.0f - e);
            pitch = dive_start_pitch + (kOverlookPitch - dive_start_pitch) * e;
            if (dt > 1e-5f) cam_vel = v3_scale(v3_sub(cam_pos, prev_pos), 1.0f / dt);
            speed = sqrtf(v3_dot(cam_vel, cam_vel));
            if (p >= 1.0f)
            {
                dive_mode = DiveMode::Manual;
                overlook_orbit = true;
                orbit_angle = 0.0f;
                target_speed = 0.0f;
                speed = 0.0f;
            }
        }
        else if (overlook_orbit)
        {
            orbit_angle += dt * 0.032f;
            const float orbit_r = fabsf(kOverlookZ);
            cam_pos = v3(sinf(orbit_angle) * orbit_r, kOverlookY, -cosf(orbit_angle) * orbit_r);
            yaw = -orbit_angle;
            pitch = kOverlookPitch;
            speed = 0.0f;
        }
        else
        {
            yaw += yaw_vel * dt;
            pitch = clampf(pitch + pitch_vel * dt, -1.45f, 1.45f);
            const float damp = expf(-dt * 5.5f);
            yaw_vel *= damp;
            pitch_vel *= damp;

            const float goal_speed = paused ? 0.0f : target_speed;
            speed += (goal_speed - speed) * (1.0f - expf(-dt * 3.5f));
            if (speed < 0.01f && goal_speed == 0.0f) speed = 0.0f;
        }

        fov_deg += (target_fov_deg - fov_deg) * (1.0f - expf(-dt * 8.0f));

        const float cp = cosf(pitch), sp = sinf(pitch);
        const float cy = cosf(yaw),   sy = sinf(yaw);
        const float3 cam_forward = v3_norm(v3(cp * sy, sp, cp * cy));
        const float3 cam_right   = v3_norm(v3_cross(cam_forward, v3(0.0f, 1.0f, 0.0f)));
        const float3 cam_up      = v3_norm(v3_cross(cam_right, cam_forward));

        if (dive_mode == DiveMode::Manual && !overlook_orbit)
        {
            cam_vel = v3_scale(cam_forward, speed);
            cam_pos = v3_add(cam_pos, v3_scale(cam_vel, dt));
        }

        // Distance-adaptive exposure: bright & sparkling from 55,600 ly, balanced inside the arm.
        const float r_xz = sqrtf(cam_pos.x * cam_pos.x + cam_pos.z * cam_pos.z);
        const float radial_out = fmaxf(r_xz - 22000.0f, 0.0f);
        const float disk_dist = sqrtf(radial_out * radial_out + cam_pos.y * cam_pos.y);
        const float exposure = 0.85f + 0.000013f * disk_dist * disk_dist;

        const float exp_lerp = 1.0f - expf(-dt * 4.0f);
        const ExposurePreset& ep = kExposurePresets[exposure_mode];
        cur_vol_gain       += (ep.vol_gain       - cur_vol_gain)       * exp_lerp;
        cur_desat          += (ep.desat          - cur_desat)          * exp_lerp;
        cur_star_exp_scale += (ep.star_exp_scale - cur_star_exp_scale) * exp_lerp;
        cur_bloom_strength += (ep.bloom_strength - cur_bloom_strength) * exp_lerp;

        // Smooth 1.2s launch fade-in.
        const float f = clampf((elapsed - 0.1f) / 1.2f, 0.0f, 1.0f);
        const float fade = f * f * (3.0f - 2.0f * f);

        if (completion.value >= 2)
            wait_timeline({.semaphore = completion.semaphore, .value = completion.value - 1});

        const uint64 slot = completion.value % 2;
        BumpAllocator frame_data(frame_ranges[slot], caps.root_alignment);
        CommandPool* pool = pools[slot];
        reset_command_pool(pool);
        CommandBuffer* cmd = begin_commands(pool);

        const SwapchainFrame frame = acquire(cmd);
        if (!frame.render_view) { end_commands(cmd); continue; }

        // Allocate/resize HDR scene + 5-mip bloom pyramid.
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

        // One-shot GPU generation of all 3M 3D stars in pure VRAM.
        if (!stars_generated)
        {
            const GpuCpuRange<GenRoot> g_root = frame_data.allocate_root<GenRoot>();
            *g_root.cpu = {
                .stars      = reinterpret_cast<Star3D*>(star_heap.range.gpu),
                .star_count = kStarCount,
                .seed       = 0x20261223u,
                .pad0       = 0.0f,
                .pad1       = 0.0f,
            };
            bind_pso(cmd, gen_cs_pso);
            dispatch(cmd, g_root.gpu, {.x = kStarCount / 256u, .y = 1, .z = 1});
            barrier(cmd, Stage::compute, Access::shader_write, Stage::vertex, Access::shader_read);
            stars_generated = true;
        }

        const float view_w = float(frame.extent.x);
        const float view_h = float(frame.extent.y);
        const float shutter_dt = (streaks_enabled && speed > 0.1f) ? fminf(dt * 1.35f, 0.045f) : 0.0f;

        const GpuCpuRange<FtlRoot> root = frame_data.allocate_root<FtlRoot>();
        *root.cpu = {
            .stars        = reinterpret_cast<Star3D*>(star_heap.range.gpu),
            .star_count   = kStarCount,
            .tan_half_fov = tanf(fov_deg * 0.5f * kDegToRad),
            .cam_pos      = {.x = cam_pos.x,     .y = cam_pos.y,     .z = cam_pos.z,     .w = elapsed},
            .cam_right    = {.x = cam_right.x,   .y = cam_right.y,   .z = cam_right.z,   .w = view_w / view_h},
            .cam_up       = {.x = cam_up.x,      .y = cam_up.y,      .z = cam_up.z,      .w = view_w},
            .cam_forward  = {.x = cam_forward.x, .y = cam_forward.y, .z = cam_forward.z, .w = view_h},
            .cam_vel      = {.x = cam_vel.x,     .y = cam_vel.y,     .z = cam_vel.z,     .w = shutter_dt},
            .params       = {.x = exposure * cur_star_exp_scale, .y = cur_vol_gain, .z = cur_desat, .w = streaks_enabled ? 1.0f : 0.0f},
        };

        // Pass 1: HDR scene (volumetric spiral galaxy disk + 3M inverse-square 3D stars).
        barrier(cmd, Stage::fragment, Access::shader_read, Stage::color_output, Access::color_write);
        begin_render_pass(cmd, {
            .colors = {{
                .render_view = scene_view,
                .load = LoadOp::clear,
                .clear = {.x = 0.0f, .y = 0.0f, .z = 0.0f, .w = 1.0f},
            }},
        });
        bind_pso(cmd, bg_pso);
        draw(cmd, root.gpu, 3);
        bind_pso(cmd, stars_pso);
        draw(cmd, root.gpu, kStarCount * 6u);
        bind_pso(cmd, local_stars_pso);
        draw(cmd, root.gpu, kLocalStarCount * 6u);
        end_render_pass(cmd);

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
                .param0      = (m == 0) ? 0.72f : 0.0f,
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
            .param0      = cur_bloom_strength,
            .param1      = 1.0f,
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

        end_commands(cmd);

        completion.value++;
        submit_and_present(device, {.commands = {cmd}, .completion = completion});
    }

    wait_idle(device);
    destroy_command_pool(pools[1]);
    destroy_command_pool(pools[0]);
    destroy_timeline_semaphore(completion.semaphore);
    destroy_pso(bloom_comp_pso);
    destroy_pso(bloom_up_pso);
    destroy_pso(bloom_down_pso);
    destroy_pso(local_stars_pso);
    destroy_pso(stars_pso);
    destroy_pso(bg_pso);
    destroy_pso(gen_cs_pso);
    destroy_gpu_heap(star_heap);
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
