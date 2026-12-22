// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' armour hair (`hero_armorHair`, `hero_armorHair_store_high`): the hero
// hair's lighting over the albedo, dyed as the armour is.

#include "prelude.slangh"

/// Where an armour hair program's maps sit, and what it makes of them.
public interface IArmorHairLayout
{
    static float2 normalUv(Interpolants i);
    static float2 albedoUv(Interpolants i);
    static float2 dyeRampUv(Interpolants i);
    static float2 dyeMaskUv(Interpolants i);
    static float2 emissiveMaskUv(Interpolants i);
    static float2 emissiveUv(Interpolants i);
    /// The undyed colour.
    static float3 color(float4 albedoMap);
    static float roughnessMap(Interpolants i);
    /// The edge mask, from the view's facing.
    static float edge(float facing);
    static float3 strand(float3 normal, float4 tangent, float3 bitangent, Interpolants i);
}

struct ArmorHairPlainUvs
{
    float2 noise, normal, emissiveMask, dyeMask, dyeRamp, flow, emissive;
    [ForceInline] __init(Interpolants i)
    {
        noise = i.texcoord11().zw;
        normal = i.texcoord12().xy;
        emissiveMask = i.texcoord14().zw;
        split(i.texcoord15(), dyeMask, dyeRamp);
        flow = i.texcoord16().xy;
        emissive = i.texcoord17().xy;
    }
};

/// `hero_armorHair`: the albedo map squared; no roughness map; the edge mask's amount
/// fixed as `_uv2Color`'s; strands along the first UV's screen-space bitangent.
public struct ArmorHairPlain : IArmorHairLayout
{
    public static float2 normalUv(Interpolants i) { return ArmorHairPlainUvs(i).normal; }
    public static float2 albedoUv(Interpolants i) { return actor::PixelLayout.uv0(i).xy; }
    public static float2 dyeRampUv(Interpolants i) { return ArmorHairPlainUvs(i).dyeRamp; }
    public static float2 dyeMaskUv(Interpolants i) { return ArmorHairPlainUvs(i).dyeMask; }
    public static float2 emissiveMaskUv(Interpolants i) { return ArmorHairPlainUvs(i).emissiveMask; }
    public static float2 emissiveUv(Interpolants i) { return ArmorHairPlainUvs(i).emissive; }
    public static float3 color(float4 albedoMap) { return albedoMap.xyz * albedoMap.xyz; }
    public static float roughnessMap(Interpolants i) { return 0.0; }
    public static float edge(float facing) { return saturate(facing * kHairEdgeSharpness); }
    public static float3 strand(float3 normal, float4 tangent, float3 bitangent, Interpolants i)
    {
        ArmorHairPlainUvs uv = ArmorHairPlainUvs(i);
        return hairScreenStrand(hairStrandWeights(uv.noise, uv.flow), normal, tangent, i);
    }
};

struct ArmorHairStoreUvs
{
    float2 albedo, noise, normal, emissiveMask, dyeMask, dyeRamp, flow, emissive, roughness;
    [ForceInline] __init(Interpolants i)
    {
        albedo = i.texcoord11().zw;
        split(i.texcoord12(), noise, normal);
        split(i.texcoord13(), emissiveMask, dyeMask);
        split(i.texcoord14(), dyeRamp, flow);
        split(i.texcoord15(), emissive, roughness);
    }
};

/// `hero_armorHair_store_high`: the albedo as it is, or, as "Albedo is Mask" says, its red
/// the gradient from the material's root to middle to tip colours; a roughness map; the
/// edge mask's amount the material's; strands along the tangent frame.
public struct ArmorHairStore : IArmorHairLayout
{
    public static float2 normalUv(Interpolants i) { return ArmorHairStoreUvs(i).normal; }
    public static float2 albedoUv(Interpolants i) { return ArmorHairStoreUvs(i).albedo; }
    public static float2 dyeRampUv(Interpolants i) { return ArmorHairStoreUvs(i).dyeRamp; }
    public static float2 dyeMaskUv(Interpolants i) { return ArmorHairStoreUvs(i).dyeMask; }
    public static float2 emissiveMaskUv(Interpolants i) { return ArmorHairStoreUvs(i).emissiveMask; }
    public static float2 emissiveUv(Interpolants i) { return ArmorHairStoreUvs(i).emissive; }
    public static float3 color(float4 albedoMap)
    {
        float grad = albedoMap.x;
        float3 c = lerp(mat(HairRootColor).xyz, mat(HairMidColor).xyz, smoothCurve(saturate(grad * 2.0)));
        c = lerp(c, mat(HairTipColor).xyz, smoothCurve(saturate((clamp(grad, 0.5, 1.0) - 0.5) * 2.0)));
        return matOn(AlbedoIsMask) ? c : albedoMap.xyz;
    }
    public static float roughnessMap(Interpolants i) { return sampleMap(roughness, ArmorHairStoreUvs(i).roughness).x; }
    public static float edge(float facing) { return saturate(facing / mat(HairEdgeMaskingAmount)); }
    public static float3 strand(float3 normal, float4 tangent, float3 bitangent, Interpolants i)
    {
        ArmorHairStoreUvs uv = ArmorHairStoreUvs(i);
        float2 w = hairStrandWeights(uv.noise, uv.flow);
        return w.x * tangent.xyz + bitangent * w.y;
    }
};

struct HeroArmorHairUvs
{
    float vertexMask;
    float2 ao;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord10().z;
        ao = i.texcoord11().xy;
    }
};

/// The armour hair: the hero hair, its colour dyed by the dye mask's channel along the
/// dye texture's ramp, the roughness by the dye's offset; no death darkening.
public struct HeroArmorHair<D : IHeroDissolve, V : IClipVolume, L : IArmorHairLayout> : actor::IHairGraph
{
    /// The hair before its coverage: whole.
    public static actor::Hair whole(Interpolants i)
    {
        HeroArmorHairUvs uv = HeroArmorHairUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float4 tangent = i.viewTangent();

        float2 baseRaw = sampleMap(normal, L.normalUv(i)).xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = normalZ(baseXy);
        float3 bitangent = cross(px.geomNormal, tangent.xyz) * tangent.w;
        float3x3 tbn = float3x3(tangent.xyz, bitangent, px.geomNormal);
        float3 viewNormal = mul(float3(baseXy, baseZ), tbn);

        actor::HitFlash hit = px.hit(viewNormal);

        actor::Blood blood = actor::Blood(actor::hairBloodMap, px.objectPos, mat(BloodinessBias), mat(BloodColor).w);
        actor::Rim rim = actor::Rim(px.glow(viewNormal));

        // The dye: the channel's ramp of three colours along the dye texture's red.
        float4 albedoMap = sampleMap(albedo, L.albedoUv(i));
        float3 color = L.color(albedoMap);
        float rough = hairRoughness(L.roughnessMap(i));
        float ramp = sampleMap(dyeRampMap, L.dyeRampUv(i)).x;
        float dyeMask = sampleMap(dyeMaskMap, L.dyeMaskUv(i)).x;
        actor::applyDye(dyeMask, ramp, color, rough);

        float emMask = sampleMap(emissiveMaskMap, L.emissiveMaskUv(i)).x;
        color = lerp(color, hairEmissiveColor(L.emissiveUv(i)), mat(HairEmissiveColorLerp) * emMask);
        color = blood.albedo(color);
        color = rim.over(color);
        color = hit.over(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        float ao = sampleMap(ao, uv.ao).x;
        actor::Frost frost = actor::Frost(hairFrost(px.objectPos, px.uv0.xy, ao, uv.vertexMask));
        color = frost.albedo(wet.hairDarkened(color));
        float3 highlight = actor::highlight(dot(px.viewVec, normalize(px.geomNormal)));
        float roughWet = wet.hairSmoothed(blood.roughness(rough));
        float emissive = ((mat(HairEmissiveTextureMultiplier) * emMask) * mat(HairEmissiveMultiplier)) *
                         blood.emissionScale();

        actor::Hair h;
        h.surface.albedo = actor::highlighted(color, highlight);
        h.surface.roughness = frost.roughness(roughWet);
        h.surface.metal = 0.0;
        h.surface.ao = mat(AOMultiplier) * ao;
        h.surface.viewNormal = mul(frost.normalFromRaw(baseRaw, baseXy, baseZ, px.objectPos), tbn);
        h.surface.emission = actor::emitted(highlight, (emissive + rim.glow) + hit.emission());
        h.surface.visible = true;
        h.surface.alpha = 1.0;
        h.strand = L.strand(normalize(h.surface.viewNormal), tangent, bitangent, i);
        h.shading = hairShading(hairReflectance());
        h.shift = actor::hairShift();
        return h;
    }

    /// The albedo's alpha times the vertex colour's red.
    public static float coverage(Interpolants i) { return sampleMap(albedo, L.albedoUv(i)).w * i.color0().x; }

    public static actor::Hair evaluate(Interpolants i)
    {
        actor::Hair h = whole(i);
        actor::Pixel px = actor::Pixel(i);
        float a = V.apply(D.alpha(coverage(i), actor::boundsAngle(px.objectPos), i), i);
        float edge = L.edge(abs(dot(px.viewDir, px.geomNormal)));
        h.surface.alpha = hairDither((a * edge) * mat(AlphaBrightnessGlobal), i.position().xy);
        return h;
    }
};

struct MonsterHairUvs
{
    float vertexMask;
    float2 ao, noise, normal;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord10().z;
        split(i.texcoord11(), ao, noise);
        normal = i.texcoord12().xy;
    }
};

/// `monster_hair`: an NPC's hair (the material's or the dyes' colours, a noise for the
/// strands, frost) with blood and the hit flash; no emission and no roughness map;
/// strands along the first UV's screen-space bitangent.
public struct MonsterHair : actor::IHairGraph
{
    public static actor::Hair evaluate(Interpolants i)
    {
        MonsterHairUvs uv = MonsterHairUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float4 tangent = i.viewTangent();

        float2 baseRaw = sampleMap(normal, uv.normal).xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = normalZ(baseXy);
        float3 bitangent = cross(px.geomNormal, tangent.xyz) * tangent.w;
        float3x3 tbn = float3x3(tangent.xyz, bitangent, px.geomNormal);
        float3 viewNormal = mul(float3(baseXy, baseZ), tbn);

        actor::HitFlash hit = px.hit(viewNormal);

        float ao = sampleMap(ao, uv.ao).x;
        actor::Frost frost = actor::Frost(hairFrost(px.objectPos, px.uv0.xy, ao, uv.vertexMask));
        actor::Blood blood = px.blood();
        float height = actor::boundsHeight(px.objectPos);
        float overWeight = actor::rimOverrideWeight(actor::rimShape(normalize(viewNormal), height), height);

        float grad = sampleMap(actor::hairGradientMap, px.uv0.xy).x;
        float3 hair = lerp(npcHairColor(0u, mat(HairRootColor).xyz), npcHairColor(2u, mat(HairMidColor).xyz),
                           smoothCurve(saturate(grad * 2.0)));
        hair = lerp(hair, npcHairColor(1u, mat(HairTipColor).xyz), smoothCurve(saturate((grad - 0.5) * 2.0)));
        float4 albedoMap = sampleMap(albedo, px.uv0.xy);
        float3 color = blood.albedo(albedoMap.xyz * hair);
        color = lerp(color, actor::overrideColor().xyz, overWeight);
        color = hit.over(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = frost.albedo(wet.hairDarkened(color));
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());
        float3 highlight = actor::highlight(dot(px.viewVec, normalize(px.geomNormal)));
        float noise = hairNoise(uv.noise);

        actor::Hair h;
        h.surface.albedo = actor::darkenAndHighlight(color, death, highlight);
        h.surface.roughness = frost.roughness(wet.hairSmoothed(blood.roughness(hairRoughness(0.0))));
        h.surface.metal = 0.0;
        h.surface.ao = mat(AOMultiplier) * ao;
        h.surface.viewNormal = mul(frost.normalFromRaw(baseRaw, baseXy, baseZ, px.objectPos), tbn);
        h.surface.emission = 0.0;
        h.surface.visible = true;
        h.surface.alpha = hairDither((albedoMap.w * i.color0().x) *
                                     saturate(abs(dot(px.viewDir, px.geomNormal)) * kHairEdgeSharpness),
                                         i.position().xy);
        h.strand = hairScreenStrand(hairStrandWeightsUnflowed(noise), normalize(h.surface.viewNormal), tangent, i);
        h.shading = hairShading(hairReflectance());
        h.shift = actor::hairShift();
        return h;
    }
};
