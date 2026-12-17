// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `monster_opaque_emissive_pulseVertically`: the plain monster with a band of glow
// sweeping along one of the bounds' axes, broken by a scrolling noise; the glow
// coloured through a ramp, and scaled between night and day.

#include "prelude.slangh"

/// The noise's two reads: the first's scroll along u and v, the second's tiling.
static const float kPulseScrollU = 0.9;
static const float kPulseScrollV = 1.053;
static const float kPulseTiling = 1.1;

/// The band sweeping along the bounds' chosen axis, 0..1.
float monsterPulseBand(float4 obj)
{
    float width = mat(EnvPulseMaskWidth);
    float at = frac(scene::time() * mat(Speed)) * (width * 2.0 + 1.0) - width;
    float axis = mat(GradientMaskingDirection);
    float gradient = axis == BoundsAxis.X ? actor::boundsAt(obj, 0)
                   : axis == BoundsAxis.Y ? actor::boundsAt(obj, 1)
                   : actor::boundsAt(obj, 2);
    float lo = saturate((gradient - at) / width);
    float hi = saturate(((width - at) + gradient) / width);
    return powExp2(smoothCurve(hi) - smoothCurve(lo), mat(EnvPulseMaskPower));
}

/// Two reads of the noise scrolling apart.
float monsterPulseNoise(float2 uv0)
{
    float scroll = scene::time() * mat(Speed1);
    float a = sampleMap(actor::pulseNoiseMap, float2(uv0.x - scroll * kPulseScrollU, uv0.y - scroll * kPulseScrollV)).x;
    float b = sampleMap(actor::pulseNoiseMap, float2(scroll + uv0.x * kPulseTiling, scroll + uv0.y * kPulseTiling)).x;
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
        float band = monsterPulseBand(ObjectLayout.objectPos(i));

        bool skin = matOn(SkinEmissive);
        float em = (mat(EmissiveTextureMultiplier) * (f.mask + f.emMap)) * mat(EmissiveMultiplier);
        float glow = ((skin ? mat(EmissiveMin) * (1.0 - em) + em : em) *
                      (mat(EmissiveMin) + band * monsterPulseNoise(actor::PixelLayout.uv0(i).xy))) *
                          mat(EmissiveMultiplier);
        float rampAt = saturate(glow);
        float3 ramp = sampleMapWith(actor::colorRampMap, rampSampler, float2(rampAt, 0.0)).xyz;

        float3 albedoMap = sampleMap(albedo, uv.maps.albedo).xyz;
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
        float roughWet = f.blood.roughness(sampleMap(roughness, actor::PixelLayout.uv0(i).xy).x) *
                         f.wet.smoothing(f.metalness);
        float dayNight = dayNightEmissive();

        actor::Surface s;
        s.albedo = lerp(actor::darkenAndHighlight(color, f.death, highlight), over.xyz, over.w * rim);
        s.roughness = f.frost.roughness(roughWet);
        s.metal = f.frost.metal(f.metalness);
        s.ao = mat(AOMultiplier) * f.ao;
        s.viewNormal = nvf;
        s.emission = actor::emitted(highlight, (dayNight * glow) * f.blood.emissionScale() + f.proximity *
                                    f.flashBoosted) + rim;
        s.visible = fadeKept(i);
        s.alpha = 1.0;
        return s;
    }
};
