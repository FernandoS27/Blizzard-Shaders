// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mesh ropes (V5 round 3, fork C): `rope_additive` and `rope_blend_lightning`, ropes drawn
// as meshes whose vertex program passes the rope's values on (VfxRopeLayout, TEXCOORD7) and
// packs its UV sets two to a TEXCOORD from 8 (D4_VFX_PAIR_<role>). Unlit and unfogged. Root:
// roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/actor";
__include "graphs/vfx/particle_pbr";

namespace diablo4::vfx
{
/// The rope's glow (the values' x), from 1 to kMaxParticleIntensity.
float meshRopeGlow(Interpolants i) { return min(max(VfxRopeLayout.values(i).x, 1.0), kMaxParticleIntensity); }
} // namespace diablo4::vfx

/// `rope_additive`: its colour map by the vertex's colour and glow, over the exposure where
/// compensated; the map's alpha by the vertex's.
public struct VfxMeshRopeAdditive : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float4 map = vfx::ropeColorMap.SampleBias(particleAlbedoSampler, vfxPair(i, D4_VFX_PAIR_color), scene::mipBias() - 2.0);
        float3 color = (map.xyz * i.color0().xyz) * vfx::meshRopeGlow(i);
        color = matOn(ExposureCompensationEnabled) ? color / viewExposure() : color;
        return float4(color, map.w * i.color0().w);
    }
};

/// `rope_blend_lightning`: two distortion maps, their sum kept within half a UV, move the noise
/// and the shape by the vertex's strength; their product is raised to a power that eases from
/// Alpha Dissolve Power Max to 1 over the rope's life, and read along the colour gradient at the
/// vertex's V.
public struct VfxMeshRopeLightning : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float2 map2 = toSigned(sampleMapWith(vfx::distortionMap2, vfxNoiseSampler, vfxPair(i, D4_VFX_PAIR_distortion2)).xy);
        float2 map1 = toSigned(sampleMapWith(vfx::distortionMap1, vfxNoiseSampler, vfxPair(i, D4_VFX_PAIR_distortion)).xy);
        float2 sum = float2(mat(UVDistortion1UStrength) * map1.x + mat(UVDistortion2UStrength) * map2.x,
                            mat(UVDistortion1VStrength) * map1.y + mat(UVDistortion2VStrength) * map2.y);
        float3 values = VfxRopeLayout.values(i);
        float2 offset = min(max(sum, -0.5), 0.5) * values.y;
        float bias = scene::mipBias() - 2.0;
        float noise = vfx::shapeMap.SampleBias(vfxShapeSampler, offset + vfxPair(i, D4_VFX_PAIR_noise1), bias).x;
        float shape = vfx::albedoShapeMap.SampleBias(vfxShapeSampler, offset + vfxPair(i, D4_VFX_PAIR_shape), bias).x;

        float masked = saturate((mat(AlphaNoiseMultiplier) * saturate(noise)) * saturate(shape));
        float power = (1.0 - mat(AlphaDissolvePowerMax)) * VfxMeshRopeLayout.lifeAlpha(i) + mat(AlphaDissolvePowerMax);
        float alpha = saturate(powExp2(masked, power));
        float3 gradient = vfx::gradientMap.SampleBias(gradientSampler, float2(masked, values.z), scene::mipBias() - 2.0).xyz;
        return float4((vfx::meshRopeGlow(i) * gradient) / viewExposure(), saturate(alpha * mat(AlphaBrightness)) * i.color0().w);
    }
};

/// What the mesh ropes read beside VfxRopeLayout's values.
public struct VfxMeshRopeLayout
{
    /// The rope's alpha over its life [inferred] (COLOR1.w), which eases the alpha's power.
    [ForceInline] public static float lifeAlpha(Interpolants i) { return i.color1().w; }
};
