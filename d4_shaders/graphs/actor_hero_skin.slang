// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' skin (`hero_opaque_skin` and its alpha test): the hero's detail
// normals over a skin tone the character's colours pick, a recoloured albedo
// shading it, body art over both, and the skin's translucency; and the dyed hero
// surface over a subsurface (`hero_opaque_subsurface`).

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
// The CBMatTex row of the emissive colour map's transform (the translator's, as read).
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

// The skin's mask (228: x where the tone covers, y the tone's place on its ramp, z the
// glow and metal's) and the body art (230, its alpha the coverage).
#ifdef D4_VK_BINDINGS
#define D4_SKIN_ROLE(id) \
    [[vk::binding(D4_VK_T_tex##id, 1)]] Texture2D<float4> tex##id : register(D4_T_tex##id);
#else
#define D4_SKIN_ROLE(id) \
    Texture2D<float4> tex##id : register(D4_T_tex##id);
#endif
#ifndef D4_T_tex228
#define D4_T_tex228 t0
#endif
#ifndef D4_T_tex230
#define D4_T_tex230 t0
#endif
D4_SKIN_ROLE(228)
D4_SKIN_ROLE(230)

namespace diablo4::actor
{
/// CBActor 20: how much the recoloured albedo shades the skin tone (x), the body art's
/// strength (y), the skin's glow (z) and how little of the glow and the skin's metal the
/// mask's blue keeps (w) [inferred: the hero's skin choices; writer not traced].
float4 heroSkin() { return gActor[20]; }
/// CBActor 21..23: the skin tone's ramp of three colours [inferred].
float3 heroSkinTone(uint entry) { return gActor[21 + entry].xyz; }
/// CBActor 24: the skin's roughness (y) and metal (z), and the body art's roughness
/// offset (w, 0.5 none) [inferred].
float4 heroSkinSurface() { return gActor[24]; }
/// CBActor 25's x: the body art's metal [inferred].
float heroSkinArtMetal() { return gActor[25].x; }
} // namespace diablo4::actor

/// Metal and albedo in TEXCOORD12, the subsurface mask and AO in 13, the normal in 14,
/// the translucency in 17's zw, the emissive maps in 18.
public struct HeroLayoutSkin : IMonsterLayout
{
    public static MonsterUvs uvs(Interpolants i)
    {
        MonsterUvs u = (MonsterUvs)0;
        u.metal = i.texcoord12().xy;
        u.albedo = i.texcoord12().zw;
        u.subsurface = i.texcoord13().xy;
        u.ao = i.texcoord13().zw;
        u.normal = i.texcoord14().xy;
        u.translucency = i.texcoord17().zw;
        u.emissive = i.texcoord18().xy;
        u.emissiveColor = i.texcoord18().zw;
        return u;
    }
};

/// The hero's detail normals, frost, blood, wetness, hit flash and highlight over the
/// skin; the emission's mask leans to the skin's glow; frost spares the subsurface.
public struct HeroSkin<D : IHeroDissolve> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MonsterUvs uv = HeroLayoutSkin.uvs(i);
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvC = i.texcoord15(), uvD = i.texcoord16();
        float vertexMask = i.texcoord11().z;

        actor::DetailSets sets = actor::DetailSets(uvD.zw, uvC.xy, uvC.zw, uvD.xy);

        // Normal: the base map, then each detail set's map laid over it.
        float3 n = sets.laid(unpackNormal(sampleMap(normal, uv.normal).xy));

        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);
        float3 viewDir = normalize(-viewPos);
        float gDotV = dot(normalize(viewDir), normalize(geomNormal));

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        // The skin tone: the ramp at the mask's place, where the subsurface mask is.
        float subsurface = sampleMap(tex145, uv.subsurface).x;
        float3 skinMask = sampleMap(tex228, i.texcoord14().zw).xyz;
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
        float3 albedoMap = sampleMap(albedo, uv.albedo).xyz;
        float4 recolor = actor::skinRecolor();
        float3 recolored = saturate(hsvToRgb(hsvShift(rgbToHsv(albedoMap), recolor.x, recolor.y, recolor.z)) * recolor.w);
        float3 base = lerp(albedoMap, recolored, subsurface);
        float shade = actor::heroSkin().x;
        float3 color = ((tone - base) + shade * (recolored * tone - tone)) * skinArea + base;
        float4 art = sampleMap(tex230, uv0.xy);
        float artAmount = actor::heroSkin().y * (mat(IsBodyMaterial) > 0.5 ? 0.0 : art.w);
        color = lerp(color, art.xyz, artAmount);

        // Emission: the mask leaning to the skin's glow, the fresnel-weighted map and the colour.
        float toneMax = max(max(tone.x, tone.y), tone.z);
        float skinGlow = (((skinMask.x * skinMask.z) * (1.0 / max(toneMax, 0.100000001))) * (1.0 - actor::heroSkin().w)) *
                         actor::heroSkin().z;
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy;
        float emMask = sampleMap(tex86, uvEm).x;
        float mask = (skinGlow - emMask) * skinArea + emMask;
        float emMap = actor::emissiveMap(uv.emissive, gDotV);
        float3 emColor = actor::emissiveColor(objectPos, uv.emissiveColor, D4_MATTEX_EMISSIVE);
        color = lerp(color, emColor, mask * mat(EmissiveColorLerp) + emMap);

        actor::Blood blood = actor::Blood(tex159, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        color = blood.albedo(color);
        float height = actor::boundsHeight(objectPos);
        float glow = actor::rimGlow(normalize(viewNormal), height);
        float4 over = actor::overrideColor();
        color = lerp(color, over.xyz, over.w * glow);

        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        color = hit.over(color);

        // Metal: the skin's where the mask covers (less by the mask's blue), the art's over it.
        float4 skinSurface = actor::heroSkinSurface();
        float metalMap = sampleMap(metal, uv.metal).x;
        float skinMetal = skinSurface.z * ((skinMask.z - 1.0) * actor::heroSkin().w + 1.0);
        float metalSkin = (skinMetal - metalMap) * skinArea + metalMap;
        float metalArt = (actor::heroSkinArtMetal() - metalSkin) * artAmount + metalSkin;
        float metalness = metalArt - metalArt * blood.cover;
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = color * wet.darkening(metalness);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow,
        // off the subsurface.
        float ao = saturate(sampleMap(ao, uv.ao).x + mat(SkinAOAdd));
        actor::Frost frost = actor::Frost((actor::frostCover(vertexMask, ao, objectPos, uv0.xy) * (1.0 - subsurface)) * actor::surfaceState().y);
        float3 nFrosted = frost.normal(n, objectPos);
        float3 highlight = actor::highlight(gDotV);
        color = frost.albedo(color);

        // Roughness: the detail sets' over the map, less in the cavities, plus the skin's;
        // the skin's own where the mask covers (kept by row 20's x), the art's offset over it.
        float cavity = 1.0 - mat(CavityMapRoughnessBlend) * sampleMap(tex120, i.texcoord17().xy).x;
        float rough = mat(SkinRoughness) + cavity * sets.roughness(sampleMap(roughness, uv0.xy).x);
        float toSkin = (skinSurface.y - rough) * skinArea;
        float roughSkin = (toSkin + rough) - shade * toSkin;
        float roughArt = (saturate((skinSurface.w * 2.0 - 1.0) + roughSkin) - roughSkin) * artAmount + roughSkin;
        float roughWet = blood.roughness(roughArt) * wet.smoothing(metalness);

        actor::Surface s;
        s.albedo = actor::highlighted(color, highlight);
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nFrosted, tbn);
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (hit.emission() + glow) +
                             ((mat(EmissiveTextureMultiplier) * (emMap + mask)) * mat(EmissiveMultiplier)) *
                                 blood.emissionScale()) /
                     readExposure(tex151, exposureSampler);
        s.visible = fadeKept(i);
        s.alpha = D.alpha(sampleMap(albedo, uv.albedo).w, actor::boundsAngle(objectPos), i);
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
        u.metal = i.texcoord12().xy;
        u.albedo = i.texcoord12().zw;
        u.ao = i.texcoord13().xy;
        u.subsurface = i.texcoord13().zw;
        u.normal = i.texcoord14().xy;
        u.translucency = i.texcoord16().zw;
        u.emissive = i.texcoord17().xy;
        u.emissiveColor = i.texcoord17().zw;
        return u;
    }
};

/// The hero's dyed surface over a subsurface: the override colour goes on before the hit
/// flash, the wetness darkens less, the glow (off the unfrosted normal) joins the emission,
/// and frost spares the subsurface.
public struct HeroSubsurface : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MonsterUvs uv = HeroLayoutSubsurface.uvs(i);
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvC = float4(i.texcoord14().zw, i.texcoord15().xy), uvD = float4(i.texcoord15().zw, i.texcoord16().xy);
        float vertexMask = i.texcoord11().z;

        actor::DetailSets sets = actor::DetailSets(uvD.zw, uvC.xy, uvC.zw, uvD.xy);

        // Normal: the base map, then each detail set's map laid over it.
        float3 n = sets.laid(unpackNormal(sampleMap(normal, uv.normal).xy));

        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float ao = sampleMap(ao, uv.ao).x;
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float3 unitViewNormal = normalize(viewNormal);
        float nDotV = dot(viewVec, unitViewNormal);
        float gDotV = dot(viewVec, normalize(geomNormal));

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow,
        // off the subsurface.
        float subsurface = sampleMap(tex145, uv.subsurface).x;
        actor::Frost frost = actor::Frost((actor::frostCover(vertexMask, ao, objectPos, uv0.xy) * (1.0 - subsurface)) * actor::surfaceState().y);

        // The dye: a ramp coordinate from the dye texture by the material's levels,
        // the channel's ramp of three colours and its roughness offset.
        float3 albedoMap = sampleMap(albedo, uv.albedo).xyz;
        actor::Dye dye = actor::Dye(uv0.xy, sets.mask, albedoMap, sampleMap(roughness, uv0.xy).x);

        // Emission: the mask (optionally sharpened), the fresnel-weighted map and the colour.
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy;
        float emMask = sampleMap(tex86, uvEm).x;
        float twoSided = mat(FresnelDoubleSided);
        float mask = actor::emissiveSharpen(emMask);
        float emMap = actor::emissiveMap(uv.emissive, gDotV);

        float roughDetail = sets.roughness(dye.roughness);
        float3 nFrosted = frost.normal(n, objectPos);
        float emLerp = mask * mat(EmissiveColorLerp) + emMap;
        float3 emColor = actor::emissiveColor(objectPos, uv.emissiveColor, D4_MATTEX_EMISSIVE);
        float3 base = dye.over(albedoMap);
        float chrFresnel = ((sampleMap(worldDyeMask, uv0.xy).x *
                             actor::fresnel(nDotV, twoSided, mat(FresnelPower), mat(FresnelSlope))) *
                            mat(FresnelStrength)) * roughDetail;
        float3 color = lerp(base, emColor, emLerp);
        color = saturate(color * chrFresnel * mat(CharacterFresnelToggle) + color);
        actor::Blood blood = actor::Blood(tex159, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        color = blood.albedo(color);
        float glow = actor::rimGlow(unitViewNormal, actor::boundsHeight(objectPos));
        float4 over = actor::overrideColor();
        color = lerp(color, over.xyz, over.w * glow);

        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        color = hit.over(color);

        float metalMap = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : sampleMap(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood.cover;
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = color * wet.darkening(metalness);
        float3 highlight = actor::highlight(gDotV);
        color = frost.albedo(color);
        float roughWet = blood.roughness(roughDetail) * wet.smoothing(metalness);

        actor::Surface s;
        s.albedo = actor::highlighted(color, highlight);
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nFrosted, tbn);
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (hit.emission() + glow) +
                             ((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) *
                                 blood.emissionScale()) /
                     readExposure(tex151, exposureSampler);
        s.visible = fadeKept(i);
        s.alpha = sampleMap(albedo, uv.albedo).w;
        return s;
    }
};
