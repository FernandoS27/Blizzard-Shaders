// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `mount_opaque_pbr_holographic_ditherBlur`: the mount's surface under a holographic
// sheen. A fresnel of the base normal, leant toward the vertex normal and biased,
// reads a colour ramp by a noise, lays it over the albedo and scales its saturation,
// and lights the emissive mask.

#include "prelude.slangh"

/// Metal and AO on 12, albedo and the gradient noise on 13, the normal and the first
/// detail set on 14, the other two on 15, the dye mask and the emissive map on 16 and
/// the emissive colour map on 17's xy.
public struct MountHoloLayout : IHeroVariant
{
    public override static HeroUvs uvs(Interpolants i)
    {
        HeroUvs uv = HeroUvs(i);
        split(i.texcoord12(), uv.maps.metal, uv.maps.ao);
        uv.maps.albedo = i.texcoord13().xy;
        split(i.texcoord14(), uv.maps.normal, uv.detail1);
        split(i.texcoord15(), uv.detail2, uv.detail3);
        split(i.texcoord16(), uv.dyeMask, uv.maps.emissive);
        uv.maps.emissiveColor = i.texcoord17().xy;
        return uv;
    }
};

namespace diablo4::actor
{
/// The view against the base normal (in view space) leant toward the vertex normal.
public float holoFacing(float3 viewDir, float3 baseNormal, float3 geomNormal)
{
    float3 leaned = (geomNormal - baseNormal) * mat(FresnelVertexNormalInfluence) + baseNormal;
    return dot(viewDir, normalize(leaned));
}

/// The holographic fresnel of @p facing: to a power, biased, by the strength.
public float holoFresnel(float facing)
{
    return (powExp2(1.0 - facing, mat(FresnelPower)) * (1.0 - mat(FresnelBias)) + mat(FresnelBias)) * mat(FresnelStrength);
}
} // namespace diablo4::actor

struct MountHolographicUvs
{
    float2 holoNoise;
    [ForceInline] __init(Interpolants i) { holoNoise = i.texcoord13().zw; }
};

public struct MountHolographic<O : IMountOpacity, L : IHeroVariant> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MountHolographicUvs uvs = MountHolographicUvs(i);
        actor::Pixel px = actor::Pixel(i);
        HeroUvs uv = L.uvs(i);
        float vertexMask = uv.frostMask;

        actor::DetailSets sets = actor::DetailSets(uv.dyeMask, uv.detail1, uv.detail2, uv.detail3);

        // Normal: the base map, then each detail set's map laid over it.
        float2 baseXy = toSigned(sampleMap(normal, uv.maps.normal).xy);
        float baseZ = normalZ(baseXy);
        float3 n = sets.laidLastStepwise(float3(baseXy, baseZ));

        float3 viewNormal = mul(n, px.tbn);

        float ao = sampleMap(ao, uv.maps.ao).x;
        float height = actor::boundsHeight(px.objectPos);

        // The sheen: the ramp by the fresnel and the noise, over the albedo, its saturation scaled.
        float holo =
            actor::holoFresnel(actor::holoFacing(px.viewVec, mul(float3(baseXy, baseZ), px.tbn), px.geomNormal));
        float shift = mat(GradientShiftStrength) * (holo + sampleMap(actor::holoNoiseMap, uvs.holoNoise).x * mat(GradientNoiseStrength));
        float sheen = saturate(holo);
        float3 sheened = lerp(sampleMap(albedo, uv.maps.albedo).xyz, sampleMap(actor::colorRampMap, float2(shift, shift)).xyz, sheen);
        float3 hsv = rgbToHsv(sheened);
        float3 albedoMap = hsvToRgb(float3(hsv.x, saturate(lerp(hsv.y, hsv.y * mat(ColorSaturationMultiplier), sheen)), hsv.z));

        // The dye: as the hero's.
        actor::Dye dye = actor::Dye(px.uv0.xy, sets.mask, albedoMap, sampleMap(roughness, px.uv0.xy).x);
        float metalness = matOn(UsesDyeOpacityPackedTexture) ? L.packedMetal(dye.tex) : sampleMap(metal, uv.maps.metal).x;

        // Emission: the mask lit by the sheen, the fresnel-weighted map and the colour.
        float mask = mat(HolographicEmissiveMultiplier) * holo +
                     sampleMap(emissiveMaskMap, L.emissiveMaskUv(px.uv0, uv)).x *
                     mat(HolographicEmissiveTextureMultiplier);
        actor::Emissive em = actor::Emissive(mask, px, uv.maps.emissive, uv.maps.emissiveColor);

        // The override colour on the rim, before the vertex colour and the wetness.
        float glow = actor::rimGlow(normalize(viewNormal), height);
        float4 overrideColor = actor::overrideColor();
        float3 base = L.dye(albedoMap, dye);
        float3 color = em.over(base);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = actor::vertexColorTinted(color, i) * wet.darkening(metalness);

        // Frost: as the hero's, an ice tint and normal.
        actor::Frost frost = actor::Frost(actor::surfaceState().y *
                                          actor::frostCover(vertexMask, ao, px.objectPos, px.uv0.xy));
        float3 nFrost = frost.normal(n, px.objectPos);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(px.gDotV);

        // Dead: darker over the darkening's duration, unless held off (row 59's x).
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());
        float roughDetail = sets.roughnessMount(dye.roughness);

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = frost.roughness(roughDetail * wet.smoothing(metalness));
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nFrost, px.tbn);
        s.emission = actor::emitted(highlight, em.term() + glow);
        s.visible = fadeKept(i);
        s.alpha = O.alpha(sampleMap(albedo, uv.maps.albedo).w, i);
        return s;
    }
};

/// `mount_hair_holographic`'s maps: the mount hair's, but the emissive mask on 13's zw and
/// its colour map on 13's xy, the roughness on 14's xy.
public struct MountHairHoloUvs : IHairUvs
{
    public static float2 normalUv(Interpolants i) { return i.texcoord12().xy; }
    public static float2 aoUv(Interpolants i) { return i.texcoord11().xy; }
    public static float2 emissiveMaskUv(Interpolants i) { return i.texcoord13().zw; }
    public static float2 emissiveUv(Interpolants i) { return i.texcoord13().xy; }
    public static float2 noiseUv(Interpolants i) { return i.texcoord11().zw; }
    public static float2 flowUv(Interpolants i) { return i.texcoord11().zw; }
    public static float2 roughnessUv(Interpolants i) { return i.texcoord14().xy; }
};

/// `mount_hair_holographic`: the mount hair's strands without a flow map; the NPCs'
/// emissive tint and a roughness map.
public struct MountHairHolo : INpcHairPolicy
{
    public typealias Uvs = MountHairHoloUvs;
    public override static float roughnessMap(Interpolants i) { return sampleMap(roughness, Uvs.roughnessUv(i)).x; }
    public override static float2 strandWeights(float2 noiseUv, float2 flowUv)
    {
        return hairStrandWeightsUnflowed(hairNoise(noiseUv));
    }
};

struct MountHairHolographicUvs
{
    float vertexMask;
    float2 holoNoise;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord10().z;
        holoNoise = i.texcoord12().zw;
    }
};

/// The mount hair under the holographic sheen: the ramp laid over the strands' colour by
/// a noise and the fresnel (taken two-sided), its saturation scaled; the fresnel lights
/// the emissive mask.
public struct MountHairHolographic<L : INpcHairPolicy> : actor::IHairGraph
{
    public static actor::Hair evaluate(Interpolants i)
    {
        MountHairHolographicUvs uv = MountHairHolographicUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float4 tangent = i.viewTangent();

        float2 baseRaw = sampleMap(normal, L.Uvs.normalUv(i)).xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = normalZ(baseXy);
        float3 bitangent = cross(px.geomNormal, tangent.xyz) * tangent.w;
        float3x3 tbn = float3x3(tangent.xyz, bitangent, px.geomNormal);
        float3 viewNormal = mul(float3(baseXy, baseZ), tbn);
        float holo = actor::holoFresnel(abs(actor::holoFacing(px.viewVec, viewNormal, px.geomNormal)));
        float sheen = saturate(holo);

        float ao = sampleMap(ao, L.Uvs.aoUv(i)).x;
        actor::Frost frost = actor::Frost(hairFrost(px.objectPos, px.uv0.xy, ao, uv.vertexMask));
        float glow = px.glow(viewNormal);

        float gradient = sampleMap(actor::hairGradientMap, px.uv0.xy).x;
        float3 hair = lerp(npcHairColor(0u, mat(HairRootColor).xyz), npcHairColor(2u, mat(HairMidColor).xyz),
                           smoothCurve(saturate(gradient * 2.0)));
        hair = lerp(hair, npcHairColor(1u, mat(HairTipColor).xyz), smoothCurve(saturate((gradient - 0.5) * 2.0)));
        float4 albedoMap = sampleMap(albedo, px.uv0.xy);
        float3 base = albedoMap.xyz * hair;
        float shift = mat(GradientShiftStrength) * holo;
        float3 sheened = ((sampleMap(actor::colorRampMap, float2(shift, shift)).xyz - base) * sampleMap(actor::holoNoiseMap, uv.holoNoise).x) * sheen + base;
        float3 hsv = rgbToHsv(sheened);
        float emMask = saturate(sampleMap(emissiveMaskMap, L.Uvs.emissiveMaskUv(i)).x + mat(HolographicEmissiveMultiplier) * holo);
        float3 color = L.emissiveTint(hsvToRgb(float3(hsv.x, saturate(lerp(hsv.y, hsv.y * mat(ColorSaturationMultiplier), sheen)),
                                                        hsv.z)),
                                      emMask, L.Uvs.emissiveUv(i));
        float4 overrideColor = actor::overrideColor();
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = frost.albedo(wet.hairDarkened(color));
        // Held off by row 59's x, where the NPCs' surface reads its y.
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathHold());
        float3 highlight = actor::highlight(dot(px.viewVec, normalize(px.geomNormal)));

        actor::Hair o;
        o.surface.albedo = actor::darkenAndHighlight(color, death, highlight);
        o.surface.roughness = frost.roughness(wet.hairSmoothed(hairRoughness(L.roughnessMap(i))));
        o.surface.metal = 0.0;
        o.surface.ao = mat(AOMultiplier) * ao;
        o.surface.viewNormal = mul(frost.normalFromRaw(baseRaw, baseXy, baseZ, px.objectPos), tbn);
        o.surface.emission = actor::emitted(highlight, L.emissive(emMask) + glow);
        o.surface.visible = true;
        o.surface.alpha = hairDither(L.coverage(albedoMap.w, i) * L.edge(abs(dot(px.viewDir, px.geomNormal))),
                                     i.position().xy);
        o.strand = L.strand(L.strandWeights(L.Uvs.noiseUv(i), L.Uvs.flowUv(i)), normalize(o.surface.viewNormal), tangent,
                            bitangent, i);
        o.shading = hairShading(L.reflectance());
        o.shift = actor::hairShift();
        return o;
    }
};
