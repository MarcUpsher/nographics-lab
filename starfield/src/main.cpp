// Interstellar Starfield — midway between the Sun and Proxima Centauri.
//
// Built with NoGraphicsAPI (C++20 + Slang) + SDL3.
// Two render passes per frame:
//   1. sky.slang   — deep interstellar void + subtle Milky Way mist (fullscreen triangle)
//   2. stars.slang — 80,000 crisp stars fetched via a 64-bit GPU pointer + additive blending

#include "starfield_shared.h"
#include "post_shared.h"
#include "ui_shared.h"

#include <NoGraphicsAPI/NoGraphicsAPI.hpp>
#include <NoGraphicsAPIUtility/bump_allocator.hpp>
#include <NoGraphicsAPIUtility/math.hpp>
#include <NoGraphicsAPIUtility/texture_allocator.hpp>

#include <SDL3/SDL.h>

#include <math.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>

using namespace gpu;

namespace {

constexpr uint32 kInitialWidth  = 1280;
constexpr uint32 kInitialHeight = 720;
constexpr uint32 kStarCount     = 80000;
constexpr uint64 kDataHeapSize    = 8 * 1024 * 1024;  // 8 MB comfortably holds 80,000 stars (~2.56 MB) + frame roots
constexpr uint64 kTextureHeapSize = 64 * 1024 * 1024; // 64 MB for offscreen HDR scene render target

constexpr float kPi = 3.14159265358979323846f;
constexpr float kDegToRad = kPi / 180.0f;

// Simple, deterministic xorshift32 RNG so the star catalog is identical every run.
struct Rng
{
    uint32 state = 0x20011968u;
    uint32 next_u32()
    {
        uint32 x = state;
        x ^= x << 13;
        x ^= x >> 17;
        x ^= x << 5;
        state = x;
        return x;
    }
    float next_float() // [0, 1)
    {
        return float(next_u32() & 0x00FFFFFFu) / float(0x01000000u);
    }
    float range(float lo, float hi)
    {
        return lo + (hi - lo) * next_float();
    }
};

// Minimal 3D vector helpers (kept tiny and readable).
float3 v3(float x, float y, float z) { return {.x = x, .y = y, .z = z}; }
float3 v3_add(float3 a, float3 b) { return v3(a.x + b.x, a.y + b.y, a.z + b.z); }
float3 v3_scale(float3 a, float s) { return v3(a.x * s, a.y * s, a.z * s); }
float  v3_dot(float3 a, float3 b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
float3 v3_cross(float3 a, float3 b)
{
    return v3(a.y * b.z - a.z * b.y,
              a.z * b.x - a.x * b.z,
              a.x * b.y - a.y * b.x);
}
float3 v3_norm(float3 a)
{
    const float len = sqrtf(v3_dot(a, a));
    return (len > 1e-6f) ? v3_scale(a, 1.0f / len) : v3(0, 0, 1);
}
float clampf(float x, float lo, float hi)
{
    return x < lo ? lo : (x > hi ? hi : x);
}

// Realistic linear spectral colors for stars (O, B, A, F, G, K, M classes).
// Intentionally restrained & cold, not neon.
float3 sample_spectral_color(Rng& rng)
{
    const float p = rng.next_float();
    if (p < 0.04f)      return v3(0.62f, 0.76f, 1.00f); // O/B — icy blue-white
    else if (p < 0.22f) return v3(0.78f, 0.87f, 1.00f); // A   — crisp white-blue
    else if (p < 0.44f) return v3(0.94f, 0.96f, 1.00f); // F   — pure cold white
    else if (p < 0.64f) return v3(1.00f, 0.96f, 0.89f); // G   — pale warm white
    else if (p < 0.82f) return v3(1.00f, 0.86f, 0.71f); // K   — muted amber
    else                return v3(1.00f, 0.70f, 0.50f); // M   — soft pale orange-red
}

// Build a tilted orthonormal basis for the Milky Way galactic plane.
void build_galactic_basis(float3& gal_right, float3& gal_up, float3& gal_forward)
{
    // Tilted ~32 degrees so the Milky Way sweeps dramatically across the sky.
    gal_up      = v3_norm(v3(-0.34f, 0.84f, 0.42f));
    gal_forward = v3_norm(v3_cross(gal_up, v3(0.28f, 0.12f, -0.95f)));
    gal_right   = v3_norm(v3_cross(gal_forward, gal_up));
}

// Populate our 80,000-star catalog:
//   - Landmarks: The Sun, Alpha Centauri A & B, and Proxima Centauri
//   - ~45 bright navigator stars
//   - ~48,000 Milky Way band stars (matching sky.slang's galactic basis)
//   - ~31,951 isotropic deep-field stars
void generate_stars(Star* out, uint32 count,
                    float3 gal_right, float3 gal_up, float3 gal_forward)
{
    Rng rng;
    uint32 i = 0;

    auto add_star = [&](float3 dir, float radius, float3 col, float brightness)
    {
        if (i >= count) return;
        const float3 d = v3_norm(dir);
        out[i].direction_and_size   = {.x = d.x, .y = d.y, .z = d.z, .w = radius};
        out[i].color_and_brightness = {.x = col.x, .y = col.y, .z = col.z, .w = brightness};
        i++;
    };

    // --- Landmarks: midway between the Sun and the Alpha/Proxima Centauri system ---
    const float3 sun_dir = v3_norm(v3(0.76f, 0.14f, 0.63f));
    add_star(sun_dir, 24.0f, v3(1.00f, 0.96f, 0.88f), 32.0f); // The Sun

    // Alpha Centauri A & B lie opposite the Sun, split by ~0.35 deg so zoom resolves the binary!
    const float3 acen_base = v3_scale(sun_dir, -1.0f);
    const float3 acen_side = v3_norm(v3_cross(acen_base, v3(0, 1, 0)));
    const float3 acen_up   = v3_norm(v3_cross(acen_side, acen_base));
    const float sep = 0.0061f; // ~0.35 degrees in radians
    add_star(v3_add(acen_base, v3_scale(acen_side, -sep * 0.5f)), 26.0f, v3(1.00f, 0.95f, 0.85f), 36.0f); // Alpha Cen A
    add_star(v3_add(acen_base, v3_scale(acen_side,  sep * 0.5f)), 18.0f, v3(1.00f, 0.86f, 0.70f), 18.0f); // Alpha Cen B

    // Proxima Centauri: a dim, cool red dwarf offset ~2.2 degrees from Alpha Cen AB.
    const float3 proxima_dir = v3_add(acen_base, v3_add(v3_scale(acen_side, 0.032f), v3_scale(acen_up, -0.022f)));
    add_star(proxima_dir, 2.2f, v3(1.00f, 0.50f, 0.28f), 0.95f);

    // --- ~45 bright navigator stars scattered around the sky ---
    for (uint32 k = 0; k < 45 && i < count; ++k)
    {
        const float z = rng.range(-1.0f, 1.0f);
        const float phi = rng.range(0.0f, 2.0f * kPi);
        const float rxy = sqrtf(fmaxf(0.0f, 1.0f - z * z));
        const float3 dir = v3(rxy * cosf(phi), z, rxy * sinf(phi));
        const float3 col = sample_spectral_color(rng);
        const float bright = rng.range(2.6f, 11.0f);
        const float radius = 2.4f + bright * 0.45f;
        add_star(dir, radius, col, bright);
    }

    // --- ~48,000 Milky Way band stars ---
    const uint32 mw_target = i + 48000;
    while (i < mw_target && i < count)
    {
        // Biased longitude: denser toward the galactic center (+gal_forward).
        float lon = rng.range(-kPi, kPi);
        if (rng.next_float() < 0.45f)
            lon *= rng.next_float(); // concentrate toward 0 (galactic center)

        // Tight Gaussian-like latitude spread around the galactic plane.
        const float u = (rng.next_float() + rng.next_float() + rng.next_float() - 1.5f) * 0.20f;
        const float lat = clampf(u, -1.2f, 1.2f);
        const float cl = cosf(lat);

        const float gx = cl * sinf(lon);
        const float gy = sinf(lat);
        const float gz = cl * cosf(lon);

        const float3 dir = v3_add(v3_add(v3_scale(gal_right, gx), v3_scale(gal_up, gy)),
                                  v3_scale(gal_forward, gz));

        // Power-law brightness: vast majority are faint, cold pinpoints.
        const float t = rng.next_float();
        const float bright = 0.13f + powf(t, 6.2f) * 3.8f;
        const float radius = clampf(0.95f + bright * 0.48f, 0.95f, 3.6f);

        // Milky Way stars skew slightly cooler blue-white on average.
        float3 col = sample_spectral_color(rng);
        if (rng.next_float() < 0.35f)
            col = v3(col.x * 0.90f, col.y * 0.95f, fminf(1.0f, col.z * 1.06f));

        add_star(dir, radius, col, bright);
    }

    // --- Remaining ~31,951 isotropic deep-field stars ---
    while (i < count)
    {
        const float z = rng.range(-1.0f, 1.0f);
        const float phi = rng.range(0.0f, 2.0f * kPi);
        const float rxy = sqrtf(fmaxf(0.0f, 1.0f - z * z));
        const float3 dir = v3(rxy * cosf(phi), z, rxy * sinf(phi));

        const float t = rng.next_float();
        const float bright = 0.13f + powf(t, 5.5f) * 4.5f;
        const float radius = clampf(0.95f + bright * 0.50f, 0.95f, 4.0f);
        add_star(dir, radius, sample_spectral_color(rng), bright);
    }
}

Span<byte> read_file(const char* path)
{
    FILE* file = fopen(path, "rb");
    if (!file)
    {
        fprintf(stderr, "Failed to open shader file: %s\n", path);
        return {};
    }
    fseek(file, 0, SEEK_END);
    const long size = ftell(file);
    fseek(file, 0, SEEK_SET);
    if (size <= 0)
    {
        fclose(file);
        return {};
    }
    byte* data = static_cast<byte*>(malloc(static_cast<size_t>(size)));
    if (!data || fread(data, 1, static_cast<size_t>(size), file) != static_cast<size_t>(size))
    {
        free(data);
        fclose(file);
        fprintf(stderr, "Failed to read shader file: %s\n", path);
        return {};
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
        out.x11_window = static_cast<unsigned long>(
            SDL_GetNumberProperty(props, SDL_PROP_WINDOW_X11_WINDOW_NUMBER, 0));
        return out.x11_window != 0;
    }
    fprintf(stderr, "SDL3 did not provide a Wayland or X11 window handle.\n");
    return false;
}

void log_gpu_error(const char* message, bool /*is_warning*/) noexcept
{
    fprintf(stderr, "[NoGraphicsAPI] %s\n", message);
}

PSO* create_fullscreen_pso(Device* device, const char* vert_path, const char* frag_path, int blend_mode, Format target_format)
{
    const Span<byte> vert = read_file(vert_path);
    const Span<byte> frag = read_file(frag_path);
    if (!vert.data || !frag.data)
    {
        free(vert.data);
        free(frag.data);
        return nullptr;
    }

    BlendState blend{};
    if (blend_mode == 1) // Additive (stars)
    {
        blend.enabled = true;
        blend.color = {.source = BlendFactor::one, .destination = BlendFactor::one, .operation = BlendOp::add};
        blend.alpha = {.source = BlendFactor::one, .destination = BlendFactor::one, .operation = BlendOp::add};
    }
    else if (blend_mode == 2) // Standard alpha (UI overlay)
    {
        blend.enabled = true;
        blend.color = {.source = BlendFactor::source_alpha, .destination = BlendFactor::one_minus_source_alpha, .operation = BlendOp::add};
        blend.alpha = {.source = BlendFactor::one, .destination = BlendFactor::one_minus_source_alpha, .operation = BlendOp::add};
    }

    PSO* pso = create_graphics_pso(device, {
        .vertex = {.code = {vert.data, vert.size}, .entry_point = "vertexMain"},
        .fragment = {.code = {frag.data, frag.size}, .entry_point = "fragmentMain"},
        .color_targets = {{.format = target_format, .blend = blend}},
        .rasterization = {.cull = CullMode::none},
    });
    free(frag.data);
    free(vert.data);
    return pso;
}

// Live Cloud Tunnel parameters controlled by the Tab slider panel.
struct TunnelParams
{
    float speed       = 51.9f;
    float roll_speed  = 0.185f;
    float wall_twist  = 0.028f;
    float curve_amp   = 1.20f;
    float smear_z     = 0.075f;
    float warp_amp    = 0.85f;
    float dark_cut    = 0.56f;
    float brightness  = 1.85f;
    float depth_fade  = 0.040f;
    float graze_soft  = 0.39f;
    float bg_stars    = 0.00f;
    float star_warp   = 0.00f;
    float radial_blur = 0.72f;
};

static const TunnelParams kDefaultPreset = {
    .speed       = 51.9f,
    .roll_speed  = 0.185f,
    .wall_twist  = 0.028f,
    .curve_amp   = 1.20f,
    .smear_z     = 0.075f,
    .warp_amp    = 0.85f,
    .dark_cut    = 0.56f,
    .brightness  = 1.85f,
    .depth_fade  = 0.040f,
    .graze_soft  = 0.39f,
    .bg_stars    = 0.00f,
    .star_warp   = 0.00f,
    .radial_blur = 0.72f,
};

static const TunnelParams kStarWhipPreset = {
    .speed       = 51.8f,
    .roll_speed  = 0.103f,
    .wall_twist  = 0.036f,
    .curve_amp   = 1.08f,
    .smear_z     = 0.141f,
    .warp_amp    = 0.28f,
    .dark_cut    = 0.78f,
    .brightness  = 1.51f,
    .depth_fade  = 0.031f,
    .graze_soft  = 0.62f,
    .bg_stars    = 0.40f,
    .star_warp   = 0.65f,
    .radial_blur = 0.55f,
};

static const TunnelParams kVortexPreset = {
    .speed       = 47.7f,
    .roll_speed  = 0.110f,
    .wall_twist  = 0.049f,
    .curve_amp   = 1.36f,
    .smear_z     = 0.063f,
    .warp_amp    = 1.37f,
    .dark_cut    = 0.32f,
    .brightness  = 1.05f,
    .depth_fade  = 0.061f,
    .graze_soft  = 0.71f,
    .bg_stars    = 0.00f,
    .star_warp   = 0.00f,
    .radial_blur = 0.00f,
};

static const TunnelParams kHyperWhipPreset = {
    .speed       = 63.6f,
    .roll_speed  = 0.276f,
    .wall_twist  = 0.060f,
    .curve_amp   = 1.94f,
    .smear_z     = 0.146f,
    .warp_amp    = 1.36f,
    .dark_cut    = 0.57f,
    .brightness  = 3.50f,
    .depth_fade  = 0.022f,
    .graze_soft  = 0.80f,
    .bg_stars    = 0.00f,
    .star_warp   = 0.00f,
    .radial_blur = 0.83f,
};

static const TunnelParams kMaelstromPreset = {
    .speed       = 28.2f,
    .roll_speed  = 0.350f,
    .wall_twist  = 0.035f,
    .curve_amp   = 2.50f,
    .smear_z     = 0.250f,
    .warp_amp    = 0.49f,
    .dark_cut    = 0.36f,
    .brightness  = 1.25f,
    .depth_fade  = 0.045f,
    .graze_soft  = 0.71f,
    .bg_stars    = 0.00f,
    .star_warp   = 0.00f,
    .radial_blur = 1.00f,
};

struct SliderDef
{
    const char* label;
    float TunnelParams::* member;
    float min_val;
    float max_val;
    const char* fmt;
};

static const SliderDef kSliders[] = {
    {"SPEED",      &TunnelParams::speed,      10.0f,  100.0f, "%.1f"},
    {"ROTATION",   &TunnelParams::roll_speed, 0.00f,  0.35f,  "%.3f"},
    {"WALL TWIST", &TunnelParams::wall_twist, 0.00f,  0.06f,  "%.3f"},
    {"CURVE",      &TunnelParams::curve_amp,  0.00f,  2.50f,  "%.2f"},
    {"SMEAR Z",    &TunnelParams::smear_z,    0.02f,  0.35f,  "%.3f"},
    {"WARP",       &TunnelParams::warp_amp,   0.00f,  1.60f,  "%.2f"},
    {"DARKNESS",   &TunnelParams::dark_cut,   0.25f,  0.85f,  "%.2f"},
    {"BRIGHTNESS", &TunnelParams::brightness, 0.40f,  3.50f,  "%.2f"},
    {"DEPTH FADE", &TunnelParams::depth_fade, 0.010f, 0.090f, "%.3f"},
    {"GRAZE SOFT", &TunnelParams::graze_soft, 0.00f,  0.80f,  "%.2f"},
    {"BG STARS",    &TunnelParams::bg_stars,    0.00f,  1.00f,  "%.2f"},
    {"STAR WARP",   &TunnelParams::star_warp,   0.00f,  1.00f,  "%.2f"},
    {"RADIAL BLUR", &TunnelParams::radial_blur, 0.00f,  1.00f,  "%.2f"},
};
constexpr int kSliderCount = int(sizeof(kSliders) / sizeof(kSliders[0]));

constexpr uint32 kMaxUiQuads = 2048;

constexpr float kPanelX = 20.0f;
constexpr float kPanelY = 14.0f;
constexpr float kPanelW = 310.0f;
constexpr float kSliderStartY = kPanelY + 42.0f;
constexpr float kSliderStepY  = 33.0f;
constexpr float kTrackX = kPanelX + 14.0f;
constexpr float kTrackW = kPanelW - 28.0f;
constexpr float kTrackH = 10.0f;
constexpr float kBtnY = kSliderStartY + float(kSliderCount) * kSliderStepY + 8.0f;
constexpr float kBtnH = 24.0f;
constexpr int   kBtnCount = 8;
constexpr int   kBtnRows  = 4;
constexpr float kPanelH = (kBtnY + kBtnH * float(kBtnRows) + 8.0f * float(kBtnRows - 1) + 14.0f) - kPanelY;

struct UiBuilder
{
    UiQuad* out;
    uint32  count;
    uint32  cap;

    void rect(float x, float y, float w, float h, float r, float g, float b, float a)
    {
        if (count >= cap) return;
        out[count++] = {
            .rect  = {.x = x, .y = y, .z = w, .w = h},
            .color = {.x = r, .y = g, .z = b, .w = a},
            .meta  = {.x = 0u, .y = 0u, .z = 0u, .w = 0u},
        };
    }

    void text(float x, float y, const char* s, float scale, float r, float g, float b, float a)
    {
        const float gw = 5.0f * scale;
        const float gh = 7.0f * scale;
        const float adv = 6.0f * scale;
        for (const char* p = s; *p; ++p)
        {
            if (count >= cap) return;
            if (*p != ' ')
            {
                out[count++] = {
                    .rect  = {.x = x, .y = y, .z = gw, .w = gh},
                    .color = {.x = r, .y = g, .z = b, .w = a},
                    .meta  = {.x = 1u, .y = uint32(static_cast<unsigned char>(*p)), .z = 0u, .w = 0u},
                };
            }
            x += adv;
        }
    }
};

void print_tunnel_params(const TunnelParams& p)
{
    printf("\n--- Tunnel Preset ---\n");
    printf("  SPEED      = %.1f\n", p.speed);
    printf("  ROTATION   = %.3f\n", p.roll_speed);
    printf("  WALL TWIST = %.3f\n", p.wall_twist);
    printf("  CURVE      = %.2f\n", p.curve_amp);
    printf("  SMEAR Z    = %.3f\n", p.smear_z);
    printf("  WARP       = %.2f\n", p.warp_amp);
    printf("  DARKNESS   = %.2f\n", p.dark_cut);
    printf("  BRIGHTNESS = %.2f\n", p.brightness);
    printf("  DEPTH FADE = %.3f\n", p.depth_fade);
    printf("  GRAZE SOFT = %.2f\n", p.graze_soft);
    printf("  BG STARS    = %.2f\n", p.bg_stars);
    printf("  STAR WARP   = %.2f\n", p.star_warp);
    printf("  RADIAL BLUR = %.2f\n", p.radial_blur);
    printf("---------------------\n");
    fflush(stdout);
}

bool point_in_rect(float px, float py, float rx, float ry, float rw, float rh)
{
    return px >= rx && px <= rx + rw && py >= ry && py <= ry + rh;
}

void get_button_rect(int idx, float& x, float& y, float& w, float& h)
{
    const float gap = 8.0f;
    w = (kTrackW - gap) * 0.5f;
    h = kBtnH;
    x = kTrackX + float(idx % 2) * (w + gap);
    y = kBtnY + float(idx / 2) * (h + gap);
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

    if (!SDL_Init(SDL_INIT_VIDEO))
    {
        fprintf(stderr, "SDL_Init failed: %s\n", SDL_GetError());
        return 1;
    }

    SDL_Window* window = SDL_CreateWindow(
        "Interstellar Starfield — Midway to Proxima Centauri",
        int(kInitialWidth), int(kInitialHeight),
        SDL_WINDOW_HIDDEN | SDL_WINDOW_FULLSCREEN | SDL_WINDOW_RESIZABLE | SDL_WINDOW_HIGH_PIXEL_DENSITY);
    if (!window)
    {
        fprintf(stderr, "SDL_CreateWindow failed: %s\n", SDL_GetError());
        SDL_Quit();
        return 1;
    }
    SDL_HideCursor();

    LinuxWindow native_window{};
    if (!get_linux_window(window, native_window))
    {
        SDL_DestroyWindow(window);
        SDL_Quit();
        return 1;
    }

    set_error_callback(log_gpu_error);
    Device* device = create_device({
        .window = &native_window,
        .swapchain_format = Format::bgra8_srgb,
    }).device;
    if (!device)
    {
        fprintf(stderr, "Failed to create NoGraphicsAPI device.\n");
        SDL_DestroyWindow(window);
        SDL_Quit();
        return 1;
    }

    const DeviceCaps& caps = get_device_caps(device);
    printf("Running on GPU: %s (%u stars)\n", caps.device_name, kStarCount);
    printf("Controls: Tab Panel | H/Enter HYPERSPACE | G Culture Energy Grid | J Jump style | 1-5 Presets | T Fractal/Cloud | [ / ] Speed | F fullscreen | Esc quit\n");

    PSO* sky_pso   = create_fullscreen_pso(device, STARFIELD_SKY_VERT_PATH,   STARFIELD_SKY_FRAG_PATH,   0, Format::rgba16_float);
    PSO* stars_pso = create_fullscreen_pso(device, STARFIELD_STARS_VERT_PATH, STARFIELD_STARS_FRAG_PATH, 1, Format::rgba16_float);
    PSO* post_pso  = create_fullscreen_pso(device, STARFIELD_POST_VERT_PATH,  STARFIELD_POST_FRAG_PATH,  0, Format::bgra8_srgb);
    PSO* ui_pso    = create_fullscreen_pso(device, STARFIELD_UI_VERT_PATH,    STARFIELD_UI_FRAG_PATH,    2, Format::bgra8_srgb);
    if (!sky_pso || !stars_pso || !post_pso || !ui_pso)
    {
        destroy_pso(ui_pso);
        destroy_pso(post_pso);
        destroy_pso(stars_pso);
        destroy_pso(sky_pso);
        destroy_device(device);
        SDL_DestroyWindow(window);
        SDL_Quit();
        return 1;
    }

    // Bindless descriptor heaps + offscreen HDR texture allocator for the radial blur pass.
    TextureDescriptorHeap* tex_desc_heap = create_texture_descriptor_heap(device, 1);
    SamplerDescriptorHeap* samp_desc_heap = create_sampler_descriptor_heap(device, 1);
    write_sampler_descriptor(samp_desc_heap, 0, {
        .min_filter = Filter::linear,
        .mag_filter = Filter::linear,
        .address_u = AddressMode::clamp_to_edge,
        .address_v = AddressMode::clamp_to_edge,
    });
    TextureHeap texture_heap = create_texture_heap(device, kTextureHeapSize);
    TextureAllocator texture_alloc(device, texture_heap, 8);
    PlacedTexture scene_tex{};
    RenderView* scene_view = nullptr;
    uint32x2 scene_extent{};

    // Build galactic plane basis and generate all 80,000 stars straight into GPU memory.
    float3 gal_right{}, gal_up{}, gal_forward{};
    build_galactic_basis(gal_right, gal_up, gal_forward);

    GpuHeap data_heap = create_gpu_heap(device, kDataHeapSize);
    BumpAllocator data_alloc(data_heap.range);
    const GpuCpuRange<byte> frame_ranges[2] = {
        data_alloc.allocate(4096),
        data_alloc.allocate(4096),
    };
    const GpuCpuRange<UiQuad> ui_ranges[2] = {
        data_alloc.allocate<UiQuad>(kMaxUiQuads),
        data_alloc.allocate<UiQuad>(kMaxUiQuads),
    };
    const GpuCpuRange<Star> star_mem = data_alloc.allocate<Star>(kStarCount);
    generate_stars(star_mem.cpu, kStarCount, gal_right, gal_up, gal_forward);

    TimelinePoint completion{.semaphore = create_timeline_semaphore(device)};
    CommandPool* pools[2] = {create_command_pool(device), create_command_pool(device)};

    // Camera state: starts gently gazing across the Milky Way toward Alpha/Proxima Centauri.
    float yaw   = 2.38f;
    float pitch = -0.10f;
    float fov_deg = 60.0f;
    float target_fov_deg = 60.0f;
    float yaw_vel = 0.0f;
    float pitch_vel = 0.0f;
    bool auto_drift = true;
    float drift_pause = 0.0f;
    bool dragging = false;
    bool fullscreen = true;

    // Live interactive slider panel state (hidden by default; press Tab to toggle).
    TunnelParams params = kDefaultPreset;
    bool panel_visible = false;
    int active_slider = -1;
    float mouse_px = 0.0f;
    float mouse_py = 0.0f;
    float cloud_cam_z = 0.0f;
    float cloud_roll  = 0.0f;

    // Warp state machine: press H or Enter to jump into hyperspace and back!
    enum class WarpPhase { Realspace, Stretching, Hyperspace, Reverting };
    WarpPhase warp_phase = WarpPhase::Realspace;
    float warp_phase_time = 0.0f;
    float tunnel_time = 0.0f;
    float stretch = 0.0f;
    float tunnel_mix = 0.0f;
    float flash = 0.0f;
    bool fractal_mode = false;
    float fractal_mix = 0.0f;
    bool grid_mode = false;
    float grid_mix = 0.0f;
    float grid_z = 0.0f;
    float grid_time = 0.0f;
    float speed_mult = 1.0f;
    bool fold_jump_style = true; // Default: understated Gravitational-Lens Fold Jump (J toggles classic SW)
    float fold_progress = 0.0f;
    float exit_progress = 0.0f;

    // One-shot random auto-jump into hyperspace (5 to 20 seconds AFTER the 2.45s launch fade).
    Rng auto_rng{.state = uint32(SDL_GetTicksNS() ^ 0x9E3779B9u) | 1u};
    const float auto_jump_delay = auto_rng.range(7.5f, 22.5f);
    bool auto_jump_pending = true;

    // Show the fullscreen window only after GPU init & star generation are 100% finished
    // so frame 0 opens cleanly on pure black with zero startup jank.
    SDL_ShowWindow(window);

    Uint64 prev_ticks = SDL_GetTicks();
    const Uint64 start_ticks = prev_ticks;
    float mouse_motion_accum = 0.0f;
    bool running = true;

    while (running)
    {
        if (g_signal_quit)
            break;

        const Uint64 now_ticks = SDL_GetTicks();
        const float dt = clampf(float(now_ticks - prev_ticks) * 0.001f, 0.0f, 0.05f);
        const float elapsed = float(now_ticks - start_ticks) * 0.001f;
        prev_ticks = now_ticks;

        // Convert logical SDL mouse coords -> pixel coords cleanly on HiDPI displays.
        int win_w = 1, win_h = 1, pix_w = 1, pix_h = 1;
        SDL_GetWindowSize(window, &win_w, &win_h);
        SDL_GetWindowSizeInPixels(window, &pix_w, &pix_h);
        const float dpi_x = float(pix_w) / float(win_w > 0 ? win_w : 1);
        const float dpi_y = float(pix_h) / float(win_h > 0 ? win_h : 1);

        auto update_slider_from_x = [&](int idx, float px)
        {
            const SliderDef& sd = kSliders[idx];
            const float norm = clampf((px - kTrackX) / kTrackW, 0.0f, 1.0f);
            params.*(sd.member) = sd.min_val + norm * (sd.max_val - sd.min_val);
        };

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

            // In screensaver mode, any input after a 1.5s grace period cleanly exits.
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
                        if (mouse_motion_accum > 24.0f)
                            running = false;
                    }
                }
                continue;
            }

            switch (event.type)
            {
            case SDL_EVENT_MOUSE_BUTTON_DOWN:
                if (event.button.button == SDL_BUTTON_LEFT)
                {
                    mouse_px = event.button.x * dpi_x;
                    mouse_py = event.button.y * dpi_y;
                    bool handled = false;

                    if (panel_visible && point_in_rect(mouse_px, mouse_py, kPanelX, kPanelY, kPanelW, kPanelH))
                    {
                        handled = true;
                        // Check sliders
                        for (int i = 0; i < kSliderCount; ++i)
                        {
                            const float sy = kSliderStartY + float(i) * kSliderStepY;
                            if (point_in_rect(mouse_px, mouse_py, kTrackX - 6.0f, sy + 12.0f, kTrackW + 12.0f, 24.0f))
                            {
                                active_slider = i;
                                update_slider_from_x(i, mouse_px);
                                break;
                            }
                        }
                        // Check buttons
                        if (active_slider < 0)
                        {
                            for (int b = 0; b < kBtnCount; ++b)
                            {
                                float bx, by, bw, bh;
                                get_button_rect(b, bx, by, bw, bh);
                                if (point_in_rect(mouse_px, mouse_py, bx, by, bw, bh))
                                {
                                    if (b == 0) // JUMP (H)
                                    {
                                        auto_jump_pending = false;
                                        if (warp_phase == WarpPhase::Realspace) { warp_phase = WarpPhase::Stretching; warp_phase_time = 0.0f; }
                                        else if (warp_phase == WarpPhase::Hyperspace) { warp_phase = WarpPhase::Reverting; warp_phase_time = 0.0f; yaw += 1.95f; pitch = clampf(-pitch * 0.5f + 0.12f, -1.1f, 1.1f); }
                                    }
                                    else if (b == 1) // FRACTAL (T)
                                    {
                                        fractal_mode = !fractal_mode;
                                        if (warp_phase == WarpPhase::Realspace && fractal_mode) { auto_jump_pending = false; warp_phase = WarpPhase::Stretching; warp_phase_time = 0.0f; }
                                    }
                                    else if (b == 2) // DEFAULT (1)
                                    {
                                        params = kDefaultPreset;
                                        speed_mult = 1.0f;
                                    }
                                    else if (b == 3) // STAR WHIP (2)
                                    {
                                        params = kStarWhipPreset;
                                        speed_mult = 1.0f;
                                    }
                                    else if (b == 4) // VORTEX (3)
                                    {
                                        params = kVortexPreset;
                                        speed_mult = 1.0f;
                                    }
                                    else if (b == 5) // HYPERWHIP (4)
                                    {
                                        params = kHyperWhipPreset;
                                        speed_mult = 1.0f;
                                    }
                                    else if (b == 6) // MAELSTROM (5)
                                    {
                                        params = kMaelstromPreset;
                                        speed_mult = 1.0f;
                                    }
                                    else if (b == 7) // PRINT
                                    {
                                        print_tunnel_params(params);
                                    }
                                    break;
                                }
                            }
                        }
                    }

                    if (!handled)
                        dragging = true;
                }
                break;
            case SDL_EVENT_MOUSE_BUTTON_UP:
                if (event.button.button == SDL_BUTTON_LEFT)
                {
                    dragging = false;
                    active_slider = -1;
                }
                break;
            case SDL_EVENT_MOUSE_MOTION:
                mouse_px = event.motion.x * dpi_x;
                mouse_py = event.motion.y * dpi_y;
                if (active_slider >= 0)
                {
                    update_slider_from_x(active_slider, mouse_px);
                }
                else if (dragging)
                {
                    const float sens = 0.0028f * (fov_deg / 60.0f);
                    yaw_vel   -= event.motion.xrel * sens * 24.0f;
                    pitch_vel -= event.motion.yrel * sens * 24.0f;
                }
                break;
            case SDL_EVENT_MOUSE_WHEEL:
                target_fov_deg = clampf(target_fov_deg - event.wheel.y * 5.0f, 15.0f, 95.0f);
                break;
            case SDL_EVENT_KEY_DOWN:
                if (event.key.key == SDLK_ESCAPE)
                    running = false;
                else if (event.key.key == SDLK_TAB)
                {
                    panel_visible = !panel_visible;
                    if (panel_visible) SDL_ShowCursor();
                    else SDL_HideCursor();
                }
                else if (event.key.key == SDLK_1)
                {
                    params = kDefaultPreset;
                    speed_mult = 1.0f;
                }
                else if (event.key.key == SDLK_2)
                {
                    params = kStarWhipPreset;
                    speed_mult = 1.0f;
                }
                else if (event.key.key == SDLK_3)
                {
                    params = kVortexPreset;
                    speed_mult = 1.0f;
                }
                else if (event.key.key == SDLK_4)
                {
                    params = kHyperWhipPreset;
                    speed_mult = 1.0f;
                }
                else if (event.key.key == SDLK_5)
                {
                    params = kMaelstromPreset;
                    speed_mult = 1.0f;
                }
                else if (event.key.key == SDLK_SPACE)
                    auto_drift = !auto_drift;
                else if (event.key.key == SDLK_H || event.key.key == SDLK_RETURN || event.key.key == SDLK_KP_ENTER)
                {
                    auto_jump_pending = false;
                    if (warp_phase == WarpPhase::Realspace)
                    {
                        warp_phase = WarpPhase::Stretching;
                        warp_phase_time = 0.0f;
                    }
                    else if (warp_phase == WarpPhase::Hyperspace)
                    {
                        warp_phase = WarpPhase::Reverting;
                        warp_phase_time = 0.0f;
                        // Emerge at a fresh heading across the galaxy!
                        yaw += 1.95f;
                        pitch = clampf(-pitch * 0.5f + 0.12f, -1.1f, 1.1f);
                    }
                }
                else if (event.key.key == SDLK_G)
                {
                    grid_mode = !grid_mode;
                    if (grid_mode)
                    {
                        fractal_mode = false;
                        auto_jump_pending = false;
                        // Level camera gently toward the infinite horizon between sea and stars.
                        yaw = 0.0f;
                        pitch = 0.02f;
                        yaw_vel = 0.0f;
                        pitch_vel = 0.0f;
                        if (warp_phase == WarpPhase::Realspace)
                        {
                            warp_phase = WarpPhase::Hyperspace;
                            warp_phase_time = 0.0f;
                        }
                    }
                    printf("Mode: %s\n", grid_mode ? "Culture Energy Grid" : "Hyperspace Tunnel");
                    fflush(stdout);
                }
                else if (event.key.key == SDLK_J)
                {
                    fold_jump_style = !fold_jump_style;
                    printf("Jump style: %s\n", fold_jump_style ? "Gravitational Fold" : "Star Wars Starlines");
                    fflush(stdout);
                }
                else if (event.key.key == SDLK_T)
                {
                    fractal_mode = !fractal_mode;
                    if (warp_phase == WarpPhase::Realspace && fractal_mode)
                    {
                        auto_jump_pending = false;
                        warp_phase = WarpPhase::Stretching;
                        warp_phase_time = 0.0f;
                    }
                }
                else if (event.key.key == SDLK_LEFTBRACKET)
                    speed_mult = clampf(speed_mult - 0.2f, 0.4f, 2.5f);
                else if (event.key.key == SDLK_RIGHTBRACKET)
                    speed_mult = clampf(speed_mult + 0.2f, 0.4f, 2.5f);
                else if (event.key.key == SDLK_R)
                {
                    yaw = 2.38f;
                    pitch = -0.10f;
                    yaw_vel = 0.0f;
                    pitch_vel = 0.0f;
                    target_fov_deg = 60.0f;
                }
                else if (event.key.key == SDLK_F || event.key.key == SDLK_F11)
                {
                    fullscreen = !fullscreen;
                    SDL_SetWindowFullscreen(window, fullscreen);
                }
                else if (event.key.key == SDLK_EQUALS || event.key.key == SDLK_KP_PLUS)
                    target_fov_deg = clampf(target_fov_deg - 5.0f, 15.0f, 95.0f);
                else if (event.key.key == SDLK_MINUS || event.key.key == SDLK_KP_MINUS)
                    target_fov_deg = clampf(target_fov_deg + 5.0f, 15.0f, 95.0f);
                break;
            default:
                break;
            }
        }
        if (!running)
            break;

        // Smooth keyboard panning (WASD / Arrows).
        const bool* keys = SDL_GetKeyboardState(nullptr);
        const float key_speed = 0.95f * (fov_deg / 60.0f);
        if (keys[SDL_SCANCODE_A] || keys[SDL_SCANCODE_LEFT])  yaw_vel   -= key_speed * dt * 8.0f;
        if (keys[SDL_SCANCODE_D] || keys[SDL_SCANCODE_RIGHT]) yaw_vel   += key_speed * dt * 8.0f;
        if (keys[SDL_SCANCODE_W] || keys[SDL_SCANCODE_UP])    pitch_vel += key_speed * dt * 8.0f;
        if (keys[SDL_SCANCODE_S] || keys[SDL_SCANCODE_DOWN])  pitch_vel -= key_speed * dt * 8.0f;

        // Weightless zero-G angular damping.
        yaw   += yaw_vel * dt;
        pitch += pitch_vel * dt;
        const float damp = expf(-dt * 5.0f);
        yaw_vel   *= damp;
        pitch_vel *= damp;

        // Serene slow auto-drift when idle in realspace (with a calm pause after exiting hyperspace).
        if (drift_pause > 0.0f)
            drift_pause = fmaxf(0.0f, drift_pause - dt);
        if (auto_drift && !dragging && warp_phase == WarpPhase::Realspace && drift_pause < 1.5f)
        {
            const float dg = clampf((1.5f - drift_pause) / 1.5f, 0.0f, 1.0f);
            const float ease = dg * dg * (3.0f - 2.0f * dg);
            yaw += dt * 0.022f * ease;
            pitch += sinf(elapsed * 0.07f) * dt * 0.008f * ease;
        }
        pitch = clampf(pitch, -1.48f, 1.48f);

        // One-shot auto-jump into hyperspace after the random startup delay.
        if (auto_jump_pending && warp_phase == WarpPhase::Realspace && elapsed >= auto_jump_delay)
        {
            warp_phase = WarpPhase::Stretching;
            warp_phase_time = 0.0f;
            auto_jump_pending = false;
        }

        // Advance hyperspace jump sequence.
        warp_phase_time += dt;
        float fov_kick = 0.0f;
        float shake = 0.0f;

        // Smooth morph between Cloud Tunnel (0) and Mandelbox Fractal Tunnel (1).
        const float target_fractal = fractal_mode ? 1.0f : 0.0f;
        fractal_mix += (target_fractal - fractal_mix) * (1.0f - expf(-dt * 3.2f));

        // Smooth morph into Iain M. Banks' Culture Energy Grid (toggle with G).
        const float target_grid = (grid_mode && warp_phase != WarpPhase::Realspace) ? 1.0f : 0.0f;
        grid_mix += (target_grid - grid_mix) * (1.0f - expf(-dt * 2.2f));
        if (grid_mix > 0.001f)
        {
            grid_time += dt;
            const float g_speed = (warp_phase == WarpPhase::Hyperspace)
                ? (10.0f + (params.speed - 10.0f) * clampf(warp_phase_time / 3.0f, 0.0f, 1.0f))
                : 14.0f;
            grid_z += dt * g_speed * 2.1f * speed_mult;
        }

        float speed_ramp = 0.0f;
        float effective_speed = 10.0f;
        float mote_mix = 0.0f;

        if (warp_phase == WarpPhase::Realspace)
        {
            stretch = 0.0f;
            tunnel_mix = 0.0f;
            flash = 0.0f;
            fold_progress = 0.0f;
            exit_progress = 0.0f;
        }
        else if (warp_phase == WarpPhase::Stretching)
        {
            if (fold_jump_style)
            {
                if (warp_phase_time < 1.4f)
                {
                    // Calm "course locked" pause: auto-drift stops and camera settles silently
                    // gazing at the destination before space begins to fold.
                    fold_progress = 0.0f;
                    exit_progress = 0.0f;
                    stretch = 0.0f;
                    flash = 0.0f;
                    tunnel_mix = 0.0f;
                    fov_kick = 0.0f;
                    shake = 0.0f;
                    mote_mix = 0.0f;
                    effective_speed = 0.0f;
                }
                else
                {
                    // Brisk distortion (~1.5s) -> tiny wispy tunnel grows (~3.3s) -> motes fade in.
                    const float p = clampf((warp_phase_time - 1.4f) / 4.8f, 0.0f, 1.0f);
                    fold_progress = fmaxf(p, 0.002f);
                    exit_progress = 0.0f;
                    stretch = 0.0f;
                    flash = 0.0f;
                    tunnel_mix = 1.0f;
                    tunnel_time += dt * speed_mult * 0.85f;
                    fov_kick = p * p * 10.0f;
                    shake = 0.0f;
                    const float sp = clampf((p - 0.32f) / 0.68f, 0.0f, 1.0f);
                    effective_speed = 5.5f + 10.5f * sp * sp;
                    const float ms = clampf((p - 0.85f) / 0.15f, 0.0f, 1.0f);
                    mote_mix = 0.35f * (ms * ms * (3.0f - 2.0f * ms));
                    if (p >= 1.0f)
                    {
                        warp_phase = WarpPhase::Hyperspace;
                        warp_phase_time = 0.0f;
                        fold_progress = 0.0f;
                    }
                }
            }
            else
            {
                // Classic Star Wars starline stretch + breach flash!
                const float p = clampf(warp_phase_time / 1.7f, 0.0f, 1.0f);
                fold_progress = 0.0f;
                exit_progress = 0.0f;
                stretch = p;
                fov_kick = p * p * 10.0f;
                shake = p * p * 0.006f;
                if (p > 0.78f)
                {
                    const float b = (p - 0.78f) / 0.22f;
                    tunnel_mix = b * b;
                    flash = sinf(b * kPi * 0.5f) * 1.1f;
                    tunnel_time += dt * speed_mult * (0.6f + b * 0.4f);
                }
                else
                {
                    tunnel_mix = 0.0f;
                    flash = 0.0f;
                }
                mote_mix = tunnel_mix;
                effective_speed = 10.0f;
                if (p >= 1.0f)
                {
                    warp_phase = WarpPhase::Hyperspace;
                    warp_phase_time = 0.0f;
                }
            }
        }
        else if (warp_phase == WarpPhase::Hyperspace)
        {
            // Smooth 3-second acceleration surge up to the preset speed!
            const float ramp_t = clampf(warp_phase_time / 3.0f, 0.0f, 1.0f);
            speed_ramp = ramp_t * ramp_t * (3.0f - 2.0f * ramp_t);
            const float start_spd = fold_jump_style ? 16.0f : 10.0f;
            effective_speed = start_spd + (params.speed - start_spd) * speed_ramp;

            stretch = 0.0f;
            fold_progress = 0.0f;
            exit_progress = 0.0f;
            tunnel_mix = 1.0f;
            tunnel_time += dt * speed_mult;
            flash = fold_jump_style ? 0.0f : (expf(-warp_phase_time * 3.8f) * 0.95f);
            fov_kick = 10.0f + 12.0f * speed_ramp + sinf(tunnel_time * 2.2f) * 1.2f * speed_ramp;
            shake = fold_jump_style ? 0.0f : (0.0014f + 0.0014f * speed_ramp);

            // Continue fading motes smoothly from 0.35 -> 1.0 over the first 0.9s inside the tunnel.
            const float mt = clampf(warp_phase_time / 0.9f, 0.0f, 1.0f);
            mote_mix = fold_jump_style ? (0.35f + 0.65f * (mt * mt * (3.0f - 2.0f * mt))) : 1.0f;
        }
        else // WarpPhase::Reverting
        {
            if (fold_jump_style)
            {
                // Forward plunge back into Realspace:
                //   Beat 1 (0.0 -> 0.30): speed drops dramatically, motes & blur fade out.
                //   Beat 2 (0.22 -> 1.0): a 3D Realspace portal opens ahead and expands past you.
                const float p = clampf(warp_phase_time / 3.8f, 0.0f, 1.0f);
                const float decel = powf(1.0f - p, 2.4f);
                fold_progress = 0.0f;
                exit_progress = fmaxf(p, 0.002f);
                tunnel_mix = 1.0f;
                stretch = 0.0f;
                flash = 0.0f;
                speed_ramp = decel;
                effective_speed = 6.0f + (params.speed - 6.0f) * decel;
                tunnel_time += dt * speed_mult * (0.18f + 0.82f * decel);
                fov_kick = 22.0f * powf(1.0f - p, 1.8f);
                shake = 0.0f;
                const float me = clampf(1.0f - p / 0.30f, 0.0f, 1.0f);
                mote_mix = me * me * (3.0f - 2.0f * me);
                if (p >= 0.998f)
                {
                    warp_phase = WarpPhase::Realspace;
                    warp_phase_time = 0.0f;
                    fold_progress = 0.0f;
                    exit_progress = 0.0f;
                    tunnel_mix = 0.0f;
                    fov_kick = 0.0f;
                    speed_ramp = 0.0f;
                    mote_mix = 0.0f;
                    drift_pause = 3.5f;
                }
            }
            else
            {
                const float p = clampf(warp_phase_time / 1.1f, 0.0f, 1.0f);
                fold_progress = 0.0f;
                exit_progress = 0.0f;
                if (p < 0.25f)
                {
                    const float b = p / 0.25f;
                    tunnel_mix = 1.0f - b;
                    stretch = 1.0f;
                    flash = sinf(b * kPi) * 0.95f;
                    tunnel_time += dt * speed_mult * (1.0f - b);
                    speed_ramp = 1.0f - b;
                    effective_speed = 10.0f + (params.speed - 10.0f) * speed_ramp;
                }
                else
                {
                    const float r = (p - 0.25f) / 0.75f;
                    tunnel_mix = 0.0f;
                    stretch = (1.0f - r) * (1.0f - r);
                    flash = 0.0f;
                    effective_speed = 10.0f;
                }
                mote_mix = tunnel_mix;
                fov_kick = (1.0f - p) * 20.0f;
                shake = (1.0f - p) * 0.004f;
                if (p >= 1.0f)
                {
                    warp_phase = WarpPhase::Realspace;
                    warp_phase_time = 0.0f;
                    drift_pause = 3.5f;
                }
            }
        }

        // Smoothly integrate tunnel position & roll so dragging sliders never jumps!
        const float active_tunnel_dt = (warp_phase == WarpPhase::Hyperspace) ? dt
                                     : (warp_phase == WarpPhase::Stretching && (tunnel_mix > 0.001f || fold_jump_style)) ? dt
                                     : (warp_phase == WarpPhase::Reverting && tunnel_mix > 0.001f) ? dt * (fold_jump_style ? 1.0f : tunnel_mix)
                                     : 0.0f;
        cloud_cam_z += active_tunnel_dt * effective_speed * speed_mult;
        cloud_roll  += active_tunnel_dt * params.roll_speed;

        // Smooth FOV zoom + dynamic hyperspace kick.
        fov_deg += (target_fov_deg - fov_deg) * (1.0f - expf(-dt * 8.0f));
        const float active_fov_deg = clampf(fov_deg + fov_kick, 15.0f, 112.0f);

        // Build camera orthonormal basis from yaw & pitch (+ subtle hyperdrive vibration).
        const float shake_y = sinf(elapsed * 53.0f) * shake;
        const float shake_p = cosf(elapsed * 47.0f) * shake * 0.75f;
        const float cp = cosf(pitch + shake_p), sp = sinf(pitch + shake_p);
        const float cy = cosf(yaw + shake_y),   sy = sinf(yaw + shake_y);
        const float3 cam_forward = v3_norm(v3(cp * sy, sp, cp * cy));
        const float3 world_up    = v3(0.0f, 1.0f, 0.0f);
        const float3 cam_right   = v3_norm(v3_cross(cam_forward, world_up));
        const float3 cam_up      = v3_norm(v3_cross(cam_right, cam_forward));

        if (completion.value >= 2)
            wait_timeline({.semaphore = completion.semaphore, .value = completion.value - 1});

        const uint64 slot = completion.value % 2;
        BumpAllocator frame_data(frame_ranges[slot], caps.root_alignment);
        CommandPool* pool = pools[slot];
        reset_command_pool(pool);
        CommandBuffer* cmd = begin_commands(pool);

        const SwapchainFrame frame = acquire(cmd);
        if (!frame.render_view)
        {
            end_commands(cmd);
            continue;
        }

        const float view_w = float(frame.extent.x);
        const float view_h = float(frame.extent.y);
        const float aspect = view_w / view_h;

        const GpuCpuRange<StarfieldRoot> root = frame_data.allocate_root<StarfieldRoot>();
        *root.cpu = {
            .stars        = star_mem.gpu,
            .star_count   = kStarCount,
            .tan_half_fov = tanf(active_fov_deg * 0.5f * kDegToRad),
            .cam_right    = {.x = cam_right.x,   .y = cam_right.y,   .z = cam_right.z,   .w = aspect},
            .cam_up       = {.x = cam_up.x,      .y = cam_up.y,      .z = cam_up.z,      .w = view_w},
            .cam_forward  = {.x = cam_forward.x, .y = cam_forward.y, .z = cam_forward.z, .w = view_h},
            .gal_right    = {.x = gal_right.x,   .y = gal_right.y,   .z = gal_right.z,   .w = elapsed},
            .gal_up       = {.x = gal_up.x,      .y = gal_up.y,      .z = gal_up.z,      .w = fractal_mix},
            .gal_forward  = {.x = gal_forward.x, .y = gal_forward.y, .z = gal_forward.z, .w = params.bg_stars},
            .warp_params  = {.x = stretch,       .y = tunnel_mix,    .z = flash,         .w = tunnel_time},
            .tunnel_p0    = {.x = params.star_warp,  .y = fold_progress,     .z = params.wall_twist, .w = params.curve_amp},
            .tunnel_p1    = {.x = params.smear_z,    .y = params.warp_amp,   .z = params.dark_cut,   .w = params.brightness},
            .tunnel_p2    = {.x = params.depth_fade, .y = params.graze_soft, .z = cloud_cam_z,       .w = cloud_roll},
            .grid_params  = {.x = grid_mix,          .y = grid_z,            .z = grid_time,         .w = exit_progress},
            .mote_params  = {.x = mote_mix,          .y = 0.0f,              .z = 0.0f,              .w = 0.0f},
        };

        // Build the live HUD slider panel quads straight into mapped GPU memory.
        UiBuilder ui{.out = ui_ranges[slot].cpu, .count = 0, .cap = kMaxUiQuads};
        if (panel_visible)
        {
            // Dark translucent glass backdrop + subtle border.
            ui.rect(kPanelX - 1.0f, kPanelY - 1.0f, kPanelW + 2.0f, kPanelH + 2.0f, 0.25f, 0.45f, 0.85f, 0.38f);
            ui.rect(kPanelX, kPanelY, kPanelW, kPanelH, 0.012f, 0.018f, 0.036f, 0.84f);
            ui.text(kPanelX + 14.0f, kPanelY + 14.0f, "TUNNEL CONTROLS (TAB)", 1.9f, 0.72f, 0.86f, 1.00f, 0.96f);
            ui.rect(kPanelX + 14.0f, kPanelY + 34.0f, kPanelW - 28.0f, 1.0f, 0.30f, 0.52f, 0.90f, 0.35f);

            for (int i = 0; i < kSliderCount; ++i)
            {
                const SliderDef& sd = kSliders[i];
                const float val = params.*(sd.member);
                const float norm = clampf((val - sd.min_val) / (sd.max_val - sd.min_val), 0.0f, 1.0f);
                const float sy = kSliderStartY + float(i) * kSliderStepY;

                // Label + live numeric readout.
                ui.text(kTrackX, sy, sd.label, 1.65f, 0.76f, 0.83f, 0.95f, 0.92f);
                char val_buf[24];
                snprintf(val_buf, sizeof(val_buf), sd.fmt, val);
                const float val_w = float(strlen(val_buf)) * 6.0f * 1.65f;
                ui.text(kTrackX + kTrackW - val_w, sy, val_buf, 1.65f, 0.55f, 0.82f, 1.00f, 0.98f);

                // Track + filled progress bar + draggable thumb.
                const float ty = sy + 18.0f;
                ui.rect(kTrackX, ty, kTrackW, kTrackH, 0.06f, 0.09f, 0.16f, 0.95f);
                const float fill_w = kTrackW * norm;
                if (fill_w > 1.0f)
                    ui.rect(kTrackX, ty, fill_w, kTrackH, 0.14f, 0.46f, 0.96f, 0.95f);
                const bool is_active = (active_slider == i);
                const float thumb_x = kTrackX + fill_w - 5.0f;
                ui.rect(thumb_x, ty - 4.0f, 10.0f, kTrackH + 8.0f,
                        is_active ? 1.00f : 0.82f,
                        is_active ? 1.00f : 0.92f,
                        1.00f, 1.00f);
            }

            const char* btn_labels[kBtnCount] = {
                (warp_phase == WarpPhase::Realspace) ? "JUMP (H)" : "EXIT (H)",
                fractal_mode ? "CLOUD (T)" : "FRACTAL (T)",
                "DEFAULT (1)",
                "STAR WHIP (2)",
                "VORTEX (3)",
                "HYPERWHIP (4)",
                "MAELSTROM (5)",
                "PRINT",
            };
            for (int b = 0; b < kBtnCount; ++b)
            {
                float bx, by, bw, bh;
                get_button_rect(b, bx, by, bw, bh);
                const bool hovered = point_in_rect(mouse_px, mouse_py, bx, by, bw, bh);
                const bool highlight = (b == 1 && fractal_mode) || (b == 0 && warp_phase != WarpPhase::Realspace);
                if (highlight)
                    ui.rect(bx, by, bw, bh, hovered ? 0.24f : 0.16f, hovered ? 0.56f : 0.42f, 0.98f, 0.92f);
                else
                    ui.rect(bx, by, bw, bh, hovered ? 0.14f : 0.07f, hovered ? 0.22f : 0.11f, hovered ? 0.36f : 0.20f, 0.92f);
                const float lw = float(strlen(btn_labels[b])) * 6.0f * 1.45f;
                ui.text(bx + (bw - lw) * 0.5f, by + 7.5f, btn_labels[b], 1.45f, 0.92f, 0.96f, 1.00f, 1.00f);
            }
        }

        // Allocate/resize the offscreen HDR scene render target for the radial blur pass.
        if (frame.extent.x != scene_extent.x || frame.extent.y != scene_extent.y)
        {
            if (scene_tex.texture)
                wait_timeline(completion);
            destroy_render_view(scene_view);
            texture_alloc.free(scene_tex);
            scene_tex = texture_alloc.allocate({
                .extent = {.x = frame.extent.x, .y = frame.extent.y, .z = 1},
                .format = Format::rgba16_float,
                .usage = TextureUsage::color_attachment | TextureUsage::sampled,
            });
            initialize_texture(cmd, scene_tex.texture);
            scene_view = create_render_view(scene_tex.texture);
            write_texture_descriptor(tex_desc_heap, 0, scene_tex.texture, TextureDescriptorType::sampled);
            scene_extent = frame.extent;
        }

        // Transition offscreen HDR target back to color write before rendering Pass 1.
        barrier(cmd,
                Stage::fragment, Access::shader_read,
                Stage::color_output, Access::color_write);

        // Pass 1 (offscreen HDR): deep space void / hyperspace tunnels + 80,000 stars.
        begin_render_pass(cmd, {
            .colors = {{
                .render_view = scene_view,
                .load = LoadOp::clear,
                .clear = {.x = 0.0f, .y = 0.0f, .z = 0.0f, .w = 1.0f},
            }},
        });
        bind_pso(cmd, sky_pso);
        draw(cmd, root.gpu, 3);
        bind_pso(cmd, stars_pso);
        draw(cmd, root.gpu, kStarCount * 6);
        end_render_pass(cmd);

        // Make Pass 1 color writes visible to the radial blur shader read.
        barrier(cmd,
                Stage::color_output, Access::color_write,
                Stage::fragment, Access::shader_read);

        // Pass 2 (swapchain): vignetted radial motion blur + crisp UI overlay.
        begin_render_pass(cmd, {
            .colors = {{
                .render_view = frame.render_view,
                .load = LoadOp::clear,
                .clear = {.x = 0.0f, .y = 0.0f, .z = 0.0f, .w = 1.0f},
            }},
        });

        set_texture_descriptor_heap(cmd, tex_desc_heap);
        set_sampler_descriptor_heap(cmd, samp_desc_heap);
        // Smooth launch fade-in from pure black:
        //   0.00 - 0.25s: hold pure black while compositor settles the fullscreen window
        //   0.25 - 2.45s: silky 2.2s smoothstep fade-in of the starfield
        float scene_fade = 1.0f;
        if (elapsed < 0.25f)
        {
            scene_fade = 0.0f;
        }
        else if (elapsed < 2.45f)
        {
            const float f = clampf((elapsed - 0.25f) / 2.2f, 0.0f, 1.0f);
            scene_fade = f * f * (3.0f - 2.0f * f);
        }

        // Keep the starfield 100% razor-sharp while approaching the 3D wormhole mouth!
        // Only ramp radial blur in once the tunnel walls actually swallow the screen.
        float blur_ramp = 0.0f;
        if (warp_phase == WarpPhase::Hyperspace)
            blur_ramp = 0.25f + 0.75f * speed_ramp;
        else if (warp_phase == WarpPhase::Stretching && fold_jump_style)
            blur_ramp = clampf((fold_progress - 0.78f) / 0.22f, 0.0f, 1.0f) * 0.25f;
        else if (warp_phase == WarpPhase::Reverting && fold_jump_style)
            blur_ramp = powf(clampf(1.0f - exit_progress / 0.40f, 0.0f, 1.0f), 1.5f);
        else
            blur_ramp = 1.0f;

        const GpuCpuRange<PostRoot> post_root = frame_data.allocate_root<PostRoot>();
        *post_root.cpu = {
            .blur_strength = params.radial_blur * fmaxf(tunnel_mix * blur_ramp, stretch * 0.65f) * (1.0f - grid_mix * 0.85f),
            .aspect        = aspect,
            .fade          = scene_fade,
            .pad1          = 0.0f,
        };
        bind_pso(cmd, post_pso);
        draw(cmd, post_root.gpu, 3);

        // Live interactive slider panel overlay (drawn AFTER blur so text stays razor-sharp).
        if (panel_visible && ui.count > 0)
        {
            const GpuCpuRange<UiRoot> ui_root = frame_data.allocate_root<UiRoot>();
            *ui_root.cpu = {
                .quads      = ui_ranges[slot].gpu,
                .quad_count = ui.count,
                .view_w     = view_w,
                .view_h     = view_h,
                .pad        = {},
            };
            bind_pso(cmd, ui_pso);
            draw(cmd, ui_root.gpu, ui.count * 6);
        }

        end_render_pass(cmd);
        end_commands(cmd);

        completion.value++;
        submit_and_present(device, {.commands = {cmd}, .completion = completion});
    }

    wait_idle(device);
    destroy_command_pool(pools[1]);
    destroy_command_pool(pools[0]);
    destroy_timeline_semaphore(completion.semaphore);
    destroy_pso(ui_pso);
    destroy_pso(post_pso);
    destroy_pso(stars_pso);
    destroy_pso(sky_pso);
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
