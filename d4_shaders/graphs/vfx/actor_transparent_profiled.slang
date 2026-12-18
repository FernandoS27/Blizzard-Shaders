// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The cinematics' transparent actor (V5 round 5, fork T2): `IGC_actor_transparent`, a surface of
// constant colour, metal and roughness whose normal and detail normal maps a distortion map pushes
// (as the skinned uber's, graphs/vfx/actor_blend_lit.slang), blended and tilted by Normal
// Intensity; its alpha dithered in over its soft edge against the scene. It is lit under the
// dimming lights with the profiled lights' specular (nodes/vfx/actor_lighting_profiled.slang),
// without emission, then fogged with the volumes. Its maps read through the probes' sampler.

#include "prelude.slangh"
__include "graphs/vfx/actor_transparent";

/// `IGC_actor_transparent`'s surface.
public struct VfxLitFrontIgcActor : IVfxLitFront
{
    public static VfxLitSurface surface(Interpolants i)
    {
        float2 mapped = toSigned(sampleMapWith(vfx::distortionMap1, passSampler3, VfxLitSurfaceUvs.distortion(i)).xy);
        float2 offset = VfxActorSkinned.distortion(VfxActorSkinned.values(i), mapped);
        float2 detailUv = VfxDistortionMapped.move(VfxLitSurfaceUvs.detail(i), offset, mat(UVDistortionNormal2Strength));
        float2 normalUv = VfxDistortionMapped.move(VfxLitSurfaceUvs.normal(i), offset, mat(UVDistortionNormal1Strength));
        float3 detail = unpackNormal(sampleMapWith(vfx::detailNormalMap, passSampler3, detailUv).xy);
        float3 n = unpackNormal(sampleMapWith(vfx::normalMap, passSampler3, normalUv).xy);
        float3 blended = float3(n.xy * detail.z + n.z * detail.xy, n.z * detail.z);
        // env::detailNormal's, its normalising folded into Normal Intensity's tilt.
        float unit = rsqrt(dot(blended, blended));
        float k = mat(NormalIntensity);
        float3 tilted = float3((k * blended.x) * unit, (k * blended.y) * unit, (unit * blended.z - 1.0) * k + 1.0);

        float soft = forward::softFade(forward::depthGap(i.viewPosition().z, i.position().xy), mat(AlphaSoftDistance));
        VfxLitSurface s;
        s.albedo = saturate(mat(Color).rgb);
        s.normal = tangentToView(tilted, i);
        s.roughness = saturate(mat(Roughness));
        s.metal = saturate(mat(Metalness));
        s.ao = 1.0;
        s.emission = 0.0;
        s.alpha = mat(AlphaMultiplier) * (soft < ditherNoise(i.position().xy) ? 0.0 : 1.0);
        return s;
    }
};

/// The light under what the dimming lights leave, with the profiled lights' specular; the
/// ambient after it and no emission.
public struct VfxLitDimmedProfiled : IVfxLitLight
{
    public static float3 shade(VfxLitSurface s, float3 P, float3 N)
    {
        pixellight::Pixel px = pixellight::pixel(P, N, normalize(-P), s.albedo, s.metal, s.roughness);
        return profiledlight::reflected(px, vertexlight::dimming(P), passSampler3) + pixellight::ambient(px);
    }
};
