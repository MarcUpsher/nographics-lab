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
    float  chroma_px    : TEXCOORD3;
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
    out.chroma_px    = 0.0f;

    if (star_idx >= root.star_count)
        return out;

    Star s = root.stars[star_idx];
    float3 dir = s.direction_and_size.xyz;

    float realspace_mix = root.transition.x;
    float sing_p        = root.transition.y;
    float ultra         = root.gal_up.x;
    float phase1        = root.gal_center.w;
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
    float depth_boost = 1.0f;
    float rim_prox = 0.0f;
    float arc_stretch = 1.0f;

    // Schwarzschild Einstein-ring gravitational lensing & frame-dragging around the forming singularity.
    if (sing_p > 0.001f)
    {
        const float kNucleateEnd = 0.36f;
        float nuc_t = saturate(sing_p / kNucleateEnd);
        float breach_p = saturate((sing_p - kNucleateEnd) / (1.0f - kNucleateEnd));

        float ap_r;
        float lens_r;
        if (sing_p <= kNucleateEnd)
        {
            float nuc_e = smoothstep(0.0f, 1.0f, nuc_t);
            ap_r = 0.16f * pow(nuc_e, 1.35f);
            lens_r = 0.03f + 0.24f * nuc_e;
        }
        else
        {
            ap_r = 0.16f + 0.55f * breach_p * breach_p + 4.50f * pow(breach_p, 3.4f);
            lens_r = ap_r * lerp(1.50f, 1.08f, smoothstep(0.0f, 0.75f, breach_p));
        }

        float h_depth = frac(sin(float(star_idx) * 12.9898f + 78.233f) * 43758.5453f);
        float d_i = 18.0f + pow(h_depth, 1.35f) * 202.0f;
        float surge = 12.0f * nuc_t * nuc_t + pow(breach_p, 1.6f) * 115.0f;
        float vz_new = vz * d_i - surge;
        if (vz_new <= 0.8f)
            return out;
        rx = (vx * d_i) / vz_new;
        ry = (vy * d_i) / vz_new;
        depth_boost = clamp(d_i / max(vz_new, 1.0f), 1.0f, 2.4f);

        float2 rp = float2(rx, ry);
        float r = length(rp);
        float r_ein = 0.5f * (r + sqrt(r * r + 4.0f * lens_r * lens_r * 0.42f));
        float r_new = max(r_ein, sqrt(r * r + ap_r * ap_r * 0.98f));

        float dist_outside = max(r_new - ap_r, 0.0f);
        rim_prox = exp(-dist_outside / max(ap_r * 0.40f, 0.065f));
        float swirl = 0.22f * sin(sing_p * 3.14159265f) * rim_prox;
        float cs = cos(swirl), sn = sin(swirl);
        float2 rot_rp = float2(cs * rp.x - sn * rp.y, sn * rp.x + cs * rp.y);
        float scale = r_new / max(r, 1e-4f);
        rx = rot_rp.x * scale;
        ry = rot_rp.y * scale;

        float mag = 1.0f + rim_prox * 1.45f * smoothstep(0.05f, 0.28f, sing_p);
        float occlude = smoothstep(ap_r * 0.96f, ap_r * 1.06f, r_new);
        lens_vis = occlude * mag;
        arc_stretch = 1.0f + rim_prox * lerp(3.6f, 6.2f, breach_p) * smoothstep(0.06f, 0.28f, sing_p);
    }
    else if (sing_p < -0.001f)
    {
        const float kNucleateEnd = 0.36f;
        float es = -sing_p;
        float nuc_t = saturate(es / kNucleateEnd);
        float breach_p = saturate((es - kNucleateEnd) / (1.0f - kNucleateEnd));

        float ap_r;
        if (es <= kNucleateEnd)
        {
            float nuc_e = smoothstep(0.0f, 1.0f, nuc_t);
            ap_r = 0.16f * pow(nuc_e, 1.35f);
        }
        else
        {
            ap_r = 0.16f + 0.55f * breach_p * breach_p + 4.50f * pow(breach_p, 3.4f);
        }

        float interior_vis = (es <= kNucleateEnd) ? smoothstep(0.42f, 1.0f, nuc_t) : 1.0f;
        if (interior_vis <= 0.001f)
            return out;

        float r = length(float2(rx, ry));
        float u_in = saturate(r / max(ap_r, 1e-4f));
        float warp_strength = lerp(0.45f, 0.0f, smoothstep(0.15f, 0.85f, breach_p));
        float inv_barrel = 1.0f / (1.0f + warp_strength * u_in * u_in);
        rx *= inv_barrel;
        ry *= inv_barrel;
        r *= inv_barrel;

        float u_w = saturate(r / max(ap_r, 1e-4f));
        float edge_clip = smoothstep(ap_r * 1.02f, ap_r * 0.92f, r);
        float lip_shadow = 1.0f - 0.55f * smoothstep(0.82f, 0.98f, u_w) * (1.0f - smoothstep(0.75f, 1.0f, breach_p));
        lens_vis = interior_vis * edge_clip * lip_shadow;

        float inner_rim = smoothstep(0.68f, 0.96f, u_w) * (1.0f - smoothstep(0.70f, 1.0f, breach_p));
        arc_stretch = 1.0f + inner_rim * 2.8f;
        rim_prox = inner_rim * 0.6f;
    }

    float aspect = root.cam_right.w;
    float2 half_vp = float2(root.cam_up.w, root.cam_forward.w) * 0.5f;

    float ndc_x =  rx / (root.tan_half_fov * aspect);
    float ndc_y = -ry /  root.tan_half_fov;
    if (abs(ndc_x) > 1.25f || abs(ndc_y) > 1.25f)
        return out;

    float depth_t = saturate((depth_boost - 1.0f) / 1.4f);
    float zoom_scale = clamp(0.577f / root.tan_half_fov, 0.85f, 2.2f);
    float pixel_radius = clamp(s.direction_and_size.w * lerp(1.0f, zoom_scale, 0.18f) * lerp(1.0f, 1.65f, depth_t), 0.95f, 24.0f);

    static const float2 kCorners[6] = {
        float2(-1.0f, -1.0f),
        float2( 1.0f, -1.0f),
        float2( 1.0f,  1.0f),
        float2(-1.0f, -1.0f),
        float2( 1.0f,  1.0f),
        float2(-1.0f,  1.0f),
    };
    float2 q = kCorners[corner];
    float2 scr_rad = float2(1.0f, 0.0f);
    float2 scr_tan = float2(0.0f, 1.0f);
    if (arc_stretch > 1.01f)
    {
        float2 scr_dir = float2(rx, -ry);
        float sl = length(scr_dir);
        scr_rad = (sl > 1e-4f) ? (scr_dir / sl) : float2(1.0f, 0.0f);
        scr_tan = float2(-scr_rad.y, scr_rad.x);
    }
    float chroma_px = 0.0f;
    if (phase1 > 0.5f && rim_prox > 0.01f && abs(sing_p) > 0.001f)
    {
        chroma_px = rim_prox * smoothstep(0.05f, 0.25f, abs(sing_p)) * clamp(1.2f + pixel_radius * 0.55f, 1.2f, 4.2f);
    }
    float rad_extent = pixel_radius + chroma_px * 1.4f;
    float2 px_off = scr_rad * (q.x * rad_extent) + scr_tan * (q.y * pixel_radius * arc_stretch);
    float2 ndc_offset = px_off / half_vp;

    out.position     = float4(ndc_x + ndc_offset.x, ndc_y + ndc_offset.y, 0.0f, 1.0f);
    out.offset_px    = float2(q.x * rad_extent, q.y * pixel_radius);
    out.pixel_radius = pixel_radius;
    out.color        = lerp(s.color_and_brightness.rgb, float3(0.84f, 0.97f, 1.00f), rim_prox * 0.35f);
    out.brightness   = s.color_and_brightness.w * vis * lens_vis * lerp(1.0f, 1.55f, depth_t);
    out.chroma_px    = chroma_px;
    return out;
}

float eval_star_profile(float r_px, float pixel_radius, float b)
{
    if (r_px > pixel_radius)
        return 0.0f;
    float core = exp(-r_px * r_px * 4.8f);
    float halo_strength = smoothstep(1.8f, 10.0f, b);
    float tight_halo = exp(-r_px * 0.75f) * 0.12f * halo_strength;
    float wide_halo  = exp(-r_px * 0.24f) * 0.022f * smoothstep(8.0f, 30.0f, b);
    float intensity = b * (core + tight_halo + wide_halo);
    float edge_fade = 1.0f - smoothstep(pixel_radius * 0.78f, pixel_radius, r_px);
    return intensity * edge_fade;
}

[shader("fragment")]
float4 fragmentMain(StarVertexOut input) : SV_Target0
{
    float b = input.brightness;
    float3 star_rgb;
    if (input.chroma_px <= 0.01f)
    {
        float r_px = length(input.offset_px);
        if (r_px > input.pixel_radius)
            return float4(0.0f, 0.0f, 0.0f, 0.0f);

        float intensity = eval_star_profile(r_px, input.pixel_radius, b);
        float white_mix = saturate((intensity - 0.85f) * 0.32f);
        star_rgb = lerp(input.color, float3(1.0f, 1.0f, 1.0f), white_mix) * intensity;
    }
    else
    {
        float i_r = eval_star_profile(length(input.offset_px + float2(-input.chroma_px, 0.0f)), input.pixel_radius, b);
        float i_g = eval_star_profile(length(input.offset_px), input.pixel_radius, b);
        float i_b = eval_star_profile(length(input.offset_px + float2( input.chroma_px, 0.0f)), input.pixel_radius, b);
        float3 i_rgb = float3(i_r, i_g, i_b);
        if (max(i_rgb.r, max(i_rgb.g, i_rgb.b)) <= 1e-5f)
            return float4(0.0f, 0.0f, 0.0f, 0.0f);

        float3 white_mix = saturate((i_rgb - 0.85f) * 0.32f);
        star_rgb = lerp(input.color, float3(1.0f, 1.0f, 1.0f), white_mix) * i_rgb;
    }
    star_rgb = star_rgb / (1.0f + star_rgb * 0.28f);
    return float4(star_rgb, 1.0f);
}
