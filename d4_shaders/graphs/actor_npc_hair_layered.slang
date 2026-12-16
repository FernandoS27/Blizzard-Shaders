// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// An NPC's hair eaten by a layered dissolve (`npc_hair_layeredDissolve`): `npc_hair`'s
// strands under three bands of colour, the dissolve's glow on the emission and its cut
// on the dithered coverage.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// The dissolve, the mask in TEXCOORD11's zw and the map on the material's choice of UV.
float npcHairLayeredDissolve(Interpolants i)
{
    float4 objectPos = i.texcoord7();
    float method = mat(DissolveUVMethod);
    float2 uv = method == LayerUv.First ? i.texcoord14().zw
              : method == LayerUv.Second ? i.texcoord11().xy
              : actor::boundsCylinderUv(objectPos);
    return saturate((mat(AlphaDissolve) * 2.0 - 1.0) + sampleMap(tex94, uv).x * sampleMap(tex97, i.texcoord11().zw).x);
}

/// AO in TEXCOORD12's xy, the noise in 11's zw, the emissive mask and flow in 13, the
/// emissive colour in 14's xy; the edge mask's amount fixed as `_uv2Color`'s.
public struct NpcHairLayeredUvs : INpcHairLayout
{
    public static float2 normalUv(Interpolants i) { return i.texcoord12().zw; }
    public static float2 aoUv(Interpolants i) { return i.texcoord12().xy; }
    public static float2 emissiveMaskUv(Interpolants i) { return i.texcoord13().xy; }
    public static float2 emissiveUv(Interpolants i) { return i.texcoord14().xy; }
    public static float2 noiseUv(Interpolants i) { return i.texcoord11().zw; }
    public static float2 flowUv(Interpolants i) { return i.texcoord13().zw; }
    public static float roughnessMap(Interpolants i) { return 0.0; }
    public static float3 strand(float2 weights, float3 normal, float4 tangent, float3 bitangent, Interpolants i)
    {
        return weights.x * tangent.xyz + bitangent * weights.y;
    }
    public static float2 strandWeights(Interpolants i) { return hairStrandWeights(noiseUv(i), flowUv(i)); }
    public static float3 emissiveTint(float3 color, float emMask, Interpolants i)
    {
        return npcHairEmissiveTint(color, emMask, emissiveUv(i));
    }
};

/// NpcHair's surface, the tinted strands shown past the third band.
public struct NpcHairLayered : actor::IHairGraph
{
    public static actor::Hair evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 tangent = i.viewTangent();
        float4 objectPos = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;

        float2 baseRaw = sampleMap(normal, NpcHairLayeredUvs.normalUv(i)).xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = normalZ(baseXy);
        float3 bitangent = cross(geomNormal, tangent.xyz) * tangent.w;
        float3x3 tbn = float3x3(tangent.xyz, bitangent, geomNormal);
        float3 viewNormal = mul(float3(baseXy, baseZ), tbn);
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);

        float ao = sampleMap(ao, NpcHairLayeredUvs.aoUv(i)).x;
        actor::Frost frost = actor::Frost(hairFrost(objectPos, uv0, ao, i.texcoord10().z));
        float glow = actor::rimGlow(normalize(viewNormal), actor::boundsHeight(objectPos));

        float grad = sampleMap(tex96, uv0).x;
        float3 hair = lerp(npcHairColor(0u, mat(HairRootColor).xyz), npcHairColor(2u, mat(HairMidColor).xyz),
                           smoothCurve(saturate(grad * 2.0)));
        hair = lerp(hair, npcHairColor(1u, mat(HairTipColor).xyz), smoothCurve(saturate((grad - 0.5) * 2.0)));
        float4 albedoMap = sampleMap(albedo, uv0);
        float emMask = sampleMap(tex86, NpcHairLayeredUvs.emissiveMaskUv(i)).x;

        float dissolve = npcHairLayeredDissolve(i);
        float first = asSwitch(dissolve + mat(DissolveLayer1Thickness));
        float inner = dissolve + (mat(DissolveLayer1Thickness) + mat(DissolveLayer2Thickness));
        float second = asSwitch(inner);
        float third = asSwitch(inner + mat(DissolveLayer3Thickness));
        float3 band = lerp(lerp(mat(DissolveLayer1Color).xyz, mat(DissolveLayer2Color).xyz, first),
                           mat(DissolveLayer3Color).xyz, second);
        float3 color = lerp(band, NpcHairLayeredUvs.emissiveTint(albedoMap.xyz * hair, emMask, i), third);

        float4 over = actor::overrideColor();
        color = lerp(color, over.xyz, over.w * glow);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = frost.albedo(wet.hairDarkened(color));
        float death = actor::deathDarken(mat(DeathDarkenDuration), gActor[59].x);
        float3 highlight = actor::highlight(dot(viewVec, normalize(geomNormal)));

        actor::Hair h;
        h.surface.albedo = actor::darkenAndHighlight(color, death, highlight);
        h.surface.roughness = frost.roughness(wet.hairSmoothed(hairRoughness(NpcHairLayeredUvs.roughnessMap(i))));
        h.surface.metal = 0.0;
        h.surface.ao = mat(AOMultiplier) * ao;
        h.surface.viewNormal = mul(frost.normalFromRaw(baseRaw, baseXy, baseZ, objectPos), tbn);
        h.surface.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                                 (NpcHairLayeredUvs.emissive(emMask) + glow) + mat(DissolveEmissiveIntensity) * (1.0 - second)) /
                             readExposure(tex151, exposureSampler);
        h.surface.visible = true;
        h.surface.alpha = hairDither(NpcHairLayeredUvs.coverage(albedoMap.w, i) * NpcHairLayeredUvs.edge(abs(dot(viewDir, geomNormal))), i.position().xy) *
                          asSwitch(npcHairLayeredDissolve(i));
        h.strand = NpcHairLayeredUvs.strand(NpcHairLayeredUvs.strandWeights(i), normalize(h.surface.viewNormal), tangent, bitangent, i);
        h.shading = hairShading(NpcHairLayeredUvs.reflectance());
        h.shift = actor::hairShift();
        return h;
    }
};
