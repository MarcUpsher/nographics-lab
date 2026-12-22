#pragma once

// Shared C++20 / Slang structs for the lightweight in-app HUD slider panel.
// Zero external dependencies, zero font textures — rendered straight via GPU pointers.

#include <NoGraphicsAPIUtility/shader_types.h>

struct UiQuad
{
    float4 rect;  // x, y, w, h in pixels from top-left
    float4 color; // r, g, b, a (linear-ish UI color)
    uint4  meta;  // x = kind (0=rounded rect, 1=5x7 glyph), y = ASCII char code
};

struct UiRoot
{
    UiQuad* quads;     // 64-bit GPU pointer to our per-frame quad array
    uint32 quad_count;
    float  view_w;
    float  view_h;
    uint32 pad[3];
};

#if !defined(__SLANG__)
static_assert(sizeof(UiQuad) == 48);
static_assert(sizeof(UiRoot) == 32);
#endif
