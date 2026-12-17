// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `IGC_hero_opaque_subsurface_pbr_bloodLerp`: the hero's skin tone, recolour and body
// art under the IGC program's procedural blood (or masked normal map), without frost,
// the actor's blood or the emissive colour.

#include "prelude.slangh"
__include "graphs/actor/igc/erode";

/// The blood's roughness over the art.
static const float kIgcSkinBloodRoughness = 0.1;

/// The IGC sets: metal and albedo (the blood's flow) in TEXCOORD12, the normal and the
/// skin's mask in 13, the translucency and the distortion in 14, the normal mask and AO
/// in 15, the subsurface mask and the masked normal in 16, the detail sets in 17 and
/// 18.zw, the dye mask in 18.xy, the cavity map in 19.
public struct IgcHeroSkinLayout : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        split(i.texcoord12(), u.maps.metal, u.maps.albedo);
        u.maps.normal = i.texcoord13().xy;
        u.translucency = i.texcoord14().xy;
        u.maps.ao = i.texcoord15().zw;
        u.subsurface = i.texcoord16().xy;
        return u;
    }
};

struct IgcHeroSkinBloodUvs
{
    float2 metal, albedo, normal, skinMask, distortion, normalMask, ao, subsurfaceMask, maskedNormal, detail1;
    float2 detail2, dyeMask, detail3, cavity;
    [ForceInline] __init(Interpolants i)
    {
        split(i.texcoord12(), metal, albedo);
        split(i.texcoord13(), normal, skinMask);
        distortion = i.texcoord14().zw;
        split(i.texcoord15(), normalMask, ao);
        split(i.texcoord16(), subsurfaceMask, maskedNormal);
        split(i.texcoord17(), detail1, detail2);
        split(i.texcoord18(), dyeMask, detail3);
        cavity = i.texcoord19().xy;
    }
};

public struct IgcHeroSkinBlood : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        IgcHeroSkinBloodUvs uvs = IgcHeroSkinBloodUvs(i);
        IgcPbrUvs uv = igcPbrUvs(float4(uvs.metal, uvs.maskedNormal), float4(uvs.albedo, uvs.ao),
                                 float4(uvs.normal, uvs.detail1), float4(uvs.detail2, uvs.detail3),
                                 float4(uvs.dyeMask, uvs.distortion), float4(uvs.normalMask, 0.0, 0.0));
        actor::Pixel px = actor::Pixel(i);
        IgcPbrNormals nn = igcPbrNormals(uv, i);
        float3 v = normalize(nn.viewDir);

        // The skin tone: the ramp at the mask's place, where the subsurface mask is.
        float subsurface = sampleMap(subsurfaceMaskMap, uvs.subsurfaceMask).x;
        float3 skinMask = sampleMap(actor::skinMaskMap, uvs.skinMask).xyz;
        float tonePos = skinMask.y * subsurface;
        float t2 = tonePos * 2.0;
        float3 tone;
        if (tonePos > 0.5)
            tone = lerp(actor::heroSkinTone(1), actor::heroSkinTone(2), t2 - 1.0);
        else
            tone = lerp(actor::heroSkinTone(0), actor::heroSkinTone(1), t2);
        float skinArea = skinMask.x * subsurface;

        // The albedo recoloured where the subsurface is; the tone, shaded by the recolour,
        // over it where the mask covers; then the body art and the blood's dark red.
        float4 albedoMap = sampleMap(albedo, uv.b.xy);
        float4 recolor = actor::skinRecolor();
        float3 recolored = saturate(hsvToRgb(hsvShift(rgbToHsv(albedoMap.xyz), recolor.x, recolor.y, recolor.z)) *
                                    recolor.w);
        float3 base = lerp(albedoMap.xyz, recolored, subsurface);
        float shade = actor::heroSkin().x;
        float3 color = ((tone - base) + shade * (recolored * tone - tone)) * skinArea + base;
        float4 art = sampleMap(actor::skinArtMap, px.uv0.xy);
        float artAmount = actor::heroSkin().y * (matOn(IsBodyMaterial) ? 0.0 : art.w);
        color = lerp(color, art.xyz, artAmount);
        color = float3(color.x + (actor::kBloodRed - color.x) * nn.cover, color.y - color.y * nn.cover,
                       color.z - color.z * nn.cover);

        actor::HitFlash hit = actor::HitFlash(nn.flash, px.viewPos);
        color = hit.over(color);

        // Metal: the skin's where the mask covers (less by the mask's blue), the art's over it.
        float4 skinSurface = actor::heroSkinSurface();
        float metalMap = sampleMap(metal, uv.a.xy).x;
        float skinMetal = skinSurface.z * ((skinMask.z - 1.0) * actor::heroSkin().w + 1.0);
        float metalSkin = (skinMetal - metalMap) * skinArea + metalMap;
        float metalness = (actor::heroSkinArtMetal() - metalSkin) * artAmount + metalSkin;
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = actor::vertexColorTinted(color, i) * wet.darkening(metalness);

        // Roughness: the detail sets' over the map, less in the cavities, plus the skin's;
        // the skin's own where the mask covers (kept by row 20's x), the art's offset over it.
        float cavity = 1.0 - mat(CavityMapRoughnessBlend) * sampleMap(actor::cavityMap, uvs.cavity).x;
        float rough = mat(SkinRoughness) + cavity * nn.sets.roughness(sampleMap(roughness, px.uv0.xy).x);
        float toSkin = (skinSurface.y - rough) * skinArea;
        float roughSkin = (toSkin + rough) - shade * toSkin;
        float roughArt = (saturate(toSigned(skinSurface.w) + roughSkin) - roughSkin) * artAmount + roughSkin;

        // Emission: the mask leaning to the skin's glow.
        float toneMax = max(max(tone.x, tone.y), tone.z);
        float skinGlow = (((skinMask.x * skinMask.z) * (1.0 / max(toneMax, kSkinToneMin))) *
                          (1.0 - actor::heroSkin().w)) *
                         actor::heroSkin().z;
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy;
        float emMask = sampleMap(emissiveMaskMap, uvEm).x;

        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathHold());
        float3 highlight = actor::highlight(dot(v, normalize(px.geomNormal)));

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = lerp(roughArt, kIgcSkinBloodRoughness, nn.cover) * wet.smoothing(metalness);
        s.metal = boostedMetal(metalness);
        s.ao = mat(AOMultiplier) * saturate(sampleMap(ao, uv.b.zw).x + mat(SkinAOAdd));
        s.viewNormal = mul(nn.bloodNormal, nn.tbn);
        s.emission = actor::emitted(highlight, (emMask + hit.emission()) + (skinGlow - emMask) * skinArea);
        s.visible = fadeKept(i);
        s.alpha = albedoMap.w;
        return s;
    }
};
