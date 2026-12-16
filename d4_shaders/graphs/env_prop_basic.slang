// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The props' standard surface (`prop_def_gbuff_basic` and its two-sided and
// opaque variants): the scene's surface with an actor's hit flash and an
// emissive map.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

#ifndef D4_S_exposureSampler
#define D4_S_exposureSampler s0
#endif
/// The sampler the exposure (a 1x1 texture) is read with.
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_S_exposureSampler, 2)]]
#endif
SamplerState exposureSampler : register(D4_S_exposureSampler);

namespace diablo4::env
{
/// How much of a fresnel a hit flash rides, by its actor::HitFlashFresnel @p mode.
float hitFlashRide(float mode, float fresnel)
{
    float ride = 1.0;
    if (mode > actor::HitFlashFresnel.Fresnel)
        ride = 1.0 - fresnel;
    else if (mode == actor::HitFlashFresnel.Fresnel)
        ride = fresnel;
    return ride;
}

/// The hit flash a prop takes when struck: a rim (the normal map's share set
/// by HitFlashNormalMapInfluence) drives a colour laid over the albedo, a tint
/// multiplied into it and a glow added to the emission.
struct PropHitFlash
{
    float strength;  ///< the flash colour's share, unclamped; also added to the emission
    float3 tint;     ///< multiplies the albedo
};

PropHitFlash propHitFlash(float3 viewNormal, Interpolants i)
{
    float3 n = i.viewNormal();
    float3 view = normalize(-i.viewPosition());
    float3 blended = normalize(float3(viewNormal.z * n.xy + viewNormal.xy * n.z, viewNormal.z * n.z));
    float3 rimNormal = lerp(n, blended, mat(HitFlashNormalMapInfluence));
    float fresnel = saturate(pow(abs(dot(view, rimNormal)), mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));

    float4 flash = actor::hitFlash(), shape = actor::hitFlashTintShape();
    PropHitFlash h;
    h.strength = flash.w * pow(saturate(hitFlashRide(flash.z, fresnel)), flash.y) * flash.x;
    h.strength = lerp(h.strength, h.strength * (shape.z + 1.0), scene::wetness().x);
    h.tint = saturate(lerp(float3(1.0, 1.0, 1.0), actor::hitFlashTint(), pow(saturate(hitFlashRide(shape.y, fresnel)), flash.y)));
    return h;
}

/// The hit flash laid on a finished prop surface, where EnableHitflash says:
/// its colour over the tinted albedo, its strength added to the emission when
/// @p glows.
void propHitFlashOn(inout Surface s, Interpolants i, bool glows = true)
{
    PropHitFlash hit = propHitFlash(tangentToView(s.normal, i), i);
    float3 flashColor = float3(0.0, 0.0, 0.0);
    if (mat(ColorHitflashEnabled) > 0.5)
        flashColor = actor::hitFlashColor();
    float3 flashed = lerp(hit.tint * s.albedo, flashColor, saturate(hit.strength));
    bool on = mat(EnableHitflash) > 0.5;
    s.albedo = on ? flashed : s.albedo;
    s.emission = on && glows ? s.emission + hit.strength : s.emission;
}

/// The hit flash with its rim taken from @p viewNormal (the blue-noise props
/// pass their normal through the tangent frame twice).
void propHitFlashWith(inout Surface s, float3 viewNormal, Interpolants i)
{
    PropHitFlash hit = propHitFlash(viewNormal, i);
    float3 flashColor = float3(0.0, 0.0, 0.0);
    if (mat(ColorHitflashEnabled) > 0.5)
        flashColor = actor::hitFlashColor();
    float3 flashed = lerp(hit.tint * s.albedo, flashColor, saturate(hit.strength));
    bool on = mat(EnableHitflash) > 0.5;
    s.albedo = on ? flashed : s.albedo;
    s.emission = on ? s.emission + hit.strength : s.emission;
}

/// The props' colour: the scene's world dye and HSV shift (in that order, the
/// shift on the tinted colour), the brightness and Helltide after them.
float3 propAlbedo(float4 base, float3 world, float3 worldNormal, float2 dyeMaskUv)
{
    float3 dyed = worldDyed(base.rgb, world, worldNormal, dyeMaskUv);
    float3 color = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;
    float3 shifted = hsvToRgb(hsvShift(rgbToHsv(color * mat(ColorTint).xyz), mat(HSVHueShift),
                                           mat(HSVSaturation), mat(HSVValue)));
    color = saturate(mat(EnvAlbedoBrightness) * lerp(color, shifted, lerp(1.0, base.a, mat(UseAlphaColorAsHSVMask))));
    return helltideDesaturate(color);
}

/// The emissive map's glow, its faint texels dithered against @p threshold.
float propGlow(float2 uv, float threshold)
{
    return ditheredGlow(sampleMap(tex86, uv).x * mat(EmissiveMultiplier), threshold);
}

/// An emission divided by the view's exposure.
float unexposed(float emission) { return emission / tex151.Sample(exposureSampler, float2(0.0, 0.0)).x; }

/// The occlusion map's UV: OverrideAOUVSet 1 or 2 picks another set.
float2 occlusionUv(float2 uv, float2 set1, float2 set2)
{
    if (mat(OverrideAOUVSet) == AoUvSet.Third)
        return set1;
    if (mat(OverrideAOUVSet) == AoUvSet.Second)
        return set2;
    return uv;
}
} // namespace diablo4::env

/// The props' colour, an emissive map whose faint texels dither (optionally
/// divided by the exposure) and the hit flash.
public struct EnvPropBasic : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8();
        float4 base = sampleMap(albedo, uv01.xy);
        float2 uv = mat(StandardTextureUVType) == UvSet.First ? uv01.xy : float2(0.0, 0.0);
        float3 n = unpackNormal(sampleMap(normal, uv).xy);
        float3 color = env::propAlbedo(base, worldPosition(i), viewToWorld(i.viewNormal()), uv23.zw);

        float threshold = ditherThreshold(i.position().xy);
        float emission = env::propGlow(i.texcoord9().xy, threshold);
        emission = mat(ENVEmissiveExposureCompensation) > 0.5 ? env::unexposed(emission) : emission;

        Surface s;
        s.albedo = color;
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv).x);
        s.ao = sampleMap(ao, env::occlusionUv(uv, uv23.xy, uv01.zw)).x;
        s.normal = n;
        s.emission = emission;
        s.coverage = ditherVisible(i, threshold);
        s.alpha = max(mat(Opaque), base.a);
        env::propHitFlashOn(s, i);
        return s;
    }
};
