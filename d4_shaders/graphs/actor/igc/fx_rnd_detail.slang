// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `SLY_fxRnd_IGC_hero_opaque_subsurface_pbr`: the IGC effect-R&D hero (IgcFxHero) with the
// dye mask's detail sets laid over each of the two map sets, and the hero translucency.

#include "prelude.slangh"
__include "graphs/actor/igc/fx_rnd";

/// The detail sets' maps (normal 212..214, roughness 218..220) and the dye mask.
public struct IgcFxDetailUvs
{
    public float2 set1, set2, set3, dyeMask;
}

public interface IIgcFxDetailLayout : IIgcFxLayout
{
    static IgcFxDetailUvs details(Interpolants i);
}

/// The three detail sets' maps laid stepwise over @p baseN by the weights @p inSet
/// (a set's one-hot weights, or a mask's).
float3 igcFxDetailNormal(float3 baseN, IgcFxDetailUvs detailUv, float3 inSet)
{
    float2 detail1 = toSigned(sampleMap(detailNormalMap1, detailUv.set1).xy);
    float2 detail2 = toSigned(sampleMap(detailNormalMap2, detailUv.set2).xy);
    float2 detail3 = toSigned(sampleMap(detailNormalMap3, detailUv.set3).xy);
    return DetailNormal(baseN, DetailLayer(detail1, inSet.x, mat(NormalIntensityDetailMap1)))
               .overStepwise(DetailLayer(detail2, inSet.y, mat(NormalIntensityDetailMap2)))
               .overStepwise(DetailLayer(detail3, inSet.z, mat(NormalIntensityDetailMap3)))
               .unit();
}

/// The detail sets' roughness offsets.
float igcFxDetailRoughness(IgcFxDetailUvs detailUv, float3 inSet)
{
    return (toSigned(sampleMap(detailRoughnessMap1, detailUv.set1).x) * inSet.x * mat(RoughnessIntensityDetailMap1) +
            (mat(RoughnessIntensityDetailMap2) * toSigned(sampleMap(detailRoughnessMap2, detailUv.set2).x)) * inSet.y) +
           toSigned(sampleMap(detailRoughnessMap3, detailUv.set3).x) * inSet.z * mat(RoughnessIntensityDetailMap3);
}

/// IgcFxHero with detail sets: each set's normal and roughness take the details before
/// the scalar map mixes them, the normals at the mix lifted by a tenth. No vertex colour,
/// no global normal intensity; the fade's dither reads COLOR0.
public struct IgcFxHeroDetail<L : IIgcFxDetailLayout> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        IgcFxUvs uv = L.uvs(i);
        IgcFxDetailUvs detailUv = L.details(i);
        actor::Pixel px = actor::Pixel(i);
        IgcFxScalar scalar = IgcFxScalar.make(uv);
        IgcFxFlow flow = IgcFxFlow.make(uv.flow, uv.strength);
        float3 inSet = actor::detailSetWeights(sampleMap(dyeMaskMap, detailUv.dyeMask).x);

        float occlusion = matOn(FunctionIGCToggleFlowAO) ? flow.sample(ao, uv.ao).x : sampleMap(ao, uv.ao).x;
        occlusion = lerp(sampleMap(actor::ao2Map, uv.ao2).x, occlusion, scalar.mix);
        float metalness = matOn(FunctionIGCToggleFlowMetalness) ? sampleMap(metal, flow.offA + uv.metal).x
                                                                    : sampleMap(metal, uv.metal).x;
        float4 albedoA = sampleMap(albedo, flow.offA + uv.albedo), albedoB = sampleMap(albedo, flow.offB + uv.albedo);
        float4 albedoMap = sampleMap(albedo, uv.albedo);
        float3 base = matOn(FunctionIGCToggleFlowColor) ? lerp(albedoA.xyz, albedoB.xyz, flow.w) : albedoMap.xyz;
        float3 color = lerp(sampleMap(actor::albedo2Map, uv.albedo2).xyz, base, scalar.mix);
        float vein = sampleMap(actor::veinMap, uv.vein).x;
        float glowMap = matOn(FunctionIGCToggleFlowEmissive) ? flow.sample(emissiveMaskMap, uv.emissive).x
                                                                 : sampleMap(emissiveMaskMap, uv.emissive).x;
        float wet = actor::wetness();
        float wetDarken = (saturate(1.0 - metalness * kWetPlainSpared) * -actor::kWetDarkening) * wet + 1.0;
        glowMap = lerp(glowMap, (mat(FunctionIGCVeinEmissiveLeadingEdgeMult) * vein) * glowMap, scalar.band);
        color = color * wetDarken;

        float3 nFlow = lerp(igcFxUnpack(sampleMap(normal, flow.offA + uv.normal)),
                            igcFxUnpack(sampleMap(normal, flow.offB + uv.normal)), flow.w);
        float3 n = matOn(FunctionIGCToggleFlowNormal) ? nFlow : igcFxUnpack(sampleMap(normal, uv.normal));
        float3 firstN = igcFxDetailNormal(n, detailUv, inSet);
        float3 secondN = igcFxDetailNormal(igcFxUnpack(sampleMap(actor::normal2Map, uv.normal2)), detailUv, inSet);
        float rough = matOn(FunctionIGCToggleFlowRoughness) ? flow.sample(roughness, uv.roughness).x
                                                                : sampleMap(roughness, uv.roughness).x;
        float rough1 = saturate(igcFxDetailRoughness(detailUv, inSet) + rough);
        float rough2 = saturate(igcFxDetailRoughness(detailUv, inSet) +
                                sampleMap(actor::roughness2Map, uv.roughness2).x);

        float dying = saturate(appearance::age() / mat(DeathDarkenDuration));
        float held = floor(saturate(actor::deathHold() * kHoldStep));
        float glow = lerp(sampleMap(actor::emissive2Map, uv.emissive2).x, glowMap, scalar.mix) *
                     ((mat(IGCEmissiveMax) - mat(IGCEmissiveMin)) * vein + mat(IGCEmissiveMin));
        float3 highlight = actor::highlight(dot(normalize(px.viewDir), normalize(px.geomNormal)));
        float death = saturate(smoothCurve(dying)) * (1.0 - held);

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = lerp(rough2, rough1, scalar.mix) *
                      (wet * (metalness * kFxWetSmoothMetal - kFxWetSmoothBase) + 1.0);
        s.metal = boostedMetal(metalness);
        s.ao = mat(AOMultiplier) * occlusion;
        s.viewNormal = mul(lerp(secondN, firstN, scalar.mix + kFxFirstLead), i.tangentFrame());
        s.emission = actor::emitted(highlight, glow * mat(IGCEmissiveAnimMult));
        s.visible = fadeKept(i);
        s.alpha = L.alpha(albedoA, albedoB, albedoMap, flow.w);
        return s;
    }
};

/// IgcFxTranslucency with the hero translucency colour for the colour map.
public struct IgcFxHeroTranslucency<L : IIgcFxLayout> : IActorTranslucency
{
    public static float3 color(Interpolants i)
    {
        IgcFxUvs uv = L.uvs(i);
        float thickness = lerp(sampleMap(actor::translucencyMap, uv.translucency2).x,
                               sampleMap(actor::igcTranslucencyMap, uv.translucency).x,
                               IgcFxScalar.make(uv).mix);
        float strength = saturate(max(mat(TranslucencyIntensity) * thickness, mat(TranslucencyMinimumBrightness)));
        return mat(TranslucencyColorHero).xyz * strength;
    }
    public override static bool on(Interpolants i) { return sampleMap(subsurfaceMaskMap, L.uvs(i).subsurface).x > 0.5; }
};

/// `SLY_fxRnd_IGC_hero_opaque_subsurface_pbr`'s TEXCOORDs.
public struct IgcFxHeroSubsurfaceLayout : IIgcFxDetailLayout
{
    public static IgcFxUvs uvs(Interpolants i)
    {
        float4 tc11 = i.texcoord11(), tc12 = i.texcoord12(), tc13 = i.texcoord13(), tc14 = i.texcoord14(),
               tc15 = i.texcoord15(), tc16 = i.texcoord16(), tc19 = i.texcoord19(), tc20 = i.texcoord20(),
               tc21 = i.texcoord21();
        IgcFxUvs uv;
        uv.scalar = tc11.zw;
        uv.overdrive = tc12.zw;
        uv.flow = tc20.xy;
        uv.strength = tc14.xy;
        uv.ao = tc15.zw;
        uv.ao2 = tc20.zw;
        uv.metal = tc11.xy;
        uv.albedo = tc11.zw;
        uv.albedo2 = tc14.zw;
        uv.emissive = tc19.xy;
        uv.vein = tc21.xy;
        uv.emissive2 = tc13.zw;
        uv.normal = tc12.xy;
        uv.normal2 = tc15.xy;
        uv.roughness = tc21.zw;
        uv.roughness2 = tc16.xy;
        uv.translucency = tc19.zw;
        uv.translucency2 = tc13.xy;
        uv.translucencyColor = float2(0.0, 0.0);
        uv.subsurface = tc16.zw;
        return uv;
    }
    public static IgcFxDetailUvs details(Interpolants i)
    {
        float4 tc17 = i.texcoord17(), tc18 = i.texcoord18();
        IgcFxDetailUvs detailUv;
        detailUv.set1 = tc17.xy;
        detailUv.set2 = tc17.zw;
        detailUv.set3 = tc18.zw;
        detailUv.dyeMask = tc18.xy;
        return detailUv;
    }
    public static float alpha(float4 phaseA, float4 phaseB, float4 unmoved, float phaseWeight)
    {
        return matOn(FunctionIGCToggleFlowAlpha) ? lerp(phaseA.w, phaseB.w, phaseWeight) : unmoved.w;
    }
};
