// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `SLY_fxRnd_IGC_hero_opaque_subsurface_pbr`: the IGC effect-R&D hero (IgcFxHero) with the
// dye mask's detail sets laid over each of the two map sets, and the hero translucency.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// The detail sets' maps (normal 212..214, roughness 218..220) and the dye mask.
public struct IgcFxDetailUvs
{
    public float2 set1, set2, set3, dyeMask;
}

public interface IIgcFxDetailLayout : IIgcFxLayout
{
    static IgcFxDetailUvs details(D4Interpolants i);
}

/// The three detail sets' maps laid stepwise over @p baseN by the weights @p inSet
/// (a set's one-hot weights, or a mask's).
float3 igcFxDetailNormal(float3 baseN, IgcFxDetailUvs detailUv, float3 inSet)
{
    float2 detail1 = d4Sample(tex212, detailUv.set1).xy * 2.0 - 1.0;
    float2 detail2 = d4Sample(tex213, detailUv.set2).xy * 2.0 - 1.0;
    float2 detail3 = d4Sample(tex214, detailUv.set3).xy * 2.0 - 1.0;
    return D4DetailNormal(baseN, D4DetailLayer(detail1, inSet.x, mat(NormalIntensityDetailMap1)))
               .overStepwise(D4DetailLayer(detail2, inSet.y, mat(NormalIntensityDetailMap2)))
               .overStepwise(D4DetailLayer(detail3, inSet.z, mat(NormalIntensityDetailMap3)))
               .unit();
}

/// The detail sets' roughness offsets.
float igcFxDetailRoughness(IgcFxDetailUvs detailUv, float3 inSet)
{
    return ((d4Sample(tex218, detailUv.set1).x * 2.0 - 1.0) * inSet.x * mat(RoughnessIntensityDetailMap1) +
            (mat(RoughnessIntensityDetailMap2) * (d4Sample(tex219, detailUv.set2).x * 2.0 - 1.0)) * inSet.y) +
           (d4Sample(tex220, detailUv.set3).x * 2.0 - 1.0) * inSet.z * mat(RoughnessIntensityDetailMap3);
}

/// IgcFxHero with detail sets: each set's normal and roughness take the details before
/// the scalar map mixes them, the normals at the mix lifted by a tenth. No vertex colour,
/// no global normal intensity; the fade's dither reads COLOR0.
public struct IgcFxHeroDetail<L : IIgcFxDetailLayout> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        IgcFxUvs uv = L.uvs(i);
        IgcFxDetailUvs detailUv = L.details(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        IgcFxScalar scalar = IgcFxScalar.make(uv);
        IgcFxFlow flow = IgcFxFlow.make(uv.flow, uv.strength);
        float3 inSet = d4DetailSetWeights(d4Sample(tex54, detailUv.dyeMask).x);

        float occlusion = mat(FunctionIGCToggleFlowAO) > 0.5 ? flow.sample(ao, uv.ao).x : d4Sample(ao, uv.ao).x;
        occlusion = lerp(d4Sample(tex121, uv.ao2).x, occlusion, scalar.mix);
        float metalness = mat(FunctionIGCToggleFlowMetalness) > 0.5 ? d4Sample(metal, flow.offA + uv.metal).x
                                                                    : d4Sample(metal, uv.metal).x;
        float4 albedoA = d4Sample(albedo, flow.offA + uv.albedo), albedoB = d4Sample(albedo, flow.offB + uv.albedo);
        float4 albedoMap = d4Sample(albedo, uv.albedo);
        float3 base = mat(FunctionIGCToggleFlowColor) > 0.5 ? lerp(albedoA.xyz, albedoB.xyz, flow.w) : albedoMap.xyz;
        float3 color = lerp(d4Sample(tex13, uv.albedo2).xyz, base, scalar.mix);
        float vein = d4Sample(tex122, uv.vein).x;
        float glowMap = mat(FunctionIGCToggleFlowEmissive) > 0.5 ? flow.sample(tex86, uv.emissive).x
                                                                 : d4Sample(tex86, uv.emissive).x;
        float wet = d4ActorWetness();
        float wetDarken = (saturate(1.0 - metalness * 0.300000012) * -0.649999976) * wet + 1.0;
        glowMap = lerp(glowMap, (mat(FunctionIGCVeinEmissiveLeadingEdgeMult) * vein) * glowMap, scalar.band);
        color = color * wetDarken;

        float3 nFlow = lerp(igcFxUnpack(d4Sample(normal, flow.offA + uv.normal)),
                            igcFxUnpack(d4Sample(normal, flow.offB + uv.normal)), flow.w);
        float3 n = mat(FunctionIGCToggleFlowNormal) > 0.5 ? nFlow : igcFxUnpack(d4Sample(normal, uv.normal));
        float3 firstN = igcFxDetailNormal(n, detailUv, inSet);
        float3 secondN = igcFxDetailNormal(igcFxUnpack(d4Sample(tex48, uv.normal2)), detailUv, inSet);
        float rough = mat(FunctionIGCToggleFlowRoughness) > 0.5 ? flow.sample(roughness, uv.roughness).x
                                                                : d4Sample(roughness, uv.roughness).x;
        float rough1 = saturate(igcFxDetailRoughness(detailUv, inSet) + rough);
        float rough2 = saturate(igcFxDetailRoughness(detailUv, inSet) + d4Sample(tex113, uv.roughness2).x);

        float dying = saturate(d4AppearanceAge() / mat(DeathDarkenDuration));
        float held = floor(saturate(gActor[59].x * 10000.0));
        float glow = lerp(d4Sample(tex202, uv.emissive2).x, glowMap, scalar.mix) *
                     ((mat(IGCEmissiveMax) - mat(IGCEmissiveMin)) * vein + mat(IGCEmissiveMin));
        float3 vd = normalize(-p);
        float3 highlight = d4ActorHighlight(dot(normalize(vd), normalize(g)));
        float death = saturate(d4SmoothCurve(dying)) * (1.0 - held);

        D4ActorSurface s;
        s.albedo = d4DarkenAndHighlight(color, death, highlight);
        s.roughness = lerp(rough2, rough1, scalar.mix) * (wet * (metalness * asfloat(0x3E75C290u) - 0.800000012) + 1.0);
        s.metal = d4BoostedMetal(metalness);
        s.ao = mat(AOMultiplier) * occlusion;
        s.viewNormal = mul(lerp(secondN, firstN, scalar.mix + 0.100000001), i.tangentFrame());
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul), glow * mat(IGCEmissiveAnimMult)) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = d4FadeKept(i);
        s.alpha = L.alpha(albedoA, albedoB, albedoMap, flow.w);
        return s;
    }
};

/// IgcFxTranslucency with the hero translucency colour for the colour map.
public struct IgcFxHeroTranslucency<L : IIgcFxLayout> : IActorTranslucency
{
    public static float3 color(D4Interpolants i)
    {
        IgcFxUvs uv = L.uvs(i);
        float thickness = lerp(d4Sample(tex104, uv.translucency2).x, d4Sample(tex118, uv.translucency).x,
                               IgcFxScalar.make(uv).mix);
        float strength = saturate(max(mat(TranslucencyIntensity) * thickness, mat(TranslucencyMinimumBrightness)));
        return mat(TranslucencyColorHero).xyz * strength;
    }
    public override static bool on(D4Interpolants i) { return d4Sample(tex145, L.uvs(i).subsurface).x > 0.5; }
};

/// `SLY_fxRnd_IGC_hero_opaque_subsurface_pbr`'s TEXCOORDs.
public struct IgcFxHeroSubsurfaceLayout : IIgcFxDetailLayout
{
    public static IgcFxUvs uvs(D4Interpolants i)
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
    public static IgcFxDetailUvs details(D4Interpolants i)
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
        return mat(FunctionIGCToggleFlowAlpha) > 0.5 ? lerp(phaseA.w, phaseB.w, phaseWeight) : unmoved.w;
    }
};
