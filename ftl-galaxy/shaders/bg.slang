// Pass 1: Deep-space void + fast 22-step 3D volumetric raymarched barred spiral galaxy disk.
// Analytically intersects bounding sphere (R=29000) & slab (|y|<=2400); sculpted, non-blown-out core.

#include <NoGraphicsAPI/shader.slang>
#include "ftl_shared.h"

GPU_ROOT(FtlRoot, root);

struct BgVertexOut
{
    float4 position : SV_Position;
    float2 ndc      : TEXCOORD0;
};

[shader("vertex")]
BgVertexOut vertexMain(uint vertex_id : SV_VertexID)
{
    float2 pos = float2(
        (vertex_id == 1) ? 3.0f : -1.0f,
        (vertex_id == 2) ? 3.0f : -1.0f
    );
    BgVertexOut out;
    out.position = float4(pos, 0.0f, 1.0f);
    out.ndc = pos;
    return out;
}

float hash21(float2 p)
{
    p = frac(p * float2(123.34f, 456.21f));
    p += dot(p, p + 45.32f);
    return frac(p.x * p.y);
}

float hash31(float3 p)
{
    p = frac(p * 0.1031f);
    p += dot(p, p.zyx + 31.32f);
    return frac((p.x + p.y) * p.z);
}

float noise3(float3 x)
{
    float3 i = floor(x);
    float3 f = frac(x);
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

float fbm2(float3 p)
{
    return noise3(p) * 0.66f + noise3(p * 2.08f + float3(7.1f, 3.7f, 11.3f)) * 0.34f;
}

bool intersect_galaxy_bounds(float3 ro, float3 rd, out float t_min, out float t_max)
{
    const float R = 29000.0f;
    const float H = 2400.0f;

    float b = dot(ro, rd);
    float c = dot(ro, ro) - R * R;
    float disc = b * b - c;
    if (disc <= 0.0f)
    {
        t_min = 0.0f; t_max = 0.0f;
        return false;
    }
    float sq = sqrt(disc);
    float s0 = -b - sq;
    float s1 = -b + sq;
    if (s1 <= 0.0f)
    {
        t_min = 0.0f; t_max = 0.0f;
        return false;
    }

    float y0 = 0.0f;
    float y1 = 1e9f;
    if (abs(rd.y) > 1e-5f)
    {
        float ta = (-H - ro.y) / rd.y;
        float tb = ( H - ro.y) / rd.y;
        y0 = min(ta, tb);
        y1 = max(ta, tb);
    }
    else if (abs(ro.y) > H)
    {
        t_min = 0.0f; t_max = 0.0f;
        return false;
    }

    t_min = max(max(s0, y0), 0.0f);
    t_max = min(s1, y1);
    return t_max > t_min;
}

[shader("fragment")]
float4 fragmentMain(BgVertexOut input) : SV_Target0
{
    float aspect = root.cam_right.w;
    float rx = input.ndc.x * root.tan_half_fov * aspect;
    float ry = -input.ndc.y * root.tan_half_fov;
    float3 ray = normalize(root.cam_forward.xyz + root.cam_right.xyz * rx + root.cam_up.xyz * ry);
    float3 cam_pos = root.cam_pos.xyz;

    // Pitch-black intergalactic void + very faint distant cosmological mist.
    float3 bg = float3(0.00018f, 0.00028f, 0.00058f);
    float bg_n = fbm2(ray * 2.8f + float3(3.1f, 1.4f, 7.2f));
    bg += float3(0.0007f, 0.0010f, 0.0020f) * smoothstep(0.48f, 0.88f, bg_n);

    float t_min, t_max;
    if (!intersect_galaxy_bounds(cam_pos, ray, t_min, t_max))
        return float4(bg, 1.0f);

    const int kSteps = 22;
    float dt_step = (t_max - t_min) / float(kSteps);
    float jitter = hash21(input.ndc * 512.0f + float2(17.1f, 43.7f));

    float3 accum = float3(0.0f, 0.0f, 0.0f);
    float trans = 1.0f;

    float3 bulge_col = float3(1.00f, 0.78f, 0.48f);
    float3 arm_blue  = float3(0.32f, 0.56f, 1.00f);
    float3 arm_cream = float3(0.92f, 0.86f, 0.76f);
    float3 h2_pink   = float3(1.00f, 0.28f, 0.52f);

    for (int i = 0; i < kSteps; ++i)
    {
        float ts = t_min + (float(i) + jitter) * dt_step;
        float near_fade = smoothstep(200.0f, 1600.0f, ts);
        if (near_fade <= 0.001f)
            continue;

        float3 p = cam_pos + ray * ts;
        float r = length(p.xz);
        float y = p.y;

        float h_disk = lerp(650.0f, 340.0f, saturate(r / 24000.0f));
        float y_disk = exp(-(y * y) / (2.0f * h_disk * h_disk));
        float r_env  = exp(-r / 9800.0f) * smoothstep(28500.0f, 18500.0f, r);

        float n_coarse = fbm2(p * 0.00024f + float3(2.3f, 0.0f, 5.7f));
        float n_fine   = noise3(p * 0.00062f + float3(n_coarse * 1.4f, 0.0f, 9.1f));

        float theta = atan2(p.z, p.x);
        float twist = 2.65f * log(r / 1200.0f + 1.0f);
        float phase = theta - twist + (n_coarse - 0.5f) * 0.75f;

        float arm2 = pow(0.5f + 0.5f * cos(2.0f * phase), 3.0f);
        float arm4 = pow(0.5f + 0.5f * cos(4.0f * phase), 2.5f);
        float arms = saturate(arm2 * 0.85f + arm4 * 0.45f) * smoothstep(1400.0f, 5500.0f, r);

        // Sculpted barred golden core bulge (tamed so it never washes out into a featureless cloud).
        float cs = 0.9063f, sn = 0.4226f;
        float bx = cs * p.x + sn * p.z;
        float bz = -sn * p.x + cs * p.z;
        float r_bar = sqrt((bx / 1.55f) * (bx / 1.55f) + bz * bz + (y * 2.1f) * (y * 2.1f));
        float bulge = exp(-(r_bar * r_bar) / (2.0f * 2600.0f * 2600.0f));
        float core_hot = exp(-(r_bar * r_bar) / (2.0f * 950.0f * 950.0f));

        // Crisp dark silhouetted dust lanes trailing slightly behind the spiral ridges.
        float y_dust = exp(-(y * y) / (2.0f * 165.0f * 165.0f));
        float dust_phase = theta - twist - 0.22f + (n_coarse - 0.5f) * 0.65f;
        float dust_ridge = pow(0.5f + 0.5f * cos(2.0f * dust_phase), 4.0f) * 0.85f
                         + pow(0.5f + 0.5f * cos(4.0f * dust_phase), 3.5f) * 0.35f;
        float dust_dens = dust_ridge * smoothstep(0.32f, 0.78f, n_fine) * y_dust * r_env * smoothstep(1200.0f, 4500.0f, r);
        trans *= exp(-dust_dens * dt_step * 0.00065f * near_fade);

        float disk_base = r_env * y_disk * (0.12f + arms * (0.55f + 0.65f * n_fine));
        float3 arm_col = lerp(arm_cream, arm_blue, smoothstep(0.25f, 0.85f, arms) * smoothstep(3200.0f, 11000.0f, r));
        float h2 = smoothstep(0.68f, 0.94f, n_fine) * smoothstep(0.45f, 0.92f, arm2) * r_env * y_disk;

        float grain = 0.75f + 0.50f * n_fine;
        float3 emiss = (arm_col * (disk_base * 0.000155f * grain)
                      + bulge_col * (bulge * 0.00016f + core_hot * 0.00028f)
                      + h2_pink * (h2 * 0.00038f)) * root.params.y;

        accum += emiss * dt_step * trans * near_fade;
        if (trans < 0.04f)
            break;
    }

    float desat = root.params.z;
    if (desat > 0.001f)
    {
        float luma = dot(accum, float3(0.2126f, 0.7152f, 0.0722f));
        accum = lerp(accum, float3(luma, luma * 0.99f, luma * 0.97f), desat);
    }

    return float4(bg * trans + accum, 1.0f);
}
