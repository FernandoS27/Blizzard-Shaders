// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The simple light without the shadow maps (V5 round 3, fork C): the `_med` weapon trails light
// per pixel by the simple light's lists (nodes/vfx/simple_lighting.slang), each shadowed light
// whole, with no projected textures.

#include "prelude.slangh"

namespace diablo4::simplelight
{
/// What the shadows leave where a program reads no map: every light whole.
pixellight::Shadows unshadowed()
{
    pixellight::Shadows s;
    s.sun = 1.0;
    s.directional[0] = 1.0;
    s.directional[1] = 1.0;
    s.point[0] = 1.0;
    s.point[1] = 1.0;
    s.point[2] = 1.0;
    s.point[3] = 1.0;
    s.spot[0] = 1.0;
    s.spot[1] = 1.0;
    s.spot[2] = 1.0;
    s.spot[3] = 1.0;
    s.cookie[0] = 1.0;
    s.cookie[1] = 1.0;
    s.cookie[2] = 1.0;
    s.cookie[3] = 1.0;
    return s;
}

/// simplelight::shade with no shadow maps: the pixel at view point @p P, unit normal @p N, of
/// @p albedo and @p metal, its @p emission and the lights' diffuse on the albedo over the SH
/// ambient; before the fog.
public float3 shadeUnshadowed(float3 P, float3 N, float3 albedo, float metal, float emission)
{
    pixellight::Pixel px = pixellight::pixel(P, N, normalize(-P), albedo, metal, 1.0);
    float3 front = diffuse(P, N, unshadowed());
    return (scene::emissionScale() * emission + scene::diffuseScale() * front) * albedo + pixellight::ambient(px);
}
} // namespace diablo4::simplelight
