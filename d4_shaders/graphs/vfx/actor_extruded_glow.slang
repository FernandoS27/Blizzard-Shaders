// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The extruded glow (V5 round 3, fork L5): `prop_def_gbuff_basic_vertanim_noise_extrudedGlow` and
// `scene_def_gbuff_basic_vertanim_noise_extrudedGlow`'s forward shell, the surface pushed out
// along its normal (graphs/vertex/vfx/surface_forward.slang's VertexExtrudedGlow). A fully rough
// dielectric in Extruded Glow Color lit by roughlight under the dimming lights, glowing in it; its
// alpha a rim away from the eye, softened where it meets the scene, through a blurred emissive mask.
// Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"
__include "graphs/vfx/actor_transparent_folded";

#ifndef D4_VFX_PAIR_glowMask
#define D4_VFX_PAIR_glowMask 0
#endif

namespace diablo4::extrudedglow
{
/// The program's own fresnel: power 1 and slope 2 (actor::fresnel).
static const float kRimPower = 1.0;
static const float kRimSlope = 2.0;
/// The glow over what the rim leaves: its power and scale.
static const float kGlowPower = 4.0;
static const float kGlowScale = 0.05;
/// The soft edge where the shell meets the scene: its distance, and the power it is raised to.
static const float kSoftDistance = 5.0;
static const float kSoftPower = 1.0;
/// The emissive mask is read this many mips blurrier than the view's bias.
static const float kMaskBlur = 8.0;
} // namespace diablo4::extrudedglow

/// The shell's uv0 (TEXCOORD7, the normal maps') and its mask's pair.
public struct VfxExtrudedGlowUvs
{
    float2 maps, glowMask;
    [ForceInline] __init(Interpolants i)
    {
        maps = i.texcoord7().xy;
        glowMask = vfxPair(i, D4_VFX_PAIR_glowMask);
    }
};

/// The shell: dithered out by the vertex fade; the normal map with a detail normal over it; its
/// alpha the glow left past the rim (on the mesh's normal) by Extruded Glow Opacity.
public struct VfxLitFrontExtrudedGlow : IVfxLitFront
{
    public static VfxLitSurface surface(Interpolants i)
    {
        VfxExtrudedGlowUvs uv = VfxExtrudedGlowUvs(i);
        float3 P = i.viewPosition();
        // The game normalizes the unit view direction once more.
        float facing = dot(normalize(normalize(-P)), normalize(i.viewNormal()));
        float rim = actor::fresnel(facing, mat(FresnelDoubleSided), extrudedglow::kRimPower, extrudedglow::kRimSlope);
        float soft = powExp2(forward::softFade(forward::depthGap(P.z, i.position().xy), extrudedglow::kSoftDistance),
                             extrudedglow::kSoftPower);
        float mask = emissiveMaskMap.SampleBias(d4Sampler0, uv.glowMask, scene::mipBias() + extrudedglow::kMaskBlur).x;
        float glow = ((powExp2(1.0 - rim, extrudedglow::kGlowPower) * extrudedglow::kGlowScale) * soft) * mask;
        if (!fadeKept(i))
            discard;
        VfxLitSurface s;
        s.albedo = saturate(mat(ExtrudedGlowColor).xyz);
        s.normal = tangentToView(env::detailNormal(unpackNormal(sampleMap(normal, uv.maps).xy),
                                                   unpackNormal(sampleMap(detailNormalMap1, uv.maps).xy)), i);
        s.roughness = 1.0;
        s.metal = 0.0;
        s.ao = 1.0;
        s.emission = s.albedo * mat(ExtrudedGlowEmissiveIntensity);
        s.alpha = glow * mat(ExtrudedGlowOpacity);
        return s;
    }
};

/// VfxLitDimmedRough with its emission (roughlight::shadeDimmed glowing).
public struct VfxLitDimmedRoughGlowing : IVfxLitLight
{
    public static float3 shade(VfxLitSurface s, float3 P, float3 N)
    {
        pixellight::Pixel px = pixellight::pixel(P, N, normalize(-P), s.albedo, s.metal, s.roughness);
        return roughlight::shadeDimmed(px, s.albedo, true, s.emission, passSampler3, vfxLitFalloffEpsilon());
    }
};
