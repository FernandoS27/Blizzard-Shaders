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

/// igcDetailNormal over a given base normal @p nb, each layer's z scaled before its
/// normalization's.
float3 igcFxDetailNormal(float3 nb, IgcFxDetailUvs du, float3 d)
{
    float2 n1 = d4Sample(tex212, du.set1).xy * 2.0 - 1.0;
    float2 n2 = d4Sample(tex213, du.set2).xy * 2.0 - 1.0;
    float2 n3 = d4Sample(tex214, du.set3).xy * 2.0 - 1.0;
    float z1 = (sqrt(max(1.0 - n1.x * n1.x - n1.y * n1.y, 0.0)) - 1.0) * d.x + 1.0;
    float z2 = (sqrt(max(1.0 - n2.x * n2.x - n2.y * n2.y, 0.0)) - 1.0) * d.y + 1.0;
    float z3 = (sqrt(max(1.0 - n3.x * n3.x - n3.y * n3.y, 0.0)) - 1.0) * d.z + 1.0;
    float k1 = d.x * mat(NormalIntensityDetailMap1);
    float3 a = float3(nb.x * z1 + k1 * n1.x * nb.z, nb.y * z1 + k1 * n1.y * nb.z, nb.z * z1);
    float ra = rsqrt(dot(a, a));
    float za = ra * a.z;
    float k2 = mat(NormalIntensityDetailMap2) * d.y;
    float3 b = float3((a.x * z2) * ra + k2 * n2.x * za, (a.y * z2) * ra + k2 * n2.y * za, za * z2);
    float rb = rsqrt(dot(b, b));
    float zb = rb * b.z;
    float k3 = mat(NormalIntensityDetailMap3) * d.z;
    float3 c = float3((b.x * z3) * rb + k3 * n3.x * zb, (b.y * z3) * rb + k3 * n3.y * zb, zb * z3);
    return c * rsqrt(dot(c, c));
}

/// The detail sets' roughness offsets.
float igcFxDetailRoughness(IgcFxDetailUvs du, float3 d)
{
    return ((d4Sample(tex218, du.set1).x * 2.0 - 1.0) * d.x * mat(RoughnessIntensityDetailMap1) +
            (mat(RoughnessIntensityDetailMap2) * (d4Sample(tex219, du.set2).x * 2.0 - 1.0)) * d.y) +
           (d4Sample(tex220, du.set3).x * 2.0 - 1.0) * d.z * mat(RoughnessIntensityDetailMap3);
}

/// IgcFxHero with detail sets: each set's normal and roughness take the details before
/// the scalar map mixes them, the normals at the mix lifted by a tenth. No vertex colour,
/// no global normal intensity; the fade's dither reads COLOR0.
public struct IgcFxHeroDetail<L : IIgcFxDetailLayout> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        IgcFxUvs uv = L.uvs(i);
        IgcFxDetailUvs du = L.details(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        IgcFxScalar sc = IgcFxScalar.make(uv);
        IgcFxFlow f = IgcFxFlow.make(uv.flow, uv.strength);
        float3 d = igcDetailSets(d4Sample(tex54, du.dyeMask).x);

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
        glowMap = lerp(glowMap, (mat(FunctionIGCVeinEmissiveLeadingEdgeMult) * vein) * glowMap, sc.band);
        color = color * wetDarken;

        float3 nFlow = lerp(igcFxUnpack(d4Sample(normal, f.offA + uv.normal)), igcFxUnpack(d4Sample(normal, f.offB + uv.normal)),
                            f.w);
        float3 n = mat(FunctionIGCToggleFlowNormal) > 0.5 ? nFlow : igcFxUnpack(d4Sample(normal, uv.normal));
        float3 n1 = igcFxDetailNormal(n, du, d);
        float3 n2 = igcFxDetailNormal(igcFxUnpack(d4Sample(tex48, uv.normal2)), du, d);
        float rough = mat(FunctionIGCToggleFlowRoughness) > 0.5 ? f.sample(roughness, uv.roughness).x
                                                                : d4Sample(roughness, uv.roughness).x;
        float rough1 = saturate(igcFxDetailRoughness(du, d) + rough);
        float rough2 = saturate(igcFxDetailRoughness(du, d) + d4Sample(tex113, uv.roughness2).x);

        float dying = saturate(d4AppearanceAge() / mat(DeathDarkenDuration));
        float held = floor(saturate(gActor[59].x * 10000.0));
        float glow = lerp(d4Sample(tex202, uv.emissive2).x, glowMap, sc.mix) *
                     ((mat(IGCEmissiveMax) - mat(IGCEmissiveMin)) * vein + mat(IGCEmissiveMin));
        float3 vd = normalize(-p);
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - dot(normalize(vd), normalize(g))) * mat(ChrHighlightFresnelPower));
        float death = saturate(dying * dying * (3.0 - dying * 2.0)) * (1.0 - held);

        D4ActorSurface s;
        s.albedo = mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death));
        s.roughness = lerp(rough2, rough1, sc.mix) * (wet * (metalness * asfloat(0x3E75C290u) - 0.800000012) + 1.0);
        s.metal = saturate(metalness * 1.20000005);
        s.ao = mat(AOMultiplier) * occlusion;
        s.viewNormal = mul(lerp(n2, n1, sc.mix + 0.100000001), float3x3(t.xyz, cross(g, t.xyz) * t.w, g));
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul), glow * mat(IGCEmissiveAnimMult)) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = i.color0().x >= d4DitherThreshold(i.position().xy);
        s.alpha = L.alpha(albedoA, albedoB, albedoMap, f.w);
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
        float t = saturate(max(mat(TranslucencyIntensity) * thickness, mat(TranslucencyMinimumBrightness)));
        return mat(TranslucencyColorHero).xyz * t;
    }
    public static bool on(D4Interpolants i) { return d4Sample(tex145, L.uvs(i).subsurface).x > 0.5; }
};

/// `SLY_fxRnd_IGC_hero_opaque_subsurface_pbr`'s TEXCOORDs.
public struct IgcFxHeroSubsurfaceLayout : IIgcFxDetailLayout
{
    public static IgcFxUvs uvs(D4Interpolants i)
    {
        float4 tc11 = i.texcoord11(), tc12 = i.texcoord12(), tc13 = i.texcoord13(), tc14 = i.texcoord14(),
               tc15 = i.texcoord15(), tc16 = i.texcoord16(), tc19 = i.texcoord19(), tc20 = i.texcoord20(),
               tc21 = i.texcoord21();
        IgcFxUvs u;
        u.scalar = tc11.zw;
        u.overdrive = tc12.zw;
        u.flow = tc20.xy;
        u.strength = tc14.xy;
        u.ao = tc15.zw;
        u.ao2 = tc20.zw;
        u.metal = tc11.xy;
        u.albedo = tc11.zw;
        u.albedo2 = tc14.zw;
        u.emissive = tc19.xy;
        u.vein = tc21.xy;
        u.emissive2 = tc13.zw;
        u.normal = tc12.xy;
        u.normal2 = tc15.xy;
        u.roughness = tc21.zw;
        u.roughness2 = tc16.xy;
        u.translucency = tc19.zw;
        u.translucency2 = tc13.xy;
        u.translucencyColor = float2(0.0, 0.0);
        u.subsurface = tc16.zw;
        return u;
    }
    public static IgcFxDetailUvs details(D4Interpolants i)
    {
        float4 tc17 = i.texcoord17(), tc18 = i.texcoord18();
        IgcFxDetailUvs u;
        u.set1 = tc17.xy;
        u.set2 = tc17.zw;
        u.set3 = tc18.zw;
        u.dyeMask = tc18.xy;
        return u;
    }
    public static float alpha(float4 a, float4 b, float4 m, float w)
    {
        return mat(FunctionIGCToggleFlowAlpha) > 0.5 ? lerp(a.w, b.w, w) : m.w;
    }
};
