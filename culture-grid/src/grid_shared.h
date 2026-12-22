#pragma once

// Shared C++20 / Slang structs for the standalone Culture Energy Grid visualization.
// Zero wormhole code, zero radial blue blur, zero tunnel rotation.

#include <NoGraphicsAPIUtility/shader_types.h>

struct Star
{
    float4 direction_and_size;   // xyz = unit direction on upper celestial vault, w = pixel radius
    float4 color_and_brightness; // rgb = linear spectral tint, w = linear HDR brightness
};

struct GridRoot
{
    Star* stars;          // 64-bit GPU pointer to our 60,000-star array
    uint32 star_count;
    float tan_half_fov;

    float4 cam_right;     // xyz = camera right,   w = aspect ratio (width / height)
    float4 cam_up;        // xyz = camera up,      w = viewport width in pixels
    float4 cam_forward;   // xyz = camera forward, w = viewport height in pixels

    float4 sim_params;    // x = travel_z, y = time_sec, z = altitude, w = fade [0..1]
    float4 gal_up;        // xyz = tilted galactic north pole for subtle Milky Way above horizon
};

#if !defined(__SLANG__)
static_assert(sizeof(Star) == 32);
static_assert(sizeof(GridRoot) == 96);
#endif
