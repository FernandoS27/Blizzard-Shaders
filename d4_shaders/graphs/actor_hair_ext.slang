// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' armour hair (`hero_armorHair`, `hero_armorHair_store_high`): the hero
// hair's lighting over the albedo, dyed as the armour is.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// Where an armour hair program's maps sit, and what it makes of them.
public interface IArmorHairLayout
{
    static float2 normalUv(D4Interpolants i);
    static float2 albedoUv(D4Interpolants i);
    static float2 dyeRampUv(D4Interpolants i);
    static float2 dyeMaskUv(D4Interpolants i);
    static float2 emissiveMaskUv(D4Interpolants i);
    static float2 emissiveUv(D4Interpolants i);
    /// The undyed colour.
    static float3 color(float4 albedoMap);
    static float roughnessMap(D4Interpolants i);
    /// The edge mask, from the view's facing.
    static float edge(float facing);
    static float3 strand(float3 normal, float4 tangent, float3 bitangent, D4Interpolants i);
}

/// `hero_armorHair`: the albedo map squared; no roughness map; the edge mask's amount
/// fixed as `_uv2Color`'s; strands along the first UV's screen-space bitangent.
public struct ArmorHairPlain : IArmorHairLayout
{
    public static float2 normalUv(D4Interpolants i) { return i.texcoord12().xy; }
    public static float2 albedoUv(D4Interpolants i) { return i.texcoord8().xy; }
    public static float2 dyeRampUv(D4Interpolants i) { return i.texcoord15().zw; }
    public static float2 dyeMaskUv(D4Interpolants i) { return i.texcoord15().xy; }
    public static float2 emissiveMaskUv(D4Interpolants i) { return i.texcoord14().zw; }
    public static float2 emissiveUv(D4Interpolants i) { return i.texcoord17().xy; }
    public static float3 color(float4 albedoMap) { return albedoMap.xyz * albedoMap.xyz; }
    public static float roughnessMap(D4Interpolants i) { return 0.0; }
    public static float edge(float facing) { return saturate(facing * 10.0); }
    public static float3 strand(float3 normal, float4 tangent, float3 bitangent, D4Interpolants i)
    {
        return NpcHairUv2.strand(hairStrandWeights(i.texcoord11().zw, i.texcoord16().xy), normal, tangent, bitangent, i);
    }
};

/// `hero_armorHair_store_high`: the albedo as it is, or, as "Albedo is Mask" says, its red
/// the gradient from the material's root to middle to tip colours; a roughness map; the
/// edge mask's amount the material's; strands along the tangent frame.
public struct ArmorHairStore : IArmorHairLayout
{
    public static float2 normalUv(D4Interpolants i) { return i.texcoord12().zw; }
    public static float2 albedoUv(D4Interpolants i) { return i.texcoord11().zw; }
    public static float2 dyeRampUv(D4Interpolants i) { return i.texcoord14().xy; }
    public static float2 dyeMaskUv(D4Interpolants i) { return i.texcoord13().zw; }
    public static float2 emissiveMaskUv(D4Interpolants i) { return i.texcoord13().xy; }
    public static float2 emissiveUv(D4Interpolants i) { return i.texcoord15().xy; }
    public static float3 color(float4 albedoMap)
    {
        float grad = albedoMap.x;
        float3 c = lerp(mat(HairRootColor).xyz, mat(HairMidColor).xyz, d4SmoothCurve(saturate(grad * 2.0)));
        c = lerp(c, mat(HairTipColor).xyz, d4SmoothCurve(saturate((clamp(grad, 0.5, 1.0) - 0.5) * 2.0)));
        return mat(AlbedoIsMask) > 0.5 ? c : albedoMap.xyz;
    }
    public static float roughnessMap(D4Interpolants i) { return d4Sample(roughness, i.texcoord15().zw).x; }
    public static float edge(float facing) { return saturate(facing / mat(HairEdgeMaskingAmount)); }
    public static float3 strand(float3 normal, float4 tangent, float3 bitangent, D4Interpolants i)
    {
        float2 w = hairStrandWeights(i.texcoord12().xy, i.texcoord14().zw);
        return w.x * tangent.xyz + bitangent * w.y;
    }
};

/// The armour hair: the hero hair, its colour dyed by the dye mask's channel along the
/// dye texture's ramp, the roughness by the dye's offset; no death darkening.
public struct HeroArmorHair<D : IHeroDissolve, V : IClipVolume, L : IArmorHairLayout> : ID4ActorHairGraph
{
    public static D4ActorHair evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;

        float2 nbRaw = d4Sample(normal, L.normalUv(i)).xy * 2.0;
        float2 nb = nbRaw - 1.0;
        float zb = d4NormalZ(nb);
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(float3(nb, zb), tbn);
        float3 vd = normalize(-p);
        float3 v = normalize(vd);

        float flash = d4HitFlashFresnel(nv, g, vd);
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);

        float blood = d4ActorBlood(tex161, obj, mat(BloodinessBias), mat(BloodColor).w);
        float glow = d4ActorRimGlow(normalize(nv), d4BoundsHeight(obj));

        // The dye: the channel's ramp of three colours along the dye texture's red.
        float4 albedoMap = d4Sample(albedo, L.albedoUv(i));
        float3 color = L.color(albedoMap);
        float rough = hairRoughness(L.roughnessMap(i));
        float ramp = d4Sample(tex56, L.dyeRampUv(i)).x;
        float dyeMask = d4Sample(tex54, L.dyeMaskUv(i)).x;
        d4ApplyDye(dyeMask, ramp, color, rough);

        float emMask = d4Sample(tex86, L.emissiveMaskUv(i)).x;
        color = lerp(color, hairEmissiveColor(L.emissiveUv(i)), mat(HairEmissiveColorLerp) * emMask);
        color = lerp(color, mat(BloodColor).xyz, blood);
        float4 over = d4ActorOverrideColor();
        color = lerp(color, over.xyz, over.w * glow);
        color = hit.over(color);
        float wet = d4ActorWetness();
        float ao = d4Sample(ao, i.texcoord11().xy).x;
        float frost = hairFrost(obj, uv0, ao, i.texcoord10().z);
        color = d4HairWetFrosted(color, wet, frost);
        float3 highlight = d4ActorHighlight(dot(v, normalize(g)));
        float roughWet = d4WetHairRoughness(d4BloodiedRoughness(rough, blood), wet);
        float emissive = ((mat(HairEmissiveTextureMultiplier) * emMask) * mat(HairEmissiveMultiplier)) *
                         d4BloodEmissionScale(blood);

        D4ActorHair h;
        h.surface.albedo = d4Highlighted(color, highlight);
        h.surface.roughness = d4FrostedRoughness(roughWet, frost);
        h.surface.metal = 0.0;
        h.surface.ao = mat(AOMultiplier) * ao;
        h.surface.viewNormal = mul(d4FrostNormalFromRaw(nbRaw, nb, zb, frost, obj), tbn);
        h.surface.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                                 (emissive + glow) + hit.emission()) /
                             d4Exposure(tex151, exposureSampler);
        h.surface.visible = true;
        float a = V.apply(D.alpha(albedoMap.w * i.color0().x, d4BoundsAngle(obj), i), i);
        float edge = L.edge(abs(dot(vd, g)));
        h.surface.alpha = hairDither((a * edge) * mat(AlphaBrightnessGlobal), i.position().xy);
        h.strand = L.strand(normalize(h.surface.viewNormal), t, bitangent, i);
        h.shading = hairShading(hairReflectance());
        h.shift = d4HairShift();
        return h;
    }
};

/// `monster_hair`: an NPC's hair (the material's or the dyes' colours, a noise for the
/// strands, frost) with blood and the hit flash; no emission and no roughness map;
/// strands along the first UV's screen-space bitangent.
public struct MonsterHair : ID4ActorHairGraph
{
    public static D4ActorHair evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;

        float2 nbRaw = d4Sample(normal, i.texcoord12().xy).xy * 2.0;
        float2 nb = nbRaw - 1.0;
        float zb = d4NormalZ(nb);
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(float3(nb, zb), tbn);
        float3 vd = normalize(-p);
        float3 v = normalize(vd);

        float flash = d4HitFlashFresnel(nv, g, vd);
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);

        float ao = d4Sample(ao, i.texcoord11().xy).x;
        float frost = hairFrost(obj, uv0, ao, i.texcoord10().z);
        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        float height = d4BoundsHeight(obj);
        float overWeight = d4RimOverrideWeight(d4RimShape(normalize(nv), height), height);

        float grad = d4Sample(tex96, uv0).x;
        float3 hair = lerp(npcHairColor(0u, mat(HairRootColor).xyz), npcHairColor(2u, mat(HairMidColor).xyz),
                           d4SmoothCurve(saturate(grad * 2.0)));
        hair = lerp(hair, npcHairColor(1u, mat(HairTipColor).xyz), d4SmoothCurve(saturate((grad - 0.5) * 2.0)));
        float4 albedoMap = d4Sample(albedo, uv0);
        float3 color = lerp(albedoMap.xyz * hair, mat(BloodColor).xyz, blood);
        color = lerp(color, d4ActorOverrideColor().xyz, overWeight);
        color = hit.over(color);
        float wet = d4ActorWetness();
        color = d4HairWetFrosted(color, wet, frost);
        float death = d4DeathDarken(mat(DeathDarkenDuration), d4DeathDarkenHeld());
        float3 highlight = d4ActorHighlight(dot(v, normalize(g)));
        float noise = hairNoise(i.texcoord11().zw);

        D4ActorHair h;
        h.surface.albedo = d4DarkenAndHighlight(color, death, highlight);
        h.surface.roughness = d4FrostedRoughness(d4WetHairRoughness(d4BloodiedRoughness(hairRoughness(0.0), blood), wet), frost);
        h.surface.metal = 0.0;
        h.surface.ao = mat(AOMultiplier) * ao;
        h.surface.viewNormal = mul(d4FrostNormalFromRaw(nbRaw, nb, zb, frost, obj), tbn);
        h.surface.emission = 0.0;
        h.surface.visible = true;
        h.surface.alpha = hairDither((albedoMap.w * i.color0().x) * saturate(abs(dot(vd, g)) * 10.0), i.position().xy);
        h.strand = NpcHairUv2.strand(float2(noise + 0.219520003, noise + 1.0), normalize(h.surface.viewNormal), t,
                                     bitangent, i);
        h.shading = hairShading(hairReflectance());
        h.shift = d4HairShift();
        return h;
    }
};
