// Slang shader for the spinning cube.
// Compiled into a NoGraphicsAPI shader package by CMake (via slangc + spirv-val).

#include <NoGraphicsAPI/shader.slang>
#include "cube_shared.h"

// Declare the single root pointer passed into this draw call.
GPU_ROOT(CubeRootArguments, root);

// Data passed from the vertex shader (per corner) to the fragment shader (per pixel).
struct VertexOutput
{
    float4 position : SV_Position; // Final clip-space position on screen
    float3 normal   : NORMAL0;     // Rotated surface normal in world space
    float3 color    : COLOR0;      // Face base color
};

// Runs once per corner (36 times per frame: 6 faces * 2 triangles * 3 corners).
[shader("vertex")]
VertexOutput vertexMain(uint vertex_id : SV_VertexID)
{
    // Fetch the vertex straight from GPU memory using a normal C-style array lookup!
    // No vertex-input layout declaration needed.
    CubeVertex v = root.vertices[vertex_id];

    VertexOutput out;
    out.position = mul(root.mvp, v.position);
    out.normal   = normalize(mul((float3x3)root.model, v.normal.xyz));
    out.color    = v.color.rgb;
    return out;
}

// Runs once per pixel covered by a triangle.
[shader("fragment")]
float4 fragmentMain(VertexOutput input) : SV_Target0
{
    // Simple directional "sun" coming from the upper-right-front.
    float3 light_dir = normalize(float3(0.45f, 0.75f, 0.55f));
    float3 normal = normalize(input.normal);

    // Diffuse lighting: bright when facing the sun, soft ambient floor otherwise.
    float diffuse = max(0.0f, dot(normal, light_dir));
    float ambient = 0.22f;
    float3 lit_color = input.color * (ambient + diffuse * 0.85f);

    // Slight cool rim highlight to make edges pop against the dark background.
    float rim = pow(1.0f - max(0.0f, normal.z), 3.0f) * 0.18f;
    lit_color += float3(0.4f, 0.65f, 1.0f) * rim;

    return float4(lit_color, 1.0f);
}
