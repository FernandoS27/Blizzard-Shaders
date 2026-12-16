// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The in-game cinematics' characters (`IGC_opaque_pbr`, its `_FullPrecision`, `_erode`
// and `_rbd_vat`, and `IGC_doublesided_pbr`): the hero's detail sets and dyes, a
// procedural blood that flows down the UV's v, the NPCs' vertex colour and death
// darkening; no frost, no rim glow.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

// The procedural blood's normal map (its flow map is 12; 45 masks the normal map 49).
#ifdef D4_VK_BINDINGS
#define D4_IGC_ROLE(id) \
    [[vk::binding(D4_VK_T_tex##id, 1)]] Texture2D<float4> tex##id : register(D4_T_tex##id);
#else
#define D4_IGC_ROLE(id) \
    Texture2D<float4> tex##id : register(D4_T_tex##id);
#endif
#ifndef D4_T_tex52
#define D4_T_tex52 t0
#endif
D4_IGC_ROLE(52)

/// An IGC program's UV sets.
public struct IgcPbrUvs
{
    /// Metal (xy), the masked normal map (zw).
    public float4 a;
    /// Albedo (xy, also the blood's flow), AO (zw).
    public float4 b;
    /// The normal map (xy), the first detail set (zw).
    public float4 c;
    /// The second and third detail sets.
    public float4 d;
    public float2 dyeMask;
    public float2 distortion;
    /// The normal map's mask (45).
    public float2 normalMask;
    /// `_erode`'s map (87).
    public float2 erode;
};

/// Where an IGC program's UV sets sit.
public interface IIgcPbrLayout
{
    static IgcPbrUvs uvs(D4Interpolants i);
}

/// The base maps in four sets, the dye mask and the distortion after them, the normal
/// map's mask last.
IgcPbrUvs igcPbrUvs(float4 setA, float4 setB, float4 setC, float4 setD, float4 dyeDistort, float4 maskSet)
{
    IgcPbrUvs uv = (IgcPbrUvs)0;
    uv.a = setA;
    uv.b = setB;
    uv.c = setC;
    uv.d = setD;
    uv.dyeMask = dyeDistort.xy;
    uv.distortion = dyeDistort.zw;
    uv.normalMask = maskSet.xy;
    return uv;
}

/// From TEXCOORD12.
public struct IgcPbrSets12 : IIgcPbrLayout
{
    public static IgcPbrUvs uvs(D4Interpolants i)
    {
        return igcPbrUvs(i.texcoord12(), i.texcoord13(), i.texcoord14(), i.texcoord15(), i.texcoord16(), i.texcoord17());
    }
};

/// `_rbd_vat`: from TEXCOORD14, after the vertex animation's.
public struct IgcPbrSets14 : IIgcPbrLayout
{
    public static IgcPbrUvs uvs(D4Interpolants i)
    {
        return igcPbrUvs(i.texcoord14(), i.texcoord15(), i.texcoord16(), i.texcoord17(), i.texcoord18(), i.texcoord19());
    }
};

/// `_erode`: the erode map takes the distortion's place, which moves to 17 before the mask.
public struct IgcPbrSetsErode : IIgcPbrLayout
{
    public static IgcPbrUvs uvs(D4Interpolants i)
    {
        IgcPbrUvs uv = IgcPbrSets12.uvs(i);
        uv.erode = i.texcoord16().zw;
        uv.distortion = i.texcoord17().xy;
        uv.normalMask = i.texcoord17().zw;
        return uv;
    }
};

/// The normal the surface writes, from the tangent-space one.
public interface IIgcPbrNormal
{
    static float3 apply(float3 normal, float3x3 tbn);
}

public struct IgcPbrNormal : IIgcPbrNormal
{
    public static float3 apply(float3 normal, float3x3 tbn) { return mul(normal, tbn); }
};

/// `IGC_opaque_pbr_FullPrecision`: the tilt scaled by IGCOverallNormalIntensity.
public struct IgcPbrNormalScaled : IIgcPbrNormal
{
    public static float3 apply(float3 normal, float3x3 tbn)
    {
        float intensity = mat(IGCOverallNormalIntensity);
        return mul(float3(intensity * normal.x, intensity * normal.y, intensity * (normal.z - 1.0) + 1.0), tbn);
    }
};

/// What the pixel's coverage is, and any change it makes to the albedo.
public interface IIgcPbrCoverage
{
    static void apply(inout D4ActorSurface s, float albedoAlpha, IgcPbrUvs uv, float3 viewDir, D4Interpolants i);
}

/// The vertex fade on the second colour; the alpha test on the albedo's alpha.
public struct IgcPbrFade : IIgcPbrCoverage
{
    public static void apply(inout D4ActorSurface s, float albedoAlpha, IgcPbrUvs uv, float3 viewDir, D4Interpolants i)
    {
        s.visible = d4FadeKept(i);
        s.alpha = albedoAlpha;
    }
};

/// `_erode`: the erode map's edge, against IGCScalarFrame, greys the albedo and wears
/// the alpha away (the pass keeps what stays at or under its reference).
public struct IgcPbrErode : IIgcPbrCoverage
{
    public static void apply(inout D4ActorSurface s, float albedoAlpha, IgcPbrUvs uv, float3 viewDir, D4Interpolants i)
    {
        float2 erode = d4Sample(tex87, uv.erode).xy;
        float edge = clamp(1.0 - erode.x / clamp(mat(IGCScalarFrame), 0.00999999978, 1.10000002), 0.0, 1.0) *
                     (1.0 - erode.y);
        s.albedo = (saturate(d4LumaRec709(s.albedo)) - s.albedo) * (edge * 20.0) + s.albedo;
        s.visible = d4FadeKept(i);
        s.alpha = (1.0 - albedoAlpha) + edge;
    }
};

/// `IGC_doublesided_pbr`: no vertex fade; the alpha, faded where the surface turns
/// edge-on, dithered as the hair's strands.
public struct IgcPbrEdgeDither : IIgcPbrCoverage
{
    public static void apply(inout D4ActorSurface s, float albedoAlpha, IgcPbrUvs uv, float3 viewDir, D4Interpolants i)
    {
        s.visible = true;
        s.alpha = hairDither((saturate(abs(dot(viewDir, i.viewNormal())) * 10.0) * albedoAlpha) * mat(AlphaBrightnessGlobal),
                             i.position().xy);
    }
};

/// An IGC program's normals: the detail one, the blood's over it, and the hit flash's
/// fresnel by the latter.
public struct IgcPbrNormals
{
    public float3 n, blood;
    public float3x3 tbn;
    public float3 vd;
    /// Where the blood (or the masked map) covers.
    public float cover;
    public D4DetailSets sets;
    public float flash;
};

/// Detail normals by the dye mask's channel, then the procedural blood (or a masked
/// normal map).
public IgcPbrNormals igcPbrNormals(IgcPbrUvs uv, D4Interpolants i)
{
    float3 g = i.viewNormal();

    // The procedural blood: the flow map read twice down v, distorted, to a contrast.
    float2 distortRaw = d4SampleWith(tex105, uvNoiseSampler, uv.distortion).xy * 2.0 - 1.0;
    float2 distortion = float2(mat(UVDistortion1UStrength), mat(UVDistortion1VStrength)) * distortRaw *
                        mat(UVDistortionGlobalStrength) * d4ActorUvClock();
    float flowV = uv.b.y - mat(IGCBloodFlowSpeed) * d4Time();
    float flowA = d4Sample(tex12, distortion + float2(uv.b.x * 5.0, flowV * 3.4000001)).x;
    float flowB = d4Sample(tex12, distortion + float2(uv.b.x * 0.75, flowV * 0.51000005)).x;
    float flow = clamp(d4Pow(flowB, mat(Contrast)) * d4Pow(flowA, mat(Contrast)), -0.0500000007, 1.0);
    float bloody = mat(IGCBloody) - 1.0;
    float over = saturate(flow + bloody) - bloody;
    float bloodAmount = saturate(over > -bloody ? over * 1.29999995 : 0.0);
    float2 bloodXy = d4Sample(tex52, float2(distortion.x + uv.b.x * 10.0, flowV * 5.0 + distortion.y)).xy * 2.0 - 1.0;
    float flowSq = flow * flow;
    float3 bloodN = float3(clamp(bloodXy.x * flowSq * mat(IGCNormalIntensity), -1.0, 1.0),
                           clamp(bloodXy.y * flowSq * mat(IGCNormalIntensity), -1.0, 1.0),
                           d4NormalZ(bloodXy));
    float normalMask = d4Sample(tex45, uv.normalMask).x;
    float2 maskedXy = d4Sample(tex49, uv.a.zw).xy * 2.0 - 1.0;
    float3 maskedN = float3(maskedXy.x * normalMask * mat(IGCNormalIntensity), maskedXy.y * normalMask * mat(IGCNormalIntensity),
                            d4NormalZ(maskedXy) * normalMask);

    // Normal: the base map, then each detail set's map laid over it.
    D4DetailSets sets = D4DetailSets(uv.dyeMask, uv.c.zw, uv.d.xy, uv.d.zw);
    float3 n = sets.laidSecondStepwise(d4UnpackNormal(d4Sample(normal, uv.c.xy).xy));
    // Where the blood runs, its normal over the detail; else the masked map's added.
    float3 nBlood = n + (mat(IGCProceduralBlood) > 0.5 ? bloodAmount * (bloodN - n) : maskedN);
    float bloodCover = mat(IGCProceduralBlood) > 0.5 ? bloodAmount : normalMask;

    IgcPbrNormals o;
    o.n = n;
    o.blood = nBlood;
    o.tbn = i.tangentFrame();
    float3 nv = mul(nBlood, o.tbn);
    o.vd = normalize(-i.viewPosition());
    o.cover = bloodCover;
    o.sets = sets;

    o.flash = d4HitFlashFresnel(nv, g, o.vd);
    return o;
}

/// Detail normals by the dye mask's channel, the procedural blood (or a masked normal
/// map), dyes, character fresnel, wetness, the hit flash, the vertex colour, the death
/// darkening and the highlight.
public struct IgcPbr<L : IIgcPbrLayout, N : IIgcPbrNormal, C : IIgcPbrCoverage> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        IgcPbrUvs uv = L.uvs(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        IgcPbrNormals normals = igcPbrNormals(uv, i);
        float3x3 tbn = normals.tbn;
        float3 nBlood = normals.blood, vd = normals.vd;
        float3 v = normalize(vd);
        float nDotV = dot(v, normalize(mul(normals.n, tbn)));
        float flash = normals.flash, bloodCover = normals.cover;

        // The dye: as the hero's.
        float4 albedoMap = d4Sample(albedo, uv.b.xy);
        D4Dye dye = D4Dye(uv0.xy, normals.sets.mask, albedoMap.xyz, d4Sample(roughness, uv0.xy).x);
        float roughDetail = normals.sets.roughness(dye.roughness);
        float chrFresnel = ((d4Sample(worldDyeMask, uv0.xy).x *
                             d4ActorFresnel(nDotV, mat(FresnelDoubleSided), mat(FresnelPower), mat(FresnelSlope))) *
                            mat(FresnelStrength)) * roughDetail;
        float3 color = saturate(dye.color * chrFresnel * mat(CharacterFresnelToggle) + dye.color);
        // The blood's dark red.
        color = float3(color.x + (0.0511219986 - color.x) * bloodCover, color.y - color.y * bloodCover,
                       color.z - color.z * bloodCover);

        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? 0.0 : d4Sample(metal, uv.a.xy).x;
        color = hit.over(color);
        float wet = d4ActorWetness();
        color = d4VertexColorTinted(color, i) * d4WetDarken(metalness, wet);

        // Held off by row 59's x, as the hair's.
        float death = d4DeathDarken(mat(DeathDarkenDuration), gActor[59].x);
        float3 highlight = d4ActorHighlight(dot(v, normalize(g)));
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy;

        D4ActorSurface s;
        s.albedo = d4DarkenAndHighlight(color, death, highlight);
        s.roughness = d4BloodiedRoughness(roughDetail, bloodCover) * d4WetRoughness(metalness, wet);
        s.metal = d4BoostedMetal(metalness);
        s.ao = d4Sample(ao, uv.b.zw).x;
        s.viewNormal = N.apply(nBlood, tbn);
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         d4Sample(tex86, uvEm).x + hit.emission()) /
                     d4Exposure(tex151, exposureSampler);
        C.apply(s, albedoMap.w, uv, vd, i);
        return s;
    }
};
