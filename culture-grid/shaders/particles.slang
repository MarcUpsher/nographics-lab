// 1,048,576-particle GPU compute wake tearing off the Culture Energy Grid in pure VRAM.
// Rendered additively into the HDR rgba16_float scene target so bright sparks bloom naturally.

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

Particle respawn_particle(uint idx, float t, bool initial)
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
    float y = initial ? (pow(h2, 2.2f) * 240.0f) : (h2 * 10.0f);

    float vx = (h3 * 2.0f - 1.0f) * 26.0f;
    float vy = 14.0f + h4 * 44.0f;
    float vz = (h3 - 0.5f) * 18.0f;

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

    if (root.sim.w > 0.5f)
    {
        root.particles[idx] = respawn_particle(idx, t, true);
        return;
    }

    Particle p = root.particles[idx];
    float seed = p.vel_seed.w;
    float age  = p.pos_age.w + dt * (0.14f + seed * 0.22f);

    // Gentle electromagnetic lift and curl-like swirl from the Energy Grid.
    float3 pos = p.pos_age.xyz;
    float3 vel = p.vel_seed.xyz;
    vel.x += sin(pos.z * 0.004f + t * 1.4f + seed * 6.283185f) * 28.0f * dt;
    vel.y += (16.0f - pos.y * 0.075f) * dt;
    vel *= exp(-dt * 0.35f);

    pos += vel * dt;
    pos.z -= speed * dt;

    if (age >= 1.0f || pos.z < -260.0f || pos.y < -5.0f || pos.y > 340.0f)
    {
        p = respawn_particle(idx, t, false);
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
    float3 rel = float3(p.pos_age.x, p.pos_age.y - root.params.x, p.pos_age.z);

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

    // Project velocity streak direction into screen space.
    float3 rel_next = rel + (p.vel_seed.xyz - float3(0.0f, 0.0f, root.sim.z)) * 0.035f;
    float nvx = dot(rel_next, root.cam_right.xyz);
    float nvy = dot(rel_next, root.cam_up.xyz);
    float nvz = max(dot(rel_next, root.cam_forward.xyz), 4.0f);
    float2 ndc_next = float2(
         (nvx / nvz) / (root.tan_half_fov * aspect),
        -(nvy / nvz) /  root.tan_half_fov
    );

    float2 delta_px = (ndc_next - ndc) * half_vp;
    float raw_len = length(delta_px);
    float2 dir_px = (raw_len > 1e-3f) ? (delta_px / raw_len) : float2(1.0f, 0.0f);
    float2 perp_px = float2(-dir_px.y, dir_px.x);

    float dist_scale = clamp(700.0f / vz, 0.45f, 1.35f);
    float streak_len = clamp(raw_len, 1.2f, 14.0f) * dist_scale;
    float spark_w    = clamp(1.1f * dist_scale, 0.9f, 2.4f);

    static const float2 kCorners[6] = {
        float2(-1.0f, -1.0f),
        float2( 1.0f, -1.0f),
        float2( 1.0f,  1.0f),
        float2(-1.0f, -1.0f),
        float2( 1.0f,  1.0f),
        float2(-1.0f,  1.0f),
    };
    float2 q = kCorners[corner];
    float2 offset_px = dir_px * (q.x * streak_len * 0.5f) + perp_px * (q.y * spark_w * 0.5f);
    float2 offset_ndc = offset_px / half_vp;

    float life_alpha   = sin(saturate(p.pos_age.w) * 3.14159265f);
    float height_fade  = smoothstep(330.0f, 180.0f, p.pos_age.y);
    float dist_fade    = smoothstep(2150.0f, 850.0f, vz) * exp(-vz * 0.00075f);
    float horizon_fade = smoothstep(-0.07f, -0.22f, rel.y / vz);
    float ultra_mix    = root.params.y;
    float seed         = p.vel_seed.w;

    float hot = pow(seed, 3.0f);
    float count_norm = pow(1048576.0f / max(float(root.particle_count), 1.0f), 0.38f);
    float3 base_col = lerp(float3(0.08f, 0.95f, 0.48f), float3(0.88f, 1.00f, 0.94f), hot);
    float intensity = (0.09f + hot * 0.48f) * life_alpha * height_fade * dist_fade * horizon_fade * ultra_mix * count_norm;

    out.position = float4(ndc + offset_ndc, 0.0f, 1.0f);
    out.local_uv = q;
    out.color    = base_col * intensity;
    return out;
}

[shader("fragment")]
float4 fragmentMain(ParticleVertexOut input) : SV_Target0
{
    float glow = exp(-dot(input.local_uv, input.local_uv) * 4.2f);
    return float4(input.color * glow, 1.0f);
}
