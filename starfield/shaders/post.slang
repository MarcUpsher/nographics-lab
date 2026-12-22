// Post-process pass: vignetted radial motion blur.
// Reads the offscreen HDR scene texture via NoGraphicsAPI's bindless descriptor heap
// and streaks the outer ring radially while keeping the dead center razor-sharp.

#include <NoGraphicsAPI/shader.slang>
#include "post_shared.h"

GPU_ROOT(PostRoot, root);

struct PostVertexOut
{
    float4 position : SV_Position;
    float2 uv       : TEXCOORD0;
};

// Covers the entire screen with one oversized triangle.
// Vulkan NDC Y points down, so (-1,-1) maps directly to texture UV (0,0).
[shader("vertex")]
PostVertexOut vertexMain(uint vertex_id : SV_VertexID)
{
    float2 pos = float2(
        (vertex_id == 1) ? 3.0f : -1.0f,
        (vertex_id == 2) ? 3.0f : -1.0f
    );
    PostVertexOut out;
    out.position = float4(pos, 0.0f, 1.0f);
    out.uv = pos * 0.5f + 0.5f;
    return out;
}

[shader("fragment")]
float4 fragmentMain(PostVertexOut input) : SV_Target0
{
    Texture2D<float4> scene = gpu_texture<Texture2D<float4>>(0);
    SamplerState linear_samp = gpu_sampler(0);

    // Zero-cost crisp passthrough in realspace or when RADIAL BLUR is 0.
    if (root.blur_strength <= 0.001f)
        return float4(scene.Sample(linear_samp, input.uv).rgb * root.fade, 1.0f);

    float2 dir = input.uv - float2(0.5f, 0.5f);
    float rad = length(float2(dir.x * root.aspect, dir.y));

    // Vignetted falloff: dead center stays razor-sharp, outer ring streaks heavily!
    float edge_weight = smoothstep(0.06f, 0.65f, rad);
    float blur_scale = root.blur_strength * 0.62f * edge_weight;

    if (blur_scale <= 0.0005f)
        return float4(scene.Sample(linear_samp, input.uv).rgb * root.fade, 1.0f);

    // 20-tap radial blur with subtle prismatic chromatic dispersion on the outer ring.
    static const int kTaps = 20;
    float3 accum = float3(0.0f, 0.0f, 0.0f);
    float w_sum = 0.0f;
    for (int i = 0; i < kTaps; ++i)
    {
        float f = float(i) / float(kTaps - 1);
        float w = 1.0f - f * 0.35f;
        float step_s = f * blur_scale;
        float2 uv_r = clamp(input.uv - dir * (step_s * 0.92f), float2(0.0f, 0.0f), float2(1.0f, 1.0f));
        float2 uv_g = clamp(input.uv - dir * (step_s * 1.00f), float2(0.0f, 0.0f), float2(1.0f, 1.0f));
        float2 uv_b = clamp(input.uv - dir * (step_s * 1.10f), float2(0.0f, 0.0f), float2(1.0f, 1.0f));
        float3 s = float3(
            scene.Sample(linear_samp, uv_r).r,
            scene.Sample(linear_samp, uv_g).g,
            scene.Sample(linear_samp, uv_b).b
        );
        accum += s * w;
        w_sum += w;
    }

    return float4((accum / w_sum) * root.fade, 1.0f);
}
