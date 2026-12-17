// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The IGC subsurface's other forms (`IGC_opaque_subsurface_pbr_FullPrecision_albedoMult`,
// `_erode`, `_vat`): IgcSubsurface's surface on their own TEXCOORDs, its albedo tinted,
// or worn away by an erode map and lit only by the emissive map.

#include "prelude.slangh"
__include "graphs/actor/igc/erode";
__include "graphs/actor/igc/subsurface";

/// The eroded edge's darkening (-8 less an ulp).
static const float kFormsErodeDarkening = asfloat(0xC0FFFFFFu);

/// Where a form reads each map: IgcSubsurface's own TEXCOORDs (and its translucency's),
/// or a form's. Only the forms that read the emissive mask, the erode map and the opacity
/// place them.
public struct IgcSubsurfaceUvs
{
    public float2 scalar, dyeMask, normal, set1, set2, set3, albedo, metal, ao, subsurface, translucency,
        translucencyColor;
    public float2 emissiveMask, erode, opacity;

    [ForceInline] public __init(Interpolants i)
    {
        split(i.texcoord12(), metal, albedo);
        split(i.texcoord13(), ao, subsurface);
        split(i.texcoord14(), normal, set1);
        split(i.texcoord15(), set2, set3);
        split(i.texcoord16(), dyeMask, translucency);
        split(i.texcoord17(), translucencyColor, opacity);
        scalar = i.texcoord18().xy;
        emissiveMask = float2(0.0, 0.0);
        erode = float2(0.0, 0.0);
    }

    /// `_erode`'s: every map a TEXCOORD lower, the erode map and the emissive map beside them.
    [ForceInline] public static IgcSubsurfaceUvs erodeForm(Interpolants i)
    {
        IgcSubsurfaceUvs uv = IgcSubsurfaceUvs(i);
        split(i.texcoord11(), uv.metal, uv.albedo);
        split(i.texcoord12(), uv.ao, uv.subsurface);
        split(i.texcoord13(), uv.normal, uv.set1);
        split(i.texcoord14(), uv.set2, uv.set3);
        split(i.texcoord15(), uv.dyeMask, uv.emissiveMask);
        split(i.texcoord16(), uv.erode, uv.translucency);
        split(i.texcoord17(), uv.translucencyColor, uv.scalar);
        return uv;
    }

    /// `_vat`'s: IgcSubsurface's but the scalar layers', the translucency's, the emissive
    /// map's and the erode map's.
    [ForceInline] public static IgcSubsurfaceUvs vatForm(Interpolants i)
    {
        IgcSubsurfaceUvs uv = IgcSubsurfaceUvs(i);
        uv.emissiveMask = i.texcoord16().zw;
        split(i.texcoord17(), uv.erode, uv.translucency);
        split(i.texcoord18(), uv.translucencyColor, uv.scalar);
        return uv;
    }
}

/// A form's TEXCOORDs, its albedo's tint and its last word on the surface: the emission,
/// the albedo's finish and the alpha (@p flashGlow is the hit flash's emission).
public interface IIgcSubsurfaceForm
{
    static IgcSubsurfaceUvs uvs(Interpolants i);
    static float3 tint(float3 albedo);
    static void finish(inout actor::Surface s, float3 highlight, float flashGlow, IgcSubsurfaceUvs uv, Interpolants i);
}

/// `_albedoMult`: IgcSubsurface with the albedo map scaled by the tint intensity.
public struct IgcSubsurfaceAlbedoMult : IIgcSubsurfaceForm
{
    public static IgcSubsurfaceUvs uvs(Interpolants i) { return IgcSubsurfaceUvs(i); }
    public static float3 tint(float3 albedo) { return mat(ColorTintIntensity) * albedo; }
    public static void finish(inout actor::Surface s, float3 highlight, float flashGlow, IgcSubsurfaceUvs uv, Interpolants i)
    {
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? actor::PixelLayout.uv0(i).zw :
                      actor::PixelLayout.uv0(i).xy;
        s.emission = (actor::emitted(highlight, sampleMap(emissiveMaskMap, uvEm).x + flashGlow)) *
                     mat(EmissiveMultiplier);
        s.alpha = sampleMap(actor::igcOpacityMap, uv.opacity).x;
    }
};

/// `_erode`: every map a TEXCOORD lower; the erode map (16.xy) darkens the albedo toward
/// its edge and is the alpha; the emissive map (15.zw) alone glows.
public struct IgcSubsurfaceErode : IIgcSubsurfaceForm
{
    public static IgcSubsurfaceUvs uvs(Interpolants i) { return IgcSubsurfaceUvs.erodeForm(i); }
    public static float3 tint(float3 albedo) { return albedo; }
    public static void finish(inout actor::Surface s, float3 highlight, float flashGlow, IgcSubsurfaceUvs uv, Interpolants i)
    {
        float edge = igcErodeEdge(sampleMap(actor::erodeMap, uv.erode).xy);
        s.albedo = (edge * kFormsErodeDarkening) * s.albedo + s.albedo;
        s.emission = sampleMap(emissiveMaskMap, uv.emissiveMask).x * mat(EmissiveMultiplier);
        s.alpha = edge;
    }
};

/// `_vat`: IgcSubsurface's TEXCOORDs but the scalar layers' (18.zw) and the
/// translucency's (17.zw, 18.xy); the albedo at half, the erode map (17.xy) the alpha,
/// the emissive map (16.zw) alone glows.
public struct IgcSubsurfaceVat : IIgcSubsurfaceForm
{
    public static IgcSubsurfaceUvs uvs(Interpolants i) { return IgcSubsurfaceUvs.vatForm(i); }
    public static float3 tint(float3 albedo) { return albedo; }
    public static void finish(inout actor::Surface s, float3 highlight, float flashGlow, IgcSubsurfaceUvs uv, Interpolants i)
    {
        s.albedo = s.albedo * 0.5;
        s.emission = sampleMap(emissiveMaskMap, uv.emissiveMask).x * mat(EmissiveMultiplier);
        s.alpha = igcErodeEdge(sampleMap(actor::erodeMap, uv.erode).xy);
    }
};

/// IgcTranslucency on a form's TEXCOORDs.
public struct IgcSubsurfaceTranslucencyOf<F : IIgcSubsurfaceForm> : IActorTranslucency
{
    public static float3 color(Interpolants i)
    {
        IgcSubsurfaceUvs uv = F.uvs(i);
        float strength = saturate(max(sampleMap(actor::translucencyMap, uv.translucency).x * mat(TranslucencyIntensity),
                                      mat(TranslucencyMinimumBrightness)));
        return sampleMap(actor::translucencyColorMap, uv.translucencyColor).xyz * strength;
    }
    public override static bool on(Interpolants i) { return sampleMap(subsurfaceMaskMap, F.uvs(i).subsurface).x > 0.5; }
};

/// IgcSubsurface (graphs/actor/igc/subsurface.slang), its maps where form @p F reads them.
public struct IgcSubsurfaceOf<F : IIgcSubsurfaceForm> : actor::ISpecularGraph
{
    public static actor::Surface evaluate(Interpolants i, out float specular)
    {
        IgcSubsurfaceUvs uv = F.uvs(i);
        actor::Pixel px = actor::Pixel(i);
        float2 uvScalar = uv.scalar;

        float2 uv1 = igcScalarUv(uvScalar, float2(mat(IGCUVPositionX), mat(IGCUVPositionY)),
                                 float2(mat(IGCUVScaleX), mat(IGCUVScaleY)), mat(IGCUVRotate));
        float2 uv2 = igcScalarUv(uvScalar, float2(mat(IGCUVPositionX2), mat(IGCUVPositionY2)),
                                 float2(mat(IGCUVScaleX2), mat(IGCUVScaleY2)), mat(IGCUVRotate2));
        float2 uv3 = igcScalarUv(uvScalar, float2(mat(IGCUVPositionX3), mat(IGCUVPositionY3)),
                                 float2(mat(IGCUVScaleX3), mat(IGCUVScaleY3)), mat(IGCUVRotate3));
        float scalar1 = sampleMapWith(actor::scalarNoise1Map, uvNoiseSampler, uv1).x;
        float scalar2 = sampleMapWith(actor::scalarNoise2Map, uvNoiseSampler, uv2).x;
        float scalar3 = sampleMapWith(actor::scalarNoise3Map, uvNoiseSampler, uv3).x;
        float step1 = mat(IGCScalarFrame) < scalar1 ? 1.0 : 0.0;
        float step2 = mat(IGCScalarFrame2) < scalar2 ? 1.0 : 0.0;
        float step3 = mat(IGCScalarFrame3) < scalar3 ? 1.0 : 0.0;
        float remap1 = saturate((scalar1 - mat(IGCScalarRemapMin)) / (mat(IGCScalarRemapMax) - mat(IGCScalarRemapMin)));
        float remap2 = saturate((scalar2 - mat(IGCScalarRemapMin2)) /
                                (mat(IGCScalarRemapMax2) - mat(IGCScalarRemapMin2)));
        float remap3 = saturate((scalar3 - mat(IGCScalarRemapMin3)) /
                                (mat(IGCScalarRemapMax3) - mat(IGCScalarRemapMin3)));
        float cover1 = matOn(IGCScalarUseMap) ? remap1 * step1 : step1;
        float bloodMix = max(max(remap1, remap2 * step2), remap3 * step3);
        float cover = max(max(cover1, step2), step3);

        actor::DetailSets sets = actor::DetailSets(uv.dyeMask, uv.set1, uv.set2, uv.set3);

        float3 n = sets.laid(unpackNormal(sampleMap(normal, uv.normal).xy));

        float3 layer1 = igcUnpack(sampleMapWith(actor::layerNormal1Map, uvNoiseSampler, uv1));
        float3 layer2 = igcUnpack(sampleMapWith(actor::layerNormal2Map, uvNoiseSampler, uv2));
        float3 layer3 = igcUnpack(sampleMapWith(detailNormalMap3, uvNoiseSampler, uv3));
        float weight1 = cover1 * mat(IGCNormalIntensity), weight2 = mat(IGCNormalIntensity2) * step2,
              weight3 = mat(IGCNormalIntensity3) * step3;
        float3 over12 = float3((weight1 * layer2.z) * layer1.x + (layer2.x * weight2) * layer1.z,
                               (weight1 * layer2.z) * layer1.y + (layer2.y * weight2) * layer1.z, layer1.z * layer2.z);
        float invLen12 = rsqrt(dot(over12, over12));
        float overZ12 = invLen12 * over12.z;
        float3 over123 = float3((layer3.z * over12.x) * invLen12 + (layer3.x * weight3) * overZ12,
                                (layer3.z * over12.y) * invLen12 + (layer3.y * weight3) * overZ12, overZ12 * layer3.z);
        float invLen123 = rsqrt(dot(over123, over123));
        float overZ123 = invLen123 * over123.z;
        float3 layered = float3(n.x * overZ123 + (n.z * over123.x) * invLen123,
                                n.y * overZ123 + (n.z * over123.y) * invLen123, overZ123 * n.z);
        float3 nFinal = layered * rsqrt(dot(layered, layered));

        float3 viewNormal = mul(nFinal, px.tbn);

        actor::HitFlash hit = px.hit(viewNormal);

        float4 albedoMap = sampleMap(albedo, uv.albedo);
        float3 color = lerp(F.tint(albedoMap.xyz), mat(IGCBloodColor1).xyz * bloodMix, cover);
        float metalness = sampleMap(metal, uv.metal).x;
        color = hit.over(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = actor::vertexColorTinted(color, i) * wet.darkening(metalness);

        float roughDetail = sets.roughness(sampleMap(roughness, px.uv0.xy).x);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());
        float3 highlight = actor::highlight(dot(px.viewVec, normalize(px.geomNormal)));

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = lerp(roughDetail, mat(FluidRoughness), cover) * wet.smoothing(metalness);
        s.metal = boostedMetal(metalness);
        s.ao = sampleMap(ao, uv.ao).x;
        s.viewNormal = viewNormal;
        s.visible = fadeKept(i);
        F.finish(s, highlight, hit.emission(), uv, i);
        specular = min(max(mat(IGCSpecularIntensity) * cover, 0.5), mat(IGCSpecularIntensity));
        return s;
    }
};
