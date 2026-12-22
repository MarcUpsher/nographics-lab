#pragma once

// Shared C++20 / Slang root arguments for the vignetted radial motion blur pass.

#include <NoGraphicsAPIUtility/shader_types.h>

struct PostRoot
{
    float blur_strength; // 0 = sharp passthrough, 1 = heavy outer-ring radial streaking
    float aspect;        // viewport width / height
    float fade;          // 0 = pure black, 1 = full scene brightness (launch fade-in)
    float pad1;
};

#if !defined(__SLANG__)
static_assert(sizeof(PostRoot) == 16);
#endif
