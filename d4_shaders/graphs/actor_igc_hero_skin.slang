// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `IGC_hero_opaque_subsurface_pbr_bloodLerp`: the hero's skin tone, recolour and body
// art under the IGC program's procedural blood (or masked normal map), without frost,
// the actor's blood or the emissive colour.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// The IGC sets: metal and albedo (the blood's flow) in TEXCOORD12, the normal and the
/// skin's mask in 13, the translucency and the distortion in 14, the normal mask and AO
/// in 15, the subsurface mask and the masked normal in 16, the detail sets in 17 and
/// 18.zw, the dye mask in 18.xy, the cavity map in 19.
public struct IgcHeroSkinLayout : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        u.metal = i.texcoord12().xy;
        u.albedo = i.texcoord12().zw;
        u.normal = i.texcoord13().xy;
        u.translucency = i.texcoord14().xy;
        u.ao = i.texcoord15().zw;
        u.subsurface = i.texcoord16().xy;
        return u;
    }
};

public struct IgcHeroSkinBlood : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float4 tc12 = i.texcoord12(), tc15 = i.texcoord15(), tc16 = i.texcoord16(), tc17 = i.texcoord17(),
               tc18 = i.texcoord18();
        IgcPbrUvs uv = igcPbrUvs(float4(tc12.xy, tc16.zw), float4(tc12.zw, tc15.zw), float4(i.texcoord13().xy, tc17.xy),
                                 float4(tc17.zw, tc18.zw), float4(tc18.xy, i.texcoord14().zw), float4(tc15.xy, 0.0, 0.0));
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        IgcPbrNormals nn = igcPbrNormals(uv, i);
        float3 v = normalize(nn.viewDir);

        // The skin tone: the ramp at the mask's place, where the subsurface mask is.
        float subsurface = sampleMap(tex145, tc16.xy).x;
        float3 skinMask = sampleMap(tex228, i.texcoord13().zw).xyz;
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
        float4 art = sampleMap(tex230, uv0.xy);
        float artAmount = actor::heroSkin().y * (mat(IsBodyMaterial) > 0.5 ? 0.0 : art.w);
        color = lerp(color, art.xyz, artAmount);
        color = float3(color.x + (actor::kBloodRed - color.x) * nn.cover, color.y - color.y * nn.cover,
                       color.z - color.z * nn.cover);

        actor::HitFlash hit = actor::HitFlash(nn.flash, viewPos);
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
        float cavity = 1.0 - mat(CavityMapRoughnessBlend) * sampleMap(tex120, i.texcoord19().xy).x;
        float rough = mat(SkinRoughness) + cavity * nn.sets.roughness(sampleMap(roughness, uv0.xy).x);
        float toSkin = (skinSurface.y - rough) * skinArea;
        float roughSkin = (toSkin + rough) - shade * toSkin;
        float roughArt = (saturate((skinSurface.w * 2.0 - 1.0) + roughSkin) - roughSkin) * artAmount + roughSkin;

        // Emission: the mask leaning to the skin's glow.
        float toneMax = max(max(tone.x, tone.y), tone.z);
        float skinGlow = (((skinMask.x * skinMask.z) * (1.0 / max(toneMax, 0.100000001))) * (1.0 - actor::heroSkin().w)) *
                         actor::heroSkin().z;
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy;
        float emMask = sampleMap(tex86, uvEm).x;

        float death = actor::deathDarken(mat(DeathDarkenDuration), gActor[59].x);
        float3 highlight = actor::highlight(dot(v, normalize(geomNormal)));

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = lerp(roughArt, 0.100000001, nn.cover) * wet.smoothing(metalness);
        s.metal = boostedMetal(metalness);
        s.ao = mat(AOMultiplier) * saturate(sampleMap(ao, uv.b.zw).x + mat(SkinAOAdd));
        s.viewNormal = mul(nn.bloodNormal, nn.tbn);
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (emMask + hit.emission()) + (skinGlow - emMask) * skinArea) /
                     readExposure(tex151, exposureSampler);
        s.visible = fadeKept(i);
        s.alpha = albedoMap.w;
        return s;
    }
};
