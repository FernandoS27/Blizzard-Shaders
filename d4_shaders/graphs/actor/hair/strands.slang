// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Hair (`npc_hair`, `npc_hair_uv2Color`, `mount_hair`, `hero_hair_high`, `hero_hair_2uv`): the
// strands' colour from root to tip along a gradient map, the hair shading model's
// strand direction from a flow map and a noise, and coverage dithered against the
// blue noise. The NPCs' take their colours from the material or the dyes and darken
// once dead; the heroes' from the dyes alone, with the hit flash and blood.

#include "prelude.slangh"

/// `npc_hair`'s maps: the normal and noise in TEXCOORD12, AO and the flow in 11, the
/// emissive colour and mask in 13.
public struct NpcHairStandardUvs : IHairUvs
{
    public static float2 normalUv(Interpolants i) { return i.texcoord12().zw; }
    public static float2 aoUv(Interpolants i) { return i.texcoord11().zw; }
    public static float2 emissiveMaskUv(Interpolants i) { return i.texcoord13().zw; }
    public static float2 emissiveUv(Interpolants i) { return i.texcoord13().xy; }
    public static float2 noiseUv(Interpolants i) { return i.texcoord12().xy; }
    public static float2 flowUv(Interpolants i) { return i.texcoord11().xy; }
};

/// `npc_hair`: coverage the albedo's alpha, strands along the vertex tangent frame.
public struct NpcHairStandard : INpcHairPolicy
{
    public typealias Uvs = NpcHairStandardUvs;
    public override static float edge(float facing) { return saturate(facing / mat(HairEdgeMaskingAmount)); }
};

/// `npc_hair_uv2Color`'s maps: the opacity and normal in TEXCOORD12, AO and the noise in
/// 11, the emissive mask and flow in 13, the emissive colour and roughness in 14.
public struct NpcHairUv2Uvs : IHairUvs
{
    public static float2 normalUv(Interpolants i) { return i.texcoord12().zw; }
    public static float2 aoUv(Interpolants i) { return i.texcoord11().zw; }
    public static float2 emissiveMaskUv(Interpolants i) { return i.texcoord13().xy; }
    public static float2 emissiveUv(Interpolants i) { return i.texcoord14().xy; }
    public static float2 noiseUv(Interpolants i) { return i.texcoord11().xy; }
    public static float2 flowUv(Interpolants i) { return i.texcoord13().zw; }
    public static float2 roughnessUv(Interpolants i) { return i.texcoord14().zw; }
    public static float2 opacityUv(Interpolants i) { return i.texcoord12().xy; }
};

/// `npc_hair_uv2Color`: an opacity map and a roughness map; the edge mask's amount fixed;
/// strands along the first UV's screen-space bitangent.
public struct NpcHairUv2 : INpcHairPolicy
{
    public typealias Uvs = NpcHairUv2Uvs;
    public override static float roughnessMap(Interpolants i) { return sampleMap(roughness, Uvs.roughnessUv(i)).x; }
    public override static float coverage(float albedoAlpha, Interpolants i)
    {
        return sampleMap(actor::hairOpacityMap, Uvs.opacityUv(i)).x * i.color0().x;
    }
    public override static float3 strand(float2 weights, float3 normal, float4 tangent, float3 bitangent, Interpolants i)
    {
        return hairScreenStrand(weights, normal, tangent, i);
    }
};

/// `mount_hair`'s maps: the normal and emissive mask in TEXCOORD12, AO and the noise in
/// 11, the roughness in 13.
public struct MountHairUvs : IHairUvs
{
    public static float2 normalUv(Interpolants i) { return i.texcoord12().xy; }
    public static float2 aoUv(Interpolants i) { return i.texcoord11().xy; }
    public static float2 emissiveMaskUv(Interpolants i) { return i.texcoord12().zw; }
    public static float2 emissiveUv(Interpolants i) { return i.texcoord12().zw; }
    public static float2 noiseUv(Interpolants i) { return i.texcoord11().zw; }
    public static float2 flowUv(Interpolants i) { return i.texcoord11().zw; }
    public static float2 roughnessUv(Interpolants i) { return i.texcoord13().xy; }
};

/// `mount_hair`: the material's colours alone, a roughness map; no emissive colour, the
/// mask the emission itself; no flow map and the reflectance at its default.
public struct MountHair : INpcHairPolicy
{
    public typealias Uvs = MountHairUvs;
    public override static float roughnessMap(Interpolants i) { return sampleMap(roughness, Uvs.roughnessUv(i)).x; }
    public override static float2 strandWeights(float2 noiseUv, float2 flowUv)
    {
        return hairStrandWeightsUnflowed(hairNoise(noiseUv));
    }
    public override static float3 emissiveTint(float3 color, float emMask, float2 emissiveUv) { return color; }
    public override static float emissive(float emMask) { return emMask; }
    public override static float reflectance() { return kHairReflectanceDefault; }
};

/// The interpolants this file's graphs read, by the map or value each feeds.
struct StrandsUvs
{
    [ForceInline] static float vertexMask(Interpolants i) { return i.texcoord10().z; }
};

/// An NPC's hair: the strands' colour times the albedo, toward the emissive colour; the
/// override colour, wetness, frost and the death darkening.
public struct NpcHair<L : INpcHairPolicy> : actor::IHairGraph
{
    public static actor::Hair evaluate(Interpolants i)
    {
        actor::Pixel px = actor::Pixel(i);
        float4 tangent = i.viewTangent();

        float2 baseRaw = sampleMap(normal, L.Uvs.normalUv(i)).xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = normalZ(baseXy);
        float3 bitangent = cross(px.geomNormal, tangent.xyz) * tangent.w;
        float3x3 tbn = float3x3(tangent.xyz, bitangent, px.geomNormal);
        float3 viewNormal = mul(float3(baseXy, baseZ), tbn);

        float ao = sampleMap(ao, L.Uvs.aoUv(i)).x;
        actor::Frost frost = actor::Frost(hairFrost(px.objectPos, px.uv0.xy, ao, StrandsUvs.vertexMask(i)));
        actor::Rim rim = actor::Rim(px.glow(viewNormal));

        float grad = sampleMap(actor::hairGradientMap, px.uv0.xy).x;
        float3 hair = lerp(npcHairColor(0u, mat(HairRootColor).xyz), npcHairColor(2u, mat(HairMidColor).xyz),
                           smoothCurve(saturate(grad * 2.0)));
        hair = lerp(hair, npcHairColor(1u, mat(HairTipColor).xyz), smoothCurve(saturate((grad - 0.5) * 2.0)));
        float4 albedoMap = sampleMap(albedo, px.uv0.xy);
        float emMask = sampleMap(emissiveMaskMap, L.Uvs.emissiveMaskUv(i)).x;
        float3 color = L.emissiveTint(albedoMap.xyz * hair, emMask, L.Uvs.emissiveUv(i));
        color = rim.over(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = frost.albedo(wet.hairDarkened(color));
        // Held off by row 59's x, where the NPCs' surface reads its y.
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathHold());
        float3 highlight = actor::highlight(dot(px.viewVec, normalize(px.geomNormal)));

        actor::Hair h;
        h.surface.albedo = actor::darkenAndHighlight(color, death, highlight);
        h.surface.roughness = frost.roughness(wet.hairSmoothed(hairRoughness(L.roughnessMap(i))));
        h.surface.metal = 0.0;
        h.surface.ao = mat(AOMultiplier) * ao;
        h.surface.viewNormal = mul(frost.normalFromRaw(baseRaw, baseXy, baseZ, px.objectPos), tbn);
        h.surface.emission = actor::emitted(highlight, L.emissive(emMask) + rim.glow);
        h.surface.visible = true;
        h.surface.alpha = hairDither(L.coverage(albedoMap.w, i) * L.edge(abs(dot(px.viewDir, px.geomNormal))),
                                     i.position().xy);
        h.strand = L.strand(L.strandWeights(L.Uvs.noiseUv(i), L.Uvs.flowUv(i)), normalize(h.surface.viewNormal), tangent,
                            bitangent, i);
        h.shading = hairShading(L.reflectance());
        h.shift = actor::hairShift();
        return h;
    }
};

/// The druid form's dissolve as the heroes' surface's (HeroDissolveDruid), on the hair's
/// maps: the ramp 159, the noise 160.
public struct HairDissolveDruid : IHeroDissolve
{
    public static float alpha(float coverage, float angle, Interpolants i)
    {
        float form = actor::druidForm(actor::shapeshiftRampMap, actor::shapeshiftNoiseMap, angle, i);
        float alpha = saturate(form * coverage);
        portableClip(alpha - kAlphaCutoff);
        return alpha;
    }
};

/// A hero hair program: where its maps sit, its colour and coverage.
public interface IHeroHairPolicy
{
    associatedtype Uvs : IHairUvs;
    /// The roughness map's red, 0 where the program has none.
    static float roughnessMap(Interpolants i);
    /// The strands' colour before the emissive colour, from the gradient @p grad.
    static float3 color(float grad, Interpolants i);
    /// The opacity map's red times the vertex colour's.
    static float coverage(Interpolants i);
    /// Whether coverage under a half, and dithered-out strands, are cut before the alpha test.
    static bool cutout();
}

/// A hero's colour set @p row: root to middle along @p toMid, then to the tip along @p toTip,
/// the first mix in bytes.
float3 heroHairDye(uint row, float toMid, float toTip)
{
    float3 root = hairDyeBytes(row, 0u), tip = hairDyeBytes(row, 1u), mid = hairDyeBytes(row, 2u);
    float3 midMix = (mid - root) * toMid + root;
    return ((tip - midMix) * kByteStep) * toTip + midMix * kByteStep;
}

/// `hero_hair_high`'s maps: the noise and albedo in TEXCOORD11, AO and the opacity in 12,
/// the normal and emissive mask in 13, the flow and emissive colour in 14.
public struct HeroHairHighUvs : IHairUvs
{
    public static float2 normalUv(Interpolants i) { return i.texcoord13().xy; }
    public static float2 aoUv(Interpolants i) { return i.texcoord12().xy; }
    public static float2 emissiveMaskUv(Interpolants i) { return i.texcoord13().zw; }
    public static float2 emissiveUv(Interpolants i) { return i.texcoord14().zw; }
    public static float2 noiseUv(Interpolants i) { return i.texcoord11().xy; }
    public static float2 flowUv(Interpolants i) { return i.texcoord14().xy; }
    public static float2 albedoUv(Interpolants i) { return i.texcoord11().zw; }
    public static float2 opacityUv(Interpolants i) { return i.texcoord12().zw; }
};

/// `hero_hair_high`: the albedo map times the dye; cut out.
public struct HeroHairHigh : IHeroHairPolicy
{
    public typealias Uvs = HeroHairHighUvs;
    public static float roughnessMap(Interpolants i) { return 0.0; }
    public static float3 color(float grad, Interpolants i)
    {
        return sampleMap(albedo, Uvs.albedoUv(i)).xyz *
               heroHairDye(8u, smoothCurve(saturate(grad * 2.0)), smoothCurve(saturate((grad - 0.5) * 2.0)));
    }
    public static float coverage(Interpolants i)
    {
        return sampleMap(actor::hairOpacityMap, Uvs.opacityUv(i)).x * i.color0().x;
    }
    public static bool cutout() { return true; }
};

/// `hero_hair_2uv`'s maps: the normal and flow on the first UV, AO and the noise in
/// TEXCOORD11, the opacity and the colour sets' mask in 12, the emissive colour and mask
/// in 13, the roughness in 14.
public struct HeroHair2UvUvs : IHairUvs
{
    public static float2 normalUv(Interpolants i) { return i.texcoord8().xy; }
    public static float2 aoUv(Interpolants i) { return i.texcoord11().xy; }
    public static float2 emissiveMaskUv(Interpolants i) { return i.texcoord13().zw; }
    public static float2 emissiveUv(Interpolants i) { return i.texcoord13().xy; }
    public static float2 noiseUv(Interpolants i) { return i.texcoord11().zw; }
    public static float2 flowUv(Interpolants i) { return i.texcoord8().xy; }
    public static float2 roughnessUv(Interpolants i) { return i.texcoord14().xy; }
    public static float2 opacityUv(Interpolants i) { return i.texcoord12().xy; }
    public static float2 dyeMaskUv(Interpolants i) { return i.texcoord12().zw; }
};

/// `hero_hair_2uv`: no albedo map; two colour sets mixed by a mask (the second's middle
/// along the gradient undoubled); a roughness map.
public struct HeroHair2Uv : IHeroHairPolicy
{
    public typealias Uvs = HeroHair2UvUvs;
    public static float roughnessMap(Interpolants i) { return sampleMap(roughness, Uvs.roughnessUv(i)).x; }
    public static float3 color(float grad, Interpolants i)
    {
        float toTip = smoothCurve(saturate((grad - 0.5) * 2.0));
        return lerp(heroHairDye(8u, smoothCurve(saturate(grad * 2.0)), toTip),
                    heroHairDye(9u, smoothCurve(saturate(grad)), toTip),
                    sampleMap(actor::hairDyeMaskMap, Uvs.dyeMaskUv(i)).x);
    }
    public static float coverage(Interpolants i)
    {
        return sampleMap(actor::hairOpacityMap, Uvs.opacityUv(i)).x * i.color0().x;
    }
    public static bool cutout() { return false; }
};

/// A hero's hair: the dyed strands toward the emissive colour, then blood, the override
/// colour and the hit flash as the heroes' surface lays them; wetness and frost. The
/// coverage goes through the druid dissolve and the clipping volume before its dither.
public struct HeroHair<D : IHeroDissolve, L : IHeroHairPolicy, V : IClipVolume> : actor::IHairGraph
{
    /// The hair before its coverage: whole.
    public static actor::Hair whole(Interpolants i)
    {
        actor::Pixel px = actor::Pixel(i);
        float4 tangent = i.viewTangent();

        float2 baseRaw = sampleMap(normal, L.Uvs.normalUv(i)).xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = normalZ(baseXy);
        float3 bitangent = cross(px.geomNormal, tangent.xyz) * tangent.w;
        float3x3 tbn = float3x3(tangent.xyz, bitangent, px.geomNormal);
        float3 viewNormal = mul(float3(baseXy, baseZ), tbn);

        actor::HitFlash hit = px.hit(viewNormal);

        actor::Blood blood = actor::Blood(actor::hairBloodMap, px.objectPos, mat(BloodinessBias), mat(BloodColor).w);
        actor::Rim rim = actor::Rim(px.glow(viewNormal));

        float grad = sampleMap(actor::hairGradientMap, px.uv0.xy).x;
        float emMask = sampleMap(emissiveMaskMap, L.Uvs.emissiveMaskUv(i)).x;
        float3 color = lerp(L.color(grad, i), hairEmissiveColor(L.Uvs.emissiveUv(i)), mat(HairEmissiveColorLerp) * emMask);
        color = blood.albedo(color);
        color = rim.over(color);
        color = hit.over(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        float ao = sampleMap(ao, L.Uvs.aoUv(i)).x;
        actor::Frost frost = actor::Frost(hairFrost(px.objectPos, px.uv0.xy, ao, StrandsUvs.vertexMask(i)));
        color = frost.albedo(wet.hairDarkened(color));
        float3 highlight = actor::highlight(dot(px.viewVec, normalize(px.geomNormal)));
        float rough = wet.hairSmoothed(blood.roughness(hairRoughness(L.roughnessMap(i))));
        float emissive = ((mat(HairEmissiveTextureMultiplier) * emMask) * mat(HairEmissiveMultiplier)) *
                         blood.emissionScale();

        actor::Hair h;
        h.surface.albedo = actor::highlighted(color, highlight);
        h.surface.roughness = frost.roughness(rough);
        h.surface.metal = 0.0;
        h.surface.ao = mat(AOMultiplier) * ao;
        h.surface.viewNormal = mul(frost.normalFromRaw(baseRaw, baseXy, baseZ, px.objectPos), tbn);
        h.surface.emission = actor::emitted(highlight, (emissive + rim.glow) + hit.emission());
        h.surface.visible = true;
        h.surface.alpha = 1.0;
        float2 weights = hairStrandWeights(L.Uvs.noiseUv(i), L.Uvs.flowUv(i));
        h.strand = hairTangentStrand(weights, tangent, bitangent);
        h.shading = hairShading(hairReflectance());
        h.shift = actor::hairShift();
        return h;
    }

    public static actor::Hair evaluate(Interpolants i)
    {
        actor::Hair h = whole(i);
        actor::Pixel px = actor::Pixel(i);
        float coverage = L.coverage(i);
        if (L.cutout())
            portableClip(coverage - 0.5);
        float dissolved = V.apply(D.alpha(coverage, actor::boundsAngle(px.objectPos), i), i);
        float edge = saturate(abs(dot(px.viewDir, px.geomNormal)) / mat(HairEdgeMaskingAmount));
        float strands = hairDither((dissolved * edge) * mat(AlphaBrightnessGlobal), i.position().xy);
        if (L.cutout())
            portableClip(strands - 1.0);
        h.surface.alpha = strands;
        return h;
    }
};
