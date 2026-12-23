// Pass 1: Deep interstellar void + subtle, unresolved Milky Way dust & starlight.
// Uses a single fullscreen triangle (no vertex buffer needed).

#include <NoGraphicsAPI/shader.slang>
#include "starfield_shared.h"

GPU_ROOT(StarfieldRoot, root);

struct SkyVertexOut
{
    float4 position : SV_Position;
    float2 ndc      : TEXCOORD0;
};

// Covers the entire screen with one oversized triangle using just SV_VertexID (0, 1, 2).
[shader("vertex")]
SkyVertexOut vertexMain(uint vertex_id : SV_VertexID)
{
    float2 pos = float2(
        (vertex_id == 1) ? 3.0f : -1.0f,
        (vertex_id == 2) ? 3.0f : -1.0f
    );
    SkyVertexOut out;
    out.position = float4(pos, 0.0f, 1.0f);
    out.ndc = pos;
    return out;
}

// Fast 3D hash for seamless procedural noise on the unit sphere (no UV seams at poles!).
float hash31(float3 p)
{
    p = frac(p * 0.1031f);
    p += dot(p, p.yzx + 33.33f);
    return frac((p.x + p.y) * p.z);
}

float noise3(float3 p)
{
    float3 i = floor(p);
    float3 f = frac(p);
    f = f * f * (3.0f - 2.0f * f);

    float n000 = hash31(i + float3(0, 0, 0));
    float n100 = hash31(i + float3(1, 0, 0));
    float n010 = hash31(i + float3(0, 1, 0));
    float n110 = hash31(i + float3(1, 1, 0));
    float n001 = hash31(i + float3(0, 0, 1));
    float n101 = hash31(i + float3(1, 0, 1));
    float n011 = hash31(i + float3(0, 1, 1));
    float n111 = hash31(i + float3(1, 1, 1));

    float nx00 = lerp(n000, n100, f.x);
    float nx10 = lerp(n010, n110, f.x);
    float nx01 = lerp(n001, n101, f.x);
    float nx11 = lerp(n011, n111, f.x);

    float nxy0 = lerp(nx00, nx10, f.y);
    float nxy1 = lerp(nx01, nx11, f.y);
    return lerp(nxy0, nxy1, f.z);
}

float fbm(float3 p)
{
    float value = 0.0f;
    float amp = 0.5f;
    for (int i = 0; i < 4; ++i)
    {
        value += amp * noise3(p);
        p = p * 2.07f + float3(17.1f, 31.7f, 11.3f);
        amp *= 0.5f;
    }
    return value;
}

// Fast 3D cellular/blotch field (2x2x2 jittered cell centers) for chunky,
// organic cloud-tank clumps separated by crisp dark crevices.
float3 hash33(float3 p)
{
    return float3(
        hash31(p + float3(12.7f, 31.1f, 74.7f)),
        hash31(p + float3(26.9f, 18.3f, 24.6f)),
        hash31(p + float3(11.3f, 27.1f, 19.7f))
    );
}

float blotch3(float3 p)
{
    float3 i = floor(p);
    float3 f = frac(p);
    float min_d = 1.0f;
    for (int z = 0; z <= 1; ++z)
    {
        for (int y = 0; y <= 1; ++y)
        {
            for (int x = 0; x <= 1; ++x)
            {
                float3 g = float3(float(x), float(y), float(z));
                float3 o = hash33(i + g) * 0.78f + 0.11f;
                float d = length(g + o - f);
                min_d = min(min_d, d);
            }
        }
    }
    return 1.0f - smoothstep(0.18f, 0.78f, min_d);
}

// Fast 3-octave 3D fBM for sphere-traced sculpted cloud walls.
float fbm3(float3 p)
{
    float value = 0.0f;
    float amp = 0.5f;
    for (int i = 0; i < 3; ++i)
    {
        value += amp * noise3(p);
        p = p * 2.07f + float3(17.1f, 31.7f, 11.3f);
        amp *= 0.5f;
    }
    return value;
}

// Gentle, long-wavelength curving path so the tunnel stretches far into the distance
// and the glowing throat glides smoothly instead of whipping around.
float2 tunnel_center(float z, float curve_amp)
{
    return float2(sin(z * 0.024f) * curve_amp, cos(z * 0.019f) * curve_amp * 0.79f);
}

// Signed distance to a smoothly undulating cavernous tunnel wall (no 3D bubbles!).
// Returns (signed_distance, broad_swell).
float2 map_tunnel(float3 p, float wall_twist, float curve_amp)
{
    float2 rel = p.xy - tunnel_center(p.z, curve_amp);

    // Moderate whole-tunnel roll along Z.
    float rot = p.z * wall_twist;
    float cr = cos(rot), sr = sin(rot);
    float3 q = float3(cr * rel.x - sr * rel.y, sr * rel.x + cr * rel.y, p.z);

    float swell = fbm3(q * float3(0.28f, 0.28f, 0.12f));
    float d     = (2.85f - swell * 0.55f) - length(rel);
    return float2(d, swell);
}

// 4-tap tetrahedron normal for the 3D cloud-tunnel surface.
float3 calc_tunnel_normal(float3 p, float wall_twist, float curve_amp)
{
    static const float e = 0.08f;
    float3 k1 = float3( 1.0f, -1.0f, -1.0f);
    float3 k2 = float3(-1.0f, -1.0f,  1.0f);
    float3 k3 = float3(-1.0f,  1.0f, -1.0f);
    float3 k4 = float3( 1.0f,  1.0f,  1.0f);
    return normalize(
        k1 * map_tunnel(p + k1 * e, wall_twist, curve_amp).x +
        k2 * map_tunnel(p + k2 * e, wall_twist, curve_amp).x +
        k3 * map_tunnel(p + k3 * e, wall_twist, curve_amp).x +
        k4 * map_tunnel(p + k4 * e, wall_twist, curve_amp).x
    );
}

// 3D Mandelbox fractal-into-fractal hyper-tunnel SDF.
// Returns (signed_distance, orbit_trap) for recursive iridescent coloring.
float2 map_fractal_tunnel(float3 p, float t_time, float curve_amp)
{
    float2 rel = p.xy - tunnel_center(p.z, curve_amp);

    // Repeat infinite nested chambers along Z with a slight per-chamber twist.
    float cell_z = floor(p.z / 6.0f + 0.5f);
    float z_rep = p.z - 6.0f * cell_z;
    float twist = cell_z * 0.42f + t_time * 0.08f;
    float ct = cos(twist), st = sin(twist);
    float2 rxy = float2(ct * rel.x - st * rel.y, st * rel.x + ct * rel.y);

    float3 pos = float3(rxy, z_rep);
    float4 z = float4(pos * 0.85f, 1.0f);
    float4 c = float4(0.85f + 0.12f * sin(t_time * 0.45f),
                      -0.62f + 0.08f * cos(t_time * 0.37f),
                      0.55f,
                      0.0f);

    float orbit_trap = 1e6f;
    static const float kScale = 2.15f;

    for (int i = 0; i < 6; ++i)
    {
        // Box fold
        z.xyz = clamp(z.xyz, -1.0f, 1.0f) * 2.0f - z.xyz;
        // Sphere fold
        float r2 = dot(z.xyz, z.xyz);
        orbit_trap = min(orbit_trap, r2);
        if (r2 < 0.25f)
            z *= 4.0f;
        else if (r2 < 1.0f)
            z /= r2;
        z = z * kScale + c;
    }

    float fractal_d = (length(z.xyz) - 1.2f) / max(abs(z.w), 1e-4f);
    // Keep a safe open flight corridor down the center of the recursive architecture.
    float corridor = 1.65f - length(rel);
    return float2(max(fractal_d, corridor), orbit_trap);
}

float3 calc_fractal_normal(float3 p, float t_time, float curve_amp)
{
    static const float e = 0.015f;
    float3 k1 = float3( 1.0f, -1.0f, -1.0f);
    float3 k2 = float3(-1.0f, -1.0f,  1.0f);
    float3 k3 = float3(-1.0f,  1.0f, -1.0f);
    float3 k4 = float3( 1.0f,  1.0f,  1.0f);
    return normalize(
        k1 * map_fractal_tunnel(p + k1 * e, t_time, curve_amp).x +
        k2 * map_fractal_tunnel(p + k2 * e, t_time, curve_amp).x +
        k3 * map_fractal_tunnel(p + k3 * e, t_time, curve_amp).x +
        k4 * map_fractal_tunnel(p + k4 * e, t_time, curve_amp).x
    );
}

// Smooth cosine palette for iridescent fractal filigree.
float3 fractal_palette(float t)
{
    float3 a = float3(0.18f, 0.28f, 0.56f);
    float3 b = float3(0.32f, 0.36f, 0.42f);
    float3 c = float3(1.00f, 1.00f, 1.00f);
    float3 d = float3(0.55f, 0.68f, 0.92f);
    return a + b * cos(6.2831853f * (c * t + d));
}

// Smoothly interpolates and refines the exact crossing of a concentric cylinder
// inside the curving tunnel so no discrete raymarch-step rings appear.
float refine_radius_crossing(float3 ro, float3 rd, float t_prev, float r_prev,
                             float t_curr, float r_curr, float target_r, float curve_amp)
{
    float f = saturate((target_r - r_prev) / max(r_curr - r_prev, 1e-4f));
    float t_est = lerp(t_prev, t_curr, f);
    float3 p_mid = ro + rd * t_est;
    float r_mid = length(p_mid.xy - tunnel_center(p_mid.z, curve_amp));
    if (r_mid < target_r)
    {
        float f2 = saturate((target_r - r_mid) / max(r_curr - r_mid, 1e-4f));
        return lerp(t_est, t_curr, f2);
    }
    float f2 = saturate((target_r - r_prev) / max(r_mid - r_prev, 1e-4f));
    return lerp(t_prev, t_est, f2);
}

// Evaluates one translucent parallax shell nested inside the main tunnel wall.
float3 eval_parallax_shell(float3 ro, float3 rd, float t_shell, float kMaxDist,
                           float cam_z_live, float curve_amp, float wall_twist,
                           float smear_z, float warp_amp, float dark_cut, float brightness,
                           float depth_fade, float speed_boost, float twist_mult,
                           float ang_freq, float cut_offset, float weight, float3 seed_off)
{
    float3 p_in = ro + rd * t_shell;
    float2 rel_in = p_in.xy - tunnel_center(p_in.z, curve_amp);
    float in_rot = p_in.z * (wall_twist * twist_mult);
    float ci = cos(in_rot), si = sin(in_rot);
    float2 ri = float2(ci * rel_in.x - si * rel_in.y, si * rel_in.x + ci * rel_in.y);
    float a_in = atan2(ri.y, ri.x);

    float fast_z = p_in.z + cam_z_live * speed_boost;
    float3 fp_base = float3(cos(a_in) * ang_freq, sin(a_in) * ang_freq, fast_z * smear_z * 0.95f) + seed_off;
    float f_warp = fbm3(fp_base * 0.72f + float3(2.3f, -1.7f, 0.5f));
    float3 fp = fp_base + float3(f_warp * warp_amp, -f_warp * warp_amp, f_warp * warp_amp * 0.90f);

    float fn = fbm3(fp) * 0.55f + blotch3(fp * 1.10f) * 0.55f;
    float f_lo = min(dark_cut + cut_offset, 0.90f);
    float f_hi = min(dark_cut + cut_offset + 0.32f, 0.99f);
    float fmask = smoothstep(f_lo, f_hi, fn);
    fmask *= fmask;

    float3 in_col = lerp(float3(0.08f, 0.24f, 0.82f), float3(0.56f, 0.75f, 1.00f), fmask);
    float in_fade = exp(-t_shell * depth_fade) * smoothstep(kMaxDist, kMaxDist * 0.35f, t_shell) * smoothstep(0.8f, 3.2f, t_shell);
    return in_col * fmask * brightness * weight * in_fade;
}

// Helper wave height for the organic emerald sea of the Culture Energy Grid.
float grid_sea_height(float2 xz, float grid_time, float detail_vis)
{
    float w1 = fbm3(float3(xz * 0.022f + float2(grid_time * 0.08f, -grid_time * 0.14f), grid_time * 0.18f));
    float w2 = fbm3(float3(xz * 0.055f + float2(-grid_time * 0.12f, grid_time * 0.10f), grid_time * 0.30f + 7.1f));
    float rip = noise3(float3(xz * 0.24f + float2(0.0f, -grid_time * 0.35f), grid_time * 1.35f));
    float fine = noise3(float3(xz * 0.72f + float2(grid_time * 0.2f, 0.0f), grid_time * 2.1f));
    return w1 * 0.50f + w2 * 0.34f + rip * 0.18f * detail_vis + fine * 0.11f * detail_vis;
}

// Evaluates Iain M. Banks' Culture Energy Grid hyperspace dimension:
//   Above: infinite pitch-black vault speckled with cold stars
//   Below: endless organic emerald-green sea with billions of lapping white wave crests
float3 eval_culture_grid(float3 ray, float grid_z, float grid_time, float3 realspace_sky)
{
    float cam_y = 18.0f + sin(grid_time * 0.70f) * 0.85f;
    float3 ro = float3(0.0f, cam_y, grid_z);

    // Horizon mist bridges the boiling emerald sea and the black starry vault above.
    float3 horizon_jade = float3(0.08f, 0.42f, 0.24f);
    float3 sky_col = float3(0.0002f, 0.0005f, 0.0008f) + realspace_sky * 0.28f;
    float sky_glow = exp(-max(ray.y, 0.0f) * 9.5f);
    sky_col += horizon_jade * sky_glow * 0.55f;

    float3 base_col = sky_col;

    // --- Infinite Organic Emerald Sea of the Energy Grid (y = 0, no literal squares!) ---
    if (ray.y < -0.002f)
    {
        float t_sea = cam_y / (-ray.y);
        float2 xz = ro.xz + ray.xz * t_sea;

        // Attenuate ultra-high frequency shimmer smoothly with distance to avoid aliasing.
        float detail_vis = exp(-t_sea * 0.011f);
        float height = grid_sea_height(xz, grid_time, detail_vis);

        // Quick 3D wave-slope highlight so swells catch crisp shimmering silver-white glints.
        float eps = 0.85f;
        float hx = grid_sea_height(xz + float2(eps, 0.0f), grid_time, detail_vis);
        float hz = grid_sea_height(xz + float2(0.0f, eps), grid_time, detail_vis);
        float3 n = normalize(float3(height - hx, 0.22f, height - hz));
        float fresnel = pow(1.0f - saturate(dot(n, -ray)), 3.2f);
        float glint = pow(saturate(dot(reflect(ray, n), normalize(float3(0.0f, 0.18f, 1.0f)))), 14.0f) * detail_vis;

        // Billions of sharp, lapping white-hot wave crests across the green sea!
        float crest = smoothstep(0.55f, 0.87f, height);
        float foam = pow(crest, 2.4f);

        float3 abyss_green   = float3(0.001f, 0.014f, 0.007f);
        float3 deep_emerald  = float3(0.009f, 0.145f, 0.068f);
        float3 bright_virid  = float3(0.055f, 0.450f, 0.200f);
        float3 white_crest   = float3(0.880f, 1.000f, 0.930f);

        float3 sea_col = lerp(abyss_green, deep_emerald, smoothstep(0.22f, 0.56f, height));
        sea_col = lerp(sea_col, bright_virid, smoothstep(0.46f, 0.80f, height));
        sea_col += white_crest * (foam * 1.20f + glint * 0.70f);
        sea_col += float3(0.06f, 0.32f, 0.18f) * fresnel * 0.55f;

        // Ethereal jade-white Gridfire mist toward the infinite horizon.
        float sea_haze = 1.0f - exp(-t_sea * 0.0048f);
        base_col = lerp(sea_col, horizon_jade * 0.72f + float3(0.08f, 0.14f, 0.11f), sea_haze);
    }

    // Subtle soft horizon band uniting sea and starry vault.
    float h_band = exp(-abs(ray.y) * 18.0f);
    base_col += float3(0.16f, 0.56f, 0.34f) * h_band * 0.32f;
    return base_col;
}

[shader("fragment")]
float4 fragmentMain(SkyVertexOut input) : SV_Target0
{
    // Reconstruct world-space view ray matching stars.slang's Vulkan Y-down projection.
    float aspect = root.cam_right.w;
    float rx = input.ndc.x * root.tan_half_fov * aspect;
    float ry = -input.ndc.y * root.tan_half_fov;
    float star_warp_in  = root.tunnel_p0.x;
    float fold_in       = root.tunnel_p0.y;
    float tunnel_mix_in = root.warp_params.y;
    float beta = (fold_in > 0.001f) ? 0.0f : clamp(star_warp_in * tunnel_mix_in * 0.88f, 0.0f, 0.90f);

    float3 cam_ray = normalize(float3(rx, ry, 1.0f));
    if (fold_in > 0.001f)
    {
        // Inverse gravitational-lens deflection scaled to the approaching 3D tunnel mouth.
        float mouth_dist = 65.0f * pow(1.0f - fold_in, 1.75f);
        float ap_r = min(2.85f / max(mouth_dist, 0.8f), 4.0f);
        float2 rp = float2(rx, ry);
        float r = length(rp);
        float r_src = sqrt(max(r * r - ap_r * ap_r * 0.65f, 0.0f));
        float swirl = -sin(fold_in * 3.1415926f) * 0.35f * exp(-r / max(ap_r * 1.4f, 0.16f));
        float cs = cos(swirl), sn = sin(swirl);
        float2 rot_rp = float2(cs * rp.x - sn * rp.y, sn * rp.x + cs * rp.y);
        float scale = (r > 1e-4f) ? (r_src / r) : 0.0f;
        cam_ray = normalize(float3(rot_rp.x * scale, rot_rp.y * scale, 1.0f));
    }
    else if (beta > 0.001f)
    {
        // Inverse Einstein relativistic aberration (-beta): bends the Milky Way forward
        // into a halo locked 1-to-1 with the warped background stars!
        float roll_s = root.tunnel_p2.w * 0.35f * star_warp_in * tunnel_mix_in;
        float crs = cos(-roll_s), srs = sin(-roll_s);
        float ux = crs * cam_ray.x - srs * cam_ray.y;
        float uy = srs * cam_ray.x + crs * cam_ray.y;
        float uz = cam_ray.z;
        float denom = max(1.0f - beta * uz, 0.05f);
        float gamma_inv = sqrt(max(1.0f - beta * beta, 0.01f));
        cam_ray = normalize(float3(ux * gamma_inv / denom, uy * gamma_inv / denom, (uz - beta) / denom));
    }
    float3 ray = normalize(root.cam_forward.xyz * cam_ray.z + root.cam_right.xyz * cam_ray.x + root.cam_up.xyz * cam_ray.y);

    // Project the ray into galactic coordinates.
    float3 gal = float3(
        dot(ray, root.gal_right.xyz),
        dot(ray, root.gal_up.xyz),
        dot(ray, root.gal_forward.xyz)
    );

    // Deep, cold interstellar void.
    float3 color = float3(0.00045f, 0.00065f, 0.0013f);

    // Unresolved Milky Way band hugging the galactic equator (gal.y ~= 0).
    float plane_narrow = exp(-abs(gal.y) * 6.0f);
    float plane_wide   = exp(-abs(gal.y) * 2.7f);

    // Subtle bulge brighter toward the galactic center (gal.z > 0).
    float center_factor = pow(max(0.0f, gal.z * 0.5f + 0.5f), 2.4f);

    // Organic clouds and dark dust rift along the galactic plane.
    float cloud = fbm(gal * 3.8f + float3(1.2f, -0.7f, 2.4f));
    float rift_noise = fbm(gal * 6.5f + float3(-4.1f, 2.3f, 0.8f));
    float rift_mask = exp(-pow(gal.y * 12.0f + (rift_noise - 0.5f) * 0.9f, 2.0f));
    float dust = 1.0f - 0.68f * rift_mask * smoothstep(0.32f, 0.72f, rift_noise);

    // Restrained cool silver-blue band with a faint warm blush near the core.
    float3 cold_mist = float3(0.011f, 0.015f, 0.028f);
    float3 warm_core = float3(0.028f, 0.023f, 0.020f);
    float3 milky_tint = lerp(cold_mist, warm_core, center_factor * 0.65f);

    float density = (plane_narrow * 0.85f + plane_wide * 0.25f)
                  * (0.55f + 0.9f * cloud)
                  * (0.45f + 0.95f * center_factor)
                  * dust;

    color += milky_tint * density;
    float3 realspace_sky = color;

    float stretch    = root.warp_params.x;
    float tunnel_mix = root.warp_params.y;
    float flash      = root.warp_params.z;
    float t_time     = root.warp_params.w;

    // Dim realspace Milky Way slightly as starlines stretch toward infinite speed.
    color *= (1.0f - stretch * 0.72f);

    if (tunnel_mix > 0.001f || flash > 0.001f)
    {
        float fractal_mix = root.gal_up.w;
        float rad = length(float2(rx, ry));
        float rad2 = rx * rx + ry * ry;

        // Subtle outer corner falloff keeps the periphery dark and dramatic.
        float vig = smoothstep(1.75f, 0.65f, rad);

        float wall_twist = root.tunnel_p0.z;
        float curve_amp  = root.tunnel_p0.w;
        float smear_z    = root.tunnel_p1.x;
        float warp_amp   = root.tunnel_p1.y;
        float dark_cut   = root.tunnel_p1.z;
        float brightness = root.tunnel_p1.w;
        float depth_fade = root.tunnel_p2.x;
        float graze_soft = root.tunnel_p2.y;
        float cam_z_live = root.tunnel_p2.z;
        float roll_live  = root.tunnel_p2.w;

        float3 cloud_tunnel = float3(0.0f, 0.0f, 0.0f);
        if (fractal_mix < 0.999f)
        {
            // High-speed flight down a long, gently curving cavernous tunnel.
            float cam_z = cam_z_live;
            float3 ro = float3(tunnel_center(cam_z, curve_amp), cam_z);
            float3 target = float3(tunnel_center(cam_z + 15.0f, curve_amp), cam_z + 15.0f);
            float3 t_fwd = normalize(target - ro);

            // Hypnotic barrel-roll rotation while keeping the vanishing throat steady.
            float roll = roll_live;
            float3 world_up = float3(sin(roll), cos(roll), 0.0f);
            float3 t_right = normalize(cross(t_fwd, world_up));
            float3 t_up = normalize(cross(t_right, t_fwd));

            float3 rd = normalize(
                t_fwd * max(0.45f, 1.0f - 0.14f * rad2) +
                t_right * (rx * (1.0f + 0.24f * rad2)) +
                t_up    * (ry * (1.0f + 0.24f * rad2))
            );

            static const int kMaxSteps = 96;
            static const float kMaxDist = 155.0f;
            static const float kNearRadius = 1.92f;
            static const float kMidRadius  = 2.38f;
            float t = 0.2f;
            float t_prev = t;
            float r_prev = 0.0f;
            float t_near = 0.0f;
            float t_mid  = 0.0f;
            bool has_near = false;
            bool has_mid  = false;
            bool hit = false;
            float mouth_alpha = 1.0f;

            // Real 3D tunnel mouth approaching from 65 units ahead during Fold Jump!
            if (fold_in > 0.001f)
            {
                float mouth_dist = 65.0f * pow(1.0f - fold_in, 1.75f);
                float z_mouth = cam_z + mouth_dist;
                float t_mouth = (rd.z > 0.05f) ? ((z_mouth - ro.z) / rd.z) : 1e6f;
                float3 p_mouth = ro + rd * t_mouth;
                float r_mouth = length(p_mouth.xy - tunnel_center(z_mouth, curve_amp));
                mouth_alpha = smoothstep(3.05f, 2.35f, r_mouth) * smoothstep(0.0f, 0.14f, fold_in);
                if (mouth_alpha > 0.001f && t_mouth > 0.2f)
                {
                    t = t_mouth;
                    t_prev = t_mouth;
                    r_prev = r_mouth;
                }
            }

            if (mouth_alpha > 0.001f)
            {
                for (int i = 0; i < kMaxSteps; ++i)
                {
                    float3 p_cur = ro + rd * t;
                    float r_rel = length(p_cur.xy - tunnel_center(p_cur.z, curve_amp));
                    if (!has_near && r_rel >= kNearRadius)
                    {
                        t_near = refine_radius_crossing(ro, rd, t_prev, r_prev, t, r_rel, kNearRadius, curve_amp);
                        has_near = true;
                    }
                    if (!has_mid && r_rel >= kMidRadius)
                    {
                        t_mid = refine_radius_crossing(ro, rd, t_prev, r_prev, t, r_rel, kMidRadius, curve_amp);
                        has_mid = true;
                    }
                    float2 res = map_tunnel(p_cur, wall_twist, curve_amp);
                    if (res.x < 0.025f)
                    {
                        hit = true;
                        break;
                    }
                    t_prev = t;
                    r_prev = r_rel;
                    t += max(res.x * 0.72f, 0.08f);
                    if (t > kMaxDist)
                        break;
                }
            }

            // True pitch-black abyss at the vanishing point (with optional faint Milky Way behind).
            float bg_stars = root.gal_forward.w;
            float3 abyss_col = float3(0.0001f, 0.0002f, 0.0008f) + realspace_sky * (bg_stars * 0.45f);
            cloud_tunnel = abyss_col;
            if (hit)
            {
                float3 hit_p = ro + rd * t;
                float3 N = calc_tunnel_normal(hit_p, wall_twist, curve_amp);

                // Gentle curvature shading so the smooth tube still reads in 3D (not bubbles!).
                float3 light_pos = float3(tunnel_center(hit_p.z + 8.0f, curve_amp), hit_p.z + 8.0f);
                float3 L = normalize(light_pos - hit_p);
                float curve_shade = 0.75f + 0.25f * saturate(dot(N, L));

                // Coordinates plastered smoothly along the curved tunnel wall.
                float2 rel = hit_p.xy - tunnel_center(hit_p.z, curve_amp);
                float wall_rot = hit_p.z * wall_twist;
                float cr = cos(wall_rot), sr = sin(wall_rot);
                float2 rr = float2(cr * rel.x - sr * rel.y, sr * rel.x + cr * rel.y);
                float wall_a = atan2(rr.y, rr.x);

                // Seamless cylindrical coords heavily smeared along Z for high-velocity streaks.
                float3 surf_p = float3(cos(wall_a) * 2.1f, sin(wall_a) * 2.1f, hit_p.z * smear_z);
                float warp = fbm3(surf_p * 0.75f + float3(2.3f, -1.7f, 0.5f));
                float3 wp = surf_p + float3(warp * warp_amp, -warp * warp_amp, warp * warp_amp * 0.94f);

                // Two layered emissive light-splotch fields smeared down the smooth wall.
                float splotch_cells = blotch3(wp * float3(1.1f, 1.1f, 0.9f));
                float splotch_smoke = fbm(wp * float3(1.35f, 1.35f, 1.1f));
                float splotch = splotch_cells * 0.52f + splotch_smoke * 0.58f;

                // Much darker tunnel wall: squared high-contrast mask leaves wide pitch-black gaps.
                float mask = smoothstep(dark_cut, min(dark_cut + 0.32f, 0.99f), splotch);
                mask = mask * mask;
                float hot  = pow(mask, 2.0f);

                // Independent low-frequency tone field for a rich range of dark-to-bright blues.
                float tone   = fbm3(wp * 0.55f + float3(-9.2f, 4.7f, -3.1f));
                float tone_v = smoothstep(0.20f, 0.80f, tone);
                float shade  = saturate(mask * (0.35f + 0.85f * tone_v));

                float3 midnight_navy = float3(0.005f, 0.016f, 0.14f);
                float3 royal_indigo  = float3(0.025f, 0.090f, 0.48f);
                float3 mid_sapphire  = float3(0.110f, 0.320f, 0.90f);
                float3 periwinkle    = float3(0.620f, 0.800f, 1.00f);

                float3 splotch_col = lerp(midnight_navy, royal_indigo, smoothstep(0.00f, 0.42f, shade));
                splotch_col = lerp(splotch_col, mid_sapphire, smoothstep(0.32f, 0.78f, shade));
                splotch_col = lerp(splotch_col, periwinkle, hot * (0.45f + 0.55f * tone_v));

                float mask_lit = mask * (0.35f + 0.85f * tone_v);
                float surge = 0.88f + 0.22f * sin(hit_p.z * 0.16f - t_time * 3.0f);
                float3 wall_col = splotch_col * mask_lit * curve_shade * surge * brightness;

                // Grazing-angle fade + smooth far-distance attenuation dissolve any
                // silhouette edge at the vanishing point into the dark abyss.
                float graze = smoothstep(0.0f, max(graze_soft, 0.001f), saturate(dot(N, -rd)));
                float depth_atten = exp(-t * depth_fade) * smoothstep(kMaxDist, kMaxDist * 0.35f, t);
                cloud_tunnel = abyss_col + wall_col * depth_atten * graze;
            }

            // 3-layer unified parallax wall (R=2.85 @ 1.00x, R=2.38 @ 1.28x, R=1.92 @ 1.62x)
            // all sharing the same sapphire/periwinkle palette, warp, and darkness!
            if (has_mid && t_mid < t)
            {
                cloud_tunnel += eval_parallax_shell(
                    ro, rd, t_mid, kMaxDist, cam_z_live, curve_amp, wall_twist,
                    smear_z, warp_amp, dark_cut, brightness, depth_fade,
                    0.28f, 1.10f, 2.25f, 0.02f, 0.42f, float3(0.0f, 0.0f, 0.0f));
            }
            if (has_near && t_near < t)
            {
                cloud_tunnel += eval_parallax_shell(
                    ro, rd, t_near, kMaxDist, cam_z_live, curve_amp, wall_twist,
                    smear_z, warp_amp, dark_cut, brightness, depth_fade,
                    0.62f, 1.24f, 2.75f, 0.06f, 0.34f, float3(6.7f, -4.3f, 9.1f));
            }
        }

        float3 fractal_tunnel = float3(0.0f, 0.0f, 0.0f);
        if (fractal_mix > 0.001f)
        {
            float cam_z = t_time * 22.0f;
            float3 ro = float3(tunnel_center(cam_z, curve_amp), cam_z);
            float3 target = float3(tunnel_center(cam_z + 7.0f, curve_amp), cam_z + 7.0f);
            float3 t_fwd = normalize(target - ro);

            float roll = t_time * 0.14f;
            float3 world_up = float3(sin(roll), cos(roll), 0.0f);
            float3 t_right = normalize(cross(t_fwd, world_up));
            float3 t_up = normalize(cross(t_right, t_fwd));

            float3 rd = normalize(
                t_fwd * max(0.45f, 1.0f - 0.12f * rad2) +
                t_right * (rx * (1.0f + 0.22f * rad2)) +
                t_up    * (ry * (1.0f + 0.22f * rad2))
            );

            static const int kFracSteps = 64;
            static const float kFracMaxDist = 30.0f;
            float t = 0.15f;
            float hit_trap = 0.0f;
            int steps_taken = 0;
            bool hit = false;

            for (int i = 0; i < kFracSteps; ++i)
            {
                steps_taken = i;
                float2 res = map_fractal_tunnel(ro + rd * t, t_time, curve_amp);
                if (res.x < 0.008f)
                {
                    hit = true;
                    hit_trap = res.y;
                    break;
                }
                t += max(res.x * 0.72f, 0.02f);
                if (t > kFracMaxDist)
                    break;
            }

            float3 throat_col = float3(0.48f, 0.72f, 1.00f);
            fractal_tunnel = throat_col * 0.85f;

            if (hit)
            {
                float3 hit_p = ro + rd * t;
                float3 N = calc_fractal_normal(hit_p, t_time, curve_amp);

                float3 light_pos = float3(tunnel_center(hit_p.z + 5.0f, curve_amp), hit_p.z + 5.0f);
                float3 L = normalize(light_pos - hit_p);

                float diff = saturate(dot(N, L) * 0.65f + 0.35f);
                float rim  = pow(1.0f - saturate(dot(N, -rd)), 2.2f);
                float ao   = saturate(1.0f - float(steps_taken) / float(kFracSteps));
                ao = pow(ao, 1.6f);

                // Iridescent recursive orbit-trap coloring (deep indigo -> cyan -> filigree highlights).
                float pal_t = clamp(sqrt(hit_trap) * 0.55f + hit_p.z * 0.025f - t_time * 0.08f, 0.0f, 10.0f);
                float3 base_col = fractal_palette(pal_t);
                float3 filigree = float3(0.75f, 0.90f, 1.00f);
                float3 accent   = float3(0.95f, 0.78f, 0.52f); // subtle gold hint on sharp ridges

                float3 wall_col = base_col * (0.20f + 0.95f * diff) * ao;
                wall_col += lerp(filigree, accent, smoothstep(0.6f, 1.0f, rim)) * rim * 0.85f * ao;

                float fog = 1.0f - exp(-t * 0.095f);
                fractal_tunnel = lerp(wall_col, throat_col, fog);
            }
        }

        float3 tunnel = lerp(cloud_tunnel, fractal_tunnel, fractal_mix);
        tunnel *= (0.16f + 0.84f * vig);

        float exit_p = root.grid_params.w;
        if (fold_in > 0.001f)
        {
            // Tunnel starts tiny & far away when it actually appears (fold_in = 0.32),
            // growing smoothly wider as speed increases toward the surge.
            float tunnel_p = smoothstep(0.32f, 1.0f, fold_in);
            if (tunnel_p > 0.001f)
            {
                float mouth_dist = 95.0f * pow(1.0f - tunnel_p, 1.25f);
                float z_mouth = cam_z_live + mouth_dist;
                float3 ro_m = float3(tunnel_center(cam_z_live, curve_amp), cam_z_live);
                float3 target_m = float3(tunnel_center(cam_z_live + 15.0f, curve_amp), cam_z_live + 15.0f);
                float3 tf = normalize(target_m - ro_m);
                float3 wu = float3(sin(roll_live), cos(roll_live), 0.0f);
                float3 tr = normalize(cross(tf, wu));
                float3 tu = normalize(cross(tr, tf));
                float3 rd_m = normalize(
                    tf * max(0.45f, 1.0f - 0.14f * rad2) +
                    tr * (rx * (1.0f + 0.24f * rad2)) +
                    tu * (ry * (1.0f + 0.24f * rad2))
                );
                float t_m = (rd_m.z > 0.05f) ? ((z_mouth - ro_m.z) / rd_m.z) : 1e6f;
                float r_m = length((ro_m + rd_m * t_m).xy - tunnel_center(z_mouth, curve_amp));
                float tunnel_emerge = smoothstep(0.0f, 0.22f, tunnel_p);
                float edge_noise = (fbm3(float3(rd_m.xy * 3.2f, tunnel_p * 1.8f + cam_z_live * 0.015f)) - 0.5f) * 0.85f;
                float mouth_alpha = smoothstep(3.55f, 1.45f, r_m + edge_noise) * tunnel_emerge;
                color = lerp(realspace_sky, tunnel, mouth_alpha);
            }
            else
            {
                color = realspace_sky;
            }
        }
        else if (exit_p > 0.001f)
        {
            // Forward plunge back into Realspace: portal opens ahead in the center of the tunnel
            // and expands outward past your periphery as you fly through it.
            float portal_p = smoothstep(0.22f, 1.0f, exit_p);
            if (portal_p > 0.001f)
            {
                float exit_dist = 65.0f * pow(1.0f - portal_p, 1.75f);
                float z_exit = cam_z_live + exit_dist;
                float3 ro_m = float3(tunnel_center(cam_z_live, curve_amp), cam_z_live);
                float3 target_m = float3(tunnel_center(cam_z_live + 15.0f, curve_amp), cam_z_live + 15.0f);
                float3 tf = normalize(target_m - ro_m);
                float3 wu = float3(sin(roll_live), cos(roll_live), 0.0f);
                float3 tr = normalize(cross(tf, wu));
                float3 tu = normalize(cross(tr, tf));
                float3 rd_m = normalize(
                    tf * max(0.45f, 1.0f - 0.14f * rad2) +
                    tr * (rx * (1.0f + 0.24f * rad2)) +
                    tu * (ry * (1.0f + 0.24f * rad2))
                );
                float t_m = (rd_m.z > 0.05f) ? ((z_exit - ro_m.z) / rd_m.z) : 1e6f;
                float r_m = length((ro_m + rd_m * t_m).xy - tunnel_center(z_exit, curve_amp));
                float edge_noise = (fbm3(float3(rd_m.xy * 3.2f, portal_p * 1.8f + cam_z_live * 0.015f)) - 0.5f) * 0.85f;
                float portal_alpha = smoothstep(3.55f, 1.45f, r_m + edge_noise) * smoothstep(0.0f, 0.20f, portal_p);
                color = lerp(tunnel, realspace_sky, portal_alpha);
            }
            else
            {
                color = tunnel;
            }
        }
        else
        {
            color = lerp(color, tunnel, tunnel_mix);

            // Crisp cold blue-white radial flash during classic Star Wars breach and reversion.
            float flash_profile = 0.28f + 1.35f * exp(-rad * 2.8f);
            color += float3(0.68f, 0.88f, 1.00f) * flash * flash_profile;
        }
    }

    // Iain M. Banks Culture Energy Grid hyperspace dimension (toggle with G).
    float grid_mix = root.grid_params.x;
    if (grid_mix > 0.001f)
    {
        float3 grid_ray = normalize(root.cam_forward.xyz + root.cam_right.xyz * rx + root.cam_up.xyz * ry);
        float3 grid_col = eval_culture_grid(grid_ray, root.grid_params.y, root.grid_params.z, realspace_sky);
        color = lerp(color, grid_col, grid_mix);
    }

    return float4(color, 1.0f);
}
