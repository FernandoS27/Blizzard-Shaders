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
    /// The alpha from the albedo map at the flow's two phases (@p a, @p b) and unmoved (@p m).
    static float alpha(float4 a, float4 b, float4 m, float w);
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
        float a = frac(phase), b = frac(phase + 0.5);
        float2 off = float2(-((flow.x * strength) * mat(UVDistortionGlobalStrength)),
                            (strength * flow.y) * mat(UVDistortionGlobalStrength));
        IgcFxFlow f;
        f.offA = a * off;
        f.offB = b * off;
        f.w = abs(a * 2.0 - 1.0);
        return f;
    }

    float4 sample(Texture2D<float4> t, float2 uv) { return lerp(d4Sample(t, offA + uv), d4Sample(t, offB + uv), w); }
};

float3 igcFxUnpack(float4 m)
{
    float2 n = m.xy * 2.0 - 1.0;
    return float3(n, sqrt(max(1.0 - n.x * n.x - n.y * n.y, 0.0)));
}

/// The scalar map's swap: `mix` takes the first set (1) over the second, `band` lights
/// the vein along its edge.
struct IgcFxScalar
{
    float mix, band;

    static IgcFxScalar make(IgcFxUvs uv)
    {
        float2 sc = d4Sample(tex16, uv.scalar).xy;
        float past = 1.0 - saturate(sc.x / (mat(IGCScalarFrame) + mat(IGCScalarFrameOffset)));
        float edge = saturate(exp2(log2(past) * 0.800000012) * 10.0);
        float over = saturate((mat(IGCScalarFrameOverDrive) * 2.0 - 1.0) + d4Sample(tex99, uv.overdrive).x);
        IgcFxScalar s;
        s.mix = saturate(mat(IGCScalarFrameOverDriveToggle) > 0.5 ? over + edge : edge);
        float near = saturate(saturate(past) * 6.66666651);
        s.band = saturate((near * 5.0) * (1.0 - near)) * sc.y;
        return s;
    }
};

/// The hero form: no hit flash; AO multiplied; the second set laid under the first.
public struct IgcFxHero<L : IIgcFxLayout> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        IgcFxUvs uv = L.uvs(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        IgcFxScalar sc = IgcFxScalar.make(uv);
        IgcFxFlow f = IgcFxFlow.make(uv.flow, uv.strength);

        float occlusion = mat(FunctionIGCToggleFlowAO) > 0.5 ? f.sample(ao, uv.ao).x : d4Sample(ao, uv.ao).x;
        occlusion = lerp(d4Sample(tex121, uv.ao2).x, occlusion, sc.mix);
        float metalness = mat(FunctionIGCToggleFlowMetalness) > 0.5 ? d4Sample(metal, f.offA + uv.metal).x
                                                                    : d4Sample(metal, uv.metal).x;
        float4 albedoA = d4Sample(albedo, f.offA + uv.albedo), albedoB = d4Sample(albedo, f.offB + uv.albedo);
        float4 albedoMap = d4Sample(albedo, uv.albedo);
        float3 base = mat(FunctionIGCToggleFlowColor) > 0.5 ? lerp(albedoA.xyz, albedoB.xyz, f.w) : albedoMap.xyz;
        float3 color = lerp(d4Sample(tex13, uv.albedo2).xyz, base, sc.mix);
        float vein = d4Sample(tex122, uv.vein).x;
        float glowMap = mat(FunctionIGCToggleFlowEmissive) > 0.5 ? f.sample(tex86, uv.emissive).x
                                                                 : d4Sample(tex86, uv.emissive).x;
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        float wetDarken = (saturate(1.0 - metalness * 0.300000012) * -0.649999976) * wet + 1.0;
        if (mat(UseVertexColor) > 0.5)
            color = (mat(VertexColorInfluence) * (i.color0().xyz - 1.0) + 1.0) * color;
        glowMap = lerp(glowMap, (mat(FunctionIGCVeinEmissiveLeadingEdgeMult) * vein) * glowMap, sc.band);
        color = color * wetDarken;

        float3 nFlow = lerp(igcFxUnpack(d4Sample(normal, f.offA + uv.normal)), igcFxUnpack(d4Sample(normal, f.offB + uv.normal)),
                            f.w);
        float dying = saturate(d4AppearanceAge() / mat(DeathDarkenDuration));
        float held = floor(saturate(gActor[59].x * 10000.0));
        float glow = lerp(d4Sample(tex202, uv.emissive2).x, glowMap, sc.mix) *
                     ((mat(IGCEmissiveMax) - mat(IGCEmissiveMin)) * vein + mat(IGCEmissiveMin));
        float3 vd = normalize(-p);
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - dot(normalize(vd), normalize(g))) * mat(ChrHighlightFresnelPower));
        float3 n = mat(FunctionIGCToggleFlowNormal) > 0.5 ? nFlow : igcFxUnpack(d4Sample(normal, uv.normal));
        float3 n2 = igcFxUnpack(d4Sample(tex48, uv.normal2));
        float rough = mat(FunctionIGCToggleFlowRoughness) > 0.5 ? f.sample(roughness, uv.roughness).x
                                                                : d4Sample(roughness, uv.roughness).x;
        float death = saturate(dying * dying * (3.0 - dying * 2.0)) * (1.0 - held);
        float k = sc.mix + 0.100000001;
        float3 nd = n - n2;
        float3 nt = float3(mat(IGCGlobalNormalIntensity) * (nd.x * k + n2.x), mat(IGCGlobalNormalIntensity) * (nd.y * k + n2.y),
                           mat(IGCGlobalNormalIntensity) * ((n2.z - 1.0) + nd.z * k) + 1.0);

        D4ActorSurface s;
        s.albedo = mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death));
        s.roughness = lerp(d4Sample(tex113, uv.roughness2).x, rough, sc.mix) *
                      (wet * (metalness * asfloat(0x3E75C290u) - 0.800000012) + 1.0);
        s.metal = saturate(metalness * 1.20000005);
        s.ao = mat(AOMultiplier) * occlusion;
        s.viewNormal = mul(nt, float3x3(t.xyz, cross(g, t.xyz) * t.w, g));
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul), glow * mat(IGCEmissiveAnimMult)) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = i.color1().x >= d4DitherThreshold(i.position().xy);
        s.alpha = L.alpha(albedoA, albedoB, albedoMap, f.w);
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
        IgcFxUvs u;
        u.scalar = tc12.zw;
        u.overdrive = tc13.zw;
        u.flow = tc15.xy;
        u.strength = tc17.xy;
        u.ao = tc12.xy;
        u.ao2 = tc15.zw;
        u.metal = tc11.xy;
        u.albedo = tc12.zw;
        u.albedo2 = tc17.zw;
        u.emissive = tc14.zw;
        u.vein = tc16.xy;
        u.emissive2 = tc16.zw;
        u.normal = tc14.xy;
        u.normal2 = tc11.zw;
        u.roughness = tc18.xy;
        u.roughness2 = tc13.xy;
        u.translucency = u.translucency2 = u.translucencyColor = u.subsurface = float2(0.0, 0.0);
        return u;
    }
    public static float alpha(float4 a, float4 b, float4 m, float w)
    {
        return mat(FunctionIGCToggleFlowAlpha) > 0.5 ? lerp(a.w, b.w, w) : m.w;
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
        float t = saturate(max(mat(TranslucencyIntensity) * thickness, mat(TranslucencyMinimumBrightness)));
        return d4Sample(tex11, uv.translucencyColor).xyz * t;
    }
    public static bool on(D4Interpolants i) { return d4Sample(tex145, L.uvs(i).subsurface).x > 0.5; }
};

/// `SLY_fxRnd_IGC_opaque_subsurface_pbr`'s TEXCOORDs.
public struct IgcFxSubsurfaceLayout : IIgcFxLayout
{
    public static IgcFxUvs uvs(D4Interpolants i)
    {
        float4 tc11 = i.texcoord11(), tc12 = i.texcoord12(), tc13 = i.texcoord13(), tc14 = i.texcoord14(),
               tc15 = i.texcoord15(), tc16 = i.texcoord16(), tc17 = i.texcoord17(), tc18 = i.texcoord18(),
               tc19 = i.texcoord19();
        IgcFxUvs u;
        u.scalar = tc11.zw;
        u.overdrive = tc12.zw;
        u.flow = tc18.zw;
        u.strength = tc14.xy;
        u.ao = tc16.xy;
        u.ao2 = tc19.xy;
        u.metal = tc11.xy;
        u.albedo = tc11.zw;
        u.albedo2 = tc15.xy;
        u.emissive = tc18.xy;
        u.vein = tc19.zw;
        u.emissive2 = tc13.zw;
        u.normal = tc12.xy;
        u.normal2 = tc15.zw;
        u.roughness = i.texcoord20().xy;
        u.roughness2 = tc16.zw;
        u.translucency = tc17.zw;
        u.translucency2 = tc13.xy;
        u.translucencyColor = tc14.zw;
        u.subsurface = tc17.xy;
        return u;
    }
    public static float alpha(float4 a, float4 b, float4 m, float w) { return 1.0; }
};
