// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Akarat's golden ghost (V5 round 3, fork L5): `akarat_goldenGhost`, a black, fully rough
// dielectric lit by its specular alone under what the dimming lights leave
// (nodes/vfx/pixel_lighting_black_dimmed.slang), then fogged with the volumes. Its alpha is the
// albedo map's, by a fresnel, the occlusion map, a noise wrapped around the bounds and pushed
// by the normal map, whitened by a gradient across the object, and a dissolve that can wrap the
// bounds too. The UV pairs are packed from TEXCOORD8 (D4_VFX_PAIR_<role>); the object position
// is TEXCOORD7's. Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/actor_blend_lit";

#ifndef D4_VFX_PAIR_dissolveAlt
#define D4_VFX_PAIR_dissolveAlt 0
#endif
#ifndef D4_MATTEX_GOLDEN_DISSOLVE
#define D4_MATTEX_GOLDEN_DISSOLVE 0
#endif

namespace diablo4::goldenghost
{
/// How much of the lerp to white the noise's whitening takes.
static const float kWhiteReach = 0.8;

/// Where the dissolve map is read (AlphaDissolveUVSource): its own pair, the first, or the
/// UV wrapped around the bounds (through its map transform).
enum DissolveUv
{
    Own = 0,
    First = 1,
    BoundsCylinder = 2,
}

/// Object position @p obj turned to the cylinder's axis (CylindricalUVProjectionDirection) and
/// mirrored through the origin by InvertCylindricalUVs, 0..1 per axis of the bounds turned alike.
float3 cylinderFrame(float3 obj)
{
    float dir = mat(CylindricalUVProjectionDirection);
    float3 lo = actor::boundsMin().xyz, hi = actor::boundsMax().xyz, q = obj;
    if (dir == CylinderAxis.Y)
    {
        q = obj.zxy;
        lo = lo.zxy;
        hi = hi.zxy;
    }
    else if (dir == CylinderAxis.X)
    {
        q = obj.yzx;
        lo = lo.yzx;
        hi = hi.yzx;
    }
    q = matOn(InvertCylindricalUVs) ? -q : q;
    return (q - lo) / (hi - lo);
}

/// @p map at @p uv, its mip from the derivatives of @p grad unscaled.
float sampleAlong(Texture2D<float4> map, float2 uv, float2 grad)
{
    return map.SampleGrad(d4Sampler0, uv, ddxCoarse(grad), ddyCoarse(grad)).x;
}
} // namespace diablo4::goldenghost

/// The golden ghost's pairs and object position.
public struct GoldenGhostUvs
{
    float3 objectPos;
    float2 dissolve, dissolveAlt, ao, color, normal;
    [ForceInline] __init(Interpolants i)
    {
        objectPos = i.texcoord7().xyz;
        dissolve = vfxPair(i, D4_VFX_PAIR_dissolve);
        dissolveAlt = vfxPair(i, D4_VFX_PAIR_dissolveAlt);
        ao = vfxPair(i, D4_VFX_PAIR_ao);
        color = vfxPair(i, D4_VFX_PAIR_color);
        normal = vfxPair(i, D4_VFX_PAIR_normal);
    }
};

/// The ghost: the noise wrapped around the bounds (angle, depth down), scrolled and pushed by
/// the view normal's x and y; the dissolve's map on its UV, leaning toward the depth along the
/// bounds; their product with the fresnel and the occlusion is the albedo map's alpha's weight.
public struct VfxGoldenGhost : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        GoldenGhostUvs uv = GoldenGhostUvs(i);
        float3 P = i.viewPosition();
        float3 frame = goldenghost::cylinderFrame(uv.objectPos);
        float turns = angleTurns(toSigned(frame.y), toSigned(frame.x));
        float down = 1.0 - frame.z;
        float2 wrapGrad = float2(seamlessTurns(turns), down);

        float3 across = (uv.objectPos - actor::boundsMin().xyz) / (actor::boundsMax().xyz - actor::boundsMin().xyz);
        float gradient = dot(across, float3(mat(ObjectSpaceGradientX), mat(ObjectSpaceGradientY), mat(ObjectSpaceGradientZ)));
        float white = saturate(mat(Noise1AlphaLerpToWhite) +
                               powExp2(gradient * 0.5 + 0.5, mat(ObjectSpaceGradientPower)) * mat(ObjectSpaceGradientScalar)) *
                      goldenghost::kWhiteReach;

        float3 viewNormal = tangentToView(unpackNormal(sampleMap(normal, uv.normal).xy), i);
        float softness = vfxBlendSoftness(forward::depthGap(P.z, i.position().xy));

        float source = mat(AlphaDissolveUVSource);
        float2 dissolveUv = source == goldenghost::DissolveUv.First ? uv.dissolveAlt
                          : source == goldenghost::DissolveUv.BoundsCylinder ?
                                matTexTransform(D4_MATTEX_GOLDEN_DISSOLVE, float2(turns, down))
                          : uv.dissolve;
        float2 dissolveGrad = source == goldenghost::DissolveUv.First ? uv.dissolveAlt
                            : source == goldenghost::DissolveUv.BoundsCylinder ? wrapGrad
                            : uv.dissolve;
        float map = goldenghost::sampleAlong(vfx::dissolveMap, dissolveUv, dissolveGrad);
        float bias = matOn(InvertXAxisBias) ? frame.z : down;
        float dissolve = vfx::uberDissolve((mat(AlphaDissolve) * i.color0().x) * softness,
                                           (bias - map) * mat(AlphaDissolveXAxisBiasAmount) + map);

        float time = scene::time();
        float2 noiseUv = float2((turns + time * mat(NoiseUScrollSpeed)) + mat(UVDistortionGlobalStrength) * toSigned(viewNormal.x),
                                (down + time * mat(NoiseVScrollSpeed)) + mat(UVDistortionGlobalStrength) * toSigned(viewNormal.y));
        float noise = goldenghost::sampleAlong(vfx::noiseMap1, noiseUv, wrapGrad);

        float3 N = normalize(i.viewNormal());
        float3 V = normalize(-P);
        float fresnel = powExp2(1.0 - abs(dot(normalize(V), N)), mat(FresnelPower));
        float occlusion = (sampleMap(ao, uv.ao).x - 1.0) * mat(EnvAOInfluence) + 1.0;
        float weight = saturate(((((occlusion * ((1.0 - noise) * white + noise)) * fresnel) * dissolve) *
                                 mat(AlphaBrightnessGlobal)));
        float alpha = sampleMap(albedo, uv.color).w * weight;

        pixellight::Pixel px = pixellight::pixel(P, VfxLitFacingTwoSided.turn(N, i), V, 0.0, 0.0, 1.0);
        float epsilon = actor::effectSoftFalloff() > 0.0 ? vertexlight::kSoftFalloffEpsilon : vertexlight::kFalloffEpsilon;
        float3 lit = blacklight::shadeDimmed(px, passSampler3, epsilon);
        // The fog volumes' far depth shares the exposure's sampler.
        return float4(forward::foggedVolumes(lit, P, i.fog().x, VfxForwardLayout.fogDensity(i), i.position().xy, passSampler1,
                                             exposureSampler),
                      alpha);
    }
};
