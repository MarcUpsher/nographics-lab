// Spinning Cube — a minimal, beginner-friendly NoGraphicsAPI (C++20 + Slang) demo.
//
// If you're coming from BASIC or Turbo Pascal, think of this program in four parts:
//   1. Open a window (using SDL3, which handles Wayland and X11 for us).
//   2. Hand the window to NoGraphicsAPI and load our compiled Slang shader.
//   3. Upload the cube's 36 corners (6 faces * 2 triangles * 3 corners) to GPU memory.
//   4. Loop every frame: rotate the cube, point the GPU at the data, draw!

#include "cube_shared.h"

#include <NoGraphicsAPI/NoGraphicsAPI.hpp>
#include <NoGraphicsAPIUtility/bump_allocator.hpp>
#include <NoGraphicsAPIUtility/math.hpp>
#include <NoGraphicsAPIUtility/texture_allocator.hpp>

#include <SDL3/SDL.h>

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

using namespace gpu;

namespace {

constexpr uint32 kInitialWidth = 800;
constexpr uint32 kInitialHeight = 600;
constexpr uint64 kDataHeapSize = 1024 * 1024;          // 1 MB for vertices + per-frame root args
constexpr uint64 kTextureHeapSize = 64 * 1024 * 1024;  // 64 MB for the depth buffer

// Helper: define one square face of the cube out of two triangles (6 vertices).
// Passing a normal and color keeps the geometry table easy to read.
constexpr CubeVertex make_vertex(float x, float y, float z,
                                 float nx, float ny, float nz,
                                 float r, float g, float b)
{
    return {
        .position = {.x = x, .y = y, .z = z, .w = 1.0f},
        .normal   = {.x = nx, .y = ny, .z = nz, .w = 0.0f},
        .color    = {.x = r, .y = g, .z = b, .w = 1.0f},
    };
}

// 36 vertices: 6 faces, each with its own color (no external texture files needed).
// Winding order is counter-clockwise when viewed from outside each face.
constexpr CubeVertex kCubeVertices[36] = {
    // Front (+Z) — Coral red
    make_vertex(-1, -1,  1,  0,  0,  1,  0.95f, 0.35f, 0.35f),
    make_vertex( 1, -1,  1,  0,  0,  1,  0.95f, 0.35f, 0.35f),
    make_vertex( 1,  1,  1,  0,  0,  1,  0.95f, 0.35f, 0.35f),
    make_vertex(-1, -1,  1,  0,  0,  1,  0.95f, 0.35f, 0.35f),
    make_vertex( 1,  1,  1,  0,  0,  1,  0.95f, 0.35f, 0.35f),
    make_vertex(-1,  1,  1,  0,  0,  1,  0.95f, 0.35f, 0.35f),

    // Back (-Z) — Teal
    make_vertex( 1, -1, -1,  0,  0, -1,  0.20f, 0.78f, 0.75f),
    make_vertex(-1, -1, -1,  0,  0, -1,  0.20f, 0.78f, 0.75f),
    make_vertex(-1,  1, -1,  0,  0, -1,  0.20f, 0.78f, 0.75f),
    make_vertex( 1, -1, -1,  0,  0, -1,  0.20f, 0.78f, 0.75f),
    make_vertex(-1,  1, -1,  0,  0, -1,  0.20f, 0.78f, 0.75f),
    make_vertex( 1,  1, -1,  0,  0, -1,  0.20f, 0.78f, 0.75f),

    // Right (+X) — Amber gold
    make_vertex( 1, -1,  1,  1,  0,  0,  0.98f, 0.75f, 0.22f),
    make_vertex( 1, -1, -1,  1,  0,  0,  0.98f, 0.75f, 0.22f),
    make_vertex( 1,  1, -1,  1,  0,  0,  0.98f, 0.75f, 0.22f),
    make_vertex( 1, -1,  1,  1,  0,  0,  0.98f, 0.75f, 0.22f),
    make_vertex( 1,  1, -1,  1,  0,  0,  0.98f, 0.75f, 0.22f),
    make_vertex( 1,  1,  1,  1,  0,  0,  0.98f, 0.75f, 0.22f),

    // Left (-X) — Electric blue
    make_vertex(-1, -1, -1, -1,  0,  0,  0.28f, 0.56f, 0.96f),
    make_vertex(-1, -1,  1, -1,  0,  0,  0.28f, 0.56f, 0.96f),
    make_vertex(-1,  1,  1, -1,  0,  0,  0.28f, 0.56f, 0.96f),
    make_vertex(-1, -1, -1, -1,  0,  0,  0.28f, 0.56f, 0.96f),
    make_vertex(-1,  1,  1, -1,  0,  0,  0.28f, 0.56f, 0.96f),
    make_vertex(-1,  1, -1, -1,  0,  0,  0.28f, 0.56f, 0.96f),

    // Top (+Y) — Mint green
    make_vertex(-1,  1,  1,  0,  1,  0,  0.38f, 0.88f, 0.48f),
    make_vertex( 1,  1,  1,  0,  1,  0,  0.38f, 0.88f, 0.48f),
    make_vertex( 1,  1, -1,  0,  1,  0,  0.38f, 0.88f, 0.48f),
    make_vertex(-1,  1,  1,  0,  1,  0,  0.38f, 0.88f, 0.48f),
    make_vertex( 1,  1, -1,  0,  1,  0,  0.38f, 0.88f, 0.48f),
    make_vertex(-1,  1, -1,  0,  1,  0,  0.38f, 0.88f, 0.48f),

    // Bottom (-Y) — Violet
    make_vertex(-1, -1, -1,  0, -1,  0,  0.68f, 0.40f, 0.95f),
    make_vertex( 1, -1, -1,  0, -1,  0,  0.68f, 0.40f, 0.95f),
    make_vertex( 1, -1,  1,  0, -1,  0,  0.68f, 0.40f, 0.95f),
    make_vertex(-1, -1, -1,  0, -1,  0,  0.68f, 0.40f, 0.95f),
    make_vertex( 1, -1,  1,  0, -1,  0,  0.68f, 0.40f, 0.95f),
    make_vertex(-1, -1,  1,  0, -1,  0,  0.68f, 0.40f, 0.95f),
};

// Simple file loader for the compiled .shader files.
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

// Fill NoGraphicsAPI's LinuxWindow struct from an SDL3 window (Wayland or X11).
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

} // namespace

int main()
{
    // --- 1. Open a window with SDL3 ---
    if (!SDL_Init(SDL_INIT_VIDEO))
    {
        fprintf(stderr, "SDL_Init failed: %s\n", SDL_GetError());
        return 1;
    }

    SDL_Window* window = SDL_CreateWindow(
        "NoGraphicsAPI - Spinning Cube (Esc to quit)",
        int(kInitialWidth), int(kInitialHeight),
        SDL_WINDOW_RESIZABLE | SDL_WINDOW_HIGH_PIXEL_DENSITY);
    if (!window)
    {
        fprintf(stderr, "SDL_CreateWindow failed: %s\n", SDL_GetError());
        SDL_Quit();
        return 1;
    }

    LinuxWindow native_window{};
    if (!get_linux_window(window, native_window))
    {
        SDL_DestroyWindow(window);
        SDL_Quit();
        return 1;
    }

    // --- 2. Create the NoGraphicsAPI GPU device ---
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
    printf("Running on GPU: %s\n", caps.device_name);

    // Load our compiled Slang shaders and create the graphics pipeline (PSO).
    const Span<byte> vert_code = read_file(SPINNING_CUBE_VERTEX_SHADER_PATH);
    const Span<byte> frag_code = read_file(SPINNING_CUBE_FRAGMENT_SHADER_PATH);
    if (!vert_code.data || !frag_code.data)
    {
        free(vert_code.data);
        free(frag_code.data);
        destroy_device(device);
        SDL_DestroyWindow(window);
        SDL_Quit();
        return 1;
    }

    PSO* cube_pso = create_graphics_pso(device, {
        .vertex = {.code = {vert_code.data, vert_code.size}, .entry_point = "vertexMain"},
        .fragment = {.code = {frag_code.data, frag_code.size}, .entry_point = "fragmentMain"},
        .color_targets = {{.format = Format::bgra8_srgb}},
        .depth_format = Format::d32_float,
        .rasterization = {.cull = CullMode::counter_clockwise},
    });
    free(frag_code.data);
    free(vert_code.data);
    if (!cube_pso)
    {
        fprintf(stderr, "Failed to create graphics PSO.\n");
        destroy_device(device);
        SDL_DestroyWindow(window);
        SDL_Quit();
        return 1;
    }

    // --- 3. Allocate GPU memory and copy our cube vertices directly into it ---
    // A mapped GPU heap gives us BOTH a CPU pointer (to write to) and a GPU pointer (for shaders).
    GpuHeap data_heap = create_gpu_heap(device, kDataHeapSize);
    BumpAllocator data_alloc(data_heap.range);

    // Two small per-frame scratch buffers (double-buffering: GPU reads frame N while CPU writes N+1).
    const GpuCpuRange<byte> frame_ranges[2] = {
        data_alloc.allocate(4096),
        data_alloc.allocate(4096),
    };

    // Allocate space for our 36 cube vertices and copy them straight in with memcpy!
    const GpuCpuRange<CubeVertex> vertex_mem = data_alloc.allocate<CubeVertex>(36);
    memcpy(vertex_mem.cpu, kCubeVertices, sizeof(kCubeVertices));

    // Texture heap for the depth buffer (so closer cube faces hide farther ones).
    TextureHeap texture_heap = create_texture_heap(device, kTextureHeapSize);
    TextureAllocator texture_alloc(device, texture_heap, 8);
    PlacedTexture depth{};
    RenderView* depth_view = nullptr;
    uint32x2 depth_extent{};

    // Synchronization objects: timeline semaphore + two command pools (one per in-flight frame).
    TimelinePoint completion{.semaphore = create_timeline_semaphore(device)};
    CommandPool* pools[2] = {create_command_pool(device), create_command_pool(device)};

    // Fixed camera sitting slightly above and back, looking at the origin (0, 0, 0).
    const float4x4 view = math::look_at_rh(
        {.x = 0.0f, .y = 1.8f, .z = 5.2f},
        {.x = 0.0f, .y = 0.0f, .z = 0.0f},
        {.x = 0.0f, .y = 1.0f, .z = 0.0f});

    // --- 4. Main animation loop ---
    const Uint64 start_ticks = SDL_GetTicks();
    bool running = true;

    while (running)
    {
        // Handle window close, Escape key, and resizes.
        SDL_Event event;
        while (SDL_PollEvent(&event))
        {
            if (event.type == SDL_EVENT_QUIT)
                running = false;
            else if (event.type == SDL_EVENT_KEY_DOWN && event.key.key == SDLK_ESCAPE)
                running = false;
            else if (event.type == SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED)
            {
                native_window.extent = {
                    .x = uint32(event.window.data1 > 0 ? event.window.data1 : 1),
                    .y = uint32(event.window.data2 > 0 ? event.window.data2 : 1),
                };
            }
        }
        if (!running)
            break;

        // Wait until the older of our two in-flight frames has finished on the GPU.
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

        // Recreate the depth buffer whenever the window is resized.
        if (frame.extent.x != depth_extent.x || frame.extent.y != depth_extent.y)
        {
            if (depth.texture)
                wait_timeline(completion);
            destroy_render_view(depth_view);
            texture_alloc.free(depth);
            depth = texture_alloc.allocate({
                .extent = {.x = frame.extent.x, .y = frame.extent.y, .z = 1},
                .format = Format::d32_float,
                .usage = TextureUsage::depth_stencil_attachment,
            });
            initialize_texture(cmd, depth.texture);
            depth_view = create_render_view(depth.texture);
            depth_extent = frame.extent;
        }

        // Compute the cube's rotation angles from elapsed wall-clock time (seconds).
        const float t = float(SDL_GetTicks() - start_ticks) * 0.001f;
        const float4x4 model = math::rotation_y(t * 0.9f) * math::rotation_x(t * 0.55f);

        // Perspective camera lens (flip Y for Vulkan screen coordinates).
        float4x4 proj = math::perspective_rh_zo(
            45.0f * math::pi / 180.0f,
            float(frame.extent.x) / float(frame.extent.y),
            0.1f, 100.0f);
        proj.rows[1].y = -proj.rows[1].y;

        // Fill our per-draw root struct using its CPU pointer...
        const GpuCpuRange<CubeRootArguments> root = frame_data.allocate_root<CubeRootArguments>();
        *root.cpu = {
            .vertices = vertex_mem.gpu,
            .padding = {},
            .mvp = proj * view * model,
            .model = model,
        };

        // Ensure previous depth writes are visible before clearing.
        barrier(cmd,
                Stage::depth_stencil_tests, Access::depth_stencil_write,
                Stage::depth_stencil_tests, Access::depth_stencil_write);

        // Clear background to deep space navy and draw the cube!
        begin_render_pass(cmd, {
            .colors = {{
                .render_view = frame.render_view,
                .load = LoadOp::clear,
                .clear = {.x = 0.04f, .y = 0.05f, .z = 0.10f, .w = 1.0f},
            }},
            .depth = {
                .render_view = depth_view,
                .load = LoadOp::clear,
                .store = StoreOp::discard,
            },
        });

        set_depth_stencil(cmd, {.depth_test = true, .depth_write = true});
        bind_pso(cmd, cube_pso);
        // ...and hand the GPU pointer to draw()! That's the entire draw call.
        draw(cmd, root.gpu, 36);

        end_render_pass(cmd);
        end_commands(cmd);

        completion.value++;
        submit_and_present(device, {.commands = {cmd}, .completion = completion});
    }

    // --- 5. Clean shutdown ---
    wait_idle(device);
    destroy_command_pool(pools[1]);
    destroy_command_pool(pools[0]);
    destroy_timeline_semaphore(completion.semaphore);
    destroy_pso(cube_pso);
    destroy_render_view(depth_view);
    texture_alloc.free(depth);
    destroy_texture_heap(texture_heap);
    destroy_gpu_heap(data_heap);
    destroy_device(device);
    SDL_DestroyWindow(window);
    SDL_Quit();
    return 0;
}
