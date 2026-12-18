// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `vfx_actor_unique_ancient_gsoft` (V5 round 4, layer 22): a ghost laid over the G-buffer. A noise
// turning about the actor's bounds lights the ghost's colour where the normal map faces the eye;
// the gradient (`89`) colours it, the hit flash and the uber's recolour finish it. A dissolve swipes
// it in; the soft edge, the albedo's alpha and the fresnel fade it.

#include "prelude.slangh"
__include "graphs/actor/monster/ghost";

namespace diablo4::vfx
{
/// The normal map's fresnel, to the first power, scaled before its saturate.
static const float kAncientFresnelScale = 1.5;
/// How fast the noise turns about the actor and rises, per second, and how often it wraps
/// around.
static const float kAncientSpin = 0.025;
static const float kAncientRise = 0.2;
static const float kAncientWraps = 2.0;
/// The soft edge reaches 1 three units in front of the scene behind.
static const float kAncientSoftScale = 1.0 / 3.0;
/// What the albedo's alpha is scaled by under the soft edge's square.
static const float kAncientAlphaGain = 5.0;
} // namespace diablo4::vfx

/// The ancient's sets: the colour's and the gradient's (TEXCOORD11), the normal's and the
/// dissolve's (12), the emissive mask's (uv0 at 8 or uv1 at 9, by zSwitch UVsets Emissive); the
/// vertex half's fresnel (13.x).
struct VfxAncientUvs
{
    float2 color, gradient, normal, dissolve, emissive;
    float fresnel;

    __init(Interpolants i)
    {
        split(i.texcoord11(), color, gradient);
        split(i.texcoord12(), normal, dissolve);
        emissive = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? i.texcoord9().xy : i.texcoord8().xy;
        fresnel = i.texcoord13().x;
    }
};

/// The ghost: Ghost Color by the noise, the albedo and the fresnel's rest, along the gradient,
/// plus Color 3 by the vertex fresnel (TEXCOORD13.x); hit-flashed, recoloured as the skinned
/// uber's, tinted for a hostile player, wet under Helltide. It glows by the emissive mask and the
/// flash; its normal is the vertex's.
public struct VfxActorAncientSoft : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        VfxAncientUvs uv = VfxAncientUvs(i);
        float3 mapped = unpackNormal(sampleMap(normal, uv.normal).xy);
        float faded = saturate(1.0 - saturate(ghost::facing(i, mapped, 1.0) * vfx::kAncientFresnelScale));
        float flashFresnel = actor::hitFlashFresnel(tangentToView(mapped, i), i.viewNormal(), normalize(-i.viewPosition()));
        actor::HitFlash hit = actor::HitFlash(flashFresnel, i.viewPosition());

        float2 polar = ghost::polarUv(i);
        float now = scene::time();
        float2 noiseUv = float2(mad(now, vfx::kAncientSpin, mad(polar.x, vfx::kAncientWraps, actor::animSeed())),
                                mad(now, vfx::kAncientRise, polar.y));
        float noise = sampleMapWith(vfx::noiseMap2, vfxNoiseSampler, noiseUv).x;
        float4 color = sampleMap(albedo, uv.color);
        float shade = saturate((((faded * noise) * mat(GhostColor).x) * mat(ColorIntensity)) * color.x);
        float along = saturate(sampleMap(vfx::noiseMap1, uv.gradient).x + shade);
        float3 ramp = sampleMapWith(vfx::gradientMap, gradientSampler, float2(along, 1.0 - mat(ColorGradientV))).xyz;
        float3 base = saturate(ramp + (mat(Color3).xyz * uv.fresnel) * mat(FresnelColorPower));

        float3 lit = hit.over(base);
        lit = matOn(UseVertexColor) ? lit * i.color0().xyz : lit;
        float3 tinted = vfxHostileTint(vfxRecolor<VfxActorSkinned>(lit * mat(ColorGlobalTint).xyz));
        float wet = saturate(max(scene::helltideWetness(), scene::namedGlobal(847879739u)));

        float glow = mat(EmissiveMultiplier) * (sampleMap(emissiveMaskMap, uv.emissive).x + hit.emission());
        float cut = saturate(toSigned(mat(AlphaDissolve)) + sampleMap(vfx::dissolveMap, uv.dissolve).x);
        float soft = saturate(forward::depthGap(i.viewPosition().z, i.position().xy) * vfx::kAncientSoftScale);
        float edge = saturate((soft * soft) * (color.w * vfx::kAncientAlphaGain));

        Surface s;
        s.albedo = matOn(RecolorForHelltideWater) ? (scene::helltideWaterColor() - tinted) * wet + tinted : tinted;
        s.roughness = 1.0;
        s.metal = gbuffer::encodeMetal(0.0);
        s.ao = 1.0;
        s.normal = i.viewNormal();
        s.emission = (matOn(ExposureCompensationEnabled) ? glow / viewExposure() : glow) * mat(RemotePlayerAlphaFadeValue);
        s.coverage = smoothCurve(saturate(cut / mat(SwipeSmoothness)));
        s.alpha = (edge * lerp(mat(EnvAlpha1), mat(EnvAlpha2), faded)) * mat(AlphaBrightnessGlobal);
        return s;
    }
};
