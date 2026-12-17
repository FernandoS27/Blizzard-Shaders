// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The IGC effect-R&D characters (`SLY_fxRnd_IGC_hero_opaque_pbr`, ...): each map able to
// flow along a flow map, and a scalar map (16) that, past its frame, swaps every map for
// a second set (121, 13, 113, 202, 48) with a vein-lit band at its edge.

#include "prelude.slangh"

/// The scalar frame's edge power and gain, the band's nearness and gain, the first set's
/// lead, and the wet's smoothing (0.24 folded).
static const float kFxEdgePower = 0.8;
static const float kFxEdgeGain = 10.0;
static const float kFxNearGain = 6.6666665;
static const float kFxBandGain = 5.0;
static const float kFxFirstLead = 0.1;
static const float kFxWetSmoothMetal = asfloat(0x3E75C290u);
static const float kFxWetSmoothBase = 0.8;

/// Where a character reads each map.
public struct IgcFxUvs
{
    public float2 scalar, overdrive, flow, strength, ao, ao2, metal, albedo, albedo2, emissive, vein, emissive2, normal,
        normal2, roughness, roughness2;
    /// The translucency's (the subsurface forms').
    public float2 translucency, translucency2, translucencyColor, subsurface;
}

public interface IIgcFxLayout
{
    static IgcFxUvs uvs(Interpolants i);
    /// The alpha from the albedo map at the flow's two phases (@p phaseA, @p phaseB) and unmoved (@p unmoved).
    static float alpha(float4 phaseA, float4 phaseB, float4 unmoved, float phaseWeight);
}

/// The flow: two phases half a cycle apart, each offsetting the UV along the flow map,
/// blended by the distance from the cycle's middle (IgcSlyFlow on other TEXCOORDs).
struct IgcFxFlow
{
    float2 offA, offB;
    float w;

    static IgcFxFlow make(float2 uvFlow, float2 uvStrength)
    {
        float2 flow = toSigned(sampleMap(flowMap, uvFlow).xy);
        float strength = sampleMap(actor::flowStrengthMap, uvStrength).x;
        float phase = scene::time() * mat(FlowSpeed);
        float phaseA = frac(phase), phaseB = frac(phase + 0.5);
        float2 offset = float2(-((flow.x * strength) * mat(UVDistortionGlobalStrength)),
                               (strength * flow.y) * mat(UVDistortionGlobalStrength));
        IgcFxFlow o;
        o.offA = phaseA * offset;
        o.offB = phaseB * offset;
        o.w = abs(toSigned(phaseA));
        return o;
    }

    float4 sample(Texture2D<float4> map, float2 uv) { return lerp(sampleMap(map, offA + uv), sampleMap(map, offB + uv),
                                                                  w); }
};

float3 igcFxUnpack(float4 texel)
{
    float2 n = toSigned(texel.xy);
    return float3(n, normalZ(n));
}

/// The scalar map's swap: `mix` takes the first set (1) over the second, `band` lights
/// the vein along its edge.
struct IgcFxScalar
{
    float mix, band;

    static IgcFxScalar make(IgcFxUvs uv)
    {
        float2 scalarMap = sampleMap(actor::scalarMap, uv.scalar).xy;
        float past = 1.0 - saturate(scalarMap.x / (mat(IGCScalarFrame) + mat(IGCScalarFrameOffset)));
        float edge = saturate(powExp2(past, kFxEdgePower) * kFxEdgeGain);
        float overdrive = saturate(toSigned(mat(IGCScalarFrameOverDrive)) +
                                   sampleMap(actor::overdriveMap, uv.overdrive).x);
        IgcFxScalar o;
        o.mix = saturate(matOn(IGCScalarFrameOverDriveToggle) ? overdrive + edge : edge);
        float near = saturate(saturate(past) * kFxNearGain);
        o.band = saturate((near * kFxBandGain) * (1.0 - near)) * scalarMap.y;
        return o;
    }
};

/// The hero form: no hit flash; AO multiplied; the second set laid under the first.
public struct IgcFxHero<L : IIgcFxLayout> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        IgcFxUvs uv = L.uvs(i);
        actor::Pixel px = actor::Pixel(i);
        IgcFxScalar scalar = IgcFxScalar.make(uv);
        IgcFxFlow flow = IgcFxFlow.make(uv.flow, uv.strength);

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
        color = actor::vertexColorTinted(color, i);
        glowMap = lerp(glowMap, (mat(FunctionIGCVeinEmissiveLeadingEdgeMult) * vein) * glowMap, scalar.band);
        color = color * wetDarken;

        float3 nFlow = lerp(igcFxUnpack(sampleMap(normal, flow.offA + uv.normal)),
                            igcFxUnpack(sampleMap(normal, flow.offB + uv.normal)), flow.w);
        float dying = saturate(appearance::age() / mat(DeathDarkenDuration));
        float held = floor(saturate(actor::deathHold() * kHoldStep));
        float glow = lerp(sampleMap(actor::emissive2Map, uv.emissive2).x, glowMap, scalar.mix) *
                     ((mat(IGCEmissiveMax) - mat(IGCEmissiveMin)) * vein + mat(IGCEmissiveMin));
        float3 highlight = actor::highlight(dot(normalize(px.viewDir), normalize(px.geomNormal)));
        float3 n = matOn(FunctionIGCToggleFlowNormal) ? nFlow : igcFxUnpack(sampleMap(normal, uv.normal));
        float3 secondN = igcFxUnpack(sampleMap(actor::normal2Map, uv.normal2));
        float rough = matOn(FunctionIGCToggleFlowRoughness) ? flow.sample(roughness, uv.roughness).x
                                                                : sampleMap(roughness, uv.roughness).x;
        float death = saturate(smoothCurve(dying)) * (1.0 - held);
        float firstWeight = scalar.mix + kFxFirstLead;
        float3 nDiff = n - secondN;
        float3 nMixed = float3(mat(IGCGlobalNormalIntensity) * (nDiff.x * firstWeight + secondN.x),
                               mat(IGCGlobalNormalIntensity) * (nDiff.y * firstWeight + secondN.y),
                               mat(IGCGlobalNormalIntensity) * ((secondN.z - 1.0) + nDiff.z * firstWeight) + 1.0);

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = lerp(sampleMap(actor::roughness2Map, uv.roughness2).x, rough, scalar.mix) *
                      (wet * (metalness * kFxWetSmoothMetal - kFxWetSmoothBase) + 1.0);
        s.metal = boostedMetal(metalness);
        s.ao = mat(AOMultiplier) * occlusion;
        s.viewNormal = mul(nMixed, i.tangentFrame());
        s.emission = actor::emitted(highlight, glow * mat(IGCEmissiveAnimMult));
        s.visible = fadeKept(i);
        s.alpha = L.alpha(albedoA, albedoB, albedoMap, flow.w);
        return s;
    }
};

/// `SLY_fxRnd_IGC_hero_opaque_pbr`'s TEXCOORDs.
public struct IgcFxHeroLayout : IIgcFxLayout
{
    public static IgcFxUvs uvs(Interpolants i)
    {
        float4 tc11 = i.texcoord11(), tc12 = i.texcoord12(), tc13 = i.texcoord13(), tc14 = i.texcoord14(),
               tc15 = i.texcoord15(), tc16 = i.texcoord16(), tc17 = i.texcoord17(), tc18 = i.texcoord18();
        IgcFxUvs uv;
        uv.scalar = tc12.zw;
        uv.overdrive = tc13.zw;
        uv.flow = tc15.xy;
        uv.strength = tc17.xy;
        uv.ao = tc12.xy;
        uv.ao2 = tc15.zw;
        uv.metal = tc11.xy;
        uv.albedo = tc12.zw;
        uv.albedo2 = tc17.zw;
        uv.emissive = tc14.zw;
        uv.vein = tc16.xy;
        uv.emissive2 = tc16.zw;
        uv.normal = tc14.xy;
        uv.normal2 = tc11.zw;
        uv.roughness = tc18.xy;
        uv.roughness2 = tc13.xy;
        uv.translucency = uv.translucency2 = uv.translucencyColor = uv.subsurface = float2(0.0, 0.0);
        return uv;
    }
    public static float alpha(float4 phaseA, float4 phaseB, float4 unmoved, float phaseWeight)
    {
        return matOn(FunctionIGCToggleFlowAlpha) ? lerp(phaseA.w, phaseB.w, phaseWeight) : unmoved.w;
    }
};

/// The subsurface forms' translucency: the thickness swapped by the scalar map like every
/// other map, its strength tinting a colour map where the subsurface mask is set.
public struct IgcFxTranslucency<L : IIgcFxLayout> : IActorTranslucency
{
    public static float3 color(Interpolants i)
    {
        IgcFxUvs uv = L.uvs(i);
        float thickness = lerp(sampleMap(actor::translucencyMap, uv.translucency2).x,
                               sampleMap(actor::igcTranslucencyMap, uv.translucency).x,
                               IgcFxScalar.make(uv).mix);
        float strength = saturate(max(mat(TranslucencyIntensity) * thickness, mat(TranslucencyMinimumBrightness)));
        return sampleMap(actor::translucencyColorMap, uv.translucencyColor).xyz * strength;
    }
    public override static bool on(Interpolants i) { return sampleMap(subsurfaceMaskMap, L.uvs(i).subsurface).x > 0.5; }
};

/// `SLY_fxRnd_IGC_opaque_subsurface_pbr`'s TEXCOORDs.
public struct IgcFxSubsurfaceLayout : IIgcFxLayout
{
    public static IgcFxUvs uvs(Interpolants i)
    {
        float4 tc11 = i.texcoord11(), tc12 = i.texcoord12(), tc13 = i.texcoord13(), tc14 = i.texcoord14(),
               tc15 = i.texcoord15(), tc16 = i.texcoord16(), tc17 = i.texcoord17(), tc18 = i.texcoord18(),
               tc19 = i.texcoord19();
        IgcFxUvs uv;
        uv.scalar = tc11.zw;
        uv.overdrive = tc12.zw;
        uv.flow = tc18.zw;
        uv.strength = tc14.xy;
        uv.ao = tc16.xy;
        uv.ao2 = tc19.xy;
        uv.metal = tc11.xy;
        uv.albedo = tc11.zw;
        uv.albedo2 = tc15.xy;
        uv.emissive = tc18.xy;
        uv.vein = tc19.zw;
        uv.emissive2 = tc13.zw;
        uv.normal = tc12.xy;
        uv.normal2 = tc15.zw;
        uv.roughness = i.texcoord20().xy;
        uv.roughness2 = tc16.zw;
        uv.translucency = tc17.zw;
        uv.translucency2 = tc13.xy;
        uv.translucencyColor = tc14.zw;
        uv.subsurface = tc17.xy;
        return uv;
    }
    public static float alpha(float4 phaseA, float4 phaseB, float4 unmoved, float phaseWeight) { return 1.0; }
};
