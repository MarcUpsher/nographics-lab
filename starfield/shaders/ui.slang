// Pass 3: Zero-dependency interactive slider panel rendered via 64-bit GPU pointers.
// Draws crisp anti-aliased rounded rectangles and a tiny built-in 5x7 bitmap font.

#include <NoGraphicsAPI/shader.slang>
#include "ui_shared.h"

GPU_ROOT(UiRoot, root);

struct UiVertexOut
{
    float4 position : SV_Position;
    float2 uv       : TEXCOORD0;
    float2 size     : TEXCOORD1;
    float4 color    : COLOR0;
    uint2  meta     : TEXCOORD2;
};

[shader("vertex")]
UiVertexOut vertexMain(uint vertex_id : SV_VertexID)
{
    uint idx    = vertex_id / 6;
    uint corner = vertex_id % 6;

    UiVertexOut out;
    out.position = float4(2.0f, 2.0f, 0.0f, 1.0f);
    out.uv       = float2(0.0f, 0.0f);
    out.size     = float2(1.0f, 1.0f);
    out.color    = float4(0.0f, 0.0f, 0.0f, 0.0f);
    out.meta     = uint2(0u, 0u);

    if (idx >= root.quad_count)
        return out;

    UiQuad q = root.quads[idx];

    static const float2 kCorners[6] = {
        float2(0.0f, 0.0f),
        float2(1.0f, 0.0f),
        float2(1.0f, 1.0f),
        float2(0.0f, 0.0f),
        float2(1.0f, 1.0f),
        float2(0.0f, 1.0f),
    };
    float2 uv = kCorners[corner];
    float2 px = q.rect.xy + uv * q.rect.zw;

    // Pixel coordinates (top-left origin) -> Vulkan NDC (Y down).
    float2 ndc = float2(
        (px.x / root.view_w) * 2.0f - 1.0f,
        (px.y / root.view_h) * 2.0f - 1.0f
    );

    out.position = float4(ndc, 0.0f, 1.0f);
    out.uv       = uv;
    out.size     = q.rect.zw;
    out.color    = q.color;
    out.meta     = q.meta.xy;
    return out;
}

// Compact 5x7 uppercase bitmap font (each row is 5 bits, MSB on the left).
uint glyph_row(uint ch, uint row)
{
    if (ch >= 97u && ch <= 122u) ch -= 32u; // lowercase -> uppercase

    uint r0=0, r1=0, r2=0, r3=0, r4=0, r5=0, r6=0;
    switch (ch)
    {
    case 65u: r0=14; r1=17; r2=17; r3=31; r4=17; r5=17; r6=17; break; // A
    case 66u: r0=30; r1=17; r2=17; r3=30; r4=17; r5=17; r6=30; break; // B
    case 67u: r0=14; r1=17; r2=16; r3=16; r4=16; r5=17; r6=14; break; // C
    case 68u: r0=28; r1=18; r2=17; r3=17; r4=17; r5=18; r6=28; break; // D
    case 69u: r0=31; r1=16; r2=16; r3=30; r4=16; r5=16; r6=31; break; // E
    case 70u: r0=31; r1=16; r2=16; r3=30; r4=16; r5=16; r6=16; break; // F
    case 71u: r0=14; r1=17; r2=16; r3=23; r4=17; r5=17; r6=15; break; // G
    case 72u: r0=17; r1=17; r2=17; r3=31; r4=17; r5=17; r6=17; break; // H
    case 73u: r0=14; r1=4;  r2=4;  r3=4;  r4=4;  r5=4;  r6=14; break; // I
    case 74u: r0=7;  r1=2;  r2=2;  r3=2;  r4=18; r5=18; r6=12; break; // J
    case 75u: r0=17; r1=18; r2=20; r3=24; r4=20; r5=18; r6=17; break; // K
    case 76u: r0=16; r1=16; r2=16; r3=16; r4=16; r5=16; r6=31; break; // L
    case 77u: r0=17; r1=27; r2=21; r3=21; r4=17; r5=17; r6=17; break; // M
    case 78u: r0=17; r1=25; r2=21; r3=19; r4=17; r5=17; r6=17; break; // N
    case 79u: r0=14; r1=17; r2=17; r3=17; r4=17; r5=17; r6=14; break; // O
    case 80u: r0=30; r1=17; r2=17; r3=30; r4=16; r5=16; r6=16; break; // P
    case 81u: r0=14; r1=17; r2=17; r3=17; r4=21; r5=18; r6=13; break; // Q
    case 82u: r0=30; r1=17; r2=17; r3=30; r4=20; r5=18; r6=17; break; // R
    case 83u: r0=15; r1=16; r2=16; r3=14; r4=1;  r5=1;  r6=30; break; // S
    case 84u: r0=31; r1=4;  r2=4;  r3=4;  r4=4;  r5=4;  r6=4;  break; // T
    case 85u: r0=17; r1=17; r2=17; r3=17; r4=17; r5=17; r6=14; break; // U
    case 86u: r0=17; r1=17; r2=17; r3=17; r4=17; r5=10; r6=4;  break; // V
    case 87u: r0=17; r1=17; r2=17; r3=21; r4=21; r5=27; r6=17; break; // W
    case 88u: r0=17; r1=17; r2=10; r3=4;  r4=10; r5=17; r6=17; break; // X
    case 89u: r0=17; r1=17; r2=10; r3=4;  r4=4;  r5=4;  r6=4;  break; // Y
    case 90u: r0=31; r1=1;  r2=2;  r3=4;  r4=8;  r5=16; r6=31; break; // Z
    case 48u: r0=14; r1=17; r2=19; r3=21; r4=25; r5=17; r6=14; break; // 0
    case 49u: r0=4;  r1=12; r2=4;  r3=4;  r4=4;  r5=4;  r6=14; break; // 1
    case 50u: r0=14; r1=17; r2=1;  r3=2;  r4=4;  r5=8;  r6=31; break; // 2
    case 51u: r0=30; r1=1;  r2=1;  r3=14; r4=1;  r5=1;  r6=30; break; // 3
    case 52u: r0=2;  r1=6;  r2=10; r3=18; r4=31; r5=2;  r6=2;  break; // 4
    case 53u: r0=31; r1=16; r2=30; r3=1;  r4=1;  r5=17; r6=14; break; // 5
    case 54u: r0=6;  r1=8;  r2=16; r3=30; r4=17; r5=17; r6=14; break; // 6
    case 55u: r0=31; r1=1;  r2=2;  r3=4;  r4=8;  r5=8;  r6=8;  break; // 7
    case 56u: r0=14; r1=17; r2=17; r3=14; r4=17; r5=17; r6=14; break; // 8
    case 57u: r0=14; r1=17; r2=17; r3=15; r4=1;  r5=2;  r6=12; break; // 9
    case 46u: r0=0;  r1=0;  r2=0;  r3=0;  r4=0;  r5=12; r6=12; break; // .
    case 45u: r0=0;  r1=0;  r2=0;  r3=31; r4=0;  r5=0;  r6=0;  break; // -
    case 58u: r0=0;  r1=12; r2=12; r3=0;  r4=12; r5=12; r6=0;  break; // :
    case 47u: r0=1;  r1=2;  r2=2;  r3=4;  r4=8;  r5=8;  r6=16; break; // /
    case 40u: r0=2;  r1=4;  r2=8;  r3=8;  r4=8;  r5=4;  r6=2;  break; // (
    case 41u: r0=8;  r1=4;  r2=2;  r3=2;  r4=2;  r5=4;  r6=8;  break; // )
    case 91u: r0=14; r1=8;  r2=8;  r3=8;  r4=8;  r5=8;  r6=14; break; // [
    case 93u: r0=14; r1=2;  r2=2;  r3=2;  r4=2;  r5=2;  r6=14; break; // ]
    default: return 0u;
    }

    if (row == 0u) return r0;
    if (row == 1u) return r1;
    if (row == 2u) return r2;
    if (row == 3u) return r3;
    if (row == 4u) return r4;
    if (row == 5u) return r5;
    return r6;
}

[shader("fragment")]
float4 fragmentMain(UiVertexOut input) : SV_Target0
{
    uint kind = input.meta.x;

    // Kind 0: Anti-aliased rounded rectangle.
    if (kind == 0u)
    {
        float2 half_s = input.size * 0.5f;
        float2 p = input.uv * input.size - half_s;
        float rad = min(5.0f, min(half_s.x, half_s.y) * 0.45f);
        float2 d = abs(p) - (half_s - rad);
        float dist = length(max(d, 0.0f)) + min(max(d.x, d.y), 0.0f) - rad;
        float alpha = saturate(0.5f - dist);
        return float4(input.color.rgb, input.color.a * alpha);
    }

    // Kind 1: Crisp 5x7 bitmap glyph.
    int col = int(floor(input.uv.x * 5.0f));
    int row = int(floor(input.uv.y * 7.0f));
    if (col < 0 || col >= 5 || row < 0 || row >= 7)
        return float4(0.0f, 0.0f, 0.0f, 0.0f);

    uint bits = glyph_row(input.meta.y, uint(row));
    uint on = (bits >> uint(4 - col)) & 1u;
    return float4(input.color.rgb, input.color.a * float(on));
}
