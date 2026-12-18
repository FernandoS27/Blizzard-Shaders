// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The cinematics' footage planes (V5 round 3, fork G): `IGC_Footage`, a film's frame on a card
// lit by the simple light's diffuse with no shadow maps, faded where it meets the scene, under
// the fog volumes; its atlas form; and the procedural planes' simply lit uber
// (graphs/vfx/actor_blend_simple_lit.slang). Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/actor_blend_simple_lit";

/// `IGC_footage_plane_procedural_noise_*`: VfxSimpleMapped's normal and metal @p M, its shadows
/// with the per-pixel light's cube bias (simplelight::shadowsFine).
public struct VfxSimpleMappedFine<M : IVfxPbrSource> : IVfxSimpleForm
{
    public static float3 normal<D : IVfxDistortion>(Interpolants i, float2 offset) { return vfxSimpleMappedNormal<D>(i, offset); }
    public static float3 shade(Interpolants i, float3 N, float3 albedo, float emission)
    {
        return simplelight::shadeFine(i.viewPosition(), N, albedo, saturate(M.metal(i)), emission);
    }
};

/// Where the camera-facing plane carries its values: one TEXCOORD on from the rigid uber's,
/// its UV pairs after them [inferred: the vertex program keeps TEXCOORD7 for its facing].
public struct VfxCamFacingLayout
{
    [ForceInline] public static float3 values(Interpolants i) { return i.texcoord8().xyz; }
};

/// The camera-facing plane: VfxActorVertex on its own values.
public struct VfxActorCamFacing : IVfxActor
{
    public static float3 values(Interpolants i) { return VfxCamFacingLayout.values(i); }
    public static float2 distortion(float3 values, float2 mapValue) { return VfxActorVertex.distortion(values, mapValue); }
    public static float3 dye(float3 color) { return color; }
};

/// The procedural footage plane: fork B's VfxActorBlendSimpleLit (values @p A, noise @p N,
/// distortion @p D, the form @p S) with its shaped alpha raised to Alpha Power Tightness; one
/// sided.
public struct VfxActorFootagePlane<A : IVfxActor, N : IVfxNoise, D : IVfxDistortion, S : IVfxSimpleForm> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 values = A.values(i);
        float2 offset = D.offset<A>(i, values);
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        VfxShape v = vfxBlendShape<N, D>(i, values, offset, vfxBlendSoftness(gap));
        float4 vertexFresnel = i.texcoord(D4_VFX_FRESNEL);
        float2 scale = VfxFormAlphaTest.fresnelColor(vertexFresnel);
        float2 gradient = vfxGradientClamp(float2(scale.x * v.gradient.x, v.gradient.y));
        float glow = vfxGlow(S.mask(i, values), VfxFormAlphaTest.fresnelEmissive(vertexFresnel));

        float2 colorUv = D.move(vfxPair(i, D4_VFX_PAIR_color), offset, mat(UVDistortionColorStrength));
        bool graded = mat(ZSwitchActorColorMethod) == ColorMethod.Gradient;
        float3 color = sampleMapWith(vfx::colorMap, vfxNoiseSampler, graded ? gradient : colorUv).xyz;
        color = graded ? color : scale.y * color;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<A>(color * mat(ColorGlobalTint).xyz);

        float unlit = saturate((v.shape * mat(AlphaShapeNoiseMultiplier)) * vfxAlphaNoise<N>(v)) * v.dissolve;
        float shaped = powExp2(unlit * VfxFormAlphaTest.fresnelAlpha(vertexFresnel), mat(AlphaPowerTightness));
        float exposure = viewExposure();
        float alpha = vfxBlendAlpha(i, shaped, gap, exposure);

        float glowExposed = glow * mat(EmissiveMultiplier);
        float emission = (matOn(ExposureCompensationEnabled) ? glowExposed / exposure : glowExposed) *
                         mat(RemotePlayerAlphaFadeValue);
        float3 tinted = vfxHostileTint(recolored);
        float3 sea = scene::helltideWaterColor();
        float3 albedo = saturate(matOn(RecolorForHelltideWater) ?
                                     ((sea - tinted) + (sea * vfx::kWaterDarken) * shaped) * vfxWet() + tinted : tinted);

        float3 P = i.viewPosition();
        float3 lit = S.shade(i, S.normal<D>(i, offset), albedo, emission);
        // The fog volumes' far depth shares the exposure's sampler.
        return float4(forward::foggedVolumes(lit, P, i.fog().x, VfxForwardLayout.fogDensity(i), i.position().xy, passSampler1,
                                             exposureSampler),
                      alpha);
    }
};

/// How far into the scene a footage plane fades in (its 1 / 0.65 folds to 1.5384616).
static const float kFootageSoftDistance = 0.65;

/// Where a footage plane keeps its frame's UV and its normal.
public struct VfxFootageLayout
{
    [ForceInline] public static float2 uv(Interpolants i) { return i.texcoord7().xy; }
    [ForceInline] public static float3 normal(Interpolants i) { return i.viewNormal(); }
};

/// `IGC_Footage`: the footage's grey (its red) tinted by Color Global Tint, its alpha raised to
/// Alpha Power Tightness by Alpha Brightness Global; the lights' diffuse on it, no ambient.
public struct VfxActorFootage : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float4 footage = sampleMap(albedo, VfxFootageLayout.uv(i));
        float3 P = i.viewPosition();
        float soft = forward::softFade(forward::depthGap(P.z, i.position().xy), kFootageSoftDistance);
        float alpha = min(max((powExp2(footage.w, mat(AlphaPowerTightness)) * mat(AlphaBrightnessGlobal)) * soft, 0.0), 1.0);
        float3 tinted = saturate(mat(ColorGlobalTint).xyz * footage.x);

        float epsilon = actor::effectSoftFalloff() > 0.0 ? vertexlight::kSoftFalloffEpsilon : vertexlight::kFalloffEpsilon;
        float3 front = simplelight::diffuseWith(P, normalize(VfxFootageLayout.normal(i)), simplelight::unshadowed(), epsilon);
        float3 lit = (front * tinted) * scene::diffuseScale();
        // The fog volumes read through the pass's first sampler, their far depth its second.
        return float4(forward::foggedVolumes(lit, P, i.fog().x, VfxForwardLayout.fogDensity(i), i.position().xy, passSampler1,
                                             passSampler2),
                      alpha);
    }
};

/// Where a camera-facing footage plane keeps its frame's UV and what offsets its start.
public struct VfxFootageAtlasLayout
{
    [ForceInline] public static float2 uv(Interpolants i) { return i.texcoord8().xy; }
    /// Summed, the plane's start in frames by Offset Multiplier [inferred: the vertex's placement].
    [ForceInline] public static float3 start(Interpolants i) { return i.texcoord7().xyz; }
};

/// Frame @p frame of the atlas of Frames U by Frames V at the frame's UV @p uv.
float2 vfxFootageAtlasUv(float frame, float2 uv)
{
    float q = frame / mat(FramesU);
    return float2((fmod(q, 1.0) * mat(FramesU) + uv.x) / mat(FramesU), (floor(q) + uv.y) / mat(FramesV));
}

/// `IGC_Footage_CamFacing`: the footage an atlas played at Speed, each frame blended into the
/// next, its grey along the colour gradient by Color Gradient Intensity; faded over Alpha Soft
/// Distance; the lights' diffuse on it and through it by Translucency, no ambient.
public struct VfxActorFootageAtlas : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float t = frac(scene::time() * mat(Speed));
        float start = dot(VfxFootageAtlasLayout.start(i), 1.0) * mat(OffsetMultiplier);
        float frames = (mat(FramesU) * mat(FramesV)) * t;
        float2 uv = VfxFootageAtlasLayout.uv(i);
        float4 next = sampleMap(albedo, vfxFootageAtlasUv(floor(frames) + floor(start + 1.0), uv));
        float4 now = sampleMap(albedo, vfxFootageAtlasUv(floor(frames) + floor(start), uv));
        float blend = frac(frames);
        float footageAlpha = (next.w - now.w) * blend + now.w;
        float grey = (next.x - now.x) * blend + now.x;

        float3 P = i.viewPosition();
        float soft = forward::softFade(forward::depthGap(P.z, i.position().xy), mat(AlphaSoftDistance));
        float alpha = min(max((powExp2(footageAlpha, mat(AlphaPowerTightness)) * mat(AlphaBrightnessGlobal)) * soft, 0.0), 1.0);
        float3 tinted = saturate(sampleMapWith(vfx::colorMap, rampSampler, (mat(ColorGradientIntensity) * grey).xx).xyz *
                                 mat(ColorGlobalTint).xyz);

        float3 N = normalize(VfxFootageLayout.normal(i));
        pixellight::Pixel px = pixellight::pixel(P, N, normalize(-P), tinted, 0.0, 1.0);
        pixellight::Shadows s = simplelight::unshadowed();
        float epsilon = actor::effectSoftFalloff() > 0.0 ? vertexlight::kSoftFalloffEpsilon : vertexlight::kFalloffEpsilon;
        float3 lit = pixellight::throughLights(px, s, saturate(mat(Translucency))) +
                     (simplelight::diffuseWith(P, N, s, epsilon) * tinted) * scene::diffuseScale();
        return float4(forward::foggedVolumes(lit, P, i.fog().x, VfxForwardLayout.fogDensity(i), i.position().xy, passSampler1,
                                             passSampler2),
                      alpha);
    }
};
