// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `monster_opaque_emissive_pulseVertically`: the plain monster with a band of glow
// sweeping along one of the bounds' axes, broken by a scrolling noise; the glow
// coloured through a ramp, and scaled between night and day.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// The band sweeping along the bounds' chosen axis, 0..1.
float monsterPulseBand(float4 obj)
{
    float width = mat(EnvPulseMaskWidth);
    float at = frac(d4Time() * mat(Speed)) * (width * 2.0 + 1.0) - width;
    float axis = mat(GradientMaskingDirection);
    float gradient = axis == 0.0 ? d4BoundsAt(obj, 0) : axis == 1.0 ? d4BoundsAt(obj, 1) : d4BoundsAt(obj, 2);
    float lo = saturate((gradient - at) / width);
    float hi = saturate(((width - at) + gradient) / width);
    return d4Pow(d4SmoothCurve(hi) - d4SmoothCurve(lo), mat(EnvPulseMaskPower));
}

/// Two reads of the noise scrolling apart.
float monsterPulseNoise(float2 uv0)
{
    float scroll = d4Time() * mat(Speed1);
    float a = d4Sample(tex19, float2(uv0.x - scroll * 0.899999976, uv0.y - scroll * 1.05299997)).x;
    float b = d4Sample(tex19, float2(scroll + uv0.x * 1.10000002, scroll + uv0.y * 1.10000002)).x;
    return saturate(d4Pow((a * 2.0) * b, mat(Power)));
}

/// The plain monster's order, the band's colour and then the ramp's laid over the
/// emissive colour; the glow scaled between night and day.
public struct MonsterPulseVertically : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        MonsterUvs uv = PetLayoutOpaque.uvs(i);
        MonsterOpaqueFront f = monsterOpaqueFront(i, uv);
        float band = monsterPulseBand(i.texcoord7());

        bool skin = mat(SkinEmissive) > 0.5;
        float em = (mat(EmissiveTextureMultiplier) * (f.mask + f.emMap)) * mat(EmissiveMultiplier);
        float glow = ((skin ? mat(EmissiveMin) * (1.0 - em) + em : em) *
                      (mat(EmissiveMin) + band * monsterPulseNoise(i.texcoord8().xy))) * mat(EmissiveMultiplier);
        float rampAt = saturate(glow);
        float3 ramp = d4SampleWith(tex89, rampSampler, float2(rampAt, 0.0)).xyz;

        float3 albedoMap = d4Sample(albedo, uv.albedo).xyz;
        float3 color = lerp(skin ? lerp(albedoMap, mat(Color).xyz, mat(ColorLerp)) : albedoMap, f.emColor, f.emLerp);
        color = lerp(color, mat(Color).xyz, mat(ColorLerp) * band);
        color = lerp(color, mat(EmissiveColor).xyz * ramp, mat(EmissiveColorLerp) * rampAt);
        color = lerp(color, mat(BloodColor).xyz, f.blood);
        color = monsterFlashWet(f, color, i);
        color = d4Frosted(color, f.frost);
        float3 highlight = d4ActorHighlight(f.gDotV);
        float3 nvf = mul(f.nf, f.tbn);
        float rim = d4ActorRimGlow(normalize(nvf), f.height);
        float4 over = d4ActorOverrideColor();
        float roughWet = d4BloodiedRoughness(d4Sample(roughness, i.texcoord8().xy).x, f.blood) *
                         d4WetRoughness(f.metalness, f.wet);
        float dayNight = lerp(mat(EmissiveMultiplierNight), mat(EmissiveMultiplierDay), d4Wetness().x);

        D4ActorSurface s;
        s.albedo = lerp(d4DarkenAndHighlight(color, f.death, highlight), over.xyz, over.w * rim);
        s.roughness = d4FrostedRoughness(roughWet, f.frost);
        s.metal = d4FrostedMetal(f.metalness, f.frost);
        s.ao = mat(AOMultiplier) * f.ao;
        s.viewNormal = nvf;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (dayNight * glow) * d4BloodEmissionScale(f.blood) + f.proximity * f.flashBoosted) /
                         d4Exposure(tex151, exposureSampler) +
                     rim;
        s.visible = d4FadeKept(i);
        s.alpha = 1.0;
        return s;
    }
};
