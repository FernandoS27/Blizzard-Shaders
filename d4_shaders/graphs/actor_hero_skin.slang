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
float3 d4HeroSkinTone(uint k) { return gActor[21 + k].xyz; }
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
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvC = i.texcoord15(), uvD = i.texcoord16();
        float vertexMask = i.texcoord11().z;

        // Which of three detail sets the dye mask's channel takes (CBAppearance 14..15).
        uint set = uint(d4DetailSetOfChannel(d4DyeChannel(d4Sample(tex54, uvD.zw).x)));
        float d1 = set == 1u ? 1.0 : 0.0, d2 = set == 2u ? 1.0 : 0.0, d3 = set == 3u ? 1.0 : 0.0;

        // Normal: the base map, then each detail set's map laid over it.
        float2 n1 = d4Sample(tex212, uvC.xy).xy * 2.0 - 1.0;
        float2 n2 = d4Sample(tex213, uvC.zw).xy * 2.0 - 1.0;
        float2 n3 = d4Sample(tex214, uvD.xy).xy * 2.0 - 1.0;
        float2 nb = d4Sample(normal, uv.normal).xy * 2.0 - 1.0;
        float z1 = (sqrt(max(1.0 - n1.x * n1.x - n1.y * n1.y, 0.0)) - 1.0) * d1 + 1.0;
        float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));
        float z2 = (sqrt(max(1.0 - n2.x * n2.x - n2.y * n2.y, 0.0)) - 1.0) * d2 + 1.0;
        float k1 = d1 * mat(NormalIntensityDetailMap1);
        float3 a = float3(nb.x * z1 + k1 * n1.x * zb, nb.y * z1 + k1 * n1.y * zb, zb * z1);
        float ra = rsqrt(dot(a, a));
        float za = ra * a.z;
        float z3 = (sqrt(max(1.0 - n3.x * n3.x - n3.y * n3.y, 0.0)) - 1.0) * d3 + 1.0;
        float k2 = d2 * mat(NormalIntensityDetailMap2);
        float3 b = float3((ra * z2) * a.x + k2 * n2.x * za, (ra * z2) * a.y + k2 * n2.y * za, za * z2);
        float rb = rsqrt(dot(b, b));
        float zb2 = rb * b.z;
        float k3 = mat(NormalIntensityDetailMap3) * d3;
        float3 c = float3((rb * z3) * b.x + k3 * n3.x * zb2, (rb * z3) * b.y + k3 * n3.y * zb2, zb2 * z3);
        float3 n = rsqrt(dot(c, c)) * c;

        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(n, tbn);
        float3 vd = normalize(-p);
        float gDotV = dot(normalize(vd), normalize(g));

        // The hit flash's fresnel, the mapped normal leaning the geometric one by the influence.
        float3 hn = float3(nv.z * g.x + nv.x * g.z, nv.z * g.y + nv.y * g.z, nv.z * g.z);
        float3 flashN = (normalize(hn) - g) * mat(HitFlashNormalMapInfluence) + g;
        float flash = saturate(exp2(log2(abs(dot(vd, flashN))) * mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));

        // The skin tone: the ramp at the mask's place, where the subsurface mask is.
        float subsurface = d4Sample(tex145, uv.subsurface).x;
        float3 skinMask = d4Sample(tex228, i.texcoord14().zw).xyz;
        float tonePos = skinMask.y * subsurface;
        float t2 = tonePos * 2.0;
        float3 tone;
        if (tonePos > 0.5)
            tone = lerp(d4HeroSkinTone(1), d4HeroSkinTone(2), t2 - 1.0);
        else
            tone = lerp(d4HeroSkinTone(0), d4HeroSkinTone(1), t2);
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
        float emFresnel = d4ActorFresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float emMap = d4Sample(tex201, uv.emissive).x * (mat(FresnelInverseEmissive) * (emFresnel * -2.0 + 1.0) + emFresnel);
        float2 uvColor = mat(EmissiveColorTextureUV) == 1.0 ? float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2))
                                                            : uv.emissiveColor;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? d4Sample(tex11, d4MatTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;
        color = lerp(color, emColor, mask * mat(EmissiveColorLerp) + emMap);

        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        color = lerp(color, mat(BloodColor).xyz, blood);
        float height = d4BoundsHeight(obj);
        float glow = d4ActorRimGlow(normalize(nv), height);
        float4 over = d4ActorOverrideColor();
        color = lerp(color, over.xyz, over.w * glow);

        float4 hf = d4HitFlash();
        float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, flash))) * hf.y)) * hf.x;
        float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        float tintWeight = exp2(log2(saturate(d4HitFlashByMode(d4HitFlashTintShape().y, flash))) * hf.y);
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
        float proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
        color = proximity * ((tinted - color) + (flashColor - tinted) * saturate(flashBoosted)) + color;

        // Metal: the skin's where the mask covers (less by the mask's blue), the art's over it.
        float4 skinSurface = d4HeroSkinSurface();
        float metalMap = d4Sample(metal, uv.metal).x;
        float skinMetal = skinSurface.z * ((skinMask.z - 1.0) * d4HeroSkin().w + 1.0);
        float metalSkin = (skinMetal - metalMap) * skinArea + metalMap;
        float metalArt = (d4HeroSkinArtMetal() - metalSkin) * artAmount + metalSkin;
        float metalness = metalArt - metalArt * blood;
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        color = color * ((saturate(0.600000024 - metalness * 0.180000007) * -0.649999976) * wet + 1.0);

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow,
        // off the subsurface.
        float ao = saturate(d4Sample(ao, uv.ao).x + mat(SkinAOAdd));
        float frostLow = saturate((vertexMask - 0.100000001) * 2.0);
        float frostHigh = exp2(log2(saturate((saturate(vertexMask) - 0.349999994) * 2.0)) * 5.0);
        float frostFine = frostLow * d4Sample(tex46, obj.xy * 1.25).x;
        float frostCoarse = d4Sample(tex46, obj.xy * 2.5).x *
                            saturate(saturate(1.0 - exp2(log2(ao) * 15.0)) * frostHigh + frostHigh);
        float frostBase = d4Sample(tex46, mad(uv0.xy, 2.0, d4FrostScroll())).x;
        float frost = (saturate(frostBase * (frostCoarse + frostLow * 0.699999988 * (frostFine * frostFine)) *
                                saturate(exp2(log2(d4BoundsAt(obj, 2) * 1.25) * 10.0))) *
                       (1.0 - subsurface)) *
                      d4ActorSurfaceState().y;
        float2 ice = d4Sample(tex49, obj.xy * 3.0).xy;
        float2 iceN = ice * 2.0 - 1.0;
        float3 nf = float3(frost * ((-0.200000003 - n.x) + ice.x * 0.400000006) + n.x,
                           frost * ((-0.200000003 - n.y) + ice.y * 0.400000006) + n.y,
                           frost * ((1.0 - n.z) + (sqrt(max(1.0 - iceN.x * iceN.x - iceN.y * iceN.y, 0.0)) - 1.0) * 0.200000003) + n.z);
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - gDotV) * mat(ChrHighlightFresnelPower));
        color = lerp(color, float3(0.267358005, 0.363604009, 0.388909996), frost);

        // Roughness: the detail sets' over the map, less in the cavities, plus the skin's;
        // the skin's own where the mask covers (kept by row 20's x), the art's offset over it.
        float roughDetail = (((d4Sample(tex218, uvC.xy).x * 2.0 - 1.0) * d1) * mat(RoughnessIntensityDetailMap1) +
                             ((d4Sample(tex219, uvC.zw).x * 2.0 - 1.0) * d2) * mat(RoughnessIntensityDetailMap2)) +
                            ((d4Sample(tex220, uvD.xy).x * 2.0 - 1.0) * d3) * mat(RoughnessIntensityDetailMap3);
        float cavity = 1.0 - mat(CavityMapRoughnessBlend) * d4Sample(tex120, i.texcoord17().xy).x;
        float rough = mat(SkinRoughness) + cavity * saturate(roughDetail + d4Sample(roughness, uv0.xy).x);
        float toSkin = (skinSurface.y - rough) * skinArea;
        float roughSkin = (toSkin + rough) - shade * toSkin;
        float roughArt = (saturate((skinSurface.w * 2.0 - 1.0) + roughSkin) - roughSkin) * artAmount + roughSkin;
        float roughWet = lerp(roughArt, 0.100000001, blood) * (wet * (metalness * 0.108000003 - 0.360000014) + 1.0);
        float metalSat = saturate(metalness * 1.20000005);

        D4ActorSurface s;
        s.albedo = mad(0.25, highlight, color);
        s.roughness = lerp(roughWet, 0.800000012, frost);
        s.metal = metalSat - metalSat * frost;
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nf, tbn);
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (proximity * flashBoosted + glow) +
                             ((mat(EmissiveTextureMultiplier) * (emMap + mask)) * mat(EmissiveMultiplier)) *
                                 (1.0 - clamp(blood, 0.0, 1.0) * 0.920000017)) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = i.color0().x >= d4DitherThreshold(i.position().xy);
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
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvC = float4(i.texcoord14().zw, i.texcoord15().xy), uvD = float4(i.texcoord15().zw, i.texcoord16().xy);
        float vertexMask = i.texcoord11().z;

        // Which of three detail sets the dye mask's channel takes (CBAppearance 14..15).
        uint set = uint(d4DetailSetOfChannel(d4DyeChannel(d4Sample(tex54, uvD.zw).x)));
        float d1 = set == 1u ? 1.0 : 0.0, d2 = set == 2u ? 1.0 : 0.0, d3 = set == 3u ? 1.0 : 0.0;

        // Normal: the base map, then each detail set's map laid over it.
        float2 n1 = d4Sample(tex212, uvC.xy).xy * 2.0 - 1.0;
        float2 n2 = d4Sample(tex213, uvC.zw).xy * 2.0 - 1.0;
        float2 n3 = d4Sample(tex214, uvD.xy).xy * 2.0 - 1.0;
        float2 nb = d4Sample(normal, uv.normal).xy * 2.0 - 1.0;
        float z1 = (sqrt(max(1.0 - n1.x * n1.x - n1.y * n1.y, 0.0)) - 1.0) * d1 + 1.0;
        float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));
        float z2 = (sqrt(max(1.0 - n2.x * n2.x - n2.y * n2.y, 0.0)) - 1.0) * d2 + 1.0;
        float k1 = d1 * mat(NormalIntensityDetailMap1);
        float3 a = float3(nb.x * z1 + k1 * n1.x * zb, nb.y * z1 + k1 * n1.y * zb, zb * z1);
        float ra = rsqrt(dot(a, a));
        float za = ra * a.z;
        float z3 = (sqrt(max(1.0 - n3.x * n3.x - n3.y * n3.y, 0.0)) - 1.0) * d3 + 1.0;
        float k2 = d2 * mat(NormalIntensityDetailMap2);
        float3 b = float3((ra * z2) * a.x + k2 * n2.x * za, (ra * z2) * a.y + k2 * n2.y * za, za * z2);
        float rb = rsqrt(dot(b, b));
        float zb2 = rb * b.z;
        float k3 = mat(NormalIntensityDetailMap3) * d3;
        float3 c = float3((rb * z3) * b.x + k3 * n3.x * zb2, (rb * z3) * b.y + k3 * n3.y * zb2, zb2 * z3);
        float3 n = rsqrt(dot(c, c)) * c;

        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(n, tbn);

        float ao = d4Sample(ao, uv.ao).x;
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float3 nvn = normalize(nv);
        float nDotV = dot(v, nvn);
        float gDotV = dot(v, normalize(g));

        // The hit flash's fresnel, the mapped normal leaning the geometric one by the influence.
        float3 hn = float3(nv.z * g.x + nv.x * g.z, nv.z * g.y + nv.y * g.z, nv.z * g.z);
        float3 flashN = (normalize(hn) - g) * mat(HitFlashNormalMapInfluence) + g;
        float flash = saturate(exp2(log2(abs(dot(vd, flashN))) * mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow,
        // off the subsurface.
        float subsurface = d4Sample(tex145, uv.subsurface).x;
        float frostLow = saturate((vertexMask - 0.100000001) * 2.0);
        float frostHigh = exp2(log2(saturate((saturate(vertexMask) - 0.349999994) * 2.0)) * 5.0);
        float frostFine = frostLow * d4Sample(tex46, obj.xy * 1.25).x;
        float frostCoarse = d4Sample(tex46, obj.xy * 2.5).x *
                            saturate(saturate(1.0 - exp2(log2(ao) * 15.0)) * frostHigh + frostHigh);
        float frostBase = d4Sample(tex46, mad(uv0.xy, 2.0, d4FrostScroll())).x;
        float frost = (saturate(frostBase * (frostCoarse + frostLow * 0.699999988 * (frostFine * frostFine)) *
                                saturate(exp2(log2(d4BoundsAt(obj, 2) * 1.25) * 10.0))) *
                       (1.0 - subsurface)) *
                      d4ActorSurfaceState().y;
        float2 ice = d4Sample(tex49, obj.xy * 3.0).xy;
        float2 iceN = ice * 2.0 - 1.0;

        // The dye: a ramp coordinate from the dye texture by the material's levels,
        // the channel's ramp of three colours and its roughness offset.
        float4 dyeTex = d4Sample(tex56, uv0.xy);
        float lo = (dyeTex.x - mat(DyeRampLevelsMin)) * 0.5 / (mat(DyeRampLevelsMid) - mat(DyeRampLevelsMin));
        float hi = (dyeTex.x - mat(DyeRampLevelsMid)) * 0.5 / (mat(DyeRampLevelsMax) - mat(DyeRampLevelsMid)) + 0.5;
        float ramp = lerp(lo, hi, dyeTex.x);
        float rough = d4Sample(roughness, uv0.xy).x;
        float3 albedoMap = d4Sample(albedo, uv.albedo).xyz;
        float3 dyed = albedoMap;
        float dyedRough = rough;
        uint channel = (d4Sample(tex54, uvD.zw).x <= 0.0 || !d4DyesOn()) ? 0u
                                                                           : (uint(d4Sample(tex54, uvD.zw).x * 255.0) >> 5) + 1u;
        if (channel != 0u)
        {
            uint dye = channel - 1u;
            uint row = dye * 3u;
            float t2 = ramp * 2.0;
            if (ramp > 0.5)
                dyed = lerp(d4DyeRamp(row + 1u).xyz, d4DyeRamp(row + 2u).xyz, t2 - 1.0);
            else
                dyed = lerp(d4DyeRamp(row).xyz, d4DyeRamp(row + 1u).xyz, t2);
            dyedRough = saturate(d4DyeRoughness(dye) + rough);
        }

        // Emission: the mask (optionally sharpened), the fresnel-weighted map and the colour.
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy;
        float sharpen = min(mat(EmissiveSharpenMiddleValue), mat(EmissiveSharpenWidth));
        float emMask = d4Sample(tex86, uvEm).x;
        float twoSided = mat(FresnelDoubleSided);
        float emFresnel = d4ActorFresnel(gDotV, twoSided, mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float2 uvColor = mat(EmissiveColorTextureUV) == 1.0 ? float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2))
                                                            : uv.emissiveColor;
        float mask = mat(UseSharpen) > 0.5 ? saturate(((sharpen - mat(EmissiveSharpenMiddleValue)) + emMask) / (sharpen * 2.0))
                                           : emMask;
        float emMap = d4Sample(tex201, uv.emissive).x * (mat(FresnelInverseEmissive) * (emFresnel * -2.0 + 1.0) + emFresnel);

        float roughDetail = saturate((((d4Sample(tex218, uvC.xy).x * 2.0 - 1.0) * d1) * mat(RoughnessIntensityDetailMap1) +
                                      ((d4Sample(tex219, uvC.zw).x * 2.0 - 1.0) * d2) * mat(RoughnessIntensityDetailMap2)) +
                                     ((d4Sample(tex220, uvD.xy).x * 2.0 - 1.0) * d3) * mat(RoughnessIntensityDetailMap3) +
                                     dyedRough);
        float3 nf = float3(frost * ((-0.200000003 - n.x) + ice.x * 0.400000006) + n.x,
                           frost * ((-0.200000003 - n.y) + ice.y * 0.400000006) + n.y,
                           frost * ((1.0 - n.z) + (sqrt(max(1.0 - iceN.x * iceN.x - iceN.y * iceN.y, 0.0)) - 1.0) * 0.200000003) + n.z);
        float emLerp = mask * mat(EmissiveColorLerp) + emMap;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? d4Sample(tex11, d4MatTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;
        float3 base = lerp(albedoMap, dyed, mat(UsesDyeOpacityPackedTexture) > 0.5 ? dyeTex.y : 1.0);
        float chrFresnel = ((d4Sample(worldDyeMask, uv0.xy).x *
                             d4ActorFresnel(nDotV, twoSided, mat(FresnelPower), mat(FresnelSlope))) *
                            mat(FresnelStrength)) * roughDetail;
        float3 color = lerp(base, emColor, emLerp);
        color = saturate(color * chrFresnel * mat(CharacterFresnelToggle) + color);
        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        color = lerp(color, mat(BloodColor).xyz, blood);
        float glow = d4ActorRimGlow(nvn, d4BoundsHeight(obj));
        float4 over = d4ActorOverrideColor();
        color = lerp(color, over.xyz, over.w * glow);

        float4 hf = d4HitFlash();
        float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, flash))) * hf.y)) * hf.x;
        float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        float tintWeight = exp2(log2(saturate(d4HitFlashByMode(d4HitFlashTintShape().y, flash))) * hf.y);
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
        float proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
        color = proximity * ((tinted - color) + (flashColor - tinted) * saturate(flashBoosted)) + color;

        float metalMap = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dyeTex.z : d4Sample(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood;
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        color = color * ((saturate(0.600000024 - metalness * 0.180000007) * -0.649999976) * wet + 1.0);
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - gDotV) * mat(ChrHighlightFresnelPower));
        color = lerp(color, float3(0.267358005, 0.363604009, 0.388909996), frost);
        float roughWet = lerp(roughDetail, 0.100000001, blood) * (wet * (metalness * 0.108000003 - 0.360000014) + 1.0);
        float metalSat = saturate(metalness * 1.20000005);

        D4ActorSurface s;
        s.albedo = mad(0.25, highlight, color);
        s.roughness = lerp(roughWet, 0.800000012, frost);
        s.metal = metalSat - metalSat * frost;
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nf, tbn);
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (proximity * flashBoosted + glow) +
                             ((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) *
                                 (1.0 - clamp(blood, 0.0, 1.0) * 0.920000017)) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = i.color0().x >= d4DitherThreshold(i.position().xy);
        s.alpha = d4Sample(albedo, uv.albedo).w;
        return s;
    }
};
