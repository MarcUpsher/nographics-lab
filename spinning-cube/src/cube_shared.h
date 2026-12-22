#pragma once

// This header is included by BOTH C++ (CPU) and Slang (GPU shader).
// Defining the data structures once here guarantees both sides agree on the
// exact byte layout in memory — a bit like a shared RECORD type in Pascal.

#include <NoGraphicsAPIUtility/shader_types.h>

// One corner of our cube.
struct CubeVertex
{
    float4 position; // 3D position (x, y, z, 1.0)
    float4 normal;   // Surface direction for lighting (nx, ny, nz, 0.0)
    float4 color;    // Base face color (r, g, b, 1.0)
};

// Every draw call hands the GPU a single 64-bit pointer to one of these.
// Instead of binding "vertex buffers" or "uniform buffers" to numbered slots,
// we just put pointers and math right inside a plain struct.
struct CubeRootArguments
{
    CubeVertex* vertices;  // 64-bit GPU pointer to our array of CubeVertex
    uint32 padding[2];     // Keeps the next matrix 16-byte aligned for the GPU
    float4x4 mvp;          // Model-View-Projection matrix (3D -> screen)
    float4x4 model;        // Model matrix (rotates surface normals for lighting)
};

#if !defined(__SLANG__)
// Sanity check at compile time: make sure C++ laid this out with no surprises.
static_assert(sizeof(CubeRootArguments) == 144);
#endif
