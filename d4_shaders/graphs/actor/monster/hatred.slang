// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The Hatred monsters (`hatred_monster_opaque_pbr`): the maps read through a distortion
// and scrolling up, the albedo turned to the Hatred colour by the vertex colour's red,
// frost and blood; no metal, no coverage dither, and an emission left unexposed. The
// add-on's gradient colour and dissolve come from the vertex.

#include "prelude.slangh"

/// The translucency's mask (three quarters over a quarter), the hatred's start, its shape's
/// curve, the occlusion's lift and the wet's darkening and smoothing (0.28 folded).
static const float kHatredMaskScale = 0.75;
static const float kHatredMaskBase = 0.25;
static const float kHatredStart = 0.2;
static const float kHatredShapeHigh = 1.5;
static const float kHatredShapeLowBase = 4.0;
static const float kHatredShapeLowScale = 6.0;
static const float kHatredOcclusionLift = 0.3;
static const float kHatredWetDarkening = 0.52;

/// The maps' UV: uv0 bent by the distortion map, through @p row's transform, scrolled in v.
float2 hatredUv(uint row, float2 bent)
{
    float2 uv = matTexTransform(row, bent);
    return float2(uv.x, uv.y + scene::time() * mat(HatredTextureVScrollSpeed));
}

/// The interpolants this file's graphs read, by the map or value each feeds.
struct HatredPixelUvs
{
    [ForceInline] static float2 subsurfaceMask(Interpolants i) { return i.texcoord12().xy; }
    [ForceInline] static float2 emissiveMask(Interpolants i) { return i.texcoord13().xy; }
    [ForceInline] static float2 translucency(Interpolants i) { return i.texcoord13().zw; }
    [ForceInline] static float vertexMask(Interpolants i) { return i.texcoord10().z; }
    [ForceInline] static float2 emissive(Interpolants i) { return i.texcoord14().xy; }
    [ForceInline] static float2 distortion(Interpolants i) { return i.texcoord14().zw; }
    [ForceInline] static float2 emissiveColor(Interpolants i) { return i.texcoord15().xy; }
    [ForceInline] static float2 dissolve(Interpolants i) { return i.texcoord16().xy; }
    [ForceInline] static float mask(Interpolants i) { return i.texcoord17().x; }
    [ForceInline] static float3 gradientColor(Interpolants i) { return i.texcoord17().yzw; }
    [ForceInline] static float gradientAmount(Interpolants i) { return i.texcoord18().x; }
    [ForceInline] static float alpha(Interpolants i) { return i.texcoord18().y; }
};

/// The translucency, dimmed where the translucency's mask (emissiveMaskMap on TEXCOORD13) is off.
public struct HatredMonsterTranslucency : IActorTranslucency
{
    public static float3 color(Interpolants i)
    {
        float t = saturate(max(sampleMap(actor::translucencyMap, HatredPixelUvs.translucency(i)).x * mat(TranslucencyIntensity),
                               mat(TranslucencyMinimumBrightness)));
        return mat(TranslucencyColorHero).xyz *
            (t * (sampleMap(emissiveMaskMap, HatredPixelUvs.emissiveMask(i)).x * kHatredMaskScale + kHatredMaskBase));
    }
    public override static bool on(Interpolants i) { return sampleMap(subsurfaceMaskMap, HatredPixelUvs.subsurfaceMask(i)).x > 0.5; }
};

public struct HatredMonster : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        actor::Pixel px = actor::Pixel(i);
        float red = i.color0().x;
        float vertexMask = HatredPixelUvs.vertexMask(i);
        bool addon = matOn(EnableHatredAddonLerpFunction);

        float2 bend = toSigned(sampleMapWith(actor::distortionMap, uvNoiseSampler, HatredPixelUvs.distortion(i)).xy);
        float2 bent = float2(bend.x * mat(UVDistortionGlobalStrength) + px.uv0.x, bend.y *
                             mat(UVDistortionGlobalStrength) + px.uv0.y);

        float2 baseRaw = sampleMap(normal, hatredUv(12, bent)).xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = normalZ(baseXy);
        float3 viewNormal = mul(float3(baseXy, baseZ), px.tbn);

        // The Hatred colour where the vertex's red is up, over the albedo.
        float4 a = sampleMap(albedo, hatredUv(4, bent));
        float3 hatred = saturate((a.xyz * mat(HatredColorMultiplier)) * mat(HatredColor).xyz);
        float3 base = lerp(mat(HatredBaseColorMultiplier) * a.xyz, hatred, saturate(red * 2.0 - kHatredStart));
        float3 gradient = ((HatredPixelUvs.gradientColor(i) - base) * HatredPixelUvs.gradientAmount(i)) * mat(EmissiveGradientColorContribution) +
                          base;
        base = addon ? gradient : base;

        // The emissive mask, shaped by the vertex's red.
        float shape = red >= 0.5 ? (toSigned(red) / (red * kHatredShapeHigh - 0.5)) * 0.5 + 0.5 :
                      ((red * 2.0) / (kHatredShapeLowBase - red * kHatredShapeLowScale)) * 0.5;
        float mask = sampleMap(emissiveMaskMap, hatredUv(16, bent)).x * shape;
        mask = addon ? max(HatredPixelUvs.mask(i), mask) : mask;
        float emMap = actor::emissiveMap(HatredPixelUvs.emissive(i), px.gDotV);
        float3 emColor = actor::emissiveColor(px.objectPos, HatredPixelUvs.emissiveColor(i), D4_MATTEX_EMISSIVE);

        actor::Blood blood = px.blood();
        actor::HitFlash hit = px.hit(viewNormal);

        // Frost, spared where the AO (lifted by the vertex's red) is dark.
        float occlusion = sampleMap(ao, hatredUv(0, bent)).x * (red + kHatredOcclusionLift);
        actor::Frost frost = actor::Frost(actor::surfaceState().y *
                                          actor::frostCover(vertexMask, occlusion, px.objectPos, px.uv0.xy));
        float3 frostNormal = frost.normalFromRaw(baseRaw, baseXy, baseZ, px.objectPos);

        float3 color = lerp(base, emColor, mask * mat(EmissiveColorLerp) + emMap);
        color = blood.albedo(color);
        color = hit.over(color);
        color = actor::vertexColorTinted(color, i);
        float wet = actor::wetness();
        color = frost.albedo(color * (1.0 - wet * kHatredWetDarkening));
        float3 highlight = actor::highlight(px.gDotV);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());
        float rough = blood.roughness(sampleMap(roughness, hatredUv(36, bent)).x) * (1.0 - wet * kWetHero.z);

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = frost.roughness(rough);
        s.metal = 0.0;
        s.ao = mat(AOMultiplier) * occlusion;
        s.viewNormal = mul(frostNormal, px.tbn);
        s.emission = ((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) *
                     blood.emissionScale();
        s.visible = true;
        float dissolve = saturate(toSigned(mat(CharacterDissolve)) +
                                  saturate(sampleMapWith(actor::dissolveMap, uvNoiseSampler, HatredPixelUvs.dissolve(i)).x));
        s.alpha = addon ? saturate(saturate(HatredPixelUvs.alpha(i)) * dissolve) : 1.0;
        return s;
    }
};
