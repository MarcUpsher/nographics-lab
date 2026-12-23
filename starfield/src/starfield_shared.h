#pragma once

// Shared C++20 / Slang header for the interstellar starfield.
// Both the CPU (main.cpp) and the GPU shaders (sky.slang, stars.slang) include
// this file so they agree on the exact byte layout in GPU memory.

#include <NoGraphicsAPIUtility/shader_types.h>

// One star on the celestial sphere (32 bytes).
struct Star
{
    float4 direction_and_size;   // xyz = unit direction, w = base pixel radius
    float4 color_and_brightness; // rgb = linear spectral color, w = linear HDR intensity
};

// Single root struct passed by 64-bit GPU pointer to both the sky and star passes.
struct StarfieldRoot
{
    Star* stars;          // 64-bit GPU pointer to our 80,000-star array
    uint32 star_count;    // Total number of stars in the array
    float tan_half_fov;   // tan(vertical_fov / 2)

    float4 cam_right;     // xyz = camera right basis,   w = aspect ratio (width / height)
    float4 cam_up;        // xyz = camera up basis,      w = viewport width in pixels
    float4 cam_forward;   // xyz = camera forward basis, w = viewport height in pixels

    float4 gal_right;     // xyz = galactic plane X,     w = elapsed time in seconds
    float4 gal_up;        // xyz = galactic north pole,  w = fractal_mix [0=cloud, 1=fractal]
    float4 gal_forward;   // xyz = galactic center dir,  w = bg_stars [0..1] (starfield in hyperspace)

    float4 warp_params;   // x = stretch [0..1], y = tunnel_mix [0..1], z = flash [0..1], w = tunnel_time

    // Live interactive Cloud Tunnel controls (adjustable with the Tab slider panel).
    float4 tunnel_p0;     // x = star_warp [0..1], y = fold_progress [0..1], z = wall_twist, w = curve_amp
    float4 tunnel_p1;     // x = smear_z, y = warp_amp, z = dark_cut, w = brightness
    float4 tunnel_p2;     // x = depth_fade, y = graze_soft, z = integrated_cam_z, w = integrated_roll
    float4 grid_params;   // x = grid_mix [0..1], y = grid_z, z = grid_time, w = exit_progress [0..1]
    float4 mote_params;   // x = mote_mix [0..1], y/z/w = unused
};

#if !defined(__SLANG__)
static_assert(sizeof(Star) == 32);
static_assert(sizeof(StarfieldRoot) == 208);
#endif
