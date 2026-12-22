// Standalone Iain M. Banks Culture Energy Grid (NoGraphicsAPI + C++20 + Slang + SDL3).
//
// Zero wormhole code, zero radial blue blur, zero tunnel rotation:
//   - Infinite pitch-black vault above, speckled with 60,000 crisp stars
//   - Endless organic emerald-green energy sea below, lapping with white wave crests

#include "grid_shared.h"

#include <NoGraphicsAPI/NoGraphicsAPI.hpp>
#include <NoGraphicsAPIUtility/bump_allocator.hpp>
#include <NoGraphicsAPIUtility/math.hpp>

#include <SDL3/SDL.h>

#include <math.h>
#include <stdio.h>
#include <stdlib.h>

using namespace gpu;

namespace {

constexpr uint32 kInitialWidth = 1280;
constexpr uint32 kInitialHeight = 720;
constexpr uint32 kStarCount = 60000;
constexpr uint64 kDataHeapSize = 8 * 1024 * 1024;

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

PSO* create_pso(Device* device, const char* vert_path, const char* frag_path, bool additive)
{
    const Span<byte> vert = read_file(vert_path);
    const Span<byte> frag = read_file(frag_path);
    if (!vert.data || !frag.data) { free(vert.data); free(frag.data); return nullptr; }

    BlendState blend{};
    if (additive)
    {
        blend.enabled = true;
        blend.color = {.source = BlendFactor::one, .destination = BlendFactor::one, .operation = BlendOp::add};
        blend.alpha = {.source = BlendFactor::one, .destination = BlendFactor::one, .operation = BlendOp::add};
    }

    PSO* pso = create_graphics_pso(device, {
        .vertex = {.code = {vert.data, vert.size}, .entry_point = "vertexMain"},
        .fragment = {.code = {frag.data, frag.size}, .entry_point = "fragmentMain"},
        .color_targets = {{.format = Format::bgra8_srgb, .blend = blend}},
        .rasterization = {.cull = CullMode::none},
    });
    free(frag.data);
    free(vert.data);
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
    printf("Controls: Left-drag / WASD look | Scroll/+/- zoom | [ / ] speed | M sky mode | F fullscreen | R reset | Esc quit\n");

    PSO* grid_pso  = create_pso(device, GRID_VERT_PATH,  GRID_FRAG_PATH,  false);
    PSO* stars_pso = create_pso(device, STARS_VERT_PATH, STARS_FRAG_PATH, true);
    if (!grid_pso || !stars_pso)
    {
        destroy_pso(stars_pso); destroy_pso(grid_pso);
        destroy_device(device); SDL_DestroyWindow(window); SDL_Quit();
        return 1;
    }

    GpuHeap data_heap = create_gpu_heap(device, kDataHeapSize);
    BumpAllocator data_alloc(data_heap.range);
    const GpuCpuRange<byte> frame_ranges[2] = { data_alloc.allocate(4096), data_alloc.allocate(4096) };
    const GpuCpuRange<Star> star_mem = data_alloc.allocate<Star>(kStarCount);
    generate_upper_vault_stars(star_mem.cpu, kStarCount);

    const float3 gal_up = v3_norm(v3(-0.34f, 0.84f, 0.42f));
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
    float speed = 440.0f;
    float travel_z = 0.0f;
    bool sky_3d_slab = false;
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
                else if (event.key.key == SDLK_LEFTBRACKET) speed = clampf(speed - 60.0f, 80.0f, 1400.0f);
                else if (event.key.key == SDLK_RIGHTBRACKET) speed = clampf(speed + 60.0f, 80.0f, 1400.0f);
                else if (event.key.key == SDLK_EQUALS || event.key.key == SDLK_KP_PLUS) target_fov_deg = clampf(target_fov_deg - 5.0f, 20.0f, 110.0f);
                else if (event.key.key == SDLK_MINUS || event.key.key == SDLK_KP_MINUS) target_fov_deg = clampf(target_fov_deg + 5.0f, 20.0f, 110.0f);
                else if (event.key.key == SDLK_R) { yaw = 0.0f; pitch = 0.0f; yaw_vel = 0.0f; pitch_vel = 0.0f; target_fov_deg = 90.0f; speed = 440.0f; }
                else if (event.key.key == SDLK_M)
                {
                    sky_3d_slab = !sky_3d_slab;
                    printf("Sky mode: %s\n", sky_3d_slab ? "3D Parallax Slab" : "2D Realspace Sheet");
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

        // Hurtling steadily forward high above the vast, glittering emerald energy sea (zero roll!).
        travel_z += dt * speed;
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
            .sim_params   = {.x = travel_z,      .y = elapsed,       .z = altitude,      .w = fade},
            .gal_up       = {.x = gal_up.x,      .y = gal_up.y,      .z = gal_up.z,      .w = sky_3d_slab ? 1.0f : 0.0f},
        };

        begin_render_pass(cmd, {
            .colors = {{
                .render_view = frame.render_view,
                .load = LoadOp::clear,
                .clear = {.x = 0.0f, .y = 0.0f, .z = 0.0f, .w = 1.0f},
            }},
        });

        // Single clean fullscreen pass: overhead 2D Realspace plane + emerald Energy Grid sea below.
        bind_pso(cmd, grid_pso);
        draw(cmd, root.gpu, 3);

        end_render_pass(cmd);
        end_commands(cmd);

        completion.value++;
        submit_and_present(device, {.commands = {cmd}, .completion = completion});
    }

    wait_idle(device);
    destroy_command_pool(pools[1]);
    destroy_command_pool(pools[0]);
    destroy_timeline_semaphore(completion.semaphore);
    destroy_pso(stars_pso);
    destroy_pso(grid_pso);
    destroy_gpu_heap(data_heap);
    destroy_device(device);
    SDL_DestroyWindow(window);
    SDL_Quit();
    return 0;
}
