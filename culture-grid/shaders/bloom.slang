// HDR 5-Mip Physically Based Bloom + ACES Filmic Tonemapping for Culture Energy Grid Ultra mode.
// Uses NoGraphicsAPI bindless descriptor heaps (scene at slot 0, bloom mips at slots 1..5).

#include <NoGraphicsAPI/shader.slang>
#include "grid_shared.h"

GPU_ROOT(BloomRoot, root);

struct BloomVertexOut
{
    float4 position : SV_Position;
    float2 uv       : TEXCOORD0;
};

[shader("vertex")]
BloomVertexOut vertexMain(uint vertex_id : SV_VertexID)
{
    float2 pos = float2(
        (vertex_id == 1) ? 3.0f : -1.0f,
        (vertex_id == 2) ? 3.0f : -1.0f
    );
    BloomVertexOut out;
    out.position = float4(pos, 0.0f, 1.0f);
    out.uv = pos * 0.5f + 0.5f;
    return out;
}

float3 apply_soft_threshold(float3 col, float threshold)
{
    // Clamp extreme fireflies so a single sub-pixel glint doesn't blow out an entire mip.
    col = min(col, float3(12.0f, 12.0f, 12.0f));
    float luma = max(col.r, max(col.g, col.b));
    float knee = 0.45f;
    float soft = clamp(luma - threshold + knee, 0.0f, 2.0f * knee);
    soft = (soft * soft) / (4.0f * knee + 1e-4f);
    float contrib = max(soft, luma - threshold) / max(luma, 1e-4f);
    return col * max(contrib, 0.0f);
}

// 13-tap Jim Jimenez energy-preserving downsample filter.
[shader("fragment")]
float4 downsampleMain(BloomVertexOut input) : SV_Target0
{
    Texture2D<float4> src = gpu_texture<Texture2D<float4>>(root.src_tex_idx);
    SamplerState samp = gpu_sampler(0);

    float2 ts = float2(root.inv_src_w, root.inv_src_h);
    float2 uv = input.uv;

    float3 a = src.Sample(samp, uv + float2(-2.0f,  2.0f) * ts).rgb;
    float3 b = src.Sample(samp, uv + float2( 0.0f,  2.0f) * ts).rgb;
    float3 c = src.Sample(samp, uv + float2( 2.0f,  2.0f) * ts).rgb;

    float3 d = src.Sample(samp, uv + float2(-2.0f,  0.0f) * ts).rgb;
    float3 e = src.Sample(samp, uv).rgb;
    float3 f = src.Sample(samp, uv + float2( 2.0f,  0.0f) * ts).rgb;

    float3 g = src.Sample(samp, uv + float2(-2.0f, -2.0f) * ts).rgb;
    float3 h = src.Sample(samp, uv + float2( 0.0f, -2.0f) * ts).rgb;
    float3 i = src.Sample(samp, uv + float2( 2.0f, -2.0f) * ts).rgb;

    float3 j = src.Sample(samp, uv + float2(-1.0f,  1.0f) * ts).rgb;
    float3 k = src.Sample(samp, uv + float2( 1.0f,  1.0f) * ts).rgb;
    float3 l = src.Sample(samp, uv + float2(-1.0f, -1.0f) * ts).rgb;
    float3 m = src.Sample(samp, uv + float2( 1.0f, -1.0f) * ts).rgb;

    if (root.param0 > 0.0f)
    {
        float th = root.param0;
        a = apply_soft_threshold(a, th); b = apply_soft_threshold(b, th); c = apply_soft_threshold(c, th);
        d = apply_soft_threshold(d, th); e = apply_soft_threshold(e, th); f = apply_soft_threshold(f, th);
        g = apply_soft_threshold(g, th); h = apply_soft_threshold(h, th); i = apply_soft_threshold(i, th);
        j = apply_soft_threshold(j, th); k = apply_soft_threshold(k, th); l = apply_soft_threshold(l, th);
        m = apply_soft_threshold(m, th);
    }

    float3 out_col = e * 0.125f
                   + (a + c + g + i) * 0.03125f
                   + (b + d + f + h) * 0.0625f
                   + (j + k + l + m) * 0.125f;
    return float4(max(out_col, float3(0.0f, 0.0f, 0.0f)), 1.0f);
}

// 9-tap tent upsample filter (drawn additively onto the next-larger bloom mip).
[shader("fragment")]
float4 upsampleMain(BloomVertexOut input) : SV_Target0
{
    Texture2D<float4> src = gpu_texture<Texture2D<float4>>(root.src_tex_idx);
    SamplerState samp = gpu_sampler(0);

    float2 ts = float2(root.inv_src_w, root.inv_src_h) * root.param0;
    float2 uv = input.uv;

    float3 a = src.Sample(samp, uv + float2(-1.0f,  1.0f) * ts).rgb;
    float3 b = src.Sample(samp, uv + float2( 0.0f,  1.0f) * ts).rgb;
    float3 c = src.Sample(samp, uv + float2( 1.0f,  1.0f) * ts).rgb;

    float3 d = src.Sample(samp, uv + float2(-1.0f,  0.0f) * ts).rgb;
    float3 e = src.Sample(samp, uv).rgb;
    float3 f = src.Sample(samp, uv + float2( 1.0f,  0.0f) * ts).rgb;

    float3 g = src.Sample(samp, uv + float2(-1.0f, -1.0f) * ts).rgb;
    float3 h = src.Sample(samp, uv + float2( 0.0f, -1.0f) * ts).rgb;
    float3 i = src.Sample(samp, uv + float2( 1.0f, -1.0f) * ts).rgb;

    float3 out_col = (e * 4.0f + (b + d + f + h) * 2.0f + (a + c + g + i)) * (1.0f / 16.0f);
    return float4(out_col, 1.0f);
}

float3 aces_tonemap(float3 x)
{
    return saturate((x * (2.51f * x + 0.03f)) / (x * (2.43f * x + 0.59f) + 0.14f));
}

[shader("fragment")]
float4 compositeMain(BloomVertexOut input) : SV_Target0
{
    Texture2D<float4> scene = gpu_texture<Texture2D<float4>>(0);
    Texture2D<float4> bloom = gpu_texture<Texture2D<float4>>(1);
    SamplerState samp = gpu_sampler(0);

    float ultra_mix = root.param0;
    float bloom_strength = root.param1;
    float fade = root.param2;

    float3 scene_col = scene.Sample(samp, input.uv).rgb;
    float3 bloom_col = bloom.Sample(samp, input.uv).rgb;
    float3 hdr = scene_col + bloom_col * bloom_strength * ultra_mix;

    float3 final_col = lerp(saturate(hdr), aces_tonemap(hdr), ultra_mix);
    return float4(final_col * fade, 1.0f);
}
