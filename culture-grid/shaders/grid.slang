// Standalone Iain M. Banks Culture Energy Grid shader:
//   Above horizon: infinite pitch-black cosmic vault + whisper-subtle Milky Way
//   Below horizon: endless organic emerald-green energy sea with billions of lapping white wave crests
//   Zero literal square grid lines, zero radial blue blur, zero tunnel rotation.

#include <NoGraphicsAPI/shader.slang>
#include "grid_shared.h"

GPU_ROOT(GridRoot, root);

struct GridVertexOut
{
    float4 position : SV_Position;
    float2 ndc      : TEXCOORD0;
};

[shader("vertex")]
GridVertexOut vertexMain(uint vertex_id : SV_VertexID)
{
    float2 pos = float2(
        (vertex_id == 1) ? 3.0f : -1.0f,
        (vertex_id == 2) ? 3.0f : -1.0f
    );
    GridVertexOut out;
    out.position = float4(pos, 0.0f, 1.0f);
    out.ndc = pos;
    return out;
}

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

// Alias-free, sparse 2D star plane layer for the infinite overhead Realspace ceiling.
float3 eval_star_plane_layer(float2 xz, float cell_size, float px_x, float px_z, float2 fwd_2d, float2 right_2d, float seed, float bright_scale, float density, float ultra)
{
    // Filter against the true foreshortened depth footprint so stars never compress into moiré near the horizon.
    float alias_fade = smoothstep(px_z * 1.4f, px_z * 4.2f, cell_size);
    if (alias_fade <= 0.001f)
        return float3(0.0f, 0.0f, 0.0f);

    float2 p = xz / cell_size;
    float2 cell = floor(p);
    float2 f = frac(p);

    float3 sum = float3(0.0f, 0.0f, 0.0f);
    // Check 2x2 nearest neighbor cells around the closest corner to avoid border clipping.
    float ox_start = (f.x < 0.5f) ? -1.0f : 0.0f;
    float oy_start = (f.y < 0.5f) ? -1.0f : 0.0f;
    for (int j = 0; j < 2; ++j)
    {
        for (int i = 0; i < 2; ++i)
        {
            float2 c = cell + float2(ox_start + float(i), oy_start + float(j));
            float h3 = hash31(float3(c, seed + 53.1f));
            if (h3 < (1.0f - density))
                continue;

            float h1 = hash31(float3(c, seed + 11.7f));
            float h2 = hash31(float3(c, seed + 29.3f));
            float h4 = hash31(float3(c, seed + 79.9f));
            float h5 = hash31(float3(c, seed + 131.7f));

            // Keep stars well inside their cell so they stay crisp.
            float2 star_pos = c + float2(0.16f + h1 * 0.68f, 0.16f + h2 * 0.68f);
            float2 delta = (p - star_pos) * cell_size;
            float2 d_px_v = float2(dot(delta, right_2d) / max(px_x, 1e-4f),
                                   dot(delta, fwd_2d)   / max(px_z, 1e-4f));
            float d_px = length(d_px_v);

            // Steep power-law brightness + randomized core/halo size so big stars are rare and varied.
            float b_norm = (h3 - (1.0f - density)) / max(density, 1e-4f);
            float b = min((0.16f + pow(b_norm, 7.5f) * 4.2f) * bright_scale, 3.2f);
            float big_t = smoothstep(1.4f, 4.2f, b);
            float core_k = lerp(4.8f, 2.2f, h5) * lerp(1.0f, lerp(0.95f, 0.48f, h5), big_t);
            float halo_k = lerp(1.15f, 0.42f, h5);
            float core = exp(-d_px * d_px * core_k);
            float halo = exp(-d_px * halo_k) * lerp(0.08f, 0.16f, h5) * big_t;
            float cross_glint = 0.0f;
            if (ultra > 0.001f && b > 2.6f)
            {
                cross_glint = (exp(-abs(d_px_v.x) * 1.6f) * exp(-abs(d_px_v.y) * 0.18f)
                             + exp(-abs(d_px_v.y) * 1.6f) * exp(-abs(d_px_v.x) * 0.18f))
                             * 0.18f * smoothstep(2.6f, 4.6f, b) * ultra;
            }

            // Restrained cold spectral tint (white, icy blue-white, pale gold, soft amber).
            float3 col = float3(0.95f, 0.97f, 1.00f);
            if (h4 < 0.28f)      col = float3(0.68f, 0.82f, 1.00f);
            else if (h4 > 0.82f) col = float3(1.00f, 0.88f, 0.72f);

            // In Ultra mode, mix in vivid O-supergiants, golden K-giants, and deep crimson M-giants.
            if (ultra > 0.001f)
            {
                float3 ultra_col = col;
                if (h4 < 0.12f)      ultra_col = float3(0.50f, 0.74f, 1.00f);
                else if (h4 > 0.92f) ultra_col = float3(1.00f, 0.34f, 0.16f);
                else if (h4 > 0.78f) ultra_col = float3(1.00f, 0.78f, 0.42f);
                col = lerp(col, ultra_col, ultra);
            }

            float intensity = b * (core + halo + cross_glint) * alias_fade;
            float white_mix = saturate((intensity - 0.85f) * 0.35f);
            sum += lerp(col, float3(1.0f, 1.0f, 1.0f), white_mix) * intensity;
        }
    }
    return sum;
}

// Staggered-height star slab layer so overhead stars drift with true 3D depth parallax.
float3 eval_star_slab_layer(float3 ray, float travel_z, float sky_h,
                            float pixel_angle, float2 fwd_2d, float2 right_2d,
                            float cell_size, float seed, float bright_scale, float density,
                            float haze_k, float ultra)
{
    float t_sky = sky_h / ray.y;
    float2 sky_xz = float2(ray.x * t_sky, travel_z + ray.z * t_sky);
    float px_x = t_sky * pixel_angle;
    float px_z = px_x / max(ray.y, 0.015f);
    float3 s = eval_star_plane_layer(sky_xz, cell_size, px_x, px_z, fwd_2d, right_2d, seed, bright_scale, density, ultra);
    return s * exp(-t_sky * haze_k);
}

// Volumetric 3D raymarched emission & reflection nebulae (Ultra mode only).
void eval_volumetric_nebula(float3 ray, float travel_z, float altitude, float sky_dist, float t, float ultra, int neb_steps,
                            out float3 out_glow, out float out_trans)
{
    out_glow = float3(0.0f, 0.0f, 0.0f);
    out_trans = 1.0f;

    float horizon_mask = smoothstep(0.06f, 0.26f, ray.y);
    if (horizon_mask <= 0.001f)
        return;

    float t0 = sky_dist / ray.y;
    float t1 = min((sky_dist + 760.0f) / ray.y, t0 + 2600.0f);
    if (t1 <= t0)
        return;

    float dist_fade = exp(-t0 * 0.00022f);
    if (dist_fade <= 0.005f)
        return;

    float dt_step = (t1 - t0) / float(neb_steps);
    float3 cam_pos = float3(0.0f, altitude, travel_z);

    float3 h_alpha = float3(0.82f, 0.09f, 0.26f);
    float3 o_iii   = float3(0.06f, 0.62f, 0.78f);
    float3 refl_b  = float3(0.18f, 0.28f, 0.88f);
    float3 gold_k  = float3(0.98f, 0.56f, 0.20f);

    float weight_scale = horizon_mask * dist_fade * ultra;

    for (int i = 0; i < neb_steps; ++i)
    {
        float ts = t0 + (float(i) + 0.5f) * dt_step;
        float3 vp = cam_pos + ray * ts;

        // Macro cloud envelope leaves vast pitch-black voids between distinct nebulae.
        float macro = noise3(vp * 0.00022f + float3(3.1f, 0.0f, 7.7f));
        float env = smoothstep(0.62f, 0.86f, macro);
        env *= smoothstep(0.45f, 0.78f, noise3(vp * 0.00011f + float3(41.3f, 0.0f, 19.1f)));
        if (env <= 0.001f)
            continue;

        // Soft vertical slab fade so clouds never clip sharply at y=760 or y=1520.
        float y_n = (vp.y - 760.0f) / 760.0f;
        float y_env = sin(saturate(y_n) * 3.14159265f);

        // Domain-warped 3D filaments for lacy ionized gas wisps.
        float3 warp = float3(
            noise3(vp * 0.0007f + float3(1.3f, 2.7f, 4.1f)),
            noise3(vp * 0.0007f + float3(5.9f, 0.4f, 8.2f)),
            noise3(vp * 0.0007f + float3(9.1f, 3.3f, 2.8f))
        ) - 0.5f;
        float wisp = fbm3(vp * 0.00135f + warp * 0.85f + float3(0.0f, t * 0.008f, 0.0f));
        float gas = env * y_env * smoothstep(0.28f, 0.82f, wisp);

        // Dark dust lanes absorb light from behind.
        float dust_n = noise3(vp * 0.0011f + float3(11.4f, 6.2f, 3.9f));
        float dust_lane = smoothstep(0.56f, 0.80f, dust_n) * env * y_env;
        float dust_dens = dust_lane * dt_step * 0.0022f * weight_scale;
        out_trans *= exp(-dust_dens);

        // Rich multi-band ionization palette.
        float band = noise3(vp * 0.00062f + float3(19.7f, 5.1f, 13.3f));
        float3 neb_col = lerp(h_alpha, o_iii, smoothstep(0.32f, 0.68f, band));
        float refl_mix = smoothstep(0.62f, 0.86f, noise3(vp * 0.00050f + float3(27.1f, 9.4f, 4.6f)));
        neb_col = lerp(neb_col, refl_b, refl_mix * 0.65f);
        neb_col = lerp(neb_col, gold_k, smoothstep(0.68f, 0.92f, wisp) * 0.45f);

        float dens = gas * dt_step * 0.00145f * weight_scale;
        out_glow += neb_col * dens * out_trans;
        out_trans *= exp(-dens * 0.30f);

        if (out_trans < 0.05f)
            break;
    }
}

// Flat 2D emission & reflection nebulae pinned directly onto the y = +760 Realspace sheet (Mode 0 Ultra).
void eval_flat_2d_nebula(float2 sky_xz, float px_z, float t, float ultra,
                        out float3 out_glow, out float out_trans)
{
    out_glow = float3(0.0f, 0.0f, 0.0f);
    out_trans = 1.0f;

    // Sparse double-gated macro envelope so flat nebulae come and go with vast dark voids between them.
    float macro = noise3(float3(sky_xz * 0.00026f + float2(3.1f, 7.7f), 1.3f));
    float env = smoothstep(0.54f, 0.72f, macro);
    env *= smoothstep(0.38f, 0.62f, noise3(float3(sky_xz * 0.00012f + float2(41.3f, 19.1f), 2.9f)));
    if (env <= 0.001f)
        return;

    // Filter fine lacy filaments smoothly against px_z so the sheet stays crisp with zero moiré.
    float detail_vis = smoothstep(140.0f, 22.0f, px_z);

    float2 warp = float2(
        noise3(float3(sky_xz * 0.00070f + float2(1.3f, 2.7f), 4.1f)),
        noise3(float3(sky_xz * 0.00070f + float2(5.9f, 0.4f), 8.2f))
    ) - 0.5f;
    float wisp_base = noise3(float3(sky_xz * 0.00095f + warp * 0.65f, 1.7f));
    float wisp_fine = fbm3(float3(sky_xz * 0.00165f + warp * 0.90f, t * 0.004f));
    float wisp = lerp(wisp_base, wisp_fine, detail_vis);
    float gas = env * smoothstep(0.26f, 0.72f, wisp);

    // Dark silhouetted dust lanes pinned on the 2D sheet dim stars behind them.
    float dust_n = noise3(float3(sky_xz * 0.00115f + warp * 0.35f + float2(11.4f, 6.2f), 3.9f));
    float dust_lane = smoothstep(0.56f, 0.80f, dust_n) * env * lerp(0.5f, 1.0f, detail_vis);
    out_trans = exp(-dust_lane * 1.15f * ultra);

    float3 h_alpha = float3(0.82f, 0.09f, 0.26f);
    float3 o_iii   = float3(0.06f, 0.62f, 0.78f);
    float3 refl_b  = float3(0.18f, 0.28f, 0.88f);
    float3 gold_k  = float3(0.98f, 0.56f, 0.20f);

    float band = noise3(float3(sky_xz * 0.00062f + float2(19.7f, 5.1f), 13.3f));
    float3 neb_col = lerp(h_alpha, o_iii, smoothstep(0.32f, 0.68f, band));
    float refl_mix = smoothstep(0.62f, 0.86f, noise3(float3(sky_xz * 0.00050f + float2(27.1f, 9.4f), 4.6f)));
    neb_col = lerp(neb_col, refl_b, refl_mix * 0.65f);
    neb_col = lerp(neb_col, gold_k, smoothstep(0.68f, 0.92f, wisp) * 0.45f);

    out_glow = neb_col * (gas * 1.45f * ultra);
}

// Sparse globular & open star clusters with 24 resolved member stars (Ultra mode only).
float3 eval_star_clusters(float2 xz, float px_x, float px_z, float2 fwd_2d, float2 right_2d, float ultra)
{
    float cell_size = 5800.0f;
    float alias_fade = smoothstep(px_z * 1.5f, px_z * 4.5f, cell_size);
    if (alias_fade <= 0.001f)
        return float3(0.0f, 0.0f, 0.0f);

    float2 p = xz / cell_size;
    float2 cell = floor(p);
    float2 f = frac(p);

    float3 sum = float3(0.0f, 0.0f, 0.0f);
    float ox_start = (f.x < 0.5f) ? -1.0f : 0.0f;
    float oy_start = (f.y < 0.5f) ? -1.0f : 0.0f;
    for (int j = 0; j < 2; ++j)
    {
        for (int i = 0; i < 2; ++i)
        {
            float2 c = cell + float2(ox_start + float(i), oy_start + float(j));
            float h_spawn = hash31(float3(c, 257.3f));
            if (h_spawn < 0.91f)
                continue;

            float h1 = hash31(float3(c, 31.3f));
            float h2 = hash31(float3(c, 59.1f));
            float h_type = hash31(float3(c, 101.9f));
            float h_size = hash31(float3(c, 151.3f));
            bool globular = (h_type < 0.55f);
            float cluster_rad = lerp(65.0f, 235.0f, h_size);

            float2 center = (c + float2(0.22f + h1 * 0.56f, 0.22f + h2 * 0.56f)) * cell_size;
            float2 rel_world = xz - center;
            float max_r = cluster_rad * 1.35f;
            if (dot(rel_world, rel_world) > (max_r * max_r))
                continue;

            // Subtle, world-scaled powdery core glow so clusters vary naturally and never bloom into solid orbs.
            float3 core_tint = globular ? float3(1.00f, 0.86f, 0.58f) : float3(0.58f, 0.80f, 1.00f);
            float r_norm = length(rel_world) / max(cluster_rad * 0.30f, 1.0f);
            float core_glow = exp(-r_norm * r_norm) * (globular ? 0.14f : 0.08f);
            float3 cluster_col = core_tint * core_glow;

            // 24 resolved member stars scattered radially around the cluster core.
            static const int kMembers = 24;
            for (int k = 0; k < kMembers; ++k)
            {
                float fk = float(k) + 1.0f;
                float ha = hash31(float3(c + float2(fk * 0.37f, fk * 0.71f), 19.3f));
                float hr = hash31(float3(c + float2(fk * 0.53f, fk * 0.29f), 67.1f));
                float hb = hash31(float3(c + float2(fk * 0.83f, fk * 0.17f), 113.7f));

                float ang = ha * 6.283185f;
                float rad = (globular ? pow(hr, 1.9f) : pow(hr, 0.9f)) * cluster_rad;
                float2 m_offset = float2(cos(ang), sin(ang)) * rad;
                float2 dm = rel_world - m_offset;
                float2 dm_px = float2(dot(dm, right_2d) / max(px_x, 1e-4f),
                                      dot(dm, fwd_2d)   / max(px_z, 1e-4f));
                float d_m = length(dm_px);

                float bright = 0.16f + pow(hb, 3.4f) * 1.15f;
                float star_pt = exp(-d_m * d_m * 3.0f);
                float3 s_tint = globular
                    ? lerp(float3(1.00f, 0.84f, 0.54f), float3(1.00f, 0.96f, 0.86f), hb)
                    : lerp(float3(0.54f, 0.78f, 1.00f), float3(0.92f, 0.97f, 1.00f), hb);
                cluster_col += s_tint * (star_pt * bright);
            }

            sum += cluster_col * alias_fade * ultra;
        }
    }
    return sum;
}

// Alias-free, sparse, soft optical glitter across the vast ocean below (zero pixellation, zero moiré).
float eval_ocean_glitter(float2 xz, float t, float cell_size, float px_x, float px_z, float2 fwd_2d, float2 right_2d, float seed)
{
    float alias_fade = smoothstep(px_z * 1.1f, px_z * 3.0f, cell_size);
    if (alias_fade <= 0.001f)
        return 0.0f;

    float2 p = xz / cell_size;
    float2 cell = floor(p);
    float2 f = frac(p);

    float sum = 0.0f;
    float ox_start = (f.x < 0.5f) ? -1.0f : 0.0f;
    float oy_start = (f.y < 0.5f) ? -1.0f : 0.0f;
    for (int j = 0; j < 2; ++j)
    {
        for (int i = 0; i < 2; ++i)
        {
            float2 c = cell + float2(ox_start + float(i), oy_start + float(j));
            float h3 = hash31(float3(c, seed + 61.3f));
            if (h3 < 0.25f)
                continue;

            float h1 = hash31(float3(c, seed + 13.1f));
            float h2 = hash31(float3(c, seed + 37.9f));
            float h4 = hash31(float3(c, seed + 97.7f));

            float2 glint_pos = c + float2(0.14f + h1 * 0.72f, 0.14f + h2 * 0.72f);
            float2 delta = (p - glint_pos) * cell_size;
            float2 d_px = float2(dot(delta, right_2d) / max(px_x, 1e-4f),
                                 dot(delta, fwd_2d)   / max(px_z, 1e-4f));
            // Crisp jewel-like optical sparkle so glints stay bright without sub-pixel static.
            float r2 = (d_px.x * 0.60f) * (d_px.x * 0.60f) + (d_px.y * 0.90f) * (d_px.y * 0.90f);
            float dot_spot = exp(-r2 * 1.65f);

            float flash = pow(0.5f + 0.5f * sin(t * (1.8f + h4 * 3.2f) + h3 * 6.283185f), 3.0f);
            float peak = 0.40f + pow((h3 - 0.25f) / 0.75f, 2.0f) * 1.85f;
            sum += dot_spot * flash * peak;
        }
    }
    return sum * alias_fade;
}

// Overhead Realspace sky evaluation (used above the horizon normally, and mirrored across y=0 during close pass-through).
float3 eval_realspace_sky(float3 ray, float sy_abs, float travel_z, float altitude, float sky_dist,
                          float t, float ultra, float pixel_angle, float2 fwd_2d, float2 right_2d,
                          int vol_neb_steps, float3 horizon_void)
{
    float3 sym_ray = float3(ray.x, sy_abs, ray.z);
    float close_t = smoothstep(180.0f, 25.0f, sky_dist);
    float ultra_close_t = smoothstep(75.0f, 12.0f, sky_dist);
    float micro_close_t = smoothstep(26.0f, 3.0f, sky_dist);

    float star_hdr = 1.0f + ultra * 0.85f;
    if (root.gal_up.w > 0.5f)
    {
        // Mode 1: 3-Layer Staggered-Depth Realspace Slab
        float sky_scale = sky_dist / 380.0f;
        float sky_h_mid = 900.0f * sky_scale;
        float t_mid = sky_h_mid / sy_abs;
        float2 sky_xz_mid = float2(ray.x * t_mid, travel_z + ray.z * t_mid);
        float px_x_mid = t_mid * pixel_angle;
        float px_z_mid = px_x_mid / max(sy_abs, 0.015f);

        float mid_fade = exp(-t_mid * 0.00014f);
        float3 sky_col = lerp(horizon_void, float3(0.0002f, 0.0004f, 0.0007f), mid_fade);

        // Whisper-subtle cosmic dust / Milky Way mist, filtered smoothly with px_z_mid.
        float dust_vis = smoothstep(700.0f, 180.0f, px_z_mid);
        float dust = fbm3(float3(sky_xz_mid * 0.00030f, 1.7f));
        sky_col += float3(0.0018f, 0.0038f, 0.0070f) * smoothstep(0.42f, 0.86f, dust) * dust_vis * mid_fade;

        // 3 sparser, staggered-height star layers for real 3D inter-star parallax.
        float3 slab_stars = eval_star_slab_layer(sym_ray, travel_z,  280.0f * sky_scale, pixel_angle, fwd_2d, right_2d, 340.0f,  1.0f, 1.40f, 0.22f, 0.00034f, ultra)
                          + eval_star_slab_layer(sym_ray, travel_z,  900.0f * sky_scale, pixel_angle, fwd_2d, right_2d, 380.0f, 17.0f, 0.95f, 0.28f, 0.00014f, ultra)
                          + eval_star_slab_layer(sym_ray, travel_z, 2220.0f * sky_scale, pixel_angle, fwd_2d, right_2d, 560.0f, 43.0f, 0.65f, 0.28f, 0.00006f, ultra);
        if (close_t > 0.001f)
        {
            slab_stars += eval_star_slab_layer(sym_ray, travel_z, 120.0f * sky_scale, pixel_angle, fwd_2d, right_2d, 64.0f, 71.0f, 0.65f, 0.14f, 0.00050f, ultra) * close_t;
        }

        if (ultra > 0.001f)
        {
            float3 neb_glow;
            float neb_trans;
            eval_volumetric_nebula(sym_ray, travel_z, altitude, sky_dist, t, ultra, vol_neb_steps, neb_glow, neb_trans);
            float3 clusters = eval_star_clusters(sky_xz_mid, px_x_mid, px_z_mid, fwd_2d, right_2d, ultra);
            sky_col += slab_stars * (star_hdr * lerp(1.0f, neb_trans, 0.50f * ultra));
            sky_col += (neb_glow + clusters) * mid_fade;
        }
        else
        {
            sky_col += slab_stars * star_hdr;
        }

        return sky_col;
    }

    // Mode 0 (default): Sparse 2D Realspace Sheet
    float sky_height = sky_dist;
    float t_sky = sky_height / sy_abs;
    float2 sky_xz = float2(ray.x * t_sky, travel_z + ray.z * t_sky);
    float px_x = t_sky * pixel_angle;
    float px_z = px_x / max(sy_abs, 0.015f);

    float3 sky_col = float3(0.0002f, 0.0004f, 0.0007f);

    float dust_vis = smoothstep(450.0f, 120.0f, px_z);
    float dust = fbm3(float3(sky_xz * 0.00055f, 1.7f));
    sky_col += float3(0.0015f, 0.0032f, 0.0060f) * smoothstep(0.45f, 0.88f, dust) * dust_vis;

    // 3 much sparser star layers on the single 2D plane so the blackness above stays vast and uncrowded.
    float emerge_lo = lerp(0.09f, 0.015f, close_t);
    float emerge_hi = lerp(0.28f, 0.10f, close_t);
    float star_emerge = smoothstep(emerge_lo, emerge_hi, sy_abs);
    float3 stars = eval_star_plane_layer(sky_xz, 440.0f, px_x, px_z, fwd_2d, right_2d,  1.0f, 1.55f, 0.22f, ultra)
                 + eval_star_plane_layer(sky_xz, 235.0f, px_x, px_z, fwd_2d, right_2d, 17.0f, 0.95f, 0.18f, ultra)
                 + eval_star_plane_layer(sky_xz, 125.0f, px_x, px_z, fwd_2d, right_2d, 43.0f, 0.58f, 0.15f, ultra);
    if (close_t > 0.001f)
    {
        stars += (eval_star_plane_layer(sky_xz, 62.0f, px_x, px_z, fwd_2d, right_2d,  71.0f, 0.68f, 0.13f, ultra)
                + eval_star_plane_layer(sky_xz, 28.0f, px_x, px_z, fwd_2d, right_2d, 109.0f, 0.58f, 0.14f, ultra))
                * close_t;
    }
    if (ultra_close_t > 0.001f)
    {
        stars += eval_star_plane_layer(sky_xz, 13.0f, px_x, px_z, fwd_2d, right_2d, 149.0f, 0.50f, 0.15f, ultra)
               * ultra_close_t;
    }
    if (micro_close_t > 0.001f)
    {
        stars += eval_star_plane_layer(sky_xz, 5.5f, px_x, px_z, fwd_2d, right_2d, 193.0f, 0.42f, 0.16f, ultra)
               * micro_close_t;
    }

    if (ultra > 0.001f)
    {
        float3 neb_glow;
        float neb_trans;
        eval_flat_2d_nebula(sky_xz, px_z, t, ultra, neb_glow, neb_trans);
        float3 clusters = eval_star_clusters(sky_xz, px_x, px_z, fwd_2d, right_2d, ultra);
        sky_col += stars * (star_emerge * star_hdr * lerp(1.0f, neb_trans, 0.50f * ultra));
        sky_col += (neb_glow + clusters) * star_emerge;
    }
    else
    {
        sky_col += stars * (star_emerge * star_hdr);
    }

    float sky_haze = 1.0f - exp(-t_sky * 0.00028f);
    return lerp(sky_col, horizon_void, sky_haze);
}

[shader("fragment")]
float4 fragmentMain(GridVertexOut input) : SV_Target0
{
    float aspect = root.cam_right.w;
    float rx = input.ndc.x * root.tan_half_fov * aspect;
    float ry = -input.ndc.y * root.tan_half_fov;
    float3 ray = normalize(root.cam_forward.xyz + root.cam_right.xyz * rx + root.cam_up.xyz * ry);

    float travel_z = root.sim_params.x;
    float t        = root.sim_params.y;
    float altitude = root.sim_params.z;
    float fade          = root.sim_params.w;
    float ultra         = root.gal_up.x;
    int vol_grid_steps  = clamp(int(root.gal_up.y + 0.5f), 16, 96);
    int vol_neb_steps   = clamp(int(root.gal_up.z + 0.5f), 20, 112);
    float realspace_mix = root.transition.x;
    float sing_p        = root.transition.y;
    float sea_reveal    = root.transition.z;
    float grid_flip     = (root.transition.w < 0.0f) ? -1.0f : 1.0f;
    float sky_dist      = max(abs(root.transition.w), 2.5f);
    float sy            = ray.y * grid_flip;

    // Shared singularity geometry (nucleation -> rapid metric breach) for both entry and exit.
    const float kNucleateEnd = 0.36f;
    bool sing_entry = (sing_p > 0.001f);
    bool sing_exit  = (sing_p < -0.001f);
    float sp = abs(sing_p);
    float r_ang = length(float2(rx, ry));
    float ang = 0.0f;
    float nuc_t = 0.0f;
    float breach_p = 0.0f;
    float ap_r = 0.0f;
    float r_eff = r_ang;
    float lens_r = 0.0f;
    float3 bg_ray = ray;
    bool eval_hyper = true;

    if (sing_entry || sing_exit)
    {
        ang = atan2(ry, rx);
        nuc_t = saturate(sp / kNucleateEnd);
        breach_p = saturate((sp - kNucleateEnd) / (1.0f - kNucleateEnd));

        if (sp <= kNucleateEnd)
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

        float rim_n = fbm3(float3(cos(ang) * 2.4f, sin(ang) * 2.4f, sp * 5.2f)) - 0.5f;
        float edge_ripple = rim_n * ap_r * lerp(0.06f, 0.035f, breach_p);
        r_eff = r_ang + edge_ripple;

        // Schwarzschild radial deflection for the exterior world.
        float r_ein = 0.5f * (r_ang + sqrt(r_ang * r_ang + 4.0f * lens_r * lens_r * 0.42f));
        float r_lensed = max(r_ein, sqrt(r_ang * r_ang + ap_r * ap_r * 0.98f));
        float2 rp_lens = float2(rx, ry) * (r_lensed / max(r_ang, 1e-4f));
        float3 lensed_ray = normalize(root.cam_forward.xyz + root.cam_right.xyz * rp_lens.x + root.cam_up.xyz * rp_lens.y);

        // Curved metric throat barrel warp for the interior world.
        float u_in = saturate(r_ang / max(ap_r, 1e-4f));
        float warp_strength = lerp(0.55f, 0.0f, smoothstep(0.15f, 0.85f, breach_p));
        float barrel = 1.0f + warp_strength * u_in * u_in;
        float3 throat_ray = normalize(root.cam_forward.xyz + root.cam_right.xyz * (rx * barrel) + root.cam_up.xyz * (ry * barrel));

        if (sing_entry)
        {
            bg_ray = lensed_ray;
            if (r_eff < ap_r * 1.15f)
            {
                ray = throat_ray;
                sy = ray.y * grid_flip;
            }
            eval_hyper = (r_eff <= ap_r * 1.18f);
        }
        else
        {
            // Exit: exterior is Hyperspace (lensed around the shadow), interior is Realspace (warped throat).
            if (r_eff > ap_r * 0.85f)
            {
                ray = lensed_ray;
                sy = ray.y * grid_flip;
            }
            bg_ray = throat_ray;
            eval_hyper = (r_eff >= ap_r * 0.88f);
        }
    }

    // Deep pitch-black 3D Realspace backdrop (+ whisper-subtle Milky Way mist).
    float3 realspace_bg = float3(0.00015f, 0.0003f, 0.0006f);
    if (realspace_mix > 0.001f || abs(sing_p) > 0.001f)
    {
        float mw_n = fbm3(bg_ray * 2.4f + float3(1.1f, 0.4f, 2.7f));
        realspace_bg += float3(0.0016f, 0.0028f, 0.0052f) * smoothstep(0.45f, 0.85f, mw_n);
    }
    if (realspace_mix >= 0.999f && abs(sing_p) <= 0.001f)
    {
        if (ultra > 0.001f)
            return float4(realspace_bg, 1.0f);
        return float4(realspace_bg * fade, 1.0f);
    }

    float pixel_angle = (2.0f * root.tan_half_fov) / max(root.cam_forward.w, 1.0f);
    float r_horiz = length(ray.xz);
    float2 fwd_2d = (r_horiz > 1e-4f) ? (ray.xz / r_horiz) : float2(0.0f, 1.0f);
    float2 right_2d = float2(-fwd_2d.y, fwd_2d.x);

    // --- Overhead Realspace Sky (toggle with M: Sparse 2D Sheet vs. 3D Parallax Slab) ---
    float3 horizon_void = float3(0.0001f, 0.0010f, 0.0004f);
    float3 color = eval_hyper ? horizon_void : realspace_bg;

    if (eval_hyper && sy > 0.0015f)
    {
        color = eval_realspace_sky(ray, sy, travel_z, altitude, sky_dist, t, ultra, pixel_angle, fwd_2d, right_2d, vol_neb_steps, horizon_void);
    }

    // --- Endless Glittering Emerald-Green Energy Sea (below in Infraspace, overhead in Ultraspace) ---
    if (eval_hyper && sy < -0.0015f)
    {
        float t_sea = altitude / (-sy);
        float2 xz = float2(ray.x * t_sea, travel_z + ray.z * t_sea);

        // True lateral (px_x) and foreshortened depth (px_z) pixel footprints for zero moiré.
        float px_x = t_sea * pixel_angle;
        float px_z = px_x / max(-sy, 0.015f);

        // 2 ultra-smooth, low-frequency, px_z-filtered ocean current layers (zero waves, zero moiré).
        float c1_vis = smoothstep(260.0f, 65.0f, px_z);
        float c2_vis = smoothstep(100.0f, 25.0f, px_z);
        float c1 = lerp(0.5f, noise3(float3(xz * 0.0038f, t * 0.05f)), c1_vis);
        float c2 = lerp(0.5f, noise3(float3(xz * 0.0095f + 19.3f, t * 0.08f)), c2_vis);
        float sea_tone = c1 * 0.65f + c2 * 0.35f;

        // Smooth, noise-free grazing Fresnel sheen for silky liquid luster toward the horizon.
        float fresnel = pow(1.0f - saturate(-sy), 4.0f);

        // 4 well-spaced, px_z-antialiased optical glitter layers spanning foreground to far horizon.
        float glitter = eval_ocean_glitter(xz, t, 110.0f, px_x, px_z, fwd_2d, right_2d,  3.1f) * 1.15f
                      + eval_ocean_glitter(xz, t,  48.0f, px_x, px_z, fwd_2d, right_2d, 19.7f) * 1.05f
                      + eval_ocean_glitter(xz, t,  22.0f, px_x, px_z, fwd_2d, right_2d, 41.3f) * 0.95f
                      + eval_ocean_glitter(xz, t,  10.0f, px_x, px_z, fwd_2d, right_2d, 73.9f) * 0.85f;
        glitter *= lerp(0.50f, 1.0f, smoothstep(0.25f, 0.72f, sea_tone));

        float3 abyss_green  = float3(0.0005f, 0.009f, 0.0038f);
        float3 deep_emerald = float3(0.005f,  0.095f, 0.042f);
        float3 bright_virid = float3(0.022f,  0.240f, 0.105f);
        float3 white_crest  = float3(0.860f,  1.000f, 0.930f);

        float3 sea_col = lerp(abyss_green, deep_emerald, smoothstep(0.18f, 0.56f, sea_tone));
        sea_col = lerp(sea_col, bright_virid, smoothstep(0.46f, 0.84f, sea_tone));
        sea_col += white_crest * (glitter * 1.55f * (1.0f + ultra * 1.15f));
        sea_col += float3(0.04f, 0.24f, 0.13f) * fresnel * 0.45f;

        // Volumetric 3D subsurface Energy Grid depth raymarch (Ultra mode only).
        float sea_haze = 1.0f - exp(-t_sea * 0.00038f);
        if (ultra > 0.001f)
        {
            float3 sub_dir = normalize(float3(ray.x * 0.78f, sy, ray.z * 0.78f));
            float3 vol_accum = float3(0.0f, 0.0f, 0.0f);
            float d_min = 10.0f;
            float d_max = 260.0f;
            float d_step = (d_max - d_min) / float(vol_grid_steps);
            float3 absorb_k = float3(0.022f, 0.0055f, 0.013f);

            for (int v = 0; v < vol_grid_steps; ++v)
            {
                float depth = d_min + (float(v) + 0.5f) * d_step;
                float3 vp = float3(xz.x, 0.0f, xz.y) + sub_dir * depth;
                float n_val = noise3(float3(vp.xz * 0.0085f + float2(t * 0.04f, -t * 0.03f), vp.y * 0.014f + t * 0.12f));
                float filament = pow(1.0f - abs(n_val * 2.0f - 1.0f), 3.0f);
                float3 trans = exp(-depth * absorb_k);
                float3 fil_col = lerp(float3(0.01f, 0.22f, 0.10f), float3(0.16f, 0.85f, 0.48f), filament);
                vol_accum += fil_col * filament * trans * (d_step * 0.014f);
            }
            sea_col += vol_accum * ultra * (1.0f - sea_haze * 0.65f);
        }

        // Recede quietly into the pitch-black horizon void (and scale by sea_reveal during descent/ascent).
        color = lerp(sea_col * sea_reveal, horizon_void, sea_haze);
    }

    // Whisper-soft breath of emerald-black between the two infinite planes.
    if (eval_hyper)
        color += float3(0.015f, 0.08f, 0.04f) * exp(-abs(ray.y) * 32.0f) * 0.04f * sea_reveal;

    // Singularity breach: dark event-horizon throat + blazing photon-ring caustic + nucleation flash.
    if (sing_entry)
    {
        float interior_vis = (sing_p <= kNucleateEnd) ? smoothstep(0.42f, 1.0f, nuc_t) : 1.0f;
        float u_in = saturate(r_eff / max(ap_r, 1e-4f));
        float lip_shadow = 1.0f - 0.55f * smoothstep(0.84f, 0.99f, u_in) * (1.0f - smoothstep(0.75f, 1.0f, breach_p));
        float3 inside_col = color * interior_vis * lip_shadow;

        float edge_soft = max(ap_r * 0.04f, 0.004f);
        float sing_mask = smoothstep(ap_r + edge_soft, ap_r - edge_soft, r_eff);
        color = lerp(realspace_bg, inside_col, sing_mask);

        // Nucleation pinpoint flash as the warship pinches spacetime into a singularity.
        if (sing_p <= kNucleateEnd)
        {
            float pinch_env = sin(saturate(nuc_t / 0.55f) * 3.14159265f) * step(nuc_t, 0.55f);
            float pinch_core = exp(-r_ang * r_ang / 0.00055f) * 2.2f + exp(-r_ang / 0.028f) * 0.35f;
            color += float3(0.94f, 0.97f, 1.00f) * pinch_core * pinch_env * lerp(0.7f, 1.6f, ultra);
        }
    }
    else if (sing_exit)
    {
        float interior_vis = (sp <= kNucleateEnd) ? smoothstep(0.42f, 1.0f, nuc_t) : 1.0f;
        float u_in = saturate(r_eff / max(ap_r, 1e-4f));
        float lip_shadow = 1.0f - 0.55f * smoothstep(0.84f, 0.99f, u_in) * (1.0f - smoothstep(0.75f, 1.0f, breach_p));
        float3 inside_col = realspace_bg * interior_vis * lip_shadow;

        float edge_soft = max(ap_r * 0.04f, 0.004f);
        float sing_mask = smoothstep(ap_r + edge_soft, ap_r - edge_soft, r_eff);
        color = lerp(color, inside_col, sing_mask);

        // Nucleation pinpoint flash as the warship pinches Hyperspace open back to Realspace.
        if (sp <= kNucleateEnd)
        {
            float pinch_env = sin(saturate(nuc_t / 0.55f) * 3.14159265f) * step(nuc_t, 0.55f);
            float pinch_core = exp(-r_ang * r_ang / 0.00055f) * 2.2f + exp(-r_ang / 0.028f) * 0.35f;
            color += float3(0.94f, 0.97f, 1.00f) * pinch_core * pinch_env * lerp(0.7f, 1.6f, ultra);
        }
    }
    else if (realspace_mix > 0.001f)
    {
        color = lerp(color, realspace_bg, realspace_mix);
    }

    if (ultra > 0.001f)
        return float4(color, 1.0f); // HDR pass: compositeMain applies ACES tonemap + fade
    return float4(color * fade, 1.0f);
}
