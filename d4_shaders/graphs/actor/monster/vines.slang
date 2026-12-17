// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The vines monster (`vines_monster_opaque_pbr`): the monster's plain surface over an
// albedo turned in HSV, tinted where it is bright and the vertex says it is lush, and
// lit through where the vertex marks it translucent.

#include "prelude.slangh"

/// The lush's gain, the brightness (an average, tripled and more), the shade's channels
/// (scale and bias each), the facing's scale and power, the roughness's power and lift.
static const float kVinesLushGain = 1.2;
static const float kVinesThird = 0.333;
static const float kVinesBrightGain = 3.5;
static const float kVinesShadeRed = 0.994478;
static const float kVinesShadeRedBias = 0.005522;
static const float kVinesShadeGreen = 0.991627;
static const float kVinesShadeGreenBias = 0.008373;
static const float kVinesShadeBlue = 0.997068;
static const float kVinesShadeBlueBias = 0.002932;
static const float kVinesFacing = 1.3;
static const float kVinesRoughPower = 1.3;
static const float kVinesRoughLift = 0.3;

/// The vines' interpolants, by the map or value each feeds.
struct VinesUvs
{
    float2 metal, albedo, ao, emissive, normal, emissiveColor;
    float lush, vine, shade;
    [ForceInline] __init(Interpolants i)
    {
        split(i.texcoord12(), metal, albedo);
        split(i.texcoord13(), ao, emissive);
        split(i.texcoord14(), normal, emissiveColor);
        lush = i.texcoord15().x;
        vine = i.texcoord15().y;
        shade = i.texcoord15().z;
    }
};

/// Metal and albedo in TEXCOORD12, AO and the emissive map in 13, the normal and the
/// emissive colour in 14.
MonsterUvs vinesUvs(Interpolants i)
{
    VinesUvs uv = VinesUvs(i);
    MonsterUvs u = (MonsterUvs)0;
    u.maps.metal = uv.metal;
    u.maps.albedo = uv.albedo;
    u.maps.ao = uv.ao;
    u.maps.emissive = uv.emissive;
    u.maps.normal = uv.normal;
    u.maps.emissiveColor = uv.emissiveColor;
    return u;
}

/// How lush the vertex says the vine is (TEXCOORD15's x or z), squared.
float vinesLush(Interpolants i)
{
    VinesUvs uv = VinesUvs(i);
    float lush = max(uv.lush, uv.shade) * kVinesLushGain;
    return lush * lush;
}

/// The albedo turned in HSV, tinted where bright by the lushness, and darkened by
/// TEXCOORD15's z off where the vertex (15.y) says.
float3 vinesColor(Interpolants i)
{
    VinesUvs uv = VinesUvs(i);
    float3 a = sampleMap(albedo, uv.albedo).xyz;
    float3 rgb = hsvToRgb(hsvShift(rgbToHsv(a), mat(HSVHueShift), mat(HSVSaturation), mat(HSVValue)));
    float bright = dot(rgb, float3(kVinesThird, kVinesThird, kVinesThird)) * kVinesBrightGain;
    float3 tint = mat(ColorTint).xyz * saturate(bright * bright);
    float3 shade = float3(uv.shade * kVinesShadeRed + kVinesShadeRedBias, uv.shade * kVinesShadeGreen + kVinesShadeGreenBias,
                          uv.shade * kVinesShadeBlue + kVinesShadeBlueBias) * rgb;
    return ((rgb - shade) + saturate(vinesLush(i)) * (tint - rgb)) * uv.vine + shade;
}

/// Lit through on the silhouette where TEXCOORD15's y is set.
public struct VinesTranslucency : IActorTranslucency
{
    public static float3 color(Interpolants i)
    {
        actor::Pixel px = actor::Pixel(i);
        float facing = saturate(powExp2(abs(dot(px.viewDir, i.viewNormal())) * kVinesFacing, kVinesFacing));
        return ((1.0 - facing) * vinesColor(i)) * mat(TranslucencyAlbedoMultiplier);
    }
    public override static bool on(Interpolants i) { return VinesUvs(i).vine > 0.5; }
};

public struct VinesMonster : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        VinesUvs uvs = VinesUvs(i);
        MonsterUvs uv = vinesUvs(i);
        MonsterOpaqueFront f = monsterOpaqueFront(i, uv);
        actor::Pixel px = actor::Pixel(i);

        float3 base = vinesColor(i);
        bool skin = matOn(SkinEmissive);
        if (skin)
            base = lerp(base, mat(Color).xyz, mat(ColorLerp));
        float3 color = lerp(base, f.emColor, f.emLerp);
        color = f.blood.albedo(color);
        color = monsterFlashWet(f, color, i);
        color = f.frost.albedo(color);
        float3 highlight = actor::highlight(f.gDotV);
        float3 nvf = mul(f.frostNormal, f.tbn);
        actor::Rim rim = actor::Rim(actor::rimGlow(normalize(nvf), f.height));

        // Rougher where the vertex is lush.
        float rough = powExp2(sampleMap(roughness, px.uv0.xy).x, kVinesRoughPower);
        rough = lerp(rough, saturate(rough + kVinesRoughLift), saturate((uvs.vine - 1.0) + vinesLush(i)));
        float roughWet = f.blood.roughness(rough) * f.wet.smoothing(f.metalness);
        float em = (mat(EmissiveTextureMultiplier) * (f.mask + f.emMap)) * mat(EmissiveMultiplier);

        actor::Surface s;
        s.albedo = rim.over(actor::darkenAndHighlight(color, f.death, highlight));
        s.roughness = f.frost.roughness(roughWet);
        s.metal = f.frost.metal(f.metalness);
        s.ao = mat(AOMultiplier) * f.ao;
        s.viewNormal = nvf;
        s.emission = actor::emitted(highlight, f.blood.emissionScale() *
                                    (skin ? mat(EmissiveMin) * (1.0 - em) + em : em) + f.proximity * f.flashBoosted) +
                     rim.glow;
        s.visible = fadeKept(i);
        s.alpha = sampleMap(albedo, uv.maps.albedo).w;
        return s;
    }
};
