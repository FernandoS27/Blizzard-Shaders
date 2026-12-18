// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The lit transparent surfaces (graphs/vfx/actor_transparent.slang) that are constant
// dielectrics (V5 round 3, fork L1): no metal map, most of them fully rough, whose programs have
// those constants folded into their lights. Their light policies light them as the game's
// compiler left them: a fully rough one with an albedo by roughlight (nodes/vfx/
// pixel_lighting_rough.slang, under the dimming lights pixel_lighting_rough_dimmed.slang), a
// black one by its specular alone (nodes/vfx/pixel_lighting_black.slang), one of any roughness
// under the dimming lights by dielectriclight (nodes/vfx/pixel_lighting_dielectric_dimmed.slang).

#include "prelude.slangh"
__include "graphs/vfx/actor_transparent";

/// The lights' falloffs are kept finite by the soft epsilon where the actor's falloff is soft.
float vfxLitFalloffEpsilon()
{
    return actor::effectSoftFalloff() > 0.0 ? vertexlight::kSoftFalloffEpsilon : vertexlight::kFalloffEpsilon;
}

/// VfxLitOpen on a fully rough 4% dielectric: pixellight's own light, folded (roughlight::shade).
public struct VfxLitOpenRough : IVfxLitLight
{
    public static float3 shade(VfxLitSurface s, float3 P, float3 N)
    {
        pixellight::Pixel px = pixellight::pixel(P, N, normalize(-P), s.albedo, s.metal, s.roughness);
        return roughlight::shade(px, s.albedo, s.emission, passSampler3, vfxLitFalloffEpsilon());
    }
};

/// VfxLitOpen on a black, fully rough 4% dielectric: its specular alone (blacklight::shade).
public struct VfxLitOpenBlack : IVfxLitLight
{
    public static float3 shade(VfxLitSurface s, float3 P, float3 N)
    {
        pixellight::Pixel px = pixellight::pixel(P, N, normalize(-P), s.albedo, s.metal, s.roughness);
        return blacklight::shade(px, passSampler3, vfxLitFalloffEpsilon());
    }
};

/// VfxLitDimmed on a fully rough 4% dielectric without emission (roughlight::shadeDimmed).
public struct VfxLitDimmedRough : IVfxLitLight
{
    public static float3 shade(VfxLitSurface s, float3 P, float3 N)
    {
        pixellight::Pixel px = pixellight::pixel(P, N, normalize(-P), s.albedo, s.metal, s.roughness);
        return roughlight::shadeDimmed(px, s.albedo, false, s.emission, passSampler3, vfxLitFalloffEpsilon());
    }
};

/// VfxLitDimmed on a 4% dielectric of any roughness (dielectriclight::shadeDimmed).
public struct VfxLitDimmedDielectric : IVfxLitLight
{
    public static float3 shade(VfxLitSurface s, float3 P, float3 N)
    {
        pixellight::Pixel px = pixellight::pixel(P, N, normalize(-P), s.albedo, s.metal, s.roughness);
        return dielectriclight::shadeDimmed(px, s.albedo, s.emission, passSampler3, vfxLitFalloffEpsilon());
    }
};
