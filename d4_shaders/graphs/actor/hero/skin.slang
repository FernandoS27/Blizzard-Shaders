// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' skin (`hero_opaque_skin` and its alpha test): the hero's detail
// normals over a skin tone the character's colours pick, a recoloured albedo
// shading it, body art over both, and the skin's translucency; and the dyed hero
// surface over a subsurface (`hero_opaque_subsurface`).

#include "prelude.slangh"

/// Metal and albedo in TEXCOORD12, the subsurface mask and AO in 13, the normal in 14,
/// the translucency in 17's zw, the emissive maps in 18.
public struct HeroLayoutSkin : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        split(i.texcoord12(), u.maps.metal, u.maps.albedo);
        split(i.texcoord13(), u.subsurface, u.maps.ao);
        u.maps.normal = i.texcoord14().xy;
        u.translucency = i.texcoord17().zw;
        split(i.texcoord18(), u.maps.emissive, u.maps.emissiveColor);
        return u;
    }
};

struct HeroSkinUvs
{
    float vertexMask;
    float2 skinMask, detail1, detail2, detail3, dyeMask, cavity;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord11().z;
        skinMask = i.texcoord14().zw;
        split(i.texcoord15(), detail1, detail2);
        split(i.texcoord16(), detail3, dyeMask);
        cavity = i.texcoord17().xy;
    }
};

/// The hero's detail normals, frost, blood, wetness, hit flash and highlight over the
/// skin; the emission's mask leans to the skin's glow; frost spares the subsurface.
public struct HeroSkin<D : IHeroDissolve> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        HeroSkinUvs uvs = HeroSkinUvs(i);
        MonsterUvs uv = HeroLayoutSkin.uvs(i);
        actor::Pixel px = actor::Pixel(i);
        float vertexMask = uvs.vertexMask;

        actor::DetailSets sets = actor::DetailSets(uvs.dyeMask, uvs.detail1, uvs.detail2, uvs.detail3);

        // Normal: the base map, then each detail set's map laid over it.
        float3 n = sets.laid(unpackNormal(sampleMap(normal, uv.maps.normal).xy));

        float3 viewNormal = mul(n, px.tbn);
        float gDotV = dot(normalize(px.viewDir), normalize(px.geomNormal));

        // The skin tone: the ramp at the mask's place, where the subsurface mask is.
        float subsurface = sampleMap(subsurfaceMaskMap, uv.subsurface).x;
        float3 skinMask = sampleMap(actor::skinMaskMap, uvs.skinMask).xyz;
        float tonePos = skinMask.y * subsurface;
        float toneT = tonePos * 2.0;
        float3 tone;
        if (tonePos > 0.5)
            tone = lerp(actor::heroSkinTone(1), actor::heroSkinTone(2), toneT - 1.0);
        else
            tone = lerp(actor::heroSkinTone(0), actor::heroSkinTone(1), toneT);
        float skinArea = skinMask.x * subsurface;

        // The albedo recoloured in HSV where the subsurface is; the tone, shaded by the
        // recolour, over it where the mask covers; then the body art.
        float3 albedoMap = sampleMap(albedo, uv.maps.albedo).xyz;
        float4 recolor = actor::skinRecolor();
        float3 recolored = saturate(hsvToRgb(hsvShift(rgbToHsv(albedoMap), recolor.x, recolor.y, recolor.z)) *
                                    recolor.w);
        float3 base = lerp(albedoMap, recolored, subsurface);
        float shade = actor::heroSkin().x;
        float3 color = ((tone - base) + shade * (recolored * tone - tone)) * skinArea + base;
        float4 art = sampleMap(actor::skinArtMap, px.uv0.xy);
        float artAmount = actor::heroSkin().y * (matOn(IsBodyMaterial) ? 0.0 : art.w);
        color = lerp(color, art.xyz, artAmount);

        // Emission: the mask leaning to the skin's glow, the fresnel-weighted map and the colour.
        float toneMax = max(max(tone.x, tone.y), tone.z);
        float skinGlow = (((skinMask.x * skinMask.z) * (1.0 / max(toneMax, kSkinToneMin))) *
                          (1.0 - actor::heroSkin().w)) *
                         actor::heroSkin().z;
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy;
        float emMask = sampleMap(emissiveMaskMap, uvEm).x;
        float mask = (skinGlow - emMask) * skinArea + emMask;
        float emMap = actor::emissiveMap(uv.maps.emissive, gDotV);
        float3 emColor = actor::emissiveColor(px.objectPos, uv.maps.emissiveColor, D4_MATTEX_EMISSIVE);
        color = lerp(color, emColor, mask * mat(EmissiveColorLerp) + emMap);

        actor::Blood blood = px.blood();
        color = blood.albedo(color);
        float height = actor::boundsHeight(px.objectPos);
        actor::Rim rim = actor::Rim(actor::rimGlow(normalize(viewNormal), height));
        color = rim.over(color);

        actor::HitFlash hit = px.hit(viewNormal);
        color = hit.over(color);

        // Metal: the skin's where the mask covers (less by the mask's blue), the art's over it.
        float4 skinSurface = actor::heroSkinSurface();
        float metalMap = sampleMap(metal, uv.maps.metal).x;
        float skinMetal = skinSurface.z * ((skinMask.z - 1.0) * actor::heroSkin().w + 1.0);
        float metalSkin = (skinMetal - metalMap) * skinArea + metalMap;
        float metalArt = (actor::heroSkinArtMetal() - metalSkin) * artAmount + metalSkin;
        float metalness = metalArt - metalArt * blood.cover;
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = color * wet.darkening(metalness);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow,
        // off the subsurface.
        float ao = saturate(sampleMap(ao, uv.maps.ao).x + mat(SkinAOAdd));
        actor::Frost frost =
            actor::Frost((actor::frostCover(vertexMask, ao, px.objectPos, px.uv0.xy) * (1.0 - subsurface)) *
                         actor::surfaceState().y);
        float3 nFrosted = frost.normal(n, px.objectPos);
        float3 highlight = actor::highlight(gDotV);
        color = frost.albedo(color);

        // Roughness: the detail sets' over the map, less in the cavities, plus the skin's;
        // the skin's own where the mask covers (kept by row 20's x), the art's offset over it.
        float cavity = 1.0 - mat(CavityMapRoughnessBlend) * sampleMap(actor::cavityMap, uvs.cavity).x;
        float rough = mat(SkinRoughness) + cavity * sets.roughness(sampleMap(roughness, px.uv0.xy).x);
        float toSkin = (skinSurface.y - rough) * skinArea;
        float roughSkin = (toSkin + rough) - shade * toSkin;
        float roughArt = (saturate(toSigned(skinSurface.w) + roughSkin) - roughSkin) * artAmount + roughSkin;
        float roughWet = blood.roughness(roughArt) * wet.smoothing(metalness);

        actor::Surface s;
        s.albedo = actor::highlighted(color, highlight);
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nFrosted, px.tbn);
        s.emission = actor::emitted(highlight, (hit.emission() + rim.glow) +
                                    ((mat(EmissiveTextureMultiplier) * (emMap + mask)) * mat(EmissiveMultiplier)) *
                                    blood.emissionScale());
        s.visible = fadeKept(i);
        s.alpha = D.alpha(sampleMap(albedo, uv.maps.albedo).w, actor::boundsAngle(px.objectPos), i);
        return s;
    }
};

/// `hero_opaque_subsurface`: metal and albedo in TEXCOORD12, AO and the subsurface mask
/// in 13, the normal in 14's xy, the translucency in 16's zw, the emissive maps in 17.
public struct HeroLayoutSubsurface : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        split(i.texcoord12(), u.maps.metal, u.maps.albedo);
        split(i.texcoord13(), u.maps.ao, u.subsurface);
        u.maps.normal = i.texcoord14().xy;
        u.translucency = i.texcoord16().zw;
        split(i.texcoord17(), u.maps.emissive, u.maps.emissiveColor);
        return u;
    }
};

struct HeroSubsurfaceUvs
{
    float vertexMask;
    float2 detail1, detail2, detail3, dyeMask;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord11().z;
        detail1 = i.texcoord14().zw;
        split(i.texcoord15(), detail2, detail3);
        dyeMask = i.texcoord16().xy;
    }
};

/// The hero's dyed surface over a subsurface: the override colour goes on before the hit
/// flash, the wetness darkens less, the glow (off the unfrosted normal) joins the emission,
/// and frost spares the subsurface.
public struct HeroSubsurface : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        HeroSubsurfaceUvs uvs = HeroSubsurfaceUvs(i);
        MonsterUvs uv = HeroLayoutSubsurface.uvs(i);
        actor::Pixel px = actor::Pixel(i);
        float vertexMask = uvs.vertexMask;

        actor::DetailSets sets = actor::DetailSets(uvs.dyeMask, uvs.detail1, uvs.detail2, uvs.detail3);

        // Normal: the base map, then each detail set's map laid over it.
        float3 n = sets.laid(unpackNormal(sampleMap(normal, uv.maps.normal).xy));

        float3 viewNormal = mul(n, px.tbn);

        float ao = sampleMap(ao, uv.maps.ao).x;
        float3 unitViewNormal = normalize(viewNormal);
        float nDotV = dot(px.viewVec, unitViewNormal);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow,
        // off the subsurface.
        float subsurface = sampleMap(subsurfaceMaskMap, uv.subsurface).x;
        actor::Frost frost =
            actor::Frost((actor::frostCover(vertexMask, ao, px.objectPos, px.uv0.xy) * (1.0 - subsurface)) *
                         actor::surfaceState().y);

        // The dye: a ramp coordinate from the dye texture by the material's levels,
        // the channel's ramp of three colours and its roughness offset.
        float3 albedoMap = sampleMap(albedo, uv.maps.albedo).xyz;
        actor::Dye dye = actor::Dye(px.uv0.xy, sets.mask, albedoMap, sampleMap(roughness, px.uv0.xy).x);

        // Emission: the mask (optionally sharpened), the fresnel-weighted map and the colour.
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy;
        float emMask = sampleMap(emissiveMaskMap, uvEm).x;
        float twoSided = mat(FresnelDoubleSided);
        float mask = actor::emissiveSharpen(emMask);
        actor::Emissive em = actor::Emissive(mask, px, uv.maps);

        float roughDetail = sets.roughness(dye.roughness);
        float3 nFrosted = frost.normal(n, px.objectPos);
        float3 base = dye.over(albedoMap);
        float chrFresnel =
            ((sampleMap(worldDyeMask, px.uv0.xy).x *
              actor::fresnel(nDotV, twoSided, mat(FresnelPower), mat(FresnelSlope))) * mat(FresnelStrength)) *
                           roughDetail;
        float3 color = em.over(base);
        color = saturate(color * chrFresnel * mat(CharacterFresnelToggle) + color);
        actor::Blood blood = px.blood();
        color = blood.albedo(color);
        actor::Rim rim = actor::Rim(actor::rimGlow(unitViewNormal, actor::boundsHeight(px.objectPos)));
        color = rim.over(color);

        actor::HitFlash hit = px.hit(viewNormal);
        color = hit.over(color);

        float metalMap = matOn(UsesDyeOpacityPackedTexture) ? dye.tex.z : sampleMap(metal, uv.maps.metal).x;
        float metalness = metalMap - metalMap * blood.cover;
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = color * wet.darkening(metalness);
        float3 highlight = actor::highlight(px.gDotV);
        color = frost.albedo(color);
        float roughWet = blood.roughness(roughDetail) * wet.smoothing(metalness);

        actor::Surface s;
        s.albedo = actor::highlighted(color, highlight);
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nFrosted, px.tbn);
        s.emission = actor::emitted(highlight, (hit.emission() + rim.glow) + em.term() * blood.emissionScale());
        s.visible = fadeKept(i);
        s.alpha = sampleMap(albedo, uv.maps.albedo).w;
        return s;
    }
};
