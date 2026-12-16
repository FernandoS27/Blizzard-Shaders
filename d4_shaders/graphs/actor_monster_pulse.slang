// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `monster_opaque_emissive_pulseVertically`: the plain monster with a band of glow
// sweeping along one of the bounds' axes, broken by a scrolling noise; the glow
// coloured through a ramp, and scaled between night and day.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// The band sweeping along the bounds' chosen axis, 0..1.
float monsterPulseBand(float4 obj)
{
    float width = mat(EnvPulseMaskWidth);
    float at = frac(scene::time() * mat(Speed)) * (width * 2.0 + 1.0) - width;
    float axis = mat(GradientMaskingDirection);
    float gradient = axis == 0.0 ? actor::boundsAt(obj, 0)
                   : axis == 1.0 ? actor::boundsAt(obj, 1)
                   : actor::boundsAt(obj, 2);
    float lo = saturate((gradient - at) / width);
    float hi = saturate(((width - at) + gradient) / width);
    return powExp2(smoothCurve(hi) - smoothCurve(lo), mat(EnvPulseMaskPower));
}

/// Two reads of the noise scrolling apart.
float monsterPulseNoise(float2 uv0)
{
    float scroll = scene::time() * mat(Speed1);
    float a = sampleMap(tex19, float2(uv0.x - scroll * 0.899999976, uv0.y - scroll * 1.05299997)).x;
    float b = sampleMap(tex19, float2(scroll + uv0.x * 1.10000002, scroll + uv0.y * 1.10000002)).x;
    return saturate(powExp2((a * 2.0) * b, mat(Power)));
}

/// The plain monster's order, the band's colour and then the ramp's laid over the
/// emissive colour; the glow scaled between night and day.
public struct MonsterPulseVertically : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MonsterUvs uv = PetLayoutOpaque.uvs(i);
        MonsterOpaqueFront f = monsterOpaqueFront(i, uv);
        float band = monsterPulseBand(i.texcoord7());

        bool skin = mat(SkinEmissive) > 0.5;
        float em = (mat(EmissiveTextureMultiplier) * (f.mask + f.emMap)) * mat(EmissiveMultiplier);
        float glow = ((skin ? mat(EmissiveMin) * (1.0 - em) + em : em) *
                      (mat(EmissiveMin) + band * monsterPulseNoise(i.texcoord8().xy))) * mat(EmissiveMultiplier);
        float rampAt = saturate(glow);
        float3 ramp = sampleMapWith(tex89, rampSampler, float2(rampAt, 0.0)).xyz;

        float3 albedoMap = sampleMap(albedo, uv.albedo).xyz;
        float3 color = lerp(skin ? lerp(albedoMap, mat(Color).xyz, mat(ColorLerp)) : albedoMap, f.emColor, f.emLerp);
        color = lerp(color, mat(Color).xyz, mat(ColorLerp) * band);
        color = lerp(color, mat(EmissiveColor).xyz * ramp, mat(EmissiveColorLerp) * rampAt);
        color = f.blood.albedo(color);
        color = monsterFlashWet(f, color, i);
        color = f.frost.albedo(color);
        float3 highlight = actor::highlight(f.gDotV);
        float3 nvf = mul(f.frostNormal, f.tbn);
        float rim = actor::rimGlow(normalize(nvf), f.height);
        float4 over = actor::overrideColor();
        float roughWet = f.blood.roughness(sampleMap(roughness, i.texcoord8().xy).x) *
                         f.wet.smoothing(f.metalness);
        float dayNight = lerp(mat(EmissiveMultiplierNight), mat(EmissiveMultiplierDay), scene::wetness().x);

        actor::Surface s;
        s.albedo = lerp(actor::darkenAndHighlight(color, f.death, highlight), over.xyz, over.w * rim);
        s.roughness = f.frost.roughness(roughWet);
        s.metal = f.frost.metal(f.metalness);
        s.ao = mat(AOMultiplier) * f.ao;
        s.viewNormal = nvf;
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (dayNight * glow) * f.blood.emissionScale() + f.proximity * f.flashBoosted) /
                         readExposure(tex151, exposureSampler) +
                     rim;
        s.visible = fadeKept(i);
        s.alpha = 1.0;
        return s;
    }
};
