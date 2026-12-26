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
    float4 gal_up;        // x = ultra_mix [0..1], y = vol_grid_steps, z = vol_neb_steps, w = sky_3d_slab (0 or 1)
    float4 transition;    // x = realspace_mix [0..1], y = singularity_p (>0 entry, <0 exit), z = sea_reveal [0..1], w = signed sky_dist (<0 = Ultraspace)
    float4 gal_center;    // xyz = Galactic Center (l=0,b=0) in world space, w = phase1_fx (0.0 or 1.0)
    float4 gal_l90;       // xyz = Galactic l=90° (b=0) in world space,      w = reserved (0)
    float4 gal_north;     // xyz = North Galactic Pole (b=+90°) in world,    w = reserved (0)
};

struct BloomRoot
{
    uint32 src_tex_idx;
    float  inv_src_w;
    float  inv_src_h;
    float  param0; // downsample: threshold; upsample: filter_radius; composite: ultra_mix
    float  param1; // composite: bloom_strength
    float  param2; // composite: fade
    float  pad0;
    float  pad1;
};

struct Particle
{
    float4 pos_age;  // xyz = pos (x,z relative to camera travel_z; y = height above sea), w = age [0..1]
    float4 vel_seed; // xyz = velocity, w = per-particle seed [0..1]
};

struct ParticleRoot
{
    Particle* particles;
    uint32 particle_count;
    float  tan_half_fov;

    float4 cam_right;    // xyz = camera right,   w = aspect
    float4 cam_up;       // xyz = camera up,      w = view_w
    float4 cam_forward;  // xyz = camera forward, w = view_h

    float4 sim;          // x = dt, y = time_sec, z = speed, w = init_flag (1.0 on first Ultra frame)
    float4 params;       // x = signed altitude (<0 = Ultraspace), y = ultra_mix, z = travel_z, w = particle_style (0 = Mist, 1 = Shimmer, 2 = Aurora)
};

#if !defined(__SLANG__)
static_assert(sizeof(Star) == 32);
static_assert(sizeof(GridRoot) == 160);
static_assert(sizeof(BloomRoot) == 32);
static_assert(sizeof(Particle) == 32);
static_assert(sizeof(ParticleRoot) == 96);
#endif
