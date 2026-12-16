// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' skin (`hero_opaque_skin` and its alpha test): the hero's detail
// normals over a skin tone the character's colours pick, a recoloured albedo
// shading it, body art over both, and the skin's translucency; and the dyed hero
// surface over a subsurface (`hero_opaque_subsurface`).

implementing d4_shaders;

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

/// CBActor 20: how much the recoloured albedo shades the skin tone (x), the body art's
/// strength (y), the skin's glow (z) and how little of the glow and the skin's metal the
/// mask's blue keeps (w) [inferred: the hero's skin choices; writer not traced].
float4 d4HeroSkin() { return gActor[20]; }
/// CBActor 21..23: the skin tone's ramp of three colours [inferred].
float3 d4HeroSkinTone(uint entry) { return gActor[21 + entry].xyz; }
/// CBActor 24: the skin's roughness (y) and metal (z), and the body art's roughness
/// offset (w, 0.5 none) [inferred].
float4 d4HeroSkinSurface() { return gActor[24]; }
/// CBActor 25's x: the body art's metal [inferred].
float d4HeroSkinArtMetal() { return gActor[25].x; }

/// Metal and albedo in TEXCOORD12, the subsurface mask and AO in 13, the normal in 14,
/// the translucency in 17's zw, the emissive maps in 18.
public struct HeroLayoutSkin : IMonsterLayout
{
    public static MonsterUvs uvs(D4Interpolants i)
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
public struct HeroSkin<D : IHeroDissolve> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        MonsterUvs uv = HeroLayoutSkin.uvs(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvC = i.texcoord15(), uvD = i.texcoord16();
        float vertexMask = i.texcoord11().z;

        D4DetailSets sets = D4DetailSets(uvD.zw, uvC.xy, uvC.zw, uvD.xy);

        // Normal: the base map, then each detail set's map laid over it.
        float3 n = sets.laid(d4UnpackNormal(d4Sample(normal, uv.normal).xy));

        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);
        float3 vd = normalize(-p);
        float gDotV = dot(normalize(vd), normalize(g));

        float flash = d4HitFlashFresnel(nv, g, vd);

        // The skin tone: the ramp at the mask's place, where the subsurface mask is.
        float subsurface = d4Sample(tex145, uv.subsurface).x;
        float3 skinMask = d4Sample(tex228, i.texcoord14().zw).xyz;
        float tonePos = skinMask.y * subsurface;
        float toneT = tonePos * 2.0;
        float3 tone;
        if (tonePos > 0.5)
            tone = lerp(d4HeroSkinTone(1), d4HeroSkinTone(2), toneT - 1.0);
        else
            tone = lerp(d4HeroSkinTone(0), d4HeroSkinTone(1), toneT);
        float skinArea = skinMask.x * subsurface;

        // The albedo recoloured in HSV where the subsurface is; the tone, shaded by the
        // recolour, over it where the mask covers; then the body art.
        float3 albedoMap = d4Sample(albedo, uv.albedo).xyz;
        float4 recolor = d4SkinRecolor();
        float3 recolored = saturate(d4HsvToRgb(d4HsvShift(d4RgbToHsv(albedoMap), recolor.x, recolor.y, recolor.z)) * recolor.w);
        float3 base = lerp(albedoMap, recolored, subsurface);
        float shade = d4HeroSkin().x;
        float3 color = ((tone - base) + shade * (recolored * tone - tone)) * skinArea + base;
        float4 art = d4Sample(tex230, uv0.xy);
        float artAmount = d4HeroSkin().y * (mat(IsBodyMaterial) > 0.5 ? 0.0 : art.w);
        color = lerp(color, art.xyz, artAmount);

        // Emission: the mask leaning to the skin's glow, the fresnel-weighted map and the colour.
        float toneMax = max(max(tone.x, tone.y), tone.z);
        float skinGlow = (((skinMask.x * skinMask.z) * (1.0 / max(toneMax, 0.100000001))) * (1.0 - d4HeroSkin().w)) *
                         d4HeroSkin().z;
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy;
        float emMask = d4Sample(tex86, uvEm).x;
        float mask = (skinGlow - emMask) * skinArea + emMask;
        float emMap = d4ActorEmissiveMap(uv.emissive, gDotV);
        float3 emColor = d4ActorEmissiveColor(obj, uv.emissiveColor, D4_MATTEX_EMISSIVE);
        color = lerp(color, emColor, mask * mat(EmissiveColorLerp) + emMap);

        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        color = lerp(color, mat(BloodColor).xyz, blood);
        float height = d4BoundsHeight(obj);
        float glow = d4ActorRimGlow(normalize(nv), height);
        float4 over = d4ActorOverrideColor();
        color = lerp(color, over.xyz, over.w * glow);

        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);
        color = hit.over(color);

        // Metal: the skin's where the mask covers (less by the mask's blue), the art's over it.
        float4 skinSurface = d4HeroSkinSurface();
        float metalMap = d4Sample(metal, uv.metal).x;
        float skinMetal = skinSurface.z * ((skinMask.z - 1.0) * d4HeroSkin().w + 1.0);
        float metalSkin = (skinMetal - metalMap) * skinArea + metalMap;
        float metalArt = (d4HeroSkinArtMetal() - metalSkin) * artAmount + metalSkin;
        float metalness = metalArt - metalArt * blood;
        float wet = d4ActorWetness();
        color = color * d4WetDarkenMonster(metalness, wet);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow,
        // off the subsurface.
        float ao = saturate(d4Sample(ao, uv.ao).x + mat(SkinAOAdd));
        float frost = (d4FrostCover(vertexMask, ao, obj, uv0.xy) * (1.0 - subsurface)) * d4ActorSurfaceState().y;
        float3 nFrosted = d4FrostNormal(n, frost, obj);
        float3 highlight = d4ActorHighlight(gDotV);
        color = d4Frosted(color, frost);

        // Roughness: the detail sets' over the map, less in the cavities, plus the skin's;
        // the skin's own where the mask covers (kept by row 20's x), the art's offset over it.
        float cavity = 1.0 - mat(CavityMapRoughnessBlend) * d4Sample(tex120, i.texcoord17().xy).x;
        float rough = mat(SkinRoughness) + cavity * sets.roughness(d4Sample(roughness, uv0.xy).x);
        float toSkin = (skinSurface.y - rough) * skinArea;
        float roughSkin = (toSkin + rough) - shade * toSkin;
        float roughArt = (saturate((skinSurface.w * 2.0 - 1.0) + roughSkin) - roughSkin) * artAmount + roughSkin;
        float roughWet = d4BloodiedRoughness(roughArt, blood) * d4WetRoughnessMonster(metalness, wet);

        D4ActorSurface s;
        s.albedo = d4Highlighted(color, highlight);
        s.roughness = d4FrostedRoughness(roughWet, frost);
        s.metal = d4FrostedMetal(metalness, frost);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nFrosted, tbn);
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (hit.emission() + glow) +
                             ((mat(EmissiveTextureMultiplier) * (emMap + mask)) * mat(EmissiveMultiplier)) *
                                 d4BloodEmissionScale(blood)) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = d4FadeKept(i);
        s.alpha = D.alpha(d4Sample(albedo, uv.albedo).w, d4BoundsAngle(obj), i);
        return s;
    }
};

/// `hero_opaque_subsurface`: metal and albedo in TEXCOORD12, AO and the subsurface mask
/// in 13, the normal in 14's xy, the translucency in 16's zw, the emissive maps in 17.
public struct HeroLayoutSubsurface : IMonsterLayout
{
    public static MonsterUvs uvs(D4Interpolants i)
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
public struct HeroSubsurface : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        MonsterUvs uv = HeroLayoutSubsurface.uvs(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvC = float4(i.texcoord14().zw, i.texcoord15().xy), uvD = float4(i.texcoord15().zw, i.texcoord16().xy);
        float vertexMask = i.texcoord11().z;

        D4DetailSets sets = D4DetailSets(uvD.zw, uvC.xy, uvC.zw, uvD.xy);

        // Normal: the base map, then each detail set's map laid over it.
        float3 n = sets.laid(d4UnpackNormal(d4Sample(normal, uv.normal).xy));

        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);

        float ao = d4Sample(ao, uv.ao).x;
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float3 nvUnit = normalize(nv);
        float nDotV = dot(v, nvUnit);
        float gDotV = dot(v, normalize(g));

        float flash = d4HitFlashFresnel(nv, g, vd);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow,
        // off the subsurface.
        float subsurface = d4Sample(tex145, uv.subsurface).x;
        float frost = (d4FrostCover(vertexMask, ao, obj, uv0.xy) * (1.0 - subsurface)) * d4ActorSurfaceState().y;

        // The dye: a ramp coordinate from the dye texture by the material's levels,
        // the channel's ramp of three colours and its roughness offset.
        float3 albedoMap = d4Sample(albedo, uv.albedo).xyz;
        D4Dye dye = D4Dye(uv0.xy, sets.mask, albedoMap, d4Sample(roughness, uv0.xy).x);

        // Emission: the mask (optionally sharpened), the fresnel-weighted map and the colour.
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy;
        float emMask = d4Sample(tex86, uvEm).x;
        float twoSided = mat(FresnelDoubleSided);
        float mask = d4EmissiveSharpen(emMask);
        float emMap = d4ActorEmissiveMap(uv.emissive, gDotV);

        float roughDetail = sets.roughness(dye.roughness);
        float3 nFrosted = d4FrostNormal(n, frost, obj);
        float emLerp = mask * mat(EmissiveColorLerp) + emMap;
        float3 emColor = d4ActorEmissiveColor(obj, uv.emissiveColor, D4_MATTEX_EMISSIVE);
        float3 base = dye.over(albedoMap);
        float chrFresnel = ((d4Sample(worldDyeMask, uv0.xy).x *
                             d4ActorFresnel(nDotV, twoSided, mat(FresnelPower), mat(FresnelSlope))) *
                            mat(FresnelStrength)) * roughDetail;
        float3 color = lerp(base, emColor, emLerp);
        color = saturate(color * chrFresnel * mat(CharacterFresnelToggle) + color);
        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        color = lerp(color, mat(BloodColor).xyz, blood);
        float glow = d4ActorRimGlow(nvUnit, d4BoundsHeight(obj));
        float4 over = d4ActorOverrideColor();
        color = lerp(color, over.xyz, over.w * glow);

        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);
        color = hit.over(color);

        float metalMap = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : d4Sample(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood;
        float wet = d4ActorWetness();
        color = color * d4WetDarkenMonster(metalness, wet);
        float3 highlight = d4ActorHighlight(gDotV);
        color = d4Frosted(color, frost);
        float roughWet = d4BloodiedRoughness(roughDetail, blood) * d4WetRoughnessMonster(metalness, wet);

        D4ActorSurface s;
        s.albedo = d4Highlighted(color, highlight);
        s.roughness = d4FrostedRoughness(roughWet, frost);
        s.metal = d4FrostedMetal(metalness, frost);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nFrosted, tbn);
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (hit.emission() + glow) +
                             ((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) *
                                 d4BloodEmissionScale(blood)) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = d4FadeKept(i);
        s.alpha = d4Sample(albedo, uv.albedo).w;
        return s;
    }
};
