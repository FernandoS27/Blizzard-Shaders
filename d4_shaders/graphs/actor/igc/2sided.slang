// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `IGC_opaque_subsurface_pbr_doubleSided`: the IGC program's procedural blood and detail
// normals over the undyed albedo, with the subsurface's wetness, lit through by a
// translucency map where its mask is set.

#include "prelude.slangh"
__include "graphs/actor/igc/pbr";

/// The blood's roughness over the detail.
static const float kIgcTwoSidedBloodRoughness = 0.1;

/// The interpolants this file's graphs read, by the map or value each feeds.
struct Igc2sidedUvs
{
    [ForceInline] static float2 metal(Interpolants i) { return i.texcoord12().xy; }
    [ForceInline] static float2 albedo(Interpolants i) { return i.texcoord12().zw; }
    [ForceInline] static float2 normal(Interpolants i) { return i.texcoord13().xy; }
    [ForceInline] static float2 distortion(Interpolants i) { return i.texcoord14().xy; }
    [ForceInline] static float2 normalMask(Interpolants i) { return i.texcoord15().zw; }
    [ForceInline] static float2 ao(Interpolants i) { return i.texcoord16().zw; }
    [ForceInline] static float2 maskedNormal(Interpolants i) { return i.texcoord17().xy; }
    [ForceInline] static float2 detail1(Interpolants i) { return i.texcoord17().zw; }
    [ForceInline] static float2 detail2(Interpolants i) { return i.texcoord18().xy; }
    [ForceInline] static float2 dyeMask(Interpolants i) { return i.texcoord18().zw; }
    [ForceInline] static float2 detail3(Interpolants i) { return i.texcoord19().xy; }
    [ForceInline] static float2 translucency(Interpolants i) { return i.texcoord13().zw; }
    [ForceInline] static float2 translucencyColor(Interpolants i) { return i.texcoord14().zw; }
    [ForceInline] static float2 subsurfaceMask(Interpolants i) { return i.texcoord16().xy; }
    [ForceInline] static float2 igcOpacity(Interpolants i) { return i.texcoord15().xy; }
};

/// Metal and albedo (the blood's flow) in TEXCOORD12, the normal in 13, the distortion in
/// 14, the normal mask in 15.zw, AO in 16.zw, the masked normal and the first detail set
/// in 17, the second set and the dye mask in 18, the third in 19.
public struct IgcPbrSetsSubsurface : IIgcPbrLayout
{
    public static IgcPbrUvs uvs(Interpolants i)
    {
        return igcPbrUvs(float4(Igc2sidedUvs.metal(i), Igc2sidedUvs.maskedNormal(i)), float4(Igc2sidedUvs.albedo(i), Igc2sidedUvs.ao(i)),
                         float4(Igc2sidedUvs.normal(i), Igc2sidedUvs.detail1(i)), float4(Igc2sidedUvs.detail2(i), Igc2sidedUvs.detail3(i)),
                         float4(Igc2sidedUvs.dyeMask(i), Igc2sidedUvs.distortion(i)), float4(Igc2sidedUvs.normalMask(i), 0.0, 0.0));
    }
};

/// The translucency map (TEXCOORD13.zw), kept above a floor, tints the colour map (14.zw)
/// where the subsurface mask (16.xy) is set.
public struct IgcTranslucencyTwoSided : IActorTranslucency
{
    public static float3 color(Interpolants i)
    {
        float t = saturate(max(sampleMap(actor::translucencyMap, Igc2sidedUvs.translucency(i)).x * mat(TranslucencyIntensity),
                               mat(TranslucencyMinimumBrightness)));
        return sampleMap(actor::translucencyColorMap, Igc2sidedUvs.translucencyColor(i)).xyz * t;
    }
    public override static bool on(Interpolants i) { return sampleMap(subsurfaceMaskMap, Igc2sidedUvs.subsurfaceMask(i)).x > 0.5; }
};

/// IgcPbr without the dye and the character fresnel; the alpha is its own map (15.xy).
public struct IgcSubsurfaceTwoSided : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        IgcPbrUvs uv = IgcPbrSetsSubsurface.uvs(i);
        actor::Pixel px = actor::Pixel(i);
        IgcPbrNormals nn = igcPbrNormals(uv, i);
        float3 v = normalize(nn.viewDir);

        // The blood's dark red over the albedo.
        float3 color = sampleMap(albedo, uv.b.xy).xyz;
        color = float3(color.x + (actor::kBloodRed - color.x) * nn.cover, color.y - color.y * nn.cover,
                       color.z - color.z * nn.cover);

        actor::HitFlash hit = actor::HitFlash(nn.flash, px.viewPos);
        float metalness = sampleMap(metal, uv.a.xy).x;
        color = hit.over(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = actor::vertexColorTinted(color, i) * wet.darkening(metalness);

        float roughDetail = nn.sets.roughness(sampleMap(roughness, px.uv0.xy).x);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathHold());
        float3 highlight = actor::highlight(dot(v, normalize(px.geomNormal)));
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy;

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = lerp(roughDetail, kIgcTwoSidedBloodRoughness, nn.cover) * wet.smoothing(metalness);
        s.metal = boostedMetal(metalness);
        s.ao = sampleMap(ao, uv.b.zw).x;
        s.viewNormal = mul(nn.bloodNormal, nn.tbn);
        s.emission = actor::emitted(highlight, sampleMap(emissiveMaskMap, uvEm).x + hit.emission());
        s.visible = fadeKept(i);
        s.alpha = sampleMap(actor::igcOpacityMap, Igc2sidedUvs.igcOpacity(i)).x;
        return s;
    }
};
