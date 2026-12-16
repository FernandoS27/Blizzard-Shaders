// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' armour hair (`hero_armorHair`, `hero_armorHair_store_high`): the hero
// hair's lighting over the albedo, dyed as the armour is.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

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

/// `hero_armorHair`: the albedo map squared; no roughness map; the edge mask's amount
/// fixed as `_uv2Color`'s; strands along the first UV's screen-space bitangent.
public struct ArmorHairPlain : IArmorHairLayout
{
    public static float2 normalUv(Interpolants i) { return i.texcoord12().xy; }
    public static float2 albedoUv(Interpolants i) { return i.texcoord8().xy; }
    public static float2 dyeRampUv(Interpolants i) { return i.texcoord15().zw; }
    public static float2 dyeMaskUv(Interpolants i) { return i.texcoord15().xy; }
    public static float2 emissiveMaskUv(Interpolants i) { return i.texcoord14().zw; }
    public static float2 emissiveUv(Interpolants i) { return i.texcoord17().xy; }
    public static float3 color(float4 albedoMap) { return albedoMap.xyz * albedoMap.xyz; }
    public static float roughnessMap(Interpolants i) { return 0.0; }
    public static float edge(float facing) { return saturate(facing * 10.0); }
    public static float3 strand(float3 normal, float4 tangent, float3 bitangent, Interpolants i)
    {
        return NpcHairUv2.strand(hairStrandWeights(i.texcoord11().zw, i.texcoord16().xy), normal, tangent, bitangent, i);
    }
};

/// `hero_armorHair_store_high`: the albedo as it is, or, as "Albedo is Mask" says, its red
/// the gradient from the material's root to middle to tip colours; a roughness map; the
/// edge mask's amount the material's; strands along the tangent frame.
public struct ArmorHairStore : IArmorHairLayout
{
    public static float2 normalUv(Interpolants i) { return i.texcoord12().zw; }
    public static float2 albedoUv(Interpolants i) { return i.texcoord11().zw; }
    public static float2 dyeRampUv(Interpolants i) { return i.texcoord14().xy; }
    public static float2 dyeMaskUv(Interpolants i) { return i.texcoord13().zw; }
    public static float2 emissiveMaskUv(Interpolants i) { return i.texcoord13().xy; }
    public static float2 emissiveUv(Interpolants i) { return i.texcoord15().xy; }
    public static float3 color(float4 albedoMap)
    {
        float grad = albedoMap.x;
        float3 c = lerp(mat(HairRootColor).xyz, mat(HairMidColor).xyz, smoothCurve(saturate(grad * 2.0)));
        c = lerp(c, mat(HairTipColor).xyz, smoothCurve(saturate((clamp(grad, 0.5, 1.0) - 0.5) * 2.0)));
        return mat(AlbedoIsMask) > 0.5 ? c : albedoMap.xyz;
    }
    public static float roughnessMap(Interpolants i) { return sampleMap(roughness, i.texcoord15().zw).x; }
    public static float edge(float facing) { return saturate(facing / mat(HairEdgeMaskingAmount)); }
    public static float3 strand(float3 normal, float4 tangent, float3 bitangent, Interpolants i)
    {
        float2 w = hairStrandWeights(i.texcoord12().xy, i.texcoord14().zw);
        return w.x * tangent.xyz + bitangent * w.y;
    }
};

/// The armour hair: the hero hair, its colour dyed by the dye mask's channel along the
/// dye texture's ramp, the roughness by the dye's offset; no death darkening.
public struct HeroArmorHair<D : IHeroDissolve, V : IClipVolume, L : IArmorHairLayout> : actor::IHairGraph
{
    public static actor::Hair evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 tangent = i.viewTangent();
        float4 objectPos = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;

        float2 baseRaw = sampleMap(normal, L.normalUv(i)).xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = normalZ(baseXy);
        float3 bitangent = cross(geomNormal, tangent.xyz) * tangent.w;
        float3x3 tbn = float3x3(tangent.xyz, bitangent, geomNormal);
        float3 viewNormal = mul(float3(baseXy, baseZ), tbn);
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);

        actor::Blood blood = actor::Blood(tex161, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        float glow = actor::rimGlow(normalize(viewNormal), actor::boundsHeight(objectPos));

        // The dye: the channel's ramp of three colours along the dye texture's red.
        float4 albedoMap = sampleMap(albedo, L.albedoUv(i));
        float3 color = L.color(albedoMap);
        float rough = hairRoughness(L.roughnessMap(i));
        float ramp = sampleMap(tex56, L.dyeRampUv(i)).x;
        float dyeMask = sampleMap(tex54, L.dyeMaskUv(i)).x;
        actor::applyDye(dyeMask, ramp, color, rough);

        float emMask = sampleMap(tex86, L.emissiveMaskUv(i)).x;
        color = lerp(color, hairEmissiveColor(L.emissiveUv(i)), mat(HairEmissiveColorLerp) * emMask);
        color = blood.albedo(color);
        float4 over = actor::overrideColor();
        color = lerp(color, over.xyz, over.w * glow);
        color = hit.over(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        float ao = sampleMap(ao, i.texcoord11().xy).x;
        actor::Frost frost = actor::Frost(hairFrost(objectPos, uv0, ao, i.texcoord10().z));
        color = frost.albedo(wet.hairDarkened(color));
        float3 highlight = actor::highlight(dot(viewVec, normalize(geomNormal)));
        float roughWet = wet.hairSmoothed(blood.roughness(rough));
        float emissive = ((mat(HairEmissiveTextureMultiplier) * emMask) * mat(HairEmissiveMultiplier)) *
                         blood.emissionScale();

        actor::Hair h;
        h.surface.albedo = actor::highlighted(color, highlight);
        h.surface.roughness = frost.roughness(roughWet);
        h.surface.metal = 0.0;
        h.surface.ao = mat(AOMultiplier) * ao;
        h.surface.viewNormal = mul(frost.normalFromRaw(baseRaw, baseXy, baseZ, objectPos), tbn);
        h.surface.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                                 (emissive + glow) + hit.emission()) /
                             readExposure(tex151, exposureSampler);
        h.surface.visible = true;
        float a = V.apply(D.alpha(albedoMap.w * i.color0().x, actor::boundsAngle(objectPos), i), i);
        float edge = L.edge(abs(dot(viewDir, geomNormal)));
        h.surface.alpha = hairDither((a * edge) * mat(AlphaBrightnessGlobal), i.position().xy);
        h.strand = L.strand(normalize(h.surface.viewNormal), tangent, bitangent, i);
        h.shading = hairShading(hairReflectance());
        h.shift = actor::hairShift();
        return h;
    }
};

/// `monster_hair`: an NPC's hair (the material's or the dyes' colours, a noise for the
/// strands, frost) with blood and the hit flash; no emission and no roughness map;
/// strands along the first UV's screen-space bitangent.
public struct MonsterHair : actor::IHairGraph
{
    public static actor::Hair evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 tangent = i.viewTangent();
        float4 objectPos = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;

        float2 baseRaw = sampleMap(normal, i.texcoord12().xy).xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = normalZ(baseXy);
        float3 bitangent = cross(geomNormal, tangent.xyz) * tangent.w;
        float3x3 tbn = float3x3(tangent.xyz, bitangent, geomNormal);
        float3 viewNormal = mul(float3(baseXy, baseZ), tbn);
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);

        float ao = sampleMap(ao, i.texcoord11().xy).x;
        actor::Frost frost = actor::Frost(hairFrost(objectPos, uv0, ao, i.texcoord10().z));
        actor::Blood blood = actor::Blood(tex159, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        float height = actor::boundsHeight(objectPos);
        float overWeight = actor::rimOverrideWeight(actor::rimShape(normalize(viewNormal), height), height);

        float grad = sampleMap(tex96, uv0).x;
        float3 hair = lerp(npcHairColor(0u, mat(HairRootColor).xyz), npcHairColor(2u, mat(HairMidColor).xyz),
                           smoothCurve(saturate(grad * 2.0)));
        hair = lerp(hair, npcHairColor(1u, mat(HairTipColor).xyz), smoothCurve(saturate((grad - 0.5) * 2.0)));
        float4 albedoMap = sampleMap(albedo, uv0);
        float3 color = blood.albedo(albedoMap.xyz * hair);
        color = lerp(color, actor::overrideColor().xyz, overWeight);
        color = hit.over(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = frost.albedo(wet.hairDarkened(color));
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathDarkenHeld());
        float3 highlight = actor::highlight(dot(viewVec, normalize(geomNormal)));
        float noise = hairNoise(i.texcoord11().zw);

        actor::Hair h;
        h.surface.albedo = actor::darkenAndHighlight(color, death, highlight);
        h.surface.roughness = frost.roughness(wet.hairSmoothed(blood.roughness(hairRoughness(0.0))));
        h.surface.metal = 0.0;
        h.surface.ao = mat(AOMultiplier) * ao;
        h.surface.viewNormal = mul(frost.normalFromRaw(baseRaw, baseXy, baseZ, objectPos), tbn);
        h.surface.emission = 0.0;
        h.surface.visible = true;
        h.surface.alpha = hairDither((albedoMap.w * i.color0().x) * saturate(abs(dot(viewDir, geomNormal)) * 10.0), i.position().xy);
        h.strand = NpcHairUv2.strand(float2(noise + 0.219520003, noise + 1.0), normalize(h.surface.viewNormal), tangent,
                                     bitangent, i);
        h.shading = hairShading(hairReflectance());
        h.shift = actor::hairShift();
        return h;
    }
};
