// One-shot GPU compute generator for 1,048,576 (1M) macro-galaxy stars in light-year coordinates.
// Local neighborhood stars are now supplied everywhere by the sliding 3D lattice (local_stars.slang).

#include <NoGraphicsAPI/shader.slang>
#include "ftl_shared.h"

GPU_ROOT(GenRoot, root);

static const float kPi = 3.14159265358979323846f;
static const float kTwoPi = 6.28318530717958647692f;

uint pcg_hash(uint x)
{
    uint state = x * 747796405u + 2891336453u;
    uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
    return (word >> 22u) ^ word;
}

float rand01(inout uint state)
{
    state = pcg_hash(state);
    return float(state & 0x00FFFFFFu) * (1.0f / 16777216.0f);
}

float rand_range(inout uint state, float lo, float hi)
{
    return lo + (hi - lo) * rand01(state);
}

float rand_gauss(inout uint state)
{
    float u1 = max(rand01(state), 1e-6f);
    float u2 = rand01(state);
    return sqrt(-2.0f * log(u1)) * cos(kTwoPi * u2);
}

float3 rand_unit_sphere(inout uint state)
{
    float z = rand_range(state, -1.0f, 1.0f);
    float phi = rand_range(state, 0.0f, kTwoPi);
    float rxy = sqrt(max(0.0f, 1.0f - z * z));
    return float3(rxy * cos(phi), z, rxy * sin(phi));
}

// Realistic Harvard spectral classes (O, B, A, F, G, K, M).
float3 sample_spectral(float u, out float lum_mult)
{
    if (u < 0.015f) { lum_mult = 14.0f; return float3(0.56f, 0.72f, 1.00f); } // O blue supergiant
    if (u < 0.065f) { lum_mult =  4.5f; return float3(0.70f, 0.82f, 1.00f); } // B blue-white
    if (u < 0.160f) { lum_mult =  2.0f; return float3(0.88f, 0.93f, 1.00f); } // A white
    if (u < 0.300f) { lum_mult =  1.2f; return float3(0.98f, 0.97f, 0.92f); } // F cream-white
    if (u < 0.500f) { lum_mult =  0.85f; return float3(1.00f, 0.93f, 0.80f); } // G solar yellow-white
    if (u < 0.760f) { lum_mult =  0.50f; return float3(1.00f, 0.79f, 0.56f); } // K warm orange
    lum_mult = 0.28f;
    return float3(1.00f, 0.56f, 0.36f); // M red-orange dwarf / giant
}

[shader("compute")]
[numthreads(256, 1, 1)]
void computeMain(uint3 tid : SV_DispatchThreadID)
{
    uint idx = tid.x;
    if (idx >= root.star_count)
        return;

    uint rng = pcg_hash(idx ^ root.seed);
    float3 pos = float3(0.0f, 0.0f, 0.0f);
    float lum = 1.0f;
    float spec_u = rand01(rng);
    float lum_mult = 1.0f;
    float3 col = sample_spectral(spec_u, lum_mult);
    float seed = rand01(rng);

    if (idx < 750000u)
    {
        // 4-Arm Grand-Design Logarithmic Spiral Disk (750K stars, r in [700, 26000] ly).
        float u_r = rand01(rng);
        float r = clamp(700.0f + (-log(max(1.0f - u_r * 0.97f, 1e-4f)) * 8200.0f), 700.0f, 26000.0f);

        float arm_pick = rand01(rng);
        uint arm = (arm_pick < 0.34f) ? 0u : (arm_pick < 0.68f) ? 2u : (arm_pick < 0.84f) ? 1u : 3u;
        bool is_primary = (arm == 0u || arm == 2u);
        float arm_base = float(arm) * (kPi * 0.5f);
        float spiral_twist = 2.65f * log(r / 1200.0f + 1.0f);
        float spread = is_primary ? (0.14f + 0.08f * (r / 26000.0f)) : (0.24f + 0.14f * (r / 26000.0f));
        float scatter = rand_gauss(rng) * spread;
        float theta = arm_base + spiral_twist + scatter;

        float scale_h = lerp(360.0f, 180.0f, saturate(r / 22000.0f));
        float y = rand_gauss(rng) * scale_h;
        pos = float3(cos(theta) * r, y, sin(theta) * r);

        float p = rand01(rng);
        float h2_u = rand01(rng);
        if (abs(scatter) < 0.085f && h2_u < 0.055f)
        {
            col = lerp(float3(1.00f, 0.36f, 0.56f), float3(1.00f, 0.58f, 0.72f), rand01(rng));
            lum = (10000.0f + pow(p, 3.6f) * 110000.0f);
        }
        else if (abs(scatter) < 0.12f)
        {
            col = lerp(col, float3(0.68f, 0.84f, 1.00f), 0.48f);
            lum = (2400.0f + pow(p, 4.6f) * 90000.0f) * lum_mult;
        }
        else
        {
            lum = (1400.0f + pow(p, 5.0f) * 70000.0f) * lum_mult;
        }
    }
    else if (idx < 930000u)
    {
        // Elongated Galactic Bar & Golden Core Bulge (180K stars, tamed luminosity for crisp granularity).
        float bar_u = rand01(rng);
        float3 g = float3(rand_gauss(rng), rand_gauss(rng), rand_gauss(rng));
        if (bar_u < 0.42f)
        {
            float3 local = float3(g.x * 3600.0f, g.y * 920.0f, g.z * 1450.0f);
            float cs = 0.9063f, sn = 0.4226f;
            pos = float3(cs * local.x - sn * local.z, local.y, sn * local.x + cs * local.z);
        }
        else
        {
            float scale = 2500.0f * lerp(0.50f, 1.25f, rand01(rng));
            pos = float3(g.x * scale, g.y * scale * 0.46f, g.z * scale);
        }

        float warm_u = rand01(rng);
        col = lerp(float3(1.00f, 0.76f, 0.46f), float3(1.00f, 0.92f, 0.74f), warm_u);
        float p = rand01(rng);
        lum = (900.0f + pow(p, 4.8f) * 28000.0f);
    }
    else
    {
        // Outer Halo & 36 Compact Globular Clusters (118K stars).
        if (idx < 1002000u)
        {
            uint gc = idx % 36u;
            uint cr = pcg_hash(gc * 13007u + 911u);
            float gr = rand_range(cr, 4000.0f, 24000.0f);
            float3 gdir = rand_unit_sphere(cr);
            gdir.y *= 0.65f;
            float3 center = normalize(gdir) * gr;
            float rad = rand_range(cr, 50.0f, 125.0f);
            pos = center + float3(rand_gauss(rng), rand_gauss(rng), rand_gauss(rng)) * rad;
            col = lerp(float3(1.00f, 0.85f, 0.62f), float3(1.00f, 0.96f, 0.86f), rand01(rng));
            float p = rand01(rng);
            lum = (2800.0f + pow(p, 4.4f) * 42000.0f);
        }
        else
        {
            float hr = rand_range(rng, 3000.0f, 32000.0f);
            float3 hdir = rand_unit_sphere(rng);
            hdir.y *= 0.58f;
            pos = normalize(hdir) * hr;
            float p = rand01(rng);
            lum = (2000.0f + pow(p, 5.2f) * 42000.0f) * lum_mult;
        }
    }

    Star3D s;
    s.pos_lum = float4(pos, lum);
    s.color_seed = float4(col, seed);
    root.stars[idx] = s;
}
