// Pass 2: True 3D inverse-square HDR starfield with velocity-based optical motion-blur streaks.
// Renders 3,145,728 stars directly from GPU VRAM; culls faint/behind stars early in the vertex shader.

#include <NoGraphicsAPI/shader.slang>
#include "ftl_shared.h"

GPU_ROOT(FtlRoot, root);

struct StarOut
{
    float4 position : SV_Position;
    float2 local_px : TEXCOORD0;
    float  half_len : TEXCOORD1;
    float  radius   : TEXCOORD2;
    float3 color    : COLOR0;
    float  flux     : TEXCOORD3;
};

[shader("vertex")]
StarOut vertexMain(uint vertex_id : SV_VertexID)
{
    uint star_idx = vertex_id / 6;
    uint corner   = vertex_id % 6;

    StarOut out;
    out.position = float4(2.0f, 2.0f, 0.0f, 1.0f);
    out.local_px = float2(0.0f, 0.0f);
    out.half_len = 0.0f;
    out.radius   = 1.0f;
    out.color    = float3(0.0f, 0.0f, 0.0f);
    out.flux     = 0.0f;

    if (star_idx >= root.star_count)
        return out;

    Star3D s = root.stars[star_idx];
    float3 rel = s.pos_lum.xyz - root.cam_pos.xyz;

    float vz = dot(rel, root.cam_forward.xyz);
    if (vz <= 0.04f)
        return out;

    float dist2 = dot(rel, rel);
    float flux = (s.pos_lum.w * root.params.x) / (dist2 + 0.12f);
    // Gentle soft-knee compression keeps 3M stars in the galactic core rich without blowing out flat white.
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

    // Apparent radius: crisp pinpoints at distance (tighter cap cuts core overdraw), blazing suns on close fly-bys.
    float dist = sqrt(dist2);
    float radius = (dist > 400.0f)
        ? clamp(1.00f + 0.30f * sqrt(min(flux, 25.0f)), 1.00f, 2.4f)
        : clamp(1.00f + 0.36f * sqrt(min(flux, 36.0f)), 1.00f, 3.4f);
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
    out.color    = s.color_seed.rgb;
    out.flux     = min(flux, 48.0f);
    return out;
}

[shader("fragment")]
float4 fragmentMain(StarOut input) : SV_Target0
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
