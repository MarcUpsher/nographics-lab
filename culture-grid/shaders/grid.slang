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
float3 eval_star_plane_layer(float2 xz, float cell_size, float px_x, float px_z, float2 fwd_2d, float2 right_2d, float seed, float bright_scale, float density, float ultra, float core_warmth)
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

            // Galactic geography tint (Q ON): warm golden K-giants in core/bar, icy-blue OB stars in spiral arms.
            if (core_warmth > 0.001f)
            {
                float3 warm_tint = lerp(float3(1.00f, 0.90f, 0.72f), float3(1.00f, 0.74f, 0.44f), h4);
                col = lerp(col, col * warm_tint * 1.15f + warm_tint * 0.12f, saturate(core_warmth) * 0.55f);
            }
            else if (core_warmth < -0.001f)
            {
                float3 ob_tint = (h4 < 0.45f) ? float3(0.56f, 0.80f, 1.00f) : col;
                col = lerp(col, ob_tint, saturate(-core_warmth) * 0.50f);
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
                            float haze_k, float ultra, float core_warmth)
{
    float t_sky = sky_h / ray.y;
    float2 sky_xz = float2(ray.x * t_sky, travel_z + ray.z * t_sky);
    float px_x = t_sky * pixel_angle;
    float px_z = px_x / max(ray.y, 0.015f);
    float3 s = eval_star_plane_layer(sky_xz, cell_size, px_x, px_z, fwd_2d, right_2d, seed, bright_scale, density, ultra, core_warmth);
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

// Top-down analytical Milky Way galactic map (4-arm spiral + Orion Spur + 27° Central Bar + dust lanes + H-II knots).
// Megascale normalized coordinates with 6.0 × 6.0 seamless super-cells; paired with 0.15× sky scroll speed
// (~2.4 hr full-galaxy crossing at default speed=1200, ~35 min to reach the Central Bar & Core).
struct GalacticSample
{
    float3 glow;        // Continuous unresolved starlight + H-II emission + warm core glow
    float  dust_trans;  // Dark molecular dust lane transmittance [0.22..1.0]
    float  density_mul; // Multiplier on star density [0.35..2.25]
    float  core_warmth; // [0..1] warm golden K/M tint in core/bar vs cool blue-white OB in arms
    float  arm_ridge;   // [0..1] spiral arm star-forming ridge intensity
};

GalacticSample eval_galactic_map(float2 xz, float px_z, float t, float ultra)
{
    GalacticSample res;
    res.glow        = float3(0.0002f, 0.0004f, 0.0007f);
    res.dust_trans  = 1.0f;
    res.density_mul = 0.35f;
    res.core_warmth = 0.0f;
    res.arm_ridge   = 0.0f;

    // Offset so travel_z=0 starts in the Orion Spur (r_g ~ 1.306, theta ~ -1.37), passing ~0.26 off-center from Core.
    float2 p_g = xz * 3.5e-6f + float2(0.26f, -1.28f);
    float2 cell = floor((p_g + 3.0f) / 6.0f);
    float2 g = p_g - cell * 6.0f;

    if (abs(cell.x) + abs(cell.y) > 0.5f)
    {
        float ang = hash31(float3(cell, 91.3f)) * 6.283185f;
        float ca = cos(ang), sa = sin(ang);
        g = float2(g.x * ca - g.y * sa, g.x * sa + g.y * ca);
    }

    float r_g = length(g);
    float outer_env = smoothstep(2.70f, 1.75f, r_g);
    if (outer_env <= 0.001f)
        return res;

    float theta = atan2(g.y, g.x);
    float med_vis  = smoothstep(650.0f, 110.0f, px_z);
    float fine_vis = smoothstep(260.0f, 35.0f, px_z);

    // Tilted 27° Central Bar & Galactic Core Bulge (megascale units).
    float bx =  g.x * 0.8910065f + g.y * 0.4539905f;
    float by = -g.x * 0.4539905f + g.y * 0.8910065f;
    float bar        = exp(-(bx * bx) / (0.525f * 0.525f) - (by * by) / (0.170f * 0.170f));
    float core_bulge = exp(-(r_g * r_g) / (0.350f * 0.350f));
    float inner_nuc  = exp(-(r_g * r_g) / (0.110f * 0.110f));

    // 4-arm logarithmic spiral (Scutum–Centaurus & Perseus major, Sagittarius–Carina & Norma–Outer minor) + Orion Spur.
    float arm_warp = (noise3(float3(g * 1.15f, 3.1f)) - 0.5f) * 0.65f;
    float log_r = log(max(r_g, 0.11f) / 0.35f);
    float phase = theta - 4.4f * log_r + arm_warp;

    float arm_major = pow(0.5f + 0.5f * cos(2.0f * phase), 3.0f);
    float arm_minor = pow(0.5f + 0.5f * cos(2.0f * phase + 3.14159265f), 3.8f) * 0.78f;
    float spur_ang = sin(0.5f * (theta + 1.37f));
    float orion_spur = exp(-pow((r_g - 1.30f) / 0.20f, 2.0f)) * exp(-(spur_ang * spur_ang) / 0.12f) * 0.82f;

    float arm_env = smoothstep(0.24f, 0.58f, r_g) * outer_env * exp(-r_g / 1.95f);
    float arms = saturate(max(max(arm_major, arm_minor), orion_spur)) * arm_env;

    // Macro trailing inner-edge dust ridge.
    float dust_phase = phase + 0.24f;
    float dust_ridge = pow(0.5f + 0.5f * cos(2.0f * dust_phase), 6.0f) * arm_env;

    // Nested mesoscale + fine local structure directly on xz (zero float32 offset jitter, smooth horizon filtering).
    float2 warp = float2(
        noise3(float3(xz * 0.000090f + float2(1.3f, 2.7f), 4.1f)),
        noise3(float3(xz * 0.000090f + float2(5.9f, 0.4f), 8.2f))
    ) - 0.5f;
    float cloud_meso   = noise3(float3(xz * 0.000045f + warp * 0.40f, 1.7f));
    float cloud_coarse = noise3(float3(xz * 0.000180f + warp * 0.55f, 2.3f));
    float cloud_fine   = fbm3(float3(xz * 0.000550f + warp * 0.75f, 2.9f));
    float cloud_local  = lerp(cloud_coarse, cloud_fine, fine_vis);
    float cloud        = lerp(cloud_meso, cloud_local, med_vis * 0.65f + fine_vis * 0.35f);

    // Mesoscale dark molecular dust rifts + fine lacy filaments along dust_ridge, bar edges, and active arms.
    float dust_meso = noise3(float3(xz * 0.000085f + warp * 0.45f + float2(11.4f, 6.2f), 5.3f));
    float dust_fine = fbm3(float3(xz * 0.000550f + warp * 0.70f + float2(3.7f, 9.1f), 7.4f));
    float dust_fil  = smoothstep(0.38f, 0.78f, lerp(dust_meso, dust_fine, med_vis * 0.55f + fine_vis * 0.45f));
    float dust_amt  = saturate((dust_ridge * 0.90f + bar * 0.35f + arms * 0.45f) * dust_fil);
    float dust_trans = exp(-dust_amt * lerp(0.75f, 1.35f, ultra));

    // Unresolved galactic starlight: cool blue-silver spiral arms, warm amber-ivory bar & core.
    float disk_mist  = exp(-r_g / 1.30f) * outer_env;
    float3 arm_glow  = float3(0.011f, 0.022f, 0.048f) * arms * lerp(0.45f, 1.45f, cloud);
    float3 core_glow = (float3(0.052f, 0.035f, 0.018f) * bar
                      + float3(0.095f, 0.068f, 0.036f) * core_bulge
                      + float3(0.140f, 0.110f, 0.070f) * inner_nuc) * lerp(0.78f, 1.18f, cloud);
    float3 base_glow = float3(0.0014f, 0.0024f, 0.0046f) * disk_mist * smoothstep(0.32f, 0.85f, cloud_meso);

    float3 glow = (base_glow + arm_glow + core_glow) * dust_trans;

    // H-II star-forming emission & reflection knots thriving inside active spiral arms.
    if (arms > 0.12f)
    {
        float knot_c = noise3(float3(xz * 0.00032f + warp * 0.65f, t * 0.002f + 12.7f));
        float knot_f = fbm3(float3(xz * 0.00095f + warp * 0.85f, t * 0.003f + 21.3f));
        float knot_n = lerp(knot_c, knot_f, fine_vis);
        float knots = smoothstep(0.54f, 0.84f, knot_n) * arms * lerp(0.35f, 1.0f, med_vis);

        float band = noise3(float3(xz * 0.00028f + float2(19.7f, 5.1f), 13.3f));
        float3 h_alpha = float3(0.68f, 0.08f, 0.22f);
        float3 o_iii   = float3(0.06f, 0.52f, 0.68f);
        float3 refl_b  = float3(0.14f, 0.24f, 0.78f);
        float3 neb_col = lerp(h_alpha, o_iii, smoothstep(0.30f, 0.70f, band));
        float refl_mix = smoothstep(0.58f, 0.85f, noise3(float3(xz * 0.00024f + float2(27.1f, 9.4f), 4.6f)));
        neb_col = lerp(neb_col, refl_b, refl_mix * 0.55f);

        glow += neb_col * (knots * lerp(0.28f, 1.15f, ultra));
    }

    res.glow        = float3(0.0002f, 0.0004f, 0.0007f) + glow;
    res.dust_trans  = dust_trans;
    res.core_warmth = saturate(bar * 0.75f + core_bulge * 1.15f);
    res.arm_ridge   = arms;
    res.density_mul = clamp(0.35f + arms * 1.25f + (bar * 0.85f + core_bulge * 1.15f), 0.35f, 2.25f);
    return res;
}

// Sparse globular & open star clusters with 24 resolved member stars (Ultra mode only).
float3 eval_star_clusters(float2 xz, float px_x, float px_z, float2 fwd_2d, float2 right_2d, float ultra,
                          float core_warmth, float arm_ridge, float phase1)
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
            float spawn_thresh = 0.91f;
            if (phase1 > 0.5f)
            {
                // Rare in inter-arm voids, richer along spiral arms and near the Galactic Core.
                spawn_thresh = clamp(0.955f - arm_ridge * 0.14f - core_warmth * 0.12f, 0.72f, 0.96f);
            }
            if (h_spawn < spawn_thresh)
                continue;

            float h1 = hash31(float3(c, 31.3f));
            float h2 = hash31(float3(c, 59.1f));
            float h_type = hash31(float3(c, 101.9f));
            float h_size = hash31(float3(c, 151.3f));
            float glob_prob = (phase1 > 0.5f) ? clamp(0.45f + core_warmth * 0.45f - arm_ridge * 0.35f, 0.15f, 0.92f) : 0.55f;
            bool globular = (h_type < glob_prob);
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
                          int vol_neb_steps, float3 horizon_void, float phase1)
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

        if (phase1 > 0.5f)
        {
            GalacticSample g = eval_galactic_map(sky_xz_mid, px_z_mid, t, ultra);
            float dm = g.density_mul;
            float warmth = g.core_warmth - g.arm_ridge * 0.45f;
            sky_col = lerp(horizon_void, g.glow, mid_fade);

            float3 slab_stars = eval_star_slab_layer(sym_ray, travel_z,  280.0f * sky_scale, pixel_angle, fwd_2d, right_2d, 340.0f,  1.0f, 1.40f, min(0.22f * dm, 0.88f), 0.00034f, ultra, warmth)
                              + eval_star_slab_layer(sym_ray, travel_z,  900.0f * sky_scale, pixel_angle, fwd_2d, right_2d, 380.0f, 17.0f, 0.95f, min(0.28f * dm, 0.88f), 0.00014f, ultra, warmth)
                              + eval_star_slab_layer(sym_ray, travel_z, 2220.0f * sky_scale, pixel_angle, fwd_2d, right_2d, 560.0f, 43.0f, 0.65f, min(0.28f * dm, 0.88f), 0.00006f, ultra, warmth);
            if (close_t > 0.001f)
            {
                slab_stars += eval_star_slab_layer(sym_ray, travel_z, 120.0f * sky_scale, pixel_angle, fwd_2d, right_2d, 64.0f, 71.0f, 0.65f, min(0.14f * dm, 0.88f), 0.00050f, ultra, warmth) * close_t;
            }

            if (ultra > 0.001f)
            {
                float3 neb_glow;
                float neb_trans;
                eval_volumetric_nebula(sym_ray, travel_z, altitude, sky_dist, t, ultra, vol_neb_steps, neb_glow, neb_trans);
                float3 clusters = eval_star_clusters(sky_xz_mid, px_x_mid, px_z_mid, fwd_2d, right_2d, ultra, g.core_warmth, g.arm_ridge, phase1);
                sky_col += slab_stars * (star_hdr * lerp(1.0f, g.dust_trans, 0.72f) * lerp(1.0f, neb_trans, 0.50f * ultra));
                sky_col += (neb_glow * lerp(0.25f, 1.0f, g.arm_ridge) + clusters) * mid_fade;
            }
            else
            {
                sky_col += slab_stars * (star_hdr * lerp(1.0f, g.dust_trans, 0.72f));
            }
            return sky_col;
        }

        // Whisper-subtle cosmic dust / Milky Way mist, filtered smoothly with px_z_mid.
        float dust_vis = smoothstep(700.0f, 180.0f, px_z_mid);
        float dust = fbm3(float3(sky_xz_mid * 0.00030f, 1.7f));
        sky_col += float3(0.0018f, 0.0038f, 0.0070f) * smoothstep(0.42f, 0.86f, dust) * dust_vis * mid_fade;

        // 3 sparser, staggered-height star layers for real 3D inter-star parallax.
        float3 slab_stars = eval_star_slab_layer(sym_ray, travel_z,  280.0f * sky_scale, pixel_angle, fwd_2d, right_2d, 340.0f,  1.0f, 1.40f, 0.22f, 0.00034f, ultra, 0.0f)
                          + eval_star_slab_layer(sym_ray, travel_z,  900.0f * sky_scale, pixel_angle, fwd_2d, right_2d, 380.0f, 17.0f, 0.95f, 0.28f, 0.00014f, ultra, 0.0f)
                          + eval_star_slab_layer(sym_ray, travel_z, 2220.0f * sky_scale, pixel_angle, fwd_2d, right_2d, 560.0f, 43.0f, 0.65f, 0.28f, 0.00006f, ultra, 0.0f);
        if (close_t > 0.001f)
        {
            slab_stars += eval_star_slab_layer(sym_ray, travel_z, 120.0f * sky_scale, pixel_angle, fwd_2d, right_2d, 64.0f, 71.0f, 0.65f, 0.14f, 0.00050f, ultra, 0.0f) * close_t;
        }

        if (ultra > 0.001f)
        {
            float3 neb_glow;
            float neb_trans;
            eval_volumetric_nebula(sym_ray, travel_z, altitude, sky_dist, t, ultra, vol_neb_steps, neb_glow, neb_trans);
            float3 clusters = eval_star_clusters(sky_xz_mid, px_x_mid, px_z_mid, fwd_2d, right_2d, ultra, 0.0f, 0.0f, 0.0f);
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
    float emerge_lo = lerp(0.09f, 0.015f, close_t);
    float emerge_hi = lerp(0.28f, 0.10f, close_t);
    float star_emerge = smoothstep(emerge_lo, emerge_hi, sy_abs);

    if (phase1 > 0.5f)
    {
        GalacticSample g = eval_galactic_map(sky_xz, px_z, t, ultra);
        float dm = g.density_mul;
        float warmth = g.core_warmth - g.arm_ridge * 0.45f;
        sky_col += (g.glow - sky_col) * star_emerge;

        float3 stars = eval_star_plane_layer(sky_xz, 440.0f, px_x, px_z, fwd_2d, right_2d,  1.0f, 1.55f, min(0.22f * dm, 0.88f), ultra, warmth)
                     + eval_star_plane_layer(sky_xz, 235.0f, px_x, px_z, fwd_2d, right_2d, 17.0f, 0.95f, min(0.18f * dm, 0.88f), ultra, warmth)
                     + eval_star_plane_layer(sky_xz, 125.0f, px_x, px_z, fwd_2d, right_2d, 43.0f, 0.58f, min(0.15f * dm, 0.88f), ultra, warmth);
        if (close_t > 0.001f)
        {
            stars += (eval_star_plane_layer(sky_xz, 62.0f, px_x, px_z, fwd_2d, right_2d,  71.0f, 0.68f, min(0.13f * dm, 0.88f), ultra, warmth)
                    + eval_star_plane_layer(sky_xz, 28.0f, px_x, px_z, fwd_2d, right_2d, 109.0f, 0.58f, min(0.14f * dm, 0.88f), ultra, warmth))
                    * close_t;
        }
        if (ultra_close_t > 0.001f)
        {
            stars += eval_star_plane_layer(sky_xz, 13.0f, px_x, px_z, fwd_2d, right_2d, 149.0f, 0.50f, min(0.15f * dm, 0.88f), ultra, warmth)
                   * ultra_close_t;
        }
        if (micro_close_t > 0.001f)
        {
            stars += eval_star_plane_layer(sky_xz, 5.5f, px_x, px_z, fwd_2d, right_2d, 193.0f, 0.42f, min(0.16f * dm, 0.88f), ultra, warmth)
                   * micro_close_t;
        }

        float star_dust = lerp(1.0f, g.dust_trans, 0.72f);
        if (ultra > 0.001f)
        {
            float3 neb_glow;
            float neb_trans;
            eval_flat_2d_nebula(sky_xz, px_z, t, ultra, neb_glow, neb_trans);
            float arm_gate = smoothstep(0.08f, 0.48f, g.arm_ridge);
            float3 clusters = eval_star_clusters(sky_xz, px_x, px_z, fwd_2d, right_2d, ultra, g.core_warmth, g.arm_ridge, phase1);
            sky_col += stars * (star_emerge * star_hdr * star_dust * lerp(1.0f, neb_trans, 0.50f * ultra * arm_gate));
            sky_col += (neb_glow * (0.45f * arm_gate) + clusters) * star_emerge;
        }
        else
        {
            sky_col += stars * (star_emerge * star_hdr * star_dust);
        }

        float sky_haze = 1.0f - exp(-t_sky * 0.00028f);
        return lerp(sky_col, horizon_void, sky_haze);
    }

    float dust_vis = smoothstep(450.0f, 120.0f, px_z);
    float dust = fbm3(float3(sky_xz * 0.00055f, 1.7f));
    sky_col += float3(0.0015f, 0.0032f, 0.0060f) * smoothstep(0.45f, 0.88f, dust) * dust_vis;

    // 3 much sparser star layers on the single 2D plane so the blackness above stays vast and uncrowded.
    float3 stars = eval_star_plane_layer(sky_xz, 440.0f, px_x, px_z, fwd_2d, right_2d,  1.0f, 1.55f, 0.22f, ultra, 0.0f)
                 + eval_star_plane_layer(sky_xz, 235.0f, px_x, px_z, fwd_2d, right_2d, 17.0f, 0.95f, 0.18f, ultra, 0.0f)
                 + eval_star_plane_layer(sky_xz, 125.0f, px_x, px_z, fwd_2d, right_2d, 43.0f, 0.58f, 0.15f, ultra, 0.0f);
    if (close_t > 0.001f)
    {
        stars += (eval_star_plane_layer(sky_xz, 62.0f, px_x, px_z, fwd_2d, right_2d,  71.0f, 0.68f, 0.13f, ultra, 0.0f)
                + eval_star_plane_layer(sky_xz, 28.0f, px_x, px_z, fwd_2d, right_2d, 109.0f, 0.58f, 0.14f, ultra, 0.0f))
                * close_t;
    }
    if (ultra_close_t > 0.001f)
    {
        stars += eval_star_plane_layer(sky_xz, 13.0f, px_x, px_z, fwd_2d, right_2d, 149.0f, 0.50f, 0.15f, ultra, 0.0f)
               * ultra_close_t;
    }
    if (micro_close_t > 0.001f)
    {
        stars += eval_star_plane_layer(sky_xz, 5.5f, px_x, px_z, fwd_2d, right_2d, 193.0f, 0.42f, 0.16f, ultra, 0.0f)
               * micro_close_t;
    }

    if (ultra > 0.001f)
    {
        float3 neb_glow;
        float neb_trans;
        eval_flat_2d_nebula(sky_xz, px_z, t, ultra, neb_glow, neb_trans);
        float3 clusters = eval_star_clusters(sky_xz, px_x, px_z, fwd_2d, right_2d, ultra, 0.0f, 0.0f, 0.0f);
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

// Realistic Milky Way galactic band aligned to the BSC5 Galactic basis (Phase 1, toggled via Q).
float3 eval_real_milky_way(float3 dir)
{
    float gx = dot(dir, root.gal_center.xyz);
    float gy = dot(dir, root.gal_l90.xyz);
    float gz = dot(dir, root.gal_north.xyz);
    float3 gdir = float3(gx, gy, gz);

    float3 base_void = float3(0.00012f, 0.00024f, 0.00050f);

    // Narrow bright disk + broader faint galactic halo.
    float disk_narrow = exp(-(gz * gz) / (0.125f * 0.125f));
    float disk_broad  = exp(-(gz * gz) / (0.320f * 0.320f));

    // Galactic Core bulge near (gx > 0, gz ~ 0) + sharper inner Sagittarius core.
    float bulge_wide  = pow(saturate(gx * 0.5f + 0.5f), 4.5f) * exp(-(gz * gz) / (0.20f * 0.20f));
    float bulge_core  = pow(saturate(gx), 5.0f) * exp(-(gz * gz) / (0.11f * 0.11f));

    // Multi-scale domain-warped organic star clouds along the plane.
    float3 warp = float3(
        noise3(gdir * 2.4f + float3(1.7f, 3.1f, 0.9f)),
        noise3(gdir * 2.4f + float3(5.3f, 0.7f, 4.2f)),
        noise3(gdir * 2.4f + float3(8.1f, 2.9f, 6.5f))
    ) - 0.5f;
    float cloud_macro = fbm3(gdir * 3.8f + warp * 0.55f + float3(1.1f, 0.4f, 2.7f));
    float cloud_fine  = fbm3(gdir * 9.5f + warp * 0.75f + float3(3.4f, 6.1f, 1.8f));
    float cloud_mod   = smoothstep(0.24f, 0.84f, cloud_macro) * lerp(0.55f, 1.25f, cloud_fine);

    // Great Rift dark dust lanes carving along the midplane (stronger toward the inner galaxy).
    float rift_env = exp(-(gz * gz) / (0.048f * 0.048f)) * smoothstep(-0.35f, 0.45f, gx);
    float rift_n   = fbm3(gdir * 6.5f + warp * 0.40f + float3(5.2f, 1.7f, 3.1f));
    float rift_mask = smoothstep(0.42f, 0.76f, rift_n) * rift_env;
    float dust_trans = 1.0f - rift_mask * 0.78f;

    // Warm pale amber-cream toward the core, cool dusty blue-silver along outer arms.
    float core_mix = smoothstep(0.05f, 0.85f, saturate(gx * 0.5f + 0.5f));
    float3 arm_col  = float3(0.0085f, 0.0115f, 0.0185f);
    float3 core_col = float3(0.0280f, 0.0215f, 0.0145f);
    float3 band_col = lerp(arm_col, core_col, core_mix);

    float lum = (disk_narrow * 0.85f + disk_broad * 0.30f) * lerp(0.28f, 1.15f, cloud_mod)
              + bulge_wide * 0.42f * lerp(0.55f, 1.10f, cloud_macro)
              + bulge_core * 0.65f * lerp(0.65f, 1.15f, cloud_fine);

    float3 mw = band_col * lum * dust_trans;
    // Very faint diffuse halo glow outside the bright clouds so the rift contrasts cleanly.
    mw += float3(0.0012f, 0.0018f, 0.0032f) * disk_broad * smoothstep(0.30f, 0.80f, cloud_macro);
    return base_void + mw;
}

// Actinic plasma temperature ramp (#4): Banksian emerald -> electric jade-teal -> sparse Cherenkov cyan-white peak (top ~12%).
float3 eval_grid_plasma_color(float energy)
{
    float e = saturate(energy);
    float3 c0 = float3(0.004f, 0.120f, 0.050f);
    float3 c1 = float3(0.018f, 0.380f, 0.170f);
    float3 c2 = float3(0.080f, 0.780f, 0.500f);
    float3 c3 = float3(0.720f, 0.960f, 1.120f);
    if (e < 0.55f)
        return lerp(c0, c1, e / 0.55f);
    if (e < 0.88f)
        return lerp(c1, c2, (e - 0.55f) / 0.33f);
    return lerp(c2, c3, (e - 0.88f) / 0.12f);
}

// Subtle quantum / caustic interference web (#3): 3 incommensurate-angle waves (zero literal Tron lines).
float eval_caustic_web(float2 p, float t)
{
    float2 w = float2(
        noise3(float3(p * 0.45f + float2(2.3f, 5.7f), t * 0.04f)),
        noise3(float3(p * 0.45f + float2(7.1f, 1.9f), -t * 0.03f))
    ) - 0.5f;
    float2 q = p + w * 1.15f;
    float w1 = sin(q.x + t * 0.12f);
    float w2 = sin(dot(q, float2(-0.454f, 0.891f)) * 1.07f - t * 0.09f);
    float w3 = sin(dot(q, float2(-0.545f, -0.839f)) * 0.94f + t * 0.11f);
    float interference = abs(w1 + w2 + w3) * 0.3333f;
    return pow(1.0f - saturate(interference), 5.5f);
}

// Bottomless Abyssal Reactor Parallax (#1): 3 deep tectonic strata + faint quantum caustic webs (#3).
float3 eval_abyssal_depths(float2 xz, float3 sub_dir, float px_z, float t, float ultra)
{
    float3 absorb_k = float3(0.0028f, 0.00065f, 0.00145f);
    float3 accum = float3(0.0f, 0.0f, 0.0f);

    // Stratum A (depth 420): mid-abyss domain-warped tectonic veins + subtle caustic web.
    float vis_a = smoothstep(320.0f, 55.0f, px_z);
    if (vis_a > 0.001f)
    {
        float d = 420.0f;
        float2 p = xz + sub_dir.xz * d;
        float2 w = float2(
            noise3(float3(p * 0.0012f + float2(1.7f, 3.1f), t * 0.025f)),
            noise3(float3(p * 0.0012f + float2(6.3f, 0.9f), -t * 0.020f))
        ) - 0.5f;
        float n = noise3(float3(p * 0.0018f + w * 0.65f, t * 0.035f + 4.1f));
        float vein = pow(1.0f - abs(n * 2.0f - 1.0f), 5.5f);
        float3 trans = exp(-d * absorb_k);
        float3 col = eval_grid_plasma_color(vein * 0.78f) * trans;
        accum += col * (vein * 0.36f * vis_a);

        float caust_vis_a = smoothstep(220.0f, 35.0f, px_z);
        if (caust_vis_a > 0.001f)
        {
            float cweb = eval_caustic_web(p * 0.0055f, t);
            accum += float3(0.03f, 0.42f, 0.25f) * trans * (cweb * 0.20f * caust_vis_a);
        }
    }

    // Stratum B (depth 880): deep-abyss continental fractures + broader caustic web.
    float vis_b = smoothstep(580.0f, 95.0f, px_z);
    if (vis_b > 0.001f)
    {
        float d = 880.0f;
        float2 p = xz + sub_dir.xz * d;
        float2 w = float2(
            noise3(float3(p * 0.00055f + float2(11.1f, 4.7f), t * 0.015f)),
            noise3(float3(p * 0.00055f + float2(2.4f, 8.8f), t * 0.012f))
        ) - 0.5f;
        float n = noise3(float3(p * 0.00075f + w * 0.55f, t * 0.022f + 13.7f));
        float vein = pow(1.0f - abs(n * 2.0f - 1.0f), 5.0f);
        float3 trans = exp(-d * absorb_k);
        float3 col = eval_grid_plasma_color(vein * 0.84f) * trans;
        accum += col * (vein * 0.48f * vis_b);

        float caust_vis_b = smoothstep(420.0f, 70.0f, px_z);
        if (caust_vis_b > 0.001f)
        {
            float cweb = eval_caustic_web(p * 0.0024f + float2(11.3f, 4.1f), t * 0.7f);
            accum += float3(0.02f, 0.36f, 0.22f) * trans * (cweb * 0.24f * caust_vis_b);
        }
    }

    // Stratum C (depth 1480): bottomless primordial core veins drifting with vast slow parallax.
    float vis_c = smoothstep(900.0f, 150.0f, px_z);
    if (vis_c > 0.001f)
    {
        float d = 1480.0f;
        float2 p = xz + sub_dir.xz * d;
        float n = noise3(float3(p * 0.00038f + float2(21.3f, 7.5f), t * 0.012f + 29.1f));
        float vein = pow(1.0f - abs(n * 2.0f - 1.0f), 4.5f);
        float3 col = eval_grid_plasma_color(vein * 0.88f) * exp(-d * absorb_k);
        accum += col * (vein * 0.62f * vis_c);
    }

    return accum * lerp(0.45f, 1.0f, ultra);
}

// Rare, mile-wide subsurface energy surges (#2): slow-breathing plasma collisions deep beneath the skin.
float3 eval_grid_surges(float2 xz, float3 sub_dir, float px_z, float t, float ultra, out float out_heat)
{
    out_heat = 0.0f;
    float cell_size = 4200.0f;
    float2 deep_xz = xz + sub_dir.xz * 340.0f;
    float2 gp = deep_xz / cell_size;
    float2 cell = floor(gp);
    float2 f = frac(gp);

    float fil_vis = smoothstep(260.0f, 38.0f, px_z);
    float3 accum = float3(0.0f, 0.0f, 0.0f);

    float ox_start = (f.x < 0.5f) ? -1.0f : 0.0f;
    float oy_start = (f.y < 0.5f) ? -1.0f : 0.0f;
    for (int j = 0; j < 2; ++j)
    {
        for (int i = 0; i < 2; ++i)
        {
            float2 c = cell + float2(ox_start + float(i), oy_start + float(j));
            float h_spawn = hash31(float3(c, 311.7f));
            if (h_spawn <= 0.78f)
                continue;

            float h_x     = hash31(float3(c, 41.3f));
            float h_z     = hash31(float3(c, 83.9f));
            float h_rad   = hash31(float3(c, 127.1f));
            float h_per   = hash31(float3(c, 193.7f));
            float h_phase = hash31(float3(c, 251.3f));

            // Long quiet breathing cycle: buildup -> bright peak -> slow smoldering decay -> dormancy.
            float period = 14.0f + h_per * 12.0f;
            float cyc = frac(t / period + h_phase);
            if (cyc >= 0.72f)
                continue;

            float pulse = smoothstep(0.0f, 0.22f, cyc) * (1.0f - smoothstep(0.28f, 0.72f, cyc));
            if (pulse <= 0.002f)
                continue;

            float2 center = (c + float2(0.20f + h_x * 0.60f, 0.20f + h_z * 0.60f)) * cell_size;
            float2 rel = deep_xz - center;
            float surge_rad = lerp(520.0f, 1150.0f, h_rad);
            float max_r = surge_rad * 1.15f;
            float d2 = dot(rel, rel);
            if (d2 > max_r * max_r)
                continue;

            float dist_n = sqrt(d2) / surge_rad;
            float env = pow(saturate(1.0f - dist_n), 2.1f) * pulse;

            // Organic branching plasma cracks radiating outward from the boiling epicenter.
            float2 w = float2(
                noise3(float3(deep_xz * 0.0026f + float2(3.1f, 7.9f), t * 0.14f)),
                noise3(float3(deep_xz * 0.0026f + float2(8.4f, 1.2f), -t * 0.11f))
            ) - 0.5f;
            float crack_c = pow(1.0f - abs(noise3(float3(deep_xz * 0.0042f + w * 0.70f, t * 0.18f)) * 2.0f - 1.0f), 2.4f);
            float crack_f = pow(1.0f - abs(noise3(float3(deep_xz * 0.0095f + w * 0.85f, t * 0.28f)) * 2.0f - 1.0f), 2.8f);
            float cracks = lerp(crack_c, lerp(crack_c, crack_f, 0.55f), fil_vis);

            float core_glow = exp(-dist_n * dist_n * 7.5f) * pulse;
            float energy = saturate(env * lerp(0.30f, 0.90f, cracks) + core_glow * 0.95f);
            float3 s_col = eval_grid_plasma_color(energy);
            float hdr_boost = lerp(0.65f, 2.35f, ultra);

            accum += s_col * (energy * hdr_boost * lerp(0.42f, 1.0f, core_glow + cracks * 0.65f));
            out_heat += env * 0.85f + core_glow * 0.65f;
        }
    }
    return accum;
}

// Faint Realspace gravity-well contours (#4): drift at the exact 0.15x Realspace scroll rate
// while fast 1.0x Energy Grid currents bend and dim gently around each mass shadow.
float3 eval_gravity_wells(float2 sea_xz, float travel_z, float px_z, float t, float ultra,
                          out float2 out_warp, out float out_darken)
{
    out_warp = float2(0.0f, 0.0f);
    out_darken = 0.0f;

    float cell_size = 4800.0f;
    float2 well_xz = float2(sea_xz.x, sea_xz.y - travel_z * 0.85f);
    float2 gp = well_xz / cell_size;
    float2 cell = floor(gp);
    float2 f = frac(gp);

    float ripple_vis = smoothstep(240.0f, 40.0f, px_z);
    float3 ripples = float3(0.0f, 0.0f, 0.0f);

    float ox_start = (f.x < 0.5f) ? -1.0f : 0.0f;
    float oy_start = (f.y < 0.5f) ? -1.0f : 0.0f;
    for (int j = 0; j < 2; ++j)
    {
        for (int i = 0; i < 2; ++i)
        {
            float2 c = cell + float2(ox_start + float(i), oy_start + float(j));
            float h_spawn = hash31(float3(c, 419.3f));
            if (h_spawn <= 0.82f)
                continue;

            float h_x   = hash31(float3(c, 53.7f));
            float h_z   = hash31(float3(c, 97.1f));
            float h_rad = hash31(float3(c, 163.9f));

            float2 center = (c + float2(0.22f + h_x * 0.56f, 0.22f + h_z * 0.56f)) * cell_size;
            float2 rel = well_xz - center;
            float rad = lerp(520.0f, 980.0f, h_rad);
            float max_r = rad * 1.35f;
            float d2 = dot(rel, rel);
            if (d2 > max_r * max_r)
                continue;

            float d = sqrt(d2);
            float dist_n = d / rad;
            float2 dir = (d > 1e-3f) ? (rel / d) : float2(1.0f, 0.0f);

            // Subtle inward gravitational warp & calm dark central bowl.
            float warp_env = exp(-dist_n * dist_n * 2.4f) * (1.0f - smoothstep(0.95f, 1.35f, dist_n));
            out_warp -= dir * (warp_env * rad * 0.14f);
            out_darken = max(out_darken, exp(-dist_n * dist_n * 4.5f) * 0.38f);

            if (ripple_vis > 0.001f)
            {
                float rim_bell = smoothstep(0.18f, 0.48f, dist_n) * (1.0f - smoothstep(0.55f, 1.15f, dist_n));
                float wave = pow(0.5f + 0.5f * sin(dist_n * 18.0f - t * 1.3f), 4.0f);
                ripples += float3(0.04f, 0.42f, 0.24f) * (wave * rim_bell * ripple_vis * lerp(0.45f, 0.95f, ultra));
            }
        }
    }
    return ripples;
}

// Far-distant, fleeting, fog-veiled energy lightning discharges (#1) erupting upward from the Grid.
float3 eval_horizon_lightning(float3 ray, float sy, float altitude, float travel_z,
                              float t, float ultra, float pixel_angle, float t_sea_limit)
{
    float cell_size = 7600.0f;
    float3 cam_g = float3(0.0f, altitude, travel_z);
    float3 ray_g = float3(ray.x, sy, ray.z);

    float3 accum = float3(0.0f, 0.0f, 0.0f);
    int2 seen[4];
    int seen_count = 0;

    static const float t_probes[4] = { 5600.0f, 8200.0f, 10800.0f, 13400.0f };
    for (int p_idx = 0; p_idx < 4; ++p_idx)
    {
        float2 probe_xz = cam_g.xz + ray_g.xz * t_probes[p_idx];
        int2 cell = int2(floor(probe_xz / cell_size));

        bool dup = false;
        for (int s = 0; s < seen_count; ++s)
        {
            if (seen[s].x == cell.x && seen[s].y == cell.y)
            {
                dup = true;
                break;
            }
        }
        if (dup)
            continue;
        seen[seen_count++] = cell;

        float2 cf = float2(float(cell.x), float(cell.y));
        float h_spawn = hash31(float3(cf, 509.1f));
        if (h_spawn <= 0.62f)
            continue;

        float h_per = hash31(float3(cf, 223.9f));
        float h_ph  = hash31(float3(cf, 277.3f));

        // Snappy, infrequent strike lifecycle (dormant >92% of the time).
        float period = 9.0f + h_per * 11.0f;
        float phase_t = t / period + h_ph;
        float cycle_idx = floor(phase_t);
        float age = frac(phase_t) * period;
        if (age >= 0.85f)
            continue;

        // Hash cycle_idx so every strike erupts from a fresh position with unique lean/height/jaggedness.
        float2 cseed = cf + float2(cycle_idx * 1.37f, cycle_idx * 2.91f);
        float h_x    = hash31(float3(cseed, 17.3f));
        float h_z    = hash31(float3(cseed, 43.9f));
        float h_h    = hash31(float3(cseed, 157.3f));
        float h_lean = hash31(float3(cseed, 191.7f));
        float h_jag  = hash31(float3(cseed, 241.3f));
        float h_fork = hash31(float3(cseed, 313.9f));
        float h_fdir = hash31(float3(cseed, 389.1f));

        float2 center = (cf + float2(0.18f + h_x * 0.64f, 0.18f + h_z * 0.64f)) * cell_size;
        float2 to_c = center - cam_g.xz;
        float dist_c = length(to_c);
        if (dist_c <= 5200.0f)
            continue;

        // Camera-facing vertical plane so distant jagged bolts never vanish edge-on.
        float2 norm = to_c / dist_c;
        float2 tang = float2(-norm.y, norm.x);
        float denom = dot(ray_g.xz, norm);
        if (denom <= 0.15f)
            continue;

        float t_hit = dot(to_c, norm) / denom;
        if (t_hit <= 5200.0f || t_hit >= 14500.0f || t_hit >= t_sea_limit)
            continue;

        float3 hit = cam_g + ray_g * t_hit;
        if (hit.y < -30.0f)
            continue;

        float H = lerp(420.0f, 1050.0f, h_h);
        float yn = hit.y / H;
        if (yn > 1.08f)
            continue;

        float u = dot(hit.xz - center, tang);
        if (abs(u) > H * 0.72f)
            continue;

        // Fast upward snap (~65 ms) + brief double-flicker + rapid dissipation; lingering faint fog flash.
        float strike_p = saturate(age / 0.065f);
        float flicker = 0.72f + 0.28f * sin(age * 95.0f + h_jag * 6.283185f);
        float bolt_env = smoothstep(0.0f, 0.015f, age) * exp(-age * 9.5f) * flicker;
        float fog_env  = smoothstep(0.0f, 0.030f, age) * exp(-age * 4.2f);

        float fog_veil = exp(-t_hit * 0.00024f) * smoothstep(5200.0f, 7000.0f, t_hit);

        // Soft heat-lightning illumination inside the distant horizon fog bank.
        float u_fog = u / (H * 0.42f);
        float y_fog = (yn - 0.18f) / 0.55f;
        float fog_blob = exp(-(u_fog * u_fog + y_fog * y_fog) * 1.35f) * smoothstep(-0.08f, 0.06f, yn);

        // Jagged upward main bolt centerline (3-octave zig-zag deflection anchored at y = 0).
        float lean = (h_lean - 0.5f) * H * 0.42f;
        float j1 = noise3(float3(yn * 5.2f + h_jag * 17.0f, h_x * 9.1f, cycle_idx * 0.73f)) - 0.5f;
        float j2 = noise3(float3(yn * 13.0f + h_jag * 31.0f, h_z * 7.3f, 2.7f)) - 0.5f;
        float j3 = noise3(float3(yn * 29.0f + h_jag * 47.0f, h_h * 5.7f, 6.1f)) - 0.5f;
        float zig = (j1 * 0.26f + j2 * 0.11f + j3 * 0.045f) * H * smoothstep(0.0f, 0.12f, yn);
        float u_bolt = lean * yn + zig;

        float tip_fade = smoothstep(strike_p, strike_p * 0.45f, yn) * smoothstep(-0.04f, 0.02f, yn);
        float px_w = max(t_hit * pixel_angle * 1.25f, 10.0f);
        float d_main = abs(u - u_bolt);
        float main_bolt = exp(-(d_main * d_main) / (px_w * px_w * 2.2f)) * tip_fade;
        float main_halo = exp(-d_main / (px_w * 5.5f)) * tip_fade * 0.35f;

        // Secondary faint fork branching upward and dissipating partway up.
        float fork_val = 0.0f;
        float yn_fork = lerp(0.28f, 0.58f, h_fork);
        if (yn >= yn_fork && yn <= yn_fork + 0.36f && strike_p > yn_fork)
        {
            float f_t = (yn - yn_fork) / 0.36f;
            float fj1 = noise3(float3(yn_fork * 5.2f + h_jag * 17.0f, h_x * 9.1f, cycle_idx * 0.73f)) - 0.5f;
            float fj2 = noise3(float3(yn_fork * 13.0f + h_jag * 31.0f, h_z * 7.3f, 2.7f)) - 0.5f;
            float u_anchor = lean * yn_fork + (fj1 * 0.26f + fj2 * 0.11f) * H;
            float f_sign = (h_fdir < 0.5f) ? -1.0f : 1.0f;
            float f_jag = (noise3(float3(f_t * 9.5f + h_fork * 23.0f, h_fdir * 11.3f, 4.9f)) - 0.5f) * H * 0.14f;
            float u_f = u_anchor + f_sign * f_t * H * 0.24f + f_jag;
            float f_fade = (1.0f - smoothstep(0.35f, 1.0f, f_t)) * smoothstep(yn_fork, yn_fork + 0.03f, strike_p);
            float d_f = abs(u - u_f);
            fork_val = exp(-(d_f * d_f) / (px_w * px_w * 1.8f)) * f_fade * 0.55f;
        }

        // Restrained ghostly silhouette + distant fog glow (never glaring).
        float3 col = float3(0.03f, 0.24f, 0.15f) * (fog_blob * fog_env * 0.55f)
                   + float3(0.14f, 0.58f, 0.42f) * (main_halo * bolt_env * 0.65f)
                   + float3(0.32f, 0.76f, 0.66f) * ((main_bolt + fork_val) * bolt_env * 0.75f);
        accum += col * (fog_veil * lerp(0.45f, 0.85f, ultra));
    }
    return accum;
}

float eval_photon_ring_channel(float d, float ring_w)
{
    return exp(-(d * d) / (ring_w * ring_w)) + 0.28f * exp(-abs(d) / (ring_w * 3.2f));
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
    float phase1        = root.gal_center.w;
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
    float rim_n = 0.0f;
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

        rim_n = fbm3(float3(cos(ang) * 2.4f, sin(ang) * 2.4f, sp * 5.2f)) - 0.5f;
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

    // Deep pitch-black 3D Realspace backdrop (+ whisper-subtle Milky Way mist, or real Galactic Plane when Q is ON).
    float3 realspace_bg = float3(0.00015f, 0.0003f, 0.0006f);
    if (realspace_mix > 0.001f || abs(sing_p) > 0.001f)
    {
        if (phase1 > 0.5f)
        {
            realspace_bg = eval_real_milky_way(bg_ray);
            if (sing_entry)
            {
                float rim_band = exp(-pow(max(r_eff - ap_r, 0.0f) / max(ap_r * 0.28f, 0.045f), 2.0f)) * smoothstep(0.06f, 0.30f, sp);
                if (rim_band > 0.01f && r_eff > ap_r * 0.90f)
                {
                    float inv_r = 1.0f / max(r_ang, 1e-4f);
                    float lr_disp = lens_r * 0.055f;
                    float lr_r = max(lens_r - lr_disp, 0.001f);
                    float lr_b = lens_r + lr_disp;
                    float r_ein_r = 0.5f * (r_ang + sqrt(r_ang * r_ang + 4.0f * lr_r * lr_r * 0.42f));
                    float r_ein_b = 0.5f * (r_ang + sqrt(r_ang * r_ang + 4.0f * lr_b * lr_b * 0.42f));
                    float rl_r = max(r_ein_r, sqrt(r_ang * r_ang + ap_r * ap_r * 0.98f));
                    float rl_b = max(r_ein_b, sqrt(r_ang * r_ang + ap_r * ap_r * 0.98f));
                    float3 ray_r = normalize(root.cam_forward.xyz + root.cam_right.xyz * (rx * rl_r * inv_r) + root.cam_up.xyz * (ry * rl_r * inv_r));
                    float3 ray_b = normalize(root.cam_forward.xyz + root.cam_right.xyz * (rx * rl_b * inv_r) + root.cam_up.xyz * (ry * rl_b * inv_r));
                    float3 mw_disp = float3(eval_real_milky_way(ray_r).r, realspace_bg.g, eval_real_milky_way(ray_b).b);
                    realspace_bg = lerp(realspace_bg, mw_disp, rim_band * 0.85f);
                }
            }
        }
        else
        {
            float mw_n = fbm3(bg_ray * 2.4f + float3(1.1f, 0.4f, 2.7f));
            realspace_bg += float3(0.0016f, 0.0028f, 0.0052f) * smoothstep(0.45f, 0.85f, mw_n);
        }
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
        float sky_travel_z = (phase1 > 0.5f) ? (travel_z * 0.15f) : travel_z;
        color = eval_realspace_sky(ray, sy, sky_travel_z, altitude, sky_dist, t, ultra, pixel_angle, fwd_2d, right_2d, vol_neb_steps, horizon_void, phase1);
    }

    // --- Endless Glittering Emerald-Green Energy Sea (below in Infraspace, overhead in Ultraspace) ---
    float t_sea_limit = 1e9f;
    if (eval_hyper && sy < -0.0015f)
    {
        float t_sea = altitude / (-sy);
        t_sea_limit = t_sea;
        float2 xz = float2(ray.x * t_sea, travel_z + ray.z * t_sea);

        // True lateral (px_x) and foreshortened depth (px_z) pixel footprints for zero moiré.
        float px_x = t_sea * pixel_angle;
        float px_z = px_x / max(-sy, 0.015f);

        float2 grav_warp = float2(0.0f, 0.0f);
        float grav_darken = 0.0f;
        float3 grav_ripples = float3(0.0f, 0.0f, 0.0f);
        if (phase1 > 0.5f)
        {
            grav_ripples = eval_gravity_wells(xz, travel_z, px_z, t, ultra, grav_warp, grav_darken);
        }
        float2 xz_warped = xz + grav_warp;

        // 2 ultra-smooth, low-frequency, px_z-filtered ocean current layers (zero waves, zero moiré).
        float c1_vis = smoothstep(260.0f, 65.0f, px_z);
        float c2_vis = smoothstep(100.0f, 25.0f, px_z);
        float c1 = lerp(0.5f, noise3(float3(xz_warped * 0.0038f, t * 0.05f)), c1_vis);
        float c2 = lerp(0.5f, noise3(float3(xz_warped * 0.0095f + 19.3f, t * 0.08f)), c2_vis);
        float sea_tone = c1 * 0.65f + c2 * 0.35f;

        // Smooth, noise-free grazing Fresnel sheen for silky liquid luster toward the horizon.
        float fresnel = pow(1.0f - saturate(-sy), 4.0f);

        // 4 well-spaced, px_z-antialiased optical glitter layers spanning foreground to far horizon.
        float glitter = eval_ocean_glitter(xz, t, 110.0f, px_x, px_z, fwd_2d, right_2d,  3.1f) * 1.15f
                      + eval_ocean_glitter(xz, t,  48.0f, px_x, px_z, fwd_2d, right_2d, 19.7f) * 1.05f
                      + eval_ocean_glitter(xz, t,  22.0f, px_x, px_z, fwd_2d, right_2d, 41.3f) * 0.95f
                      + eval_ocean_glitter(xz, t,  10.0f, px_x, px_z, fwd_2d, right_2d, 73.9f) * 0.85f;
        if (phase1 > 0.5f)
        {
            glitter += eval_ocean_glitter(xz, t, 240.0f, px_x, px_z, fwd_2d, right_2d, 107.3f) * 1.10f
                     + eval_ocean_glitter(xz, t, 520.0f, px_x, px_z, fwd_2d, right_2d, 151.9f) * 0.95f;
        }
        glitter *= lerp(0.50f, 1.0f, smoothstep(0.25f, 0.72f, sea_tone));

        float3 abyss_green  = float3(0.0005f, 0.009f, 0.0038f);
        float3 deep_emerald = float3(0.005f,  0.095f, 0.042f);
        float3 bright_virid = float3(0.022f,  0.240f, 0.105f);
        float3 white_crest  = float3(0.860f,  1.000f, 0.930f);

        float sea_haze = 1.0f - exp(-t_sea * 0.00038f);
        float surge_heat = 0.0f;
        float3 abyss_col = float3(0.0f, 0.0f, 0.0f);
        float3 surge_col = float3(0.0f, 0.0f, 0.0f);

        if (phase1 > 0.5f)
        {
            float3 deep_dir = normalize(float3(ray.x * 0.65f, sy, ray.z * 0.65f));
            surge_col = eval_grid_surges(xz_warped, deep_dir, px_z, t, ultra, surge_heat);
            abyss_col = eval_abyssal_depths(xz_warped, deep_dir, px_z, t, ultra);
            glitter *= (1.0f + surge_heat * 1.35f);
            white_crest = lerp(white_crest, float3(0.80f, 0.99f, 1.06f), saturate(max(glitter - 1.25f, 0.0f) * 0.35f + surge_heat * 0.75f));
        }

        float3 sea_col = lerp(abyss_green, deep_emerald, smoothstep(0.18f, 0.56f, sea_tone));
        sea_col = lerp(sea_col, bright_virid, smoothstep(0.46f, 0.84f, sea_tone));
        sea_col += white_crest * (glitter * 1.55f * (1.0f + ultra * 1.15f));
        sea_col += float3(0.04f, 0.24f, 0.13f) * fresnel * 0.45f;

        // Volumetric 3D subsurface Energy Grid depth raymarch (Ultra mode only).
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
                float3 vp = float3(xz_warped.x, 0.0f, xz_warped.y) + sub_dir * depth;
                float n_val = noise3(float3(vp.xz * 0.0085f + float2(t * 0.04f, -t * 0.03f), vp.y * 0.014f + t * 0.12f));
                float ridge = 1.0f - abs(n_val * 2.0f - 1.0f);
                float3 trans = exp(-depth * absorb_k);
                if (phase1 > 0.5f)
                {
                    float filament = pow(ridge, 4.2f);
                    float hot_core = pow(ridge, 12.0f);
                    float3 fil_col = eval_grid_plasma_color(saturate(filament * 0.65f + hot_core * 0.55f + surge_heat * 0.45f));
                    vol_accum += fil_col * filament * trans * (d_step * 0.012f);
                }
                else
                {
                    float filament = pow(ridge, 3.0f);
                    float3 fil_col = lerp(float3(0.01f, 0.22f, 0.10f), float3(0.16f, 0.85f, 0.48f), filament);
                    vol_accum += fil_col * filament * trans * (d_step * 0.014f);
                }
            }
            sea_col += vol_accum * ultra * (1.0f - sea_haze * 0.65f);
        }

        if (phase1 > 0.5f)
        {
            sea_col += (abyss_col + surge_col) * (1.0f - sea_haze * 0.60f);
            sea_col *= (1.0f - grav_darken);
            sea_col += grav_ripples * (1.0f - sea_haze * 0.70f);
        }

        // Recede quietly into the pitch-black horizon void (and scale by sea_reveal during descent/ascent).
        color = lerp(sea_col * sea_reveal, horizon_void, sea_haze);
    }

    // Far-distant, fleeting, fog-veiled energy lightning discharges (#1) erupting off the Grid.
    if (phase1 > 0.5f && eval_hyper && sea_reveal > 0.01f && sy > -0.22f && sy < 0.22f)
    {
        color += eval_horizon_lightning(ray, sy, altitude, travel_z, t, ultra, pixel_angle, t_sea_limit) * sea_reveal;
    }

    // Whisper-soft breath of emerald-black between the two infinite planes (or radiant boundary-layer mist #2 when Q is ON).
    if (eval_hyper)
    {
        if (phase1 > 0.5f)
        {
            if (abs(sy) < 0.22f)
            {
                float vert_mist = (sy >= 0.0f) ? exp(-sy * 14.0f) : exp(sy * 28.0f);
                float bank_n = fbm3(float3(fwd_2d * 2.6f, t * 0.05f + travel_z * 0.00003f));
                float mist_env = vert_mist * lerp(0.45f, 1.25f, smoothstep(0.28f, 0.80f, bank_n));

                float far_heat = 0.0f;
                float2 far_xz = float2(fwd_2d.x * 4800.0f, travel_z + fwd_2d.y * 4800.0f);
                eval_grid_surges(far_xz, float3(ray.x, -0.1f, ray.z), 180.0f, t, ultra, far_heat);

                float3 mist_col = lerp(float3(0.009f, 0.052f, 0.026f), float3(0.045f, 0.165f, 0.125f), saturate(far_heat * 0.85f));
                color += mist_col * (mist_env * 0.22f * sea_reveal * lerp(0.65f, 1.15f, ultra));
            }
        }
        else
        {
            color += float3(0.015f, 0.08f, 0.04f) * exp(-abs(ray.y) * 32.0f) * 0.04f * sea_reveal;
        }
    }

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

        // Chromatic Einstein photon ring (Phase 1, toggled via Q).
        if (phase1 > 0.5f)
        {
            float ring_w = max(ap_r * 0.045f, 0.0055f);
            float disp   = max(ap_r * 0.022f, 0.0028f) * (1.0f - 0.35f * breach_p);
            float3 pr = float3(
                eval_photon_ring_channel((r_eff - disp) - ap_r, ring_w),
                eval_photon_ring_channel(r_eff - ap_r, ring_w),
                eval_photon_ring_channel((r_eff + disp) - ap_r, ring_w)
            );
            float3 ring_tint = float3(0.95f, 0.98f, 1.15f);
            float ring_env = smoothstep(0.06f, 0.32f, sp) * (1.0f - smoothstep(0.72f, 0.98f, breach_p))
                           * (0.85f + 0.35f * (rim_n + 0.5f)) * lerp(0.55f, 1.15f, ultra);
            color += pr * ring_tint * ring_env;
        }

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

        // Chromatic Einstein photon ring (Phase 1, toggled via Q).
        if (phase1 > 0.5f)
        {
            float ring_w = max(ap_r * 0.045f, 0.0055f);
            float disp   = max(ap_r * 0.022f, 0.0028f) * (1.0f - 0.35f * breach_p);
            float3 pr = float3(
                eval_photon_ring_channel((r_eff - disp) - ap_r, ring_w),
                eval_photon_ring_channel(r_eff - ap_r, ring_w),
                eval_photon_ring_channel((r_eff + disp) - ap_r, ring_w)
            );
            float3 ring_tint = float3(0.95f, 1.12f, 0.98f);
            float ring_env = smoothstep(0.06f, 0.32f, sp) * (1.0f - smoothstep(0.72f, 0.98f, breach_p))
                           * (0.85f + 0.35f * (rim_n + 0.5f)) * lerp(0.55f, 1.15f, ultra);
            color += pr * ring_tint * ring_env;
        }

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
