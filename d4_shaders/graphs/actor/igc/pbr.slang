// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The in-game cinematics' characters (`IGC_opaque_pbr`, its `_FullPrecision`, `_erode`
// and `_rbd_vat`, and `IGC_doublesided_pbr`): the hero's detail sets and dyes, a
// procedural blood that flows down the UV's v, the NPCs' vertex colour and death
// darkening; no frost, no rim glow.

#include "prelude.slangh"
__include "graphs/actor/igc/erode";

/// The erosion's lift toward the luma, and the procedural blood: the flow's two reads'
/// tiling (u, v each), the flow's floor, and the blood normal's tiling.
static const float kPbrErodeLift = 20.0;
static const float kPbrFlowAU = 5.0;
static const float kPbrFlowAV = 3.4;
static const float kPbrFlowBU = 0.75;
static const float kPbrFlowBV = 0.51000005;
static const float kPbrFlowFloor = 0.05;
static const float kPbrBloodTilingU = 10.0;
static const float kPbrBloodTilingV = 5.0;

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
    static IgcPbrUvs uvs(Interpolants i);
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

struct IgcPbrSets12Uvs
{
    float4 setA, setB, setC, setD, dyeDistort, maskSet;
    [ForceInline] __init(Interpolants i)
    {
        setA = i.texcoord12();
        setB = i.texcoord13();
        setC = i.texcoord14();
        setD = i.texcoord15();
        dyeDistort = i.texcoord16();
        maskSet = i.texcoord17();
    }
};

/// From TEXCOORD12.
public struct IgcPbrSets12 : IIgcPbrLayout
{
    public static IgcPbrUvs uvs(Interpolants i)
    {
        IgcPbrSets12Uvs uv = IgcPbrSets12Uvs(i);
        return igcPbrUvs(uv.setA, uv.setB, uv.setC, uv.setD, uv.dyeDistort,
                         uv.maskSet);
    }
};

struct IgcPbrSets14Uvs
{
    float4 setA, setB, setC, setD, dyeDistort, maskSet;
    [ForceInline] __init(Interpolants i)
    {
        setA = i.texcoord14();
        setB = i.texcoord15();
        setC = i.texcoord16();
        setD = i.texcoord17();
        dyeDistort = i.texcoord18();
        maskSet = i.texcoord19();
    }
};

/// `_rbd_vat`: from TEXCOORD14, after the vertex animation's.
public struct IgcPbrSets14 : IIgcPbrLayout
{
    public static IgcPbrUvs uvs(Interpolants i)
    {
        IgcPbrSets14Uvs uv = IgcPbrSets14Uvs(i);
        return igcPbrUvs(uv.setA, uv.setB, uv.setC, uv.setD, uv.dyeDistort,
                         uv.maskSet);
    }
};

/// IgcPbrSetsErode's interpolants past the base sets, by the map each feeds.
struct IgcPbrSetsErodeUvs
{
    float2 erode, distortion, normalMask;
    [ForceInline] __init(Interpolants i)
    {
        erode = i.texcoord16().zw;
        split(i.texcoord17(), distortion, normalMask);
    }
};

/// `_erode`: the erode map takes the distortion's place, which moves to 17 before the mask.
public struct IgcPbrSetsErode : IIgcPbrLayout
{
    public static IgcPbrUvs uvs(Interpolants i)
    {
        IgcPbrSetsErodeUvs at = IgcPbrSetsErodeUvs(i);
        IgcPbrUvs uv = IgcPbrSets12.uvs(i);
        uv.erode = at.erode;
        uv.distortion = at.distortion;
        uv.normalMask = at.normalMask;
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
    static void apply(inout actor::Surface s, float albedoAlpha, IgcPbrUvs uv, float3 viewDir, Interpolants i);
}

/// The vertex fade on the second colour; the alpha test on the albedo's alpha.
public struct IgcPbrFade : IIgcPbrCoverage
{
    public static void apply(inout actor::Surface s, float albedoAlpha, IgcPbrUvs uv, float3 viewDir, Interpolants i)
    {
        s.visible = fadeKept(i);
        s.alpha = albedoAlpha;
    }
};

/// `_erode`: the erode map's edge, against IGCScalarFrame, greys the albedo and wears
/// the alpha away (the pass keeps what stays at or under its reference).
public struct IgcPbrErode : IIgcPbrCoverage
{
    public static void apply(inout actor::Surface s, float albedoAlpha, IgcPbrUvs uv, float3 viewDir, Interpolants i)
    {
        float2 erode = sampleMap(actor::erodeMap, uv.erode).xy;
        float edge = clamp(1.0 - erode.x / clamp(mat(IGCScalarFrame), kErodeFrameMin, kErodeFrameMax), 0.0, 1.0) *
                     (1.0 - erode.y);
        s.albedo = (saturate(lumaRec709(s.albedo)) - s.albedo) * (edge * kPbrErodeLift) + s.albedo;
        s.visible = fadeKept(i);
        s.alpha = (1.0 - albedoAlpha) + edge;
    }
};

/// `IGC_doublesided_pbr`: no vertex fade; the alpha, faded where the surface turns
/// edge-on, dithered as the hair's strands.
public struct IgcPbrEdgeDither : IIgcPbrCoverage
{
    public static void apply(inout actor::Surface s, float albedoAlpha, IgcPbrUvs uv, float3 viewDir, Interpolants i)
    {
        s.visible = true;
        s.alpha = hairDither((saturate(abs(dot(viewDir, i.viewNormal())) * kHairEdgeSharpness) * albedoAlpha) *
                             mat(AlphaBrightnessGlobal),
                             i.position().xy);
    }
};

/// An IGC program's normals: the detail one, the blood's over it, and the hit flash's
/// fresnel by the latter.
public struct IgcPbrNormals
{
    public float3 detailNormal, bloodNormal;
    public float3x3 tbn;
    public float3 viewDir;
    /// Where the blood (or the masked map) covers.
    public float cover;
    public actor::DetailSets sets;
    public float flash;
};

/// Detail normals by the dye mask's channel, then the procedural blood (or a masked
/// normal map).
public IgcPbrNormals igcPbrNormals(IgcPbrUvs uv, Interpolants i)
{
    actor::Pixel px = actor::Pixel(i);

    // The procedural blood: the flow map read twice down v, distorted, to a contrast.
    float2 distortRaw = toSigned(sampleMapWith(actor::distortionMap, uvNoiseSampler, uv.distortion).xy);
    float2 distortion = float2(mat(UVDistortion1UStrength), mat(UVDistortion1VStrength)) * distortRaw *
                        mat(UVDistortionGlobalStrength) * actor::uvClock();
    float flowV = uv.b.y - mat(IGCBloodFlowSpeed) * scene::time();
    float flowA = sampleMap(actor::bloodFlowNoiseMap, distortion + float2(uv.b.x * kPbrFlowAU, flowV * kPbrFlowAV)).x;
    float flowB = sampleMap(actor::bloodFlowNoiseMap, distortion + float2(uv.b.x * kPbrFlowBU, flowV * kPbrFlowBV)).x;
    float flow = clamp(powExp2(flowB, mat(Contrast)) * powExp2(flowA, mat(Contrast)), -kPbrFlowFloor, 1.0);
    float bloody = mat(IGCBloody) - 1.0;
    float over = saturate(flow + bloody) - bloody;
    float bloodAmount = saturate(over > -bloody ? over * actor::kBloodBoost : 0.0);
    float2 bloodXy =
        toSigned(sampleMap(actor::pbrBloodNormalMap,
                           float2(distortion.x + uv.b.x * kPbrBloodTilingU, flowV * kPbrBloodTilingV +
                                  distortion.y)).xy);
    float flowSq = flow * flow;
    float3 bloodN = float3(clamp(bloodXy.x * flowSq * mat(IGCNormalIntensity), -1.0, 1.0),
                           clamp(bloodXy.y * flowSq * mat(IGCNormalIntensity), -1.0, 1.0),
                           normalZ(bloodXy));
    float normalMask = sampleMap(actor::normalMaskMap, uv.normalMask).x;
    float2 maskedXy = toSigned(sampleMap(actor::maskedNormalMap, uv.a.zw).xy);
    float3 maskedN = float3(maskedXy.x * normalMask * mat(IGCNormalIntensity), maskedXy.y * normalMask *
                            mat(IGCNormalIntensity),
                            normalZ(maskedXy) * normalMask);

    // Normal: the base map, then each detail set's map laid over it.
    actor::DetailSets sets = actor::DetailSets(uv.dyeMask, uv.c.zw, uv.d.xy, uv.d.zw);
    float3 n = sets.laidSecondStepwise(unpackNormal(sampleMap(normal, uv.c.xy).xy));
    // Where the blood runs, its normal over the detail; else the masked map's added.
    float3 nBlood = n + (matOn(IGCProceduralBlood) ? bloodAmount * (bloodN - n) : maskedN);
    float bloodCover = matOn(IGCProceduralBlood) ? bloodAmount : normalMask;

    IgcPbrNormals o;
    o.detailNormal = n;
    o.bloodNormal = nBlood;
    o.tbn = i.tangentFrame();
    float3 viewNormal = mul(nBlood, o.tbn);
    o.viewDir = normalize(-i.viewPosition());
    o.cover = bloodCover;
    o.sets = sets;

    o.flash = actor::hitFlashFresnel(viewNormal, px.geomNormal, o.viewDir);
    return o;
}

/// Detail normals by the dye mask's channel, the procedural blood (or a masked normal
/// map), dyes, character fresnel, wetness, the hit flash, the vertex colour, the death
/// darkening and the highlight.
public struct IgcPbr<L : IIgcPbrLayout, N : IIgcPbrNormal, C : IIgcPbrCoverage> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        IgcPbrUvs uv = L.uvs(i);
        actor::Pixel px = actor::Pixel(i);
        IgcPbrNormals normals = igcPbrNormals(uv, i);
        float3x3 tbn = normals.tbn;
        float3 nBlood = normals.bloodNormal, vd = normals.viewDir;
        float3 viewVec = normalize(vd);
        float nDotV = dot(viewVec, normalize(mul(normals.detailNormal, tbn)));
        float flash = normals.flash;
        actor::Blood blood = actor::Blood(normals.cover);

        // The dye: as the hero's.
        float4 albedoMap = sampleMap(albedo, uv.b.xy);
        actor::Dye dye = actor::Dye(px.uv0.xy, normals.sets.mask, albedoMap.xyz, sampleMap(roughness, px.uv0.xy).x);
        float roughDetail = normals.sets.roughness(dye.roughness);
        float chrFresnel =
            ((sampleMap(worldDyeMask, px.uv0.xy).x *
              actor::fresnel(nDotV, mat(FresnelDoubleSided), mat(FresnelPower), mat(FresnelSlope))) *
             mat(FresnelStrength)) * roughDetail;
        float3 color = saturate(dye.color * chrFresnel * mat(CharacterFresnelToggle) + dye.color);
        // The blood's dark red.
        color = float3(color.x + (actor::kBloodRed - color.x) * blood.cover, color.y - color.y * blood.cover,
                       color.z - color.z * blood.cover);

        actor::HitFlash hit = actor::HitFlash(flash, px.viewPos);
        float metalness = matOn(UsesDyeOpacityPackedTexture) ? 0.0 : sampleMap(metal, uv.a.xy).x;
        color = hit.over(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = actor::vertexColorTinted(color, i) * wet.darkening(metalness);

        // Held off by row 59's x, as the hair's.
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathHold());
        float3 highlight = actor::highlight(dot(viewVec, normalize(px.geomNormal)));
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy;

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = blood.roughness(roughDetail) * wet.smoothing(metalness);
        s.metal = boostedMetal(metalness);
        s.ao = sampleMap(ao, uv.b.zw).x;
        s.viewNormal = N.apply(nBlood, tbn);
        s.emission = actor::emitted(highlight, sampleMap(emissiveMaskMap, uvEm).x + hit.emission());
        C.apply(s, albedoMap.w, uv, vd, i);
        return s;
    }
};
