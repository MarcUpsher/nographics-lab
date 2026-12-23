#pragma once

// Shared C++20 / Slang structs for the true-3D FTL Galaxy flight simulation.
// World units are literal light-years (ly); Phase 1 assumes Euclidean flight (c -> infinity).

#include <NoGraphicsAPIUtility/shader_types.h>

struct Star3D
{
    float4 pos_lum;    // xyz = 3D position in light-years, w = intrinsic luminosity L
    float4 color_seed; // rgb = linear spectral tint,       w = size/seed in [0..1]
};

struct GenRoot
{
    Star3D* stars;
    uint32  star_count;
    uint32  seed;
    float   pad0;
    float   pad1;
};

struct FtlRoot
{
    Star3D* stars;
    uint32  star_count;
    float   tan_half_fov;

    float4 cam_pos;     // xyz = camera position in ly,      w = elapsed time (sec)
    float4 cam_right;   // xyz = camera right,               w = aspect ratio (width / height)
    float4 cam_up;      // xyz = camera up,                  w = viewport width in pixels
    float4 cam_forward; // xyz = camera forward,             w = viewport height in pixels
    float4 cam_vel;     // xyz = camera velocity (ly/s),     w = shutter_dt (sec, 0 when streaks off)
    float4 params;      // x = exposure, y = fade [0..1], z = speed_ly_s, w = streaks_enabled (0/1)
};

struct BloomRoot
{
    uint32 src_tex_idx;
    float  inv_src_w;
    float  inv_src_h;
    float  param0; // downsample: threshold; upsample: filter_radius; composite: bloom_strength
    float  param1; // composite: bloom_mix
    float  param2; // composite: fade
    float  pad0;
    float  pad1;
};

#if !defined(__SLANG__)
static_assert(sizeof(Star3D) == 32);
static_assert(sizeof(GenRoot) == 24);
static_assert(sizeof(FtlRoot) == 112);
static_assert(sizeof(BloomRoot) == 32);
#endif
