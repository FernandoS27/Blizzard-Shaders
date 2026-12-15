// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The props' standard surface (`prop_def_gbuff_basic` and its two-sided and
// opaque variants): the scene's surface with an actor's hit flash and an
// emissive map.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

#ifndef D4_S_exposureSampler
#define D4_S_exposureSampler s0
#endif
/// The sampler the exposure (a 1x1 texture) is read with.
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_S_exposureSampler, 2)]]
#endif
SamplerState exposureSampler : register(D4_S_exposureSampler);

/// How much of a fresnel a hit flash rides, by its mode: above 1 the rim's
/// inverse, 1 the rim, else all of it.
float d4HitFlashRide(float mode, float fresnel)
{
    float ride = 1.0;
    if (mode > 1.0)
        ride = 1.0 - fresnel;
    else if (mode == 1.0)
        ride = fresnel;
    return ride;
}

/// The hit flash a prop takes when struck: a rim (the normal map's share set
/// by HitFlashNormalMapInfluence) drives a colour laid over the albedo, a tint
/// multiplied into it and a glow added to the emission.
struct D4PropHitFlash
{
    float strength;  ///< the flash colour's share, unclamped; also added to the emission
    float3 tint;     ///< multiplies the albedo
};

D4PropHitFlash d4PropHitFlash(float3 viewNormal, D4Interpolants i)
{
    float3 n = i.viewNormal();
    float3 view = normalize(-i.viewPosition());
    float3 blended = normalize(float3(viewNormal.z * n.xy + viewNormal.xy * n.z, viewNormal.z * n.z));
    float3 rimNormal = lerp(n, blended, mat(HitFlashNormalMapInfluence));
    float fresnel = saturate(pow(abs(dot(view, rimNormal)), mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));

    float4 flash = d4HitFlash(), shape = d4HitFlashTintShape();
    D4PropHitFlash h;
    h.strength = flash.w * pow(saturate(d4HitFlashRide(flash.z, fresnel)), flash.y) * flash.x;
    h.strength = lerp(h.strength, h.strength * (shape.z + 1.0), d4Wetness().x);
    h.tint = saturate(lerp(float3(1.0, 1.0, 1.0), d4HitFlashTint(), pow(saturate(d4HitFlashRide(shape.y, fresnel)), flash.y)));
    return h;
}

/// The hit flash laid on a finished prop surface, where EnableHitflash says:
/// its colour over the tinted albedo, its strength added to the emission when
/// @p glows.
void d4PropHitFlashOn(inout D4Surface s, D4Interpolants i, bool glows = true)
{
    D4PropHitFlash hit = d4PropHitFlash(d4TangentToView(s.normal, i), i);
    float3 flashColor = float3(0.0, 0.0, 0.0);
    if (mat(ColorHitflashEnabled) > 0.5)
        flashColor = d4HitFlashColor();
    float3 flashed = lerp(hit.tint * s.albedo, flashColor, saturate(hit.strength));
    bool on = mat(EnableHitflash) > 0.5;
    s.albedo = on ? flashed : s.albedo;
    s.emission = on && glows ? s.emission + hit.strength : s.emission;
}

/// The hit flash with its rim taken from @p viewNormal (the blue-noise props
/// pass their normal through the tangent frame twice).
void d4PropHitFlashWith(inout D4Surface s, float3 viewNormal, D4Interpolants i)
{
    D4PropHitFlash hit = d4PropHitFlash(viewNormal, i);
    float3 flashColor = float3(0.0, 0.0, 0.0);
    if (mat(ColorHitflashEnabled) > 0.5)
        flashColor = d4HitFlashColor();
    float3 flashed = lerp(hit.tint * s.albedo, flashColor, saturate(hit.strength));
    bool on = mat(EnableHitflash) > 0.5;
    s.albedo = on ? flashed : s.albedo;
    s.emission = on ? s.emission + hit.strength : s.emission;
}

/// The props' colour: the scene's world dye and HSV shift (in that order, the
/// shift on the tinted colour), the brightness and Helltide after them.
float3 d4PropAlbedo(float4 base, float3 world, float3 worldNormal, float2 dyeMaskUv)
{
    float3 dyed = d4WorldDye(base.rgb, world, worldNormal, dyeMaskUv);
    float3 color = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;
    float3 shifted = d4HsvToRgb(d4HsvShift(d4RgbToHsv(color * mat(ColorTint).xyz), mat(HSVHueShift),
                                           mat(HSVSaturation), mat(HSVValue)));
    color = saturate(mat(EnvAlbedoBrightness) * lerp(color, shifted, lerp(1.0, base.a, mat(UseAlphaColorAsHSVMask))));
    return lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
}

/// The emissive map's glow, its faint texels dithered against @p threshold.
float d4PropGlow(float2 uv, float threshold)
{
    float glow = d4Sample(tex86, uv).x * mat(EmissiveMultiplier);
    return glow > 0.00499999989 ? glow : (glow * 200.0 >= threshold ? 0.00499999989 : 0.0);
}

/// An emission divided by the view's exposure.
float d4Unexposed(float emission) { return emission / tex151.Sample(exposureSampler, float2(0.0, 0.0)).x; }

/// The occlusion map's UV: OverrideAOUVSet 1 or 2 picks another set.
float2 d4AoUv(float2 uv, float2 set1, float2 set2)
{
    if (mat(OverrideAOUVSet) == 1.0)
        return set1;
    if (mat(OverrideAOUVSet) == 2.0)
        return set2;
    return uv;
}

/// The props' colour, an emissive map whose faint texels dither (optionally
/// divided by the exposure) and the hit flash.
public struct EnvPropBasic : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8();
        float4 base = d4Sample(albedo, uv01.xy);
        float2 uv = mat(StandardTextureUVType) == 0.0 ? uv01.xy : float2(0.0, 0.0);
        float3 n = d4UnpackNormal(d4Sample(normal, uv).xy);
        float3 color = d4PropAlbedo(base, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), uv23.zw);

        float threshold = d4DitherThreshold(i.position().xy);
        float emission = d4PropGlow(i.texcoord9().xy, threshold);
        emission = mat(ENVEmissiveExposureCompensation) > 0.5 ? d4Unexposed(emission) : emission;

        D4Surface s;
        s.albedo = color;
        s.roughness = d4RoughnessLerp(d4Sample(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = saturate(d4Sample(metal, uv).x * 1.20000005);
        s.ao = d4Sample(ao, d4AoUv(uv, uv23.xy, uv01.zw)).x;
        s.normal = n;
        s.emission = emission;
        s.coverage = d4DitherVisible(i, threshold);
        s.alpha = max(mat(Opaque), base.a);
        d4PropHitFlashOn(s, i);
        return s;
    }
};
