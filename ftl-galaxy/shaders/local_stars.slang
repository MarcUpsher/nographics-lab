// Pass 3: Sliding 3D Procedural Local Star Lattice (262,144 stars, zero VRAM buffer).
// Uses two nested 32x32x32x4 cubic lattices sliding with floor(cam_pos / cell_size) and
// deterministic PCG spatial hashing, weighted by the barred spiral galaxy density profile.

#include <NoGraphicsAPI/shader.slang>
#include "ftl_shared.h"

GPU_ROOT(FtlRoot, root);

static const float kPi = 3.14159265358979323846f;

uint pcg_hash(uint x)
{
    uint state = x * 747796405u + 2891336453u;
    uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
    return (word >> 22u) ^ word;
}

uint hash_cell(int3 cell, uint sub_idx, uint grid_id)
{
    uint h = pcg_hash(asuint(cell.x) ^ 0x9E3779B9u);
    h = pcg_hash(h ^ (asuint(cell.y) * 0x85EBCA6Bu));
    h = pcg_hash(h ^ (asuint(cell.z) * 0xC2B2AE35u));
    h = pcg_hash(h ^ (sub_idx * 2246822519u + grid_id * 3266489917u));
    return h;
}

float rand01(inout uint state)
{
    state = pcg_hash(state);
    return float(state & 0x00FFFFFFu) * (1.0f / 16777216.0f);
}

// Matching barred spiral galaxy density profile [0..1] in world light-year coordinates.
float galactic_density(float3 p, out float bulge_mix, out float arm_mix)
{
    float r = length(p.xz);
    float y = abs(p.y);
    if (r > 28000.0f || y > 2400.0f)
    {
        bulge_mix = 0.0f;
        arm_mix = 0.0f;
        return 0.0f;
    }

    float h_disk = lerp(520.0f, 240.0f, saturate(r / 24000.0f));
    float y_disk = exp(-(y * y) / (2.0f * h_disk * h_disk));
    float r_env = exp(-r / 9500.0f) * smoothstep(28000.0f, 18000.0f, r);

    float theta = atan2(p.z, p.x);
    float twist = 2.65f * log(r / 1200.0f + 1.0f);
    float phase = theta - twist;
    float arm2 = pow(0.5f + 0.5f * cos(2.0f * phase), 2.5f);
    float arm4 = pow(0.5f + 0.5f * cos(4.0f * phase), 2.0f);
    arm_mix = saturate(arm2 * 0.80f + arm4 * 0.45f) * smoothstep(1000.0f, 4500.0f, r);

    // Barred core bulge (rotated ~25 degrees).
    float cs = 0.9063f, sn = 0.4226f;
    float bx = cs * p.x + sn * p.z;
    float bz = -sn * p.x + cs * p.z;
    float r_bar = sqrt((bx / 1.55f) * (bx / 1.55f) + bz * bz + (p.y * 2.1f) * (p.y * 2.1f));
    bulge_mix = exp(-(r_bar * r_bar) / (2.0f * 2800.0f * 2800.0f));

    float disk_dens = r_env * y_disk * (0.28f + 0.72f * arm_mix);
    return saturate(max(disk_dens, bulge_mix * 0.95f));
}

float3 sample_spectral(float u, float bulge_mix, float arm_mix, out float lum_mult)
{
    float3 col;
    if (u < 0.020f)      { lum_mult = 12.0f; col = float3(0.56f, 0.72f, 1.00f); }
    else if (u < 0.075f) { lum_mult =  4.2f; col = float3(0.70f, 0.82f, 1.00f); }
    else if (u < 0.175f) { lum_mult =  2.0f; col = float3(0.88f, 0.93f, 1.00f); }
    else if (u < 0.320f) { lum_mult =  1.2f; col = float3(0.98f, 0.97f, 0.92f); }
    else if (u < 0.520f) { lum_mult =  0.85f; col = float3(1.00f, 0.93f, 0.80f); }
    else if (u < 0.780f) { lum_mult =  0.50f; col = float3(1.00f, 0.79f, 0.56f); }
    else                 { lum_mult =  0.30f; col = float3(1.00f, 0.56f, 0.36f); }

    // Warmer in the core bulge, slightly bluer in spiral arm ridges.
    col = lerp(col, float3(1.00f, 0.80f, 0.52f), bulge_mix * 0.50f);
    col = lerp(col, float3(0.70f, 0.85f, 1.00f), arm_mix * (1.0f - bulge_mix) * 0.25f);
    return col;
}

struct LocalStarOut
{
    float4 position : SV_Position;
    float2 local_px : TEXCOORD0;
    float  half_len : TEXCOORD1;
    float  radius   : TEXCOORD2;
    float3 color    : COLOR0;
    float  flux     : TEXCOORD3;
};

[shader("vertex")]
LocalStarOut vertexMain(uint vertex_id : SV_VertexID)
{
    uint star_idx = vertex_id / 6;
    uint corner   = vertex_id % 6;

    LocalStarOut out;
    out.position = float4(2.0f, 2.0f, 0.0f, 1.0f);
    out.local_px = float2(0.0f, 0.0f);
    out.half_len = 0.0f;
    out.radius   = 1.0f;
    out.color    = float3(0.0f, 0.0f, 0.0f);
    out.flux     = 0.0f;

    // Two nested 32x32x32 x 4-star sliding cubic grids (131,072 stars each = 262,144 total).
    uint grid_id = (star_idx < 131072u) ? 0u : 1u;
    uint local_id = (grid_id == 0u) ? star_idx : (star_idx - 131072u);
    if (local_id >= 131072u)
        return out;

    uint sub_idx = local_id & 3u;
    uint cell_idx = local_id >> 2u;
    int ix = int(cell_idx & 31u) - 16;
    int iy = int((cell_idx >> 5u) & 31u) - 16;
    int iz = int((cell_idx >> 10u) & 31u) - 16;

    float cell_size = (grid_id == 0u) ? 16.0f : 96.0f;
    int3 base_cell = int3(floor(root.cam_pos.xyz / cell_size));
    int3 world_cell = base_cell + int3(ix, iy, iz);

    uint rng = hash_cell(world_cell, sub_idx, grid_id);
    float rx = rand01(rng);
    float ry = rand01(rng);
    float rz = rand01(rng);
    float spawn_u = rand01(rng);

    float3 star_pos = (float3(world_cell) + float3(rx, ry, rz)) * cell_size;

    float bulge_mix, arm_mix;
    float dens = galactic_density(star_pos, bulge_mix, arm_mix);
    if (spawn_u > dens)
        return out;

    float3 rel = star_pos - root.cam_pos.xyz;
    float vz = dot(rel, root.cam_forward.xyz);
    if (vz <= 0.04f)
        return out;

    float dist2 = dot(rel, rel);
    float dist = sqrt(dist2);

    // Smooth spherical shell fades so Grid A hands off seamlessly into Grid B with zero popping.
    float shell_fade = (grid_id == 0u)
        ? smoothstep(250.0f, 185.0f, dist)
        : (smoothstep(1500.0f, 1100.0f, dist) * smoothstep(140.0f, 220.0f, dist));
    if (shell_fade <= 0.001f)
        return out;

    float lum_u = rand01(rng);
    float spec_u = rand01(rng);
    float lum_mult = 1.0f;
    float3 col = sample_spectral(spec_u, bulge_mix, arm_mix, lum_mult);
    float lum = (grid_id == 0u)
        ? ((1.5f + pow(lum_u, 4.8f) * 140.0f) * lum_mult)
        : ((28.0f + pow(lum_u, 4.8f) * 2800.0f) * lum_mult);

    // Clamp exposure for local lattice stars so flying near the disk rim never blows them out.
    float local_exp = min(root.params.x, 2.5f);
    float flux = ((lum * local_exp) / (dist2 + 0.12f)) * shell_fade;
    flux = flux / (1.0f + flux * 0.025f);
    if (flux < 0.0022f)
        return out;

    float vx = dot(rel, root.cam_right.xyz);
    float vy = dot(rel, root.cam_up.xyz);
    float aspect = root.cam_right.w;
    float2 half_vp = float2(root.cam_up.w, root.cam_forward.w) * 0.5f;

    float ndc_x =  (vx / vz) / (root.tan_half_fov * aspect);
    float ndc_y = -(vy / vz) /  root.tan_half_fov;
    if (abs(ndc_x) > 1.45f || abs(ndc_y) > 1.45f)
        return out;

    float radius = clamp(1.00f + 0.34f * sqrt(min(flux, 36.0f)), 1.00f, 3.4f);
    if (dist < 3.5f)
    {
        float close_r = (3.5f / max(dist, 0.25f)) * 3.8f;
        radius = clamp(max(radius, close_r), 1.00f, 48.0f);
    }

    // True 3D optical velocity motion-blur streak.
    float2 streak_dir = float2(1.0f, 0.0f);
    float streak_len = 0.0f;
    float shutter_dt = root.cam_vel.w;
    if (shutter_dt > 0.0f)
    {
        float3 rel_prev = rel + root.cam_vel.xyz * shutter_dt;
        float vz_prev = max(dot(rel_prev, root.cam_forward.xyz), 0.04f);
        float vx_prev = dot(rel_prev, root.cam_right.xyz);
        float vy_prev = dot(rel_prev, root.cam_up.xyz);

        float ndc_px =  (vx_prev / vz_prev) / (root.tan_half_fov * aspect);
        float ndc_py = -(vy_prev / vz_prev) /  root.tan_half_fov;

        float2 delta_px = float2(ndc_x - ndc_px, ndc_y - ndc_py) * half_vp;
        float raw_len = length(delta_px);
        if (raw_len > 0.35f)
        {
            streak_dir = delta_px / raw_len;
            streak_len = min(raw_len, 220.0f);
            flux /= (1.0f + streak_len / max(radius * 2.4f, 1.0f));
        }
    }

    static const float2 kCorners[6] = {
        float2(-1.0f, -1.0f),
        float2( 1.0f, -1.0f),
        float2( 1.0f,  1.0f),
        float2(-1.0f, -1.0f),
        float2( 1.0f,  1.0f),
        float2(-1.0f,  1.0f),
    };
    float2 q = kCorners[corner];
    float half_len = streak_len * 0.5f;
    float ext_x = half_len + radius;
    float ext_y = radius;

    float2 local_px = float2(q.x * ext_x, q.y * ext_y);
    float2 perp = float2(-streak_dir.y, streak_dir.x);
    float2 offset_px = streak_dir * (local_px.x - half_len) + perp * local_px.y;
    float2 ndc_offset = offset_px / half_vp;

    out.position = float4(ndc_x + ndc_offset.x, ndc_y + ndc_offset.y, 0.0f, 1.0f);
    out.local_px = local_px;
    out.half_len = half_len;
    out.radius   = radius;
    out.color    = col;
    out.flux     = min(flux, 48.0f);
    return out;
}

[shader("fragment")]
float4 fragmentMain(LocalStarOut input) : SV_Target0
{
    float d_cap = length(float2(max(abs(input.local_px.x) - input.half_len, 0.0f), input.local_px.y));
    if (d_cap > input.radius)
        return float4(0.0f, 0.0f, 0.0f, 0.0f);

    float rn = d_cap / max(input.radius, 1e-4f);
    float core = exp(-rn * rn * 9.5f);
    float halo_w = smoothstep(0.4f, 6.0f, input.flux);
    float tight_halo = exp(-rn * 3.8f) * 0.24f * halo_w;
    float wide_halo  = exp(-rn * 1.9f) * 0.06f * smoothstep(3.0f, 18.0f, input.flux);
    float edge_fade  = 1.0f - smoothstep(0.76f, 1.0f, rn);

    float intensity = input.flux * (core + tight_halo + wide_halo) * edge_fade;
    float white_mix = saturate((intensity - 0.90f) * 0.36f);
    float3 rgb = lerp(input.color, float3(1.0f, 1.0f, 1.0f), white_mix) * intensity;
    return float4(rgb, 1.0f);
}
