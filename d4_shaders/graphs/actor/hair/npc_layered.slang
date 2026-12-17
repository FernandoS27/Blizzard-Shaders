// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// An NPC's hair eaten by a layered dissolve (`npc_hair_layeredDissolve`): `npc_hair`'s
// strands under three bands of colour, the dissolve's glow on the emission and its cut
// on the dithered coverage.

#include "prelude.slangh"

/// NpcHairLayered's interpolants past its maps, by the map or value each feeds.
struct NpcHairLayeredPixelUvs
{
    float vertexMask;
    float2 swipeSecond, dissolveNoise, swipe;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord10().z;
        split(i.texcoord11(), swipeSecond, dissolveNoise);
        swipe = i.texcoord14().zw;
    }
};

/// The dissolve, the mask in TEXCOORD11's zw and the map on the material's choice of UV.
float npcHairLayeredDissolve(Interpolants i)
{
    NpcHairLayeredPixelUvs uvs = NpcHairLayeredPixelUvs(i);
    actor::Pixel px = actor::Pixel(i);
    float method = mat(DissolveUVMethod);
    float2 uv = method == LayerUv.First ? uvs.swipe
              : method == LayerUv.Second ? uvs.swipeSecond
              : actor::boundsCylinderUv(px.objectPos);
    return saturate(toSigned(mat(AlphaDissolve)) + sampleMap(actor::dissolveSwipeMap, uv).x * sampleMap(actor::dissolveNoiseMap, uvs.dissolveNoise).x);
}

/// AO in TEXCOORD12's xy, the noise in 11's zw, the emissive mask and flow in 13, the
/// emissive colour in 14's xy; the edge mask's amount fixed as `_uv2Color`'s.
public struct NpcHairLayeredUvs : IHairUvs
{
    public static float2 normalUv(Interpolants i) { return i.texcoord12().zw; }
    public static float2 aoUv(Interpolants i) { return i.texcoord12().xy; }
    public static float2 emissiveMaskUv(Interpolants i) { return i.texcoord13().xy; }
    public static float2 emissiveUv(Interpolants i) { return i.texcoord14().xy; }
    public static float2 noiseUv(Interpolants i) { return i.texcoord11().zw; }
    public static float2 flowUv(Interpolants i) { return i.texcoord13().zw; }
};

/// NpcHair's surface, the tinted strands shown past the third band.
public struct NpcHairLayered : actor::IHairGraph
{
    public static actor::Hair evaluate(Interpolants i)
    {
        NpcHairLayeredPixelUvs uv = NpcHairLayeredPixelUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float4 tangent = i.viewTangent();

        float2 baseRaw = sampleMap(normal, NpcHairLayeredUvs.normalUv(i)).xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = normalZ(baseXy);
        float3 bitangent = cross(px.geomNormal, tangent.xyz) * tangent.w;
        float3x3 tbn = float3x3(tangent.xyz, bitangent, px.geomNormal);
        float3 viewNormal = mul(float3(baseXy, baseZ), tbn);

        float ao = sampleMap(ao, NpcHairLayeredUvs.aoUv(i)).x;
        actor::Frost frost = actor::Frost(hairFrost(px.objectPos, px.uv0.xy, ao, uv.vertexMask));
        actor::Rim rim = actor::Rim(px.glow(viewNormal));

        float grad = sampleMap(actor::hairGradientMap, px.uv0.xy).x;
        float3 hair = lerp(npcHairColor(0u, mat(HairRootColor).xyz), npcHairColor(2u, mat(HairMidColor).xyz),
                           smoothCurve(saturate(grad * 2.0)));
        hair = lerp(hair, npcHairColor(1u, mat(HairTipColor).xyz), smoothCurve(saturate((grad - 0.5) * 2.0)));
        float4 albedoMap = sampleMap(albedo, px.uv0.xy);
        float emMask = sampleMap(emissiveMaskMap, NpcHairLayeredUvs.emissiveMaskUv(i)).x;

        float dissolve = npcHairLayeredDissolve(i);
        float first = asSwitch(dissolve + mat(DissolveLayer1Thickness));
        float inner = dissolve + (mat(DissolveLayer1Thickness) + mat(DissolveLayer2Thickness));
        float second = asSwitch(inner);
        float third = asSwitch(inner + mat(DissolveLayer3Thickness));
        float3 band = lerp(lerp(mat(DissolveLayer1Color).xyz, mat(DissolveLayer2Color).xyz, first),
                           mat(DissolveLayer3Color).xyz, second);
        float3 color = lerp(band, npcHairEmissiveTint(albedoMap.xyz * hair, emMask, NpcHairLayeredUvs.emissiveUv(i)), third);

        color = rim.over(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = frost.albedo(wet.hairDarkened(color));
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathHold());
        float3 highlight = actor::highlight(dot(px.viewVec, normalize(px.geomNormal)));

        actor::Hair h;
        h.surface.albedo = actor::darkenAndHighlight(color, death, highlight);
        h.surface.roughness = frost.roughness(wet.hairSmoothed(hairRoughness(0.0)));
        h.surface.metal = 0.0;
        h.surface.ao = mat(AOMultiplier) * ao;
        h.surface.viewNormal = mul(frost.normalFromRaw(baseRaw, baseXy, baseZ, px.objectPos), tbn);
        h.surface.emission = actor::emitted(highlight, (npcHairEmissive(emMask) + rim.glow) +
                                            mat(DissolveEmissiveIntensity) * (1.0 - second));
        h.surface.visible = true;
        h.surface.alpha = hairDither((albedoMap.w * i.color0().x) * hairEdgeFixed(abs(dot(px.viewDir, px.geomNormal))),
                                     i.position().xy) *
                          asSwitch(npcHairLayeredDissolve(i));
        h.strand = hairTangentStrand(hairStrandWeights(NpcHairLayeredUvs.noiseUv(i), NpcHairLayeredUvs.flowUv(i)), tangent,
                                     bitangent);
        h.shading = hairShading(hairReflectance());
        h.shift = actor::hairShift();
        return h;
    }
};
