// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The IGC effect-R&D characters (`SLY_fxRnd_IGC_hero_opaque_pbr`, ...): each map able to
// flow along a flow map, and a scalar map (16) that, past its frame, swaps every map for
// a second set (121, 13, 113, 202, 48) with a vein-lit band at its edge.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

// The AO the scalar map swaps in.
#ifdef D4_VK_BINDINGS
#define D4_IGC_FX_ROLE(id) \
    [[vk::binding(D4_VK_T_tex##id, 1)]] Texture2D<float4> tex##id : register(D4_T_tex##id);
#else
#define D4_IGC_FX_ROLE(id) \
    Texture2D<float4> tex##id : register(D4_T_tex##id);
#endif
#ifndef D4_T_tex121
#define D4_T_tex121 t0
#endif
D4_IGC_FX_ROLE(121)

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
    static IgcFxUvs uvs(D4Interpolants i);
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
        float2 flow = d4Sample(tex88, uvFlow).xy * 2.0 - 1.0;
        float strength = d4Sample(tex107, uvStrength).x;
        float phase = d4Time() * mat(FlowSpeed);
        float phaseA = frac(phase), phaseB = frac(phase + 0.5);
        float2 offset = float2(-((flow.x * strength) * mat(UVDistortionGlobalStrength)),
                               (strength * flow.y) * mat(UVDistortionGlobalStrength));
        IgcFxFlow o;
        o.offA = phaseA * offset;
        o.offB = phaseB * offset;
        o.w = abs(phaseA * 2.0 - 1.0);
        return o;
    }

    float4 sample(Texture2D<float4> map, float2 uv) { return lerp(d4Sample(map, offA + uv), d4Sample(map, offB + uv), w); }
};

float3 igcFxUnpack(float4 texel)
{
    float2 n = texel.xy * 2.0 - 1.0;
    return float3(n, d4NormalZ(n));
}

/// The scalar map's swap: `mix` takes the first set (1) over the second, `band` lights
/// the vein along its edge.
struct IgcFxScalar
{
    float mix, band;

    static IgcFxScalar make(IgcFxUvs uv)
    {
        float2 scalarMap = d4Sample(tex16, uv.scalar).xy;
        float past = 1.0 - saturate(scalarMap.x / (mat(IGCScalarFrame) + mat(IGCScalarFrameOffset)));
        float edge = saturate(d4Pow(past, 0.800000012) * 10.0);
        float overdrive = saturate((mat(IGCScalarFrameOverDrive) * 2.0 - 1.0) + d4Sample(tex99, uv.overdrive).x);
        IgcFxScalar o;
        o.mix = saturate(mat(IGCScalarFrameOverDriveToggle) > 0.5 ? overdrive + edge : edge);
        float near = saturate(saturate(past) * 6.66666651);
        o.band = saturate((near * 5.0) * (1.0 - near)) * scalarMap.y;
        return o;
    }
};

/// The hero form: no hit flash; AO multiplied; the second set laid under the first.
public struct IgcFxHero<L : IIgcFxLayout> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        IgcFxUvs uv = L.uvs(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        IgcFxScalar scalar = IgcFxScalar.make(uv);
        IgcFxFlow flow = IgcFxFlow.make(uv.flow, uv.strength);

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
        color = d4VertexColorTinted(color, i);
        glowMap = lerp(glowMap, (mat(FunctionIGCVeinEmissiveLeadingEdgeMult) * vein) * glowMap, scalar.band);
        color = color * wetDarken;

        float3 nFlow = lerp(igcFxUnpack(d4Sample(normal, flow.offA + uv.normal)),
                            igcFxUnpack(d4Sample(normal, flow.offB + uv.normal)), flow.w);
        float dying = saturate(d4AppearanceAge() / mat(DeathDarkenDuration));
        float held = floor(saturate(gActor[59].x * 10000.0));
        float glow = lerp(d4Sample(tex202, uv.emissive2).x, glowMap, scalar.mix) *
                     ((mat(IGCEmissiveMax) - mat(IGCEmissiveMin)) * vein + mat(IGCEmissiveMin));
        float3 vd = normalize(-p);
        float3 highlight = d4ActorHighlight(dot(normalize(vd), normalize(g)));
        float3 n = mat(FunctionIGCToggleFlowNormal) > 0.5 ? nFlow : igcFxUnpack(d4Sample(normal, uv.normal));
        float3 secondN = igcFxUnpack(d4Sample(tex48, uv.normal2));
        float rough = mat(FunctionIGCToggleFlowRoughness) > 0.5 ? flow.sample(roughness, uv.roughness).x
                                                                : d4Sample(roughness, uv.roughness).x;
        float death = saturate(d4SmoothCurve(dying)) * (1.0 - held);
        float firstWeight = scalar.mix + 0.100000001;
        float3 nDiff = n - secondN;
        float3 nMixed = float3(mat(IGCGlobalNormalIntensity) * (nDiff.x * firstWeight + secondN.x),
                               mat(IGCGlobalNormalIntensity) * (nDiff.y * firstWeight + secondN.y),
                               mat(IGCGlobalNormalIntensity) * ((secondN.z - 1.0) + nDiff.z * firstWeight) + 1.0);

        D4ActorSurface s;
        s.albedo = d4DarkenAndHighlight(color, death, highlight);
        s.roughness = lerp(d4Sample(tex113, uv.roughness2).x, rough, scalar.mix) *
                      (wet * (metalness * asfloat(0x3E75C290u) - 0.800000012) + 1.0);
        s.metal = d4BoostedMetal(metalness);
        s.ao = mat(AOMultiplier) * occlusion;
        s.viewNormal = mul(nMixed, i.tangentFrame());
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul), glow * mat(IGCEmissiveAnimMult)) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = d4FadeKept(i);
        s.alpha = L.alpha(albedoA, albedoB, albedoMap, flow.w);
        return s;
    }
};

/// `SLY_fxRnd_IGC_hero_opaque_pbr`'s TEXCOORDs.
public struct IgcFxHeroLayout : IIgcFxLayout
{
    public static IgcFxUvs uvs(D4Interpolants i)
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
        return mat(FunctionIGCToggleFlowAlpha) > 0.5 ? lerp(phaseA.w, phaseB.w, phaseWeight) : unmoved.w;
    }
};

/// The subsurface forms' translucency: the thickness swapped by the scalar map like every
/// other map, its strength tinting a colour map where the subsurface mask is set.
public struct IgcFxTranslucency<L : IIgcFxLayout> : IActorTranslucency
{
    public static float3 color(D4Interpolants i)
    {
        IgcFxUvs uv = L.uvs(i);
        float thickness = lerp(d4Sample(tex104, uv.translucency2).x, d4Sample(tex118, uv.translucency).x,
                               IgcFxScalar.make(uv).mix);
        float strength = saturate(max(mat(TranslucencyIntensity) * thickness, mat(TranslucencyMinimumBrightness)));
        return d4Sample(tex11, uv.translucencyColor).xyz * strength;
    }
    public override static bool on(D4Interpolants i) { return d4Sample(tex145, L.uvs(i).subsurface).x > 0.5; }
};

/// `SLY_fxRnd_IGC_opaque_subsurface_pbr`'s TEXCOORDs.
public struct IgcFxSubsurfaceLayout : IIgcFxLayout
{
    public static IgcFxUvs uvs(D4Interpolants i)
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
