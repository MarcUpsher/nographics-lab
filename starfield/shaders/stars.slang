// Pass 2: 80,000 crisp stars fetched straight from a 64-bit GPU pointer.
// In realspace, each star is a needle-sharp pinpoint quad.
// During a Star Wars hyperspace jump, stars stretch radially into converging
// blue-white light needles, then morph into rushing speed streaks in hyperspace.

#include <NoGraphicsAPI/shader.slang>
#include "starfield_shared.h"

GPU_ROOT(StarfieldRoot, root);

struct StarVertexOut
{
    float4 position     : SV_Position;
    float2 seg_pos      : TEXCOORD0;   // x = along-segment [0..seg_len], y = perpendicular [-hw..hw] (pixels)
    float2 seg_info     : TEXCOORD1;   // x = seg_len (pixels), y = half_width (pixels)
    float3 color        : COLOR0;      // Linear spectral tint
    float2 light_info   : TEXCOORD2;   // x = brightness, y = stretch_mode [0=point, 1=line]
};

float hash11(uint n)
{
    n = (n ^ 61u) ^ (n >> 16u);
    n = n + (n << 3u);
    n = n ^ (n >> 4u);
    n = n * 0x27d4eb2du;
    n = n ^ (n >> 15u);
    return float(n & 0x00FFFFFFu) / float(0x01000000u);
}

[shader("vertex")]
StarVertexOut vertexMain(uint vertex_id : SV_VertexID)
{
    uint star_idx = vertex_id / 6;
    uint corner   = vertex_id % 6;

    StarVertexOut out;
    out.position   = float4(2.0f, 2.0f, 2.0f, 1.0f); // Off-screen degenerate fallback
    out.seg_pos    = float2(0.0f, 0.0f);
    out.seg_info   = float2(0.0f, 1.0f);
    out.color      = float3(0.0f, 0.0f, 0.0f);
    out.light_info = float2(0.0f, 0.0f);

    if (star_idx >= root.star_count)
        return out;

    float aspect = root.cam_right.w;
    float view_w = root.cam_up.w;
    float view_h = root.cam_forward.w;
    float2 half_vp = float2(view_w, view_h) * 0.5f;

    float stretch    = root.warp_params.x;
    float tunnel_mix = root.warp_params.y;
    float t_time     = root.warp_params.w;

    static const float2 kCorners[6] = {
        float2(0.0f, -1.0f),
        float2(1.0f, -1.0f),
        float2(1.0f,  1.0f),
        float2(0.0f, -1.0f),
        float2(1.0f,  1.0f),
        float2(0.0f,  1.0f),
    };
    float2 c = kCorners[corner];

    float grid_mix = root.grid_params.x;
    float exit_p = root.grid_params.w;
    float fold = root.tunnel_p0.y;
    float mote_vis = root.mote_params.x * (1.0f - grid_mix);

    // --- Sparse foreground cosmic motes accelerating smoothly at a calmer pace than the tunnel ---
    // In Fold Jump mode, the motes awaken FIRST (~1.5s in), a full second before the tunnel!
    if (mote_vis > 0.01f && star_idx < 75u)
    {
        float r1 = hash11(star_idx * 3u + 17u);
        float r2 = hash11(star_idx * 3u + 41u);
        float r3 = hash11(star_idx * 3u + 73u);

        float rad_m = 0.55f + r1 * 1.25f;
        float ang_m = r2 * 6.2831853f + root.tunnel_p2.w * 0.65f;
        float mx = cos(ang_m) * rad_m;
        float my = sin(ang_m) * rad_m;

        float z_cycle = frac(r3 - root.tunnel_p2.z * 0.020f);
        float z_head = 0.25f + z_cycle * 42.0f;
        float z_tail = z_head + 0.90f + r1 * 0.80f;

        float2 ndc_h = float2( (mx / z_head) / (root.tan_half_fov * aspect),
                              -(my / z_head) /  root.tan_half_fov);
        float2 ndc_t = float2( (mx / z_tail) / (root.tan_half_fov * aspect),
                              -(my / z_tail) /  root.tan_half_fov);

        if ((abs(ndc_h.x) > 1.35f || abs(ndc_h.y) > 1.35f) &&
            (abs(ndc_t.x) > 1.35f || abs(ndc_t.y) > 1.35f))
            return out;

        float2 p0_px = ndc_t * half_vp;
        float2 p1_px = ndc_h * half_vp;
        float2 seg_delta = p1_px - p0_px;
        float seg_len = length(seg_delta);
        float2 tangent = (seg_len > 0.001f) ? (seg_delta / seg_len) : float2(1.0f, 0.0f);
        float2 perp = float2(-tangent.y, tangent.x);

        float hw = 0.75f + r2 * 0.35f;
        float along = (c.x == 0.0f) ? -hw : (seg_len + hw);
        float across = c.y * hw;
        float2 pos_px = p0_px + tangent * along + perp * across;

        float fade = smoothstep(0.0f, 0.06f, z_cycle) * (1.0f - smoothstep(0.75f, 1.0f, z_cycle));
        float bright = (0.38f + r1 * 0.62f) * fade * mote_vis;
        float3 mote_col = lerp(float3(0.55f, 0.78f, 1.00f), float3(0.95f, 0.98f, 1.00f), r2);

        out.position   = float4(pos_px / half_vp, 0.0f, 1.0f);
        out.seg_pos    = float2(along, across);
        out.seg_info   = float2(seg_len, hw);
        out.color      = mote_col;
        out.light_info = float2(bright, 1.0f);
        return out;
    }

    // In hyperspace, optionally let the cold 80,000-star field glimmer faintly behind the tunnel.
    // In Culture Energy Grid mode, show crisp stars across the infinite black sky ABOVE the horizon!
    float bg_stars = root.gal_forward.w;
    float portal_p = (exit_p > 0.001f) ? smoothstep(0.22f, 1.0f, exit_p) : 0.0f;
    float star_vis = (fold > 0.001f)   ? (1.0f - smoothstep(0.75f, 1.0f, fold))
                   : (exit_p > 0.001f) ? max(smoothstep(0.0f, 0.14f, portal_p), tunnel_mix * bg_stars)
                                       : max(1.0f - tunnel_mix, tunnel_mix * bg_stars);
    if (grid_mix > 0.01f)
    {
        float sky_mask = smoothstep(-0.01f, 0.06f, root.stars[star_idx].direction_and_size.y);
        star_vis = max(star_vis * (1.0f - grid_mix), grid_mix * sky_mask);
    }
    if (star_vis <= 0.001f)
        return out;

    // --- Realspace pinpoint stars (with radial starline stretch during jump/reversion) ---
    Star s = root.stars[star_idx];
    float3 dir = s.direction_and_size.xyz;

    float vx = dot(dir, root.cam_right.xyz);
    float vy = dot(dir, root.cam_up.xyz);
    float vz = dot(dir, root.cam_forward.xyz);

    // Relativistic universe warping in hyperspace: Einstein aberration pulls stars
    // from behind you forward into view, with Doppler blue/red shift & beaming!
    float star_warp = root.tunnel_p0.x;
    float beta = clamp(star_warp * tunnel_mix * 0.88f, 0.0f, 0.90f);
    float3 star_color = s.color_and_brightness.rgb;
    float beam = 1.0f;

    if (beta > 0.001f && fold <= 0.001f && exit_p <= 0.001f && grid_mix <= 0.01f)
    {
        float denom = max(1.0f + beta * vz, 0.05f);
        float gamma_inv = sqrt(max(1.0f - beta * beta, 0.01f));
        vx = (vx * gamma_inv) / denom;
        vy = (vy * gamma_inv) / denom;
        vz = (vz + beta) / denom;

        // Gentle relativistic roll matching the sky shader's warped Milky Way.
        float roll_s = root.tunnel_p2.w * 0.35f * star_warp * tunnel_mix;
        float crs = cos(roll_s), srs = sin(roll_s);
        float rvx = crs * vx - srs * vy;
        float rvy = srs * vx + crs * vy;
        vx = rvx;
        vy = rvy;

        // Doppler shift: icy blue-white ahead, subtle warm amber-red toward the periphery.
        float doppler = gamma_inv / max(1.0f - beta * vz, 0.08f);
        float warp_amt = star_warp * tunnel_mix;
        float blue_mix = saturate((doppler - 1.0f) * 0.55f) * warp_amt;
        float red_mix  = saturate((0.95f - doppler) * 0.90f) * warp_amt;
        star_color = lerp(star_color, float3(0.62f, 0.84f, 1.00f), blue_mix * 0.85f);
        star_color = lerp(star_color, float3(1.00f, 0.56f, 0.34f), red_mix * 0.70f);
        beam = clamp(pow(doppler, 0.45f), 0.55f, 1.65f);
    }

    if (vz <= 0.001f)
        return out;

    // Camera-ray offset before projection.
    float rx = vx / vz;
    float ry = vy / vz;

    // Gravitational-Lens Fold Jump: gently part stars around the approaching 3D tunnel mouth!
    if (fold > 0.001f)
    {
        float fold_ease = smoothstep(0.0f, 0.18f, fold);
        float mouth_dist = 65.0f * pow(1.0f - fold, 1.75f);
        float ap_r = min(2.85f / max(mouth_dist, 0.6f), 4.5f) * fold_ease;
        float2 rp = float2(rx, ry);
        float r = length(rp);
        float r_new = sqrt(r * r + ap_r * ap_r * 0.65f);
        float swirl = sin(fold * 3.1415926f) * 0.35f * exp(-r / max(ap_r * 1.4f, 0.16f));
        float cs = cos(swirl), sn = sin(swirl);
        float2 rot_rp = float2(cs * rp.x - sn * rp.y, sn * rp.x + cs * rp.y);
        float scale = r_new / max(r, 1e-4f);
        rx = rot_rp.x * scale;
        ry = rot_rp.y * scale;

        // Occlude stars cleanly behind the approaching 3D tunnel mouth.
        float mouth_occlude = smoothstep(ap_r * 0.78f, ap_r * 1.12f, r_new);
        beam *= lerp(1.0f, mouth_occlude, fold_ease);

        // Whisper-subtle periwinkle tint on lensed stars (no bright ring!).
        float ring_prox = exp(-pow((r_new - ap_r * 1.05f) / max(ap_r * 0.35f, 0.08f), 2.0f));
        float shimmer = ring_prox * sin(fold * 3.1415926f);
        star_color = lerp(star_color, float3(0.68f, 0.84f, 1.00f), shimmer * 0.16f);
        beam *= (1.0f + shimmer * 0.12f);
    }

    // Forward plunge exit: reveal crisp unwarped Realspace stars inside the expanding central portal.
    if (exit_p > 0.001f)
    {
        float exit_dist = 65.0f * pow(1.0f - portal_p, 1.75f);
        float ap_r = min(2.75f / max(exit_dist, 0.45f), 5.0f);
        float portal_mask = smoothstep(ap_r * 1.06f, ap_r * 0.72f, length(float2(rx, ry))) * smoothstep(0.0f, 0.14f, portal_p);
        beam *= max(portal_mask, bg_stars * (1.0f - portal_mask));
    }

    // Project onto Vulkan Y-down NDC (matches sky.slang exactly!).
    float ndc_x =  rx / (root.tan_half_fov * aspect);
    float ndc_y = -ry /  root.tan_half_fov;

    if (abs(ndc_x) > 1.35f || abs(ndc_y) > 1.35f)
        return out;

    float base_bright = s.color_and_brightness.w * star_vis * beam;
    float micro_stretch = (fold > 0.001f || grid_mix > 0.01f) ? 0.0f : (star_warp * tunnel_mix * 0.22f);

    // Realspace pinpoint mode (unchanged crisp eye-view look).
    if (stretch < 0.001f && micro_stretch < 0.001f)
    {
        float zoom_scale = clamp(0.577f / root.tan_half_fov, 0.85f, 2.2f);
        float pixel_radius = s.direction_and_size.w * lerp(1.0f, zoom_scale, 0.18f);
        pixel_radius = clamp(pixel_radius, 0.95f, 28.0f);

        float2 q = float2(c.x * 2.0f - 1.0f, c.y);
        float2 ndc_offset = q * (pixel_radius / half_vp);

        out.position   = float4(ndc_x + ndc_offset.x, ndc_y + ndc_offset.y, 0.0f, 1.0f);
        out.seg_pos    = q * pixel_radius;
        out.seg_info   = float2(0.0f, pixel_radius);
        out.color      = star_color;
        out.light_info = float2(base_bright, 0.0f);
        return out;
    }

    // Starline stretch mode (or subtle teardrop velocity micro-streaks in warped hyperspace).
    float2 p0_px = float2(ndc_x, ndc_y) * half_vp;
    float star_var = 0.65f + hash11(star_idx * 7u + 13u) * 0.70f;
    float len_scale = (stretch >= 0.001f)
        ? (pow(stretch, 2.2f) * 3.6f * star_var)
        : (micro_stretch * 0.32f * star_var);
    float2 p1_px = p0_px * (1.0f + len_scale);

    float2 seg_delta = p1_px - p0_px;
    float seg_len = length(seg_delta);
    float2 tangent = (seg_len > 0.001f) ? (seg_delta / seg_len) : float2(1.0f, 0.0f);
    float2 perp = float2(-tangent.y, tangent.x);

    float zoom_scale = clamp(0.577f / root.tan_half_fov, 0.85f, 2.2f);
    float base_radius = clamp(s.direction_and_size.w * lerp(1.0f, zoom_scale, 0.18f), 0.95f, 28.0f);
    float line_hw = clamp(base_radius * 0.75f, 0.95f, 4.2f);
    float eff_stretch = max(stretch, micro_stretch * 1.6f);
    float hw = lerp(base_radius, line_hw, smoothstep(0.0f, 0.35f, eff_stretch));

    float along = (c.x == 0.0f) ? -hw : (seg_len + hw);
    float across = c.y * hw;
    float2 pos_px = p0_px + tangent * along + perp * across;
    float2 ndc = pos_px / half_vp;

    // Smoothly shift starlight colder blue-white during jump stretch.
    float3 stretch_col = lerp(star_color, float3(0.72f, 0.89f, 1.00f), stretch * 0.75f);
    float stretch_bright = base_bright * (1.0f + stretch * 0.95f);

    out.position   = float4(ndc.x, ndc.y, 0.0f, 1.0f);
    out.seg_pos    = float2(along, across);
    out.seg_info   = float2(seg_len, hw);
    out.color      = stretch_col;
    out.light_info = float2(stretch_bright, smoothstep(0.02f, 0.25f, eff_stretch));
    return out;
}

[shader("fragment")]
float4 fragmentMain(StarVertexOut input) : SV_Target0
{
    float seg_len = input.seg_info.x;
    float hw      = input.seg_info.y;
    float b       = input.light_info.x;
    float mode    = input.light_info.y;

    // Exact distance to the line segment (reduces to distance from point when seg_len == 0).
    float dx = max(0.0f, max(-input.seg_pos.x, input.seg_pos.x - seg_len));
    float r_px = length(float2(dx, input.seg_pos.y));

    if (r_px > hw)
        return float4(0.0f, 0.0f, 0.0f, 0.0f);

    float intensity = 0.0f;
    if (mode < 0.01f)
    {
        // Needle-sharp human-eye realspace star.
        float core = exp(-r_px * r_px * 4.8f);
        float halo_strength = smoothstep(1.8f, 10.0f, b);
        float tight_halo = exp(-r_px * 0.75f) * 0.12f * halo_strength;
        float wide_halo  = exp(-r_px * 0.24f) * 0.022f * smoothstep(8.0f, 30.0f, b);

        float spikes = 0.0f;
        if (b > 12.0f)
        {
            float2 p = input.seg_pos;
            float cs = 0.92718f; // cos(22 deg)
            float sn = 0.37461f; // sin(22 deg)
            float2 rp = float2(cs * p.x - sn * p.y, sn * p.x + cs * p.y);
            float s1 = exp(-abs(rp.x) * 2.4f) * exp(-abs(rp.y) * 0.18f);
            float s2 = exp(-abs(rp.y) * 2.4f) * exp(-abs(rp.x) * 0.18f);
            spikes = (s1 + s2) * 0.08f * smoothstep(12.0f, 32.0f, b);
        }

        intensity = b * (core + tight_halo + wide_halo + spikes);
    }
    else
    {
        // Crisp glowing light needle with a slightly hotter leading head.
        float line_core = exp(-r_px * r_px * 2.9f);
        float line_glow = exp(-r_px * 0.95f) * 0.24f;
        float t_along = (seg_len > 0.001f) ? saturate(input.seg_pos.x / seg_len) : 1.0f;
        float head_boost = lerp(0.28f, 1.35f, pow(t_along, 1.2f));
        intensity = b * (line_core + line_glow) * lerp(1.0f, head_boost, mode);
    }

    float edge_fade = 1.0f - smoothstep(hw * 0.78f, hw, r_px);
    intensity *= edge_fade;

    float white_mix = saturate((intensity - 0.85f) * 0.32f);
    float3 star_rgb = lerp(input.color, float3(1.0f, 1.0f, 1.0f), white_mix) * intensity;
    star_rgb = star_rgb / (1.0f + star_rgb * 0.28f);

    return float4(star_rgb, 1.0f);
}
