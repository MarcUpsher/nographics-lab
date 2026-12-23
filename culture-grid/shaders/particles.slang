// Up to 8,388,608-particle GPU compute wake in pure VRAM (3 selectable styles via P):
//   Style 0: Luminous Diamond Mist (crisp round twinkling pinpoints drifting softly off the grid)
//   Style 1: Low Surface Shimmer (horizontally elongated sparkling flecks hugging y = 0..26)
//   Style 2: Coherent Aurora Currents (smooth 3D curl-like rivers of emerald-teal light)

#include <NoGraphicsAPI/shader.slang>
#include "grid_shared.h"

GPU_ROOT(ParticleRoot, root);

float hash_u32(uint x)
{
    x ^= x >> 16;
    x *= 0x7feb352du;
    x ^= x >> 15;
    x *= 0x846ca68bu;
    x ^= x >> 16;
    return float(x & 0x00FFFFFFu) / float(0x01000000u);
}

Particle respawn_particle(uint idx, float t, bool initial, int style)
{
    uint s_base = idx * 747796405u + (initial ? 1337u : uint(t * 1000.0f) * 2891336453u);
    float h0 = hash_u32(s_base + 1u);
    float h1 = hash_u32(s_base + 2u);
    float h2 = hash_u32(s_base + 3u);
    float h3 = hash_u32(s_base + 4u);
    float h4 = hash_u32(s_base + 5u);

    // Gentle concentration near the central flight corridor.
    float sx = (h0 * 2.0f - 1.0f);
    float x = sx * lerp(1.0f, abs(sx), 0.35f) * 2000.0f;
    float z = initial ? (40.0f + h1 * 2160.0f) : (160.0f + h1 * 2040.0f);

    float y, vx, vy, vz;
    if (style == 1)
    {
        // Low Surface Shimmer: hugs right along the glittering ocean surface (y = 0..26).
        y  = 0.5f + h2 * 23.5f;
        vx = (h3 * 2.0f - 1.0f) * 45.0f;
        vy = -2.0f + h4 * 8.0f;
        vz = (h3 - 0.5f) * 22.0f;
    }
    else if (style == 2)
    {
        // Coherent Aurora Currents: undulating ribbons flowing above the sea.
        float ribbon = 0.5f + 0.5f * sin(x * 0.0022f + z * 0.0014f + t * 0.35f);
        y  = 12.0f + ribbon * 115.0f + (h2 - 0.5f) * 38.0f;
        vx = sin(z * 0.0018f + y * 0.008f + t * 0.45f) * 40.0f;
        vy = cos(x * 0.0020f + z * 0.0015f - t * 0.40f) * 14.0f;
        vz = (h3 - 0.5f) * 12.0f;
    }
    else
    {
        // Luminous Diamond Mist: soft upward spray drifting gently off the grid.
        y  = initial ? (pow(h2, 2.0f) * 240.0f) : (h2 * 10.0f);
        vx = (h3 * 2.0f - 1.0f) * 18.0f;
        vy = 10.0f + h4 * 28.0f;
        vz = (h3 - 0.5f) * 14.0f;
    }

    Particle p;
    p.pos_age  = float4(x, y, z, initial ? h3 : 0.0f);
    p.vel_seed = float4(vx, vy, vz, h4);
    return p;
}

[shader("compute")]
[numthreads(256, 1, 1)]
void computeMain(uint3 tid : SV_DispatchThreadID)
{
    uint idx = tid.x;
    if (idx >= root.particle_count)
        return;

    float dt    = root.sim.x;
    float t     = root.sim.y;
    float speed = root.sim.z;
    int style   = int(root.params.w + 0.5f);

    if (root.sim.w > 0.5f)
    {
        root.particles[idx] = respawn_particle(idx, t, true, style);
        return;
    }

    Particle p = root.particles[idx];
    float seed = p.vel_seed.w;
    float3 pos = p.pos_age.xyz;
    float3 vel = p.vel_seed.xyz;
    float age;

    if (style == 1)
    {
        // Low Surface Shimmer: brisk horizontal skimming + faster twinkle cycle.
        age = p.pos_age.w + dt * (0.28f + seed * 0.38f);
        vel.x += sin(pos.z * 0.005f + t * 2.0f + seed * 6.283185f) * 14.0f * dt;
        vel.y += (8.0f - pos.y) * 1.4f * dt;
        vel *= exp(-dt * 0.45f);
    }
    else if (style == 2)
    {
        // Coherent Aurora Currents: smooth 3D curl-like flow field pulling motes into silky rivers.
        age = p.pos_age.w + dt * (0.12f + seed * 0.16f);
        float fx = sin(pos.z * 0.0018f + pos.y * 0.008f + t * 0.45f) * 65.0f
                 + cos(pos.x * 0.0024f - t * 0.30f) * 35.0f;
        float fy = cos(pos.x * 0.0020f + pos.z * 0.0015f - t * 0.40f) * 28.0f
                 + (85.0f - pos.y) * 0.35f;
        vel.x = lerp(vel.x, fx, saturate(dt * 2.2f));
        vel.y = lerp(vel.y, fy, saturate(dt * 2.2f));
        vel.z *= exp(-dt * 0.5f);
    }
    else
    {
        // Luminous Diamond Mist: gentle swirling lift off the Energy Grid.
        age = p.pos_age.w + dt * (0.14f + seed * 0.22f);
        vel.x += sin(pos.z * 0.003f + t + seed * 6.283185f) * 18.0f * dt;
        vel.y += (10.0f - pos.y * 0.055f) * dt;
        vel *= exp(-dt * 0.35f);
    }

    pos += vel * dt;
    pos.z -= speed * dt;

    bool out_of_bounds = (age >= 1.0f || pos.z < -260.0f || pos.y < -5.0f || pos.y > 320.0f);
    if (style == 1 && pos.y > 42.0f)
        out_of_bounds = true;

    if (out_of_bounds)
    {
        p = respawn_particle(idx, t, false, style);
    }
    else
    {
        p.pos_age  = float4(pos, age);
        p.vel_seed = float4(vel, seed);
    }

    root.particles[idx] = p;
}

struct ParticleVertexOut
{
    float4 position : SV_Position;
    float2 local_uv : TEXCOORD0;
    float3 color    : COLOR0;
};

[shader("vertex")]
ParticleVertexOut vertexMain(uint vertex_id : SV_VertexID)
{
    uint idx    = vertex_id / 6;
    uint corner = vertex_id % 6;

    ParticleVertexOut out;
    out.position = float4(2.0f, 2.0f, 0.0f, 1.0f);
    out.local_uv = float2(0.0f, 0.0f);
    out.color    = float3(0.0f, 0.0f, 0.0f);

    if (idx >= root.particle_count)
        return out;

    Particle p = root.particles[idx];
    float grid_flip = (root.params.x < 0.0f) ? -1.0f : 1.0f;
    float altitude  = abs(root.params.x);
    float3 rel = float3(p.pos_age.x, (p.pos_age.y - altitude) * grid_flip, p.pos_age.z);

    float vx = dot(rel, root.cam_right.xyz);
    float vy = dot(rel, root.cam_up.xyz);
    float vz = dot(rel, root.cam_forward.xyz);
    if (vz < 8.0f || vz > 2200.0f)
        return out;

    float aspect = root.cam_right.w;
    float2 vp = float2(root.cam_up.w, root.cam_forward.w);
    float2 half_vp = vp * 0.5f;

    float2 ndc = float2(
         (vx / vz) / (root.tan_half_fov * aspect),
        -(vy / vz) /  root.tan_half_fov
    );
    if (abs(ndc.x) > 1.15f || abs(ndc.y) > 1.15f)
        return out;

    float t            = root.sim.y;
    int style          = int(root.params.w + 0.5f);
    float seed         = p.vel_seed.w;
    float life_alpha   = sin(saturate(p.pos_age.w) * 3.14159265f);
    float height_fade  = smoothstep(320.0f, 180.0f, p.pos_age.y);
    float dist_fade    = smoothstep(2150.0f, 850.0f, vz) * exp(-vz * 0.00075f);
    float horizon_fade = smoothstep(-0.07f, -0.22f, (rel.y * grid_flip) / vz);
    float ultra_mix    = root.params.y;
    float count_norm   = pow(524288.0f / max(float(root.particle_count), 1.0f), 0.38f);
    float dist_scale   = clamp(700.0f / vz, 0.45f, 1.35f);
    float hot          = pow(seed, 3.0f);

    float w_px, h_px;
    float3 base_col;
    float intensity;

    if (style == 1)
    {
        // Low Surface Shimmer: horizontal screen-aligned sparkling energy flecks.
        w_px = clamp(3.6f * dist_scale, 1.8f, 6.0f);
        h_px = clamp(1.15f * dist_scale, 0.85f, 1.8f);
        float flash = pow(0.5f + 0.5f * sin(t * (3.2f + seed * 4.5f) + seed * 6.283185f), 4.0f);
        base_col = lerp(float3(0.14f, 0.96f, 0.56f), float3(0.92f, 1.00f, 0.96f), hot);
        intensity = (0.16f + hot * 0.95f) * (0.25f + 0.75f * flash);
    }
    else if (style == 2)
    {
        // Coherent Aurora Currents: soft glowing motes blending into silky emerald-teal rivers.
        float size = clamp(3.6f * dist_scale, 1.8f, 5.8f);
        w_px = size;
        h_px = size;
        base_col = lerp(float3(0.04f, 0.88f, 0.52f), float3(0.28f, 0.96f, 0.88f), seed);
        intensity = 0.055f + hot * 0.22f;
    }
    else
    {
        // Luminous Diamond Mist: crisp round twinkling pinpoints drifting softly off the grid.
        float size = clamp(1.7f * dist_scale, 1.1f, 3.0f);
        w_px = size;
        h_px = size;
        float twinkle = 0.42f + 0.58f * pow(0.5f + 0.5f * sin(t * (2.2f + seed * 3.8f) + seed * 6.283185f), 3.0f);
        base_col = lerp(float3(0.08f, 0.95f, 0.48f), float3(0.90f, 1.00f, 0.95f), hot);
        intensity = (0.11f + hot * 0.62f) * twinkle;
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
    float2 offset_px = float2(q.x * w_px * 0.5f, q.y * h_px * 0.5f);
    float2 offset_ndc = offset_px / half_vp;

    out.position = float4(ndc + offset_ndc, 0.0f, 1.0f);
    out.local_uv = q;
    out.color    = base_col * (intensity * life_alpha * height_fade * dist_fade * horizon_fade * ultra_mix * count_norm);
    return out;
}

[shader("fragment")]
float4 fragmentMain(ParticleVertexOut input) : SV_Target0
{
    float glow = exp(-dot(input.local_uv, input.local_uv) * 4.2f);
    return float4(input.color * glow, 1.0f);
}
