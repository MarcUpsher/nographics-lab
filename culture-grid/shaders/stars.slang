// Pass 2: 60,000 crisp, cold human-eye stars across the infinite black sky ABOVE the horizon.

#include <NoGraphicsAPI/shader.slang>
#include "grid_shared.h"

GPU_ROOT(GridRoot, root);

struct StarVertexOut
{
    float4 position     : SV_Position;
    float2 offset_px    : TEXCOORD0;
    float  pixel_radius : TEXCOORD1;
    float3 color        : COLOR0;
    float  brightness   : TEXCOORD2;
};

[shader("vertex")]
StarVertexOut vertexMain(uint vertex_id : SV_VertexID)
{
    uint star_idx = vertex_id / 6;
    uint corner   = vertex_id % 6;

    StarVertexOut out;
    out.position     = float4(2.0f, 2.0f, 0.0f, 1.0f);
    out.offset_px    = float2(0.0f, 0.0f);
    out.pixel_radius = 1.0f;
    out.color        = float3(0.0f, 0.0f, 0.0f);
    out.brightness   = 0.0f;

    if (star_idx >= root.star_count)
        return out;

    Star s = root.stars[star_idx];
    float3 dir = s.direction_and_size.xyz;

    float realspace_mix = root.transition.x;
    float sing_p        = root.transition.y;
    float ultra         = root.gal_up.x;
    float fade          = (ultra > 0.001f) ? 1.0f : root.sim_params.w;
    float vis           = realspace_mix * fade;
    if (vis <= 0.001f)
        return out;

    float vx = dot(dir, root.cam_right.xyz);
    float vy = dot(dir, root.cam_up.xyz);
    float vz = dot(dir, root.cam_forward.xyz);
    if (vz <= 0.001f)
        return out;

    float rx = vx / vz;
    float ry = vy / vz;
    float lens_vis = 1.0f;

    // Quick Culture singularity breach: part 3D stars smoothly around the growing aperture.
    if (sing_p > 0.001f)
    {
        float ease = smoothstep(0.0f, 0.22f, sing_p);
        float ap_r = (0.04f + pow(sing_p, 1.9f) * 3.2f) * ease;
        float rush = pow(sing_p, 1.65f) * 1.35f;
        float2 rp = float2(rx, ry) * (1.0f + rush);
        float r = length(rp);
        float r_new = sqrt(r * r + ap_r * ap_r * 0.85f);
        float swirl = sin(sing_p * 3.1415926f) * 0.28f * exp(-r / max(ap_r * 1.3f, 0.14f));
        float cs = cos(swirl), sn = sin(swirl);
        float2 rot_rp = float2(cs * rp.x - sn * rp.y, sn * rp.x + cs * rp.y);
        float scale = r_new / max(r, 1e-4f);
        rx = rot_rp.x * scale;
        ry = rot_rp.y * scale;

        float occlude = smoothstep(ap_r * 0.72f, ap_r * 1.05f, r_new);
        lens_vis = lerp(1.0f, occlude, ease);
    }
    else if (sing_p < -0.001f)
    {
        float es = -sing_p;
        float ease = smoothstep(0.0f, 0.22f, es);
        float ap_r = (0.08f + pow(es, 1.15f) * 3.2f) * ease;
        lens_vis = smoothstep(ap_r * 1.15f, ap_r * 0.45f, length(float2(rx, ry))) * ease;
    }

    float aspect = root.cam_right.w;
    float2 half_vp = float2(root.cam_up.w, root.cam_forward.w) * 0.5f;

    float ndc_x =  rx / (root.tan_half_fov * aspect);
    float ndc_y = -ry /  root.tan_half_fov;
    if (abs(ndc_x) > 1.25f || abs(ndc_y) > 1.25f)
        return out;

    float zoom_scale = clamp(0.577f / root.tan_half_fov, 0.85f, 2.2f);
    float pixel_radius = clamp(s.direction_and_size.w * lerp(1.0f, zoom_scale, 0.18f), 0.95f, 24.0f);

    static const float2 kCorners[6] = {
        float2(-1.0f, -1.0f),
        float2( 1.0f, -1.0f),
        float2( 1.0f,  1.0f),
        float2(-1.0f, -1.0f),
        float2( 1.0f,  1.0f),
        float2(-1.0f,  1.0f),
    };
    float2 q = kCorners[corner];
    float2 ndc_offset = q * (pixel_radius / half_vp);

    out.position     = float4(ndc_x + ndc_offset.x, ndc_y + ndc_offset.y, 0.0f, 1.0f);
    out.offset_px    = q * pixel_radius;
    out.pixel_radius = pixel_radius;
    out.color        = s.color_and_brightness.rgb;
    out.brightness   = s.color_and_brightness.w * vis * lens_vis;
    return out;
}

[shader("fragment")]
float4 fragmentMain(StarVertexOut input) : SV_Target0
{
    float r_px = length(input.offset_px);
    if (r_px > input.pixel_radius)
        return float4(0.0f, 0.0f, 0.0f, 0.0f);

    float b = input.brightness;
    float core = exp(-r_px * r_px * 4.8f);
    float halo_strength = smoothstep(1.8f, 10.0f, b);
    float tight_halo = exp(-r_px * 0.75f) * 0.12f * halo_strength;
    float wide_halo  = exp(-r_px * 0.24f) * 0.022f * smoothstep(8.0f, 30.0f, b);

    float intensity = b * (core + tight_halo + wide_halo);
    float edge_fade = 1.0f - smoothstep(input.pixel_radius * 0.78f, input.pixel_radius, r_px);
    intensity *= edge_fade;

    float white_mix = saturate((intensity - 0.85f) * 0.32f);
    float3 star_rgb = lerp(input.color, float3(1.0f, 1.0f, 1.0f), white_mix) * intensity;
    star_rgb = star_rgb / (1.0f + star_rgb * 0.28f);
    return float4(star_rgb, 1.0f);
}
