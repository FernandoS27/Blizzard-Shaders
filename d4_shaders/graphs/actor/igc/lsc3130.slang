// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `IGC_LSC3130_opaque_subsurface_pbr_doubleSided`: the IGC character without dye or
// blood, cut away by the props' dissolve (a map and a direction) with its coloured,
// glowing edge, and translucent where the subsurface mask is set.

#include "prelude.slangh"

/// The interpolants this file's graphs read, by the map or value each feeds.
struct Lsc3130Uvs
{
    [ForceInline] static float2 subsurfaceMask(Interpolants i) { return i.texcoord14().zw; }
    [ForceInline] static float2 translucency(Interpolants i) { return i.texcoord18().xy; }
    [ForceInline] static float2 translucencyColor(Interpolants i) { return i.texcoord18().zw; }
    [ForceInline] static float2 emissiveSecond(Interpolants i) { return i.texcoord10().xy; }
    [ForceInline] static float2 metal(Interpolants i) { return i.texcoord13().xy; }
    [ForceInline] static float2 albedo(Interpolants i) { return i.texcoord13().zw; }
    [ForceInline] static float2 ao(Interpolants i) { return i.texcoord14().xy; }
    [ForceInline] static float2 dissolve(Interpolants i) { return i.texcoord15().xy; }
    [ForceInline] static float2 normal(Interpolants i) { return i.texcoord15().zw; }
    [ForceInline] static float2 detail1(Interpolants i) { return i.texcoord16().xy; }
    [ForceInline] static float2 detail2(Interpolants i) { return i.texcoord16().zw; }
    [ForceInline] static float2 detail3(Interpolants i) { return i.texcoord17().xy; }
    [ForceInline] static float2 dyeMask(Interpolants i) { return i.texcoord17().zw; }
    [ForceInline] static float2 igcOpacity(Interpolants i) { return i.texcoord19().xy; }
};

/// The colour map (TEXCOORD18.zw) at the translucency map's strength (18.xy), kept
/// above a floor, where the subsurface mask (14.zw) is set.
public struct IgcLsc3130Translucency : IActorTranslucency
{
    public static float3 color(Interpolants i)
    {
        float strength = saturate(max(sampleMap(actor::translucencyMap, Lsc3130Uvs.translucency(i)).x * mat(TranslucencyIntensity),
                                      mat(TranslucencyMinimumBrightness)));
        return sampleMap(actor::translucencyColorMap, Lsc3130Uvs.translucencyColor(i)).rgb * strength;
    }
    public override static bool on(Interpolants i) { return sampleMap(subsurfaceMaskMap, Lsc3130Uvs.subsurfaceMask(i)).x > 0.5; }
};

/// Metal and albedo in TEXCOORD13, AO and the subsurface mask in 14, the dissolve map and
/// the normal in 15, the detail sets in 16 and 17.xy, the dye mask in 17.zw, the
/// translucency in 18 and the alpha map in 19; roughness and the emissive on 9 and 10.
public struct IgcLsc3130Dissolve : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        actor::Pixel px = actor::Pixel(i);
        float4 uv0 = float4(px.uv0.zw, Lsc3130Uvs.emissiveSecond(i));
        actor::DetailSets sets = actor::DetailSets(Lsc3130Uvs.dyeMask(i), Lsc3130Uvs.detail1(i), Lsc3130Uvs.detail2(i), Lsc3130Uvs.detail3(i));
        float3 n = sets.laidLastStepwise(unpackNormal(sampleMap(normal, Lsc3130Uvs.normal(i)).xy));
        float3 viewNormal = mul(n, i.tangentFrame());

        // The dissolve and its edge: the edge's colour (flat, or along a gradient)
        // fades into the albedo, and its glow adds to the emissive mask.
        env::Dissolve dissolve = env::dissolve(i, Lsc3130Uvs.dissolve(i));
        float keep = dissolve.value < dissolve.progress ? 1.0 : 0.0;
        float edge = saturate(mat(DissolveEdgeHarshness) * (dissolve.progress - dissolve.value));
        bool edgeOn = matOn(UseDissolveEdge);
        float3 gradient = sampleMapWith(actor::colorRampMap, gradientSampler,
                                        float2(1.0 - edge, mat(AlphaDissolveEdgeColorGradientV))).xyz;
        float3 edgeColor = mat(DissolveEdgeColorMode) == EdgeColor.Gradient ? gradient :
                           mat(AlphaDissolveEdgeColor).xyz;
        float4 albedoMap = sampleMap(albedo, Lsc3130Uvs.albedo(i));
        float3 color = edgeOn ? lerp(edgeColor, albedoMap.xyz, edge) : albedoMap.xyz;

        actor::HitFlash hit = px.hit(viewNormal);
        float metalness = sampleMap(metal, Lsc3130Uvs.metal(i)).x;
        color = hit.over(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = actor::vertexColorTinted(color, i) * wet.darkening(metalness);

        float rough = sets.roughness(sampleMap(roughness, uv0.xy).x);
        float dither = fadeKept(i) ? 1.0 : 0.0;
        float shown = dither * keep;

        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::deathHold());
        float3 highlight = actor::highlight(dot(px.viewVec, normalize(px.geomNormal)));
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy;
        float mask = sampleMap(emissiveMaskMap, uvEm).x;
        float glow = edgeOn ? mask + mat(DissolveEmissiveIntensity) * (1.0 - edge) : mask;
        glow = matOn(ExposureCompensationEnabled) ? unexposed(glow) : glow;

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = rough * wet.smoothing(metalness);
        s.metal = boostedMetal(metalness);
        s.ao = sampleMap(ao, Lsc3130Uvs.ao(i)).x;
        s.viewNormal = viewNormal;
        s.emission = actor::emitted(highlight, glow * shown + hit.emission());
        s.visible = dither > 0.0;
        s.alpha = (shown * keep) *
                  lerp(1.0, sampleMap(actor::igcOpacityMap, Lsc3130Uvs.igcOpacity(i)).x, mat(EnvColorTextureAlphaInfluence));
        return s;
    }
};
