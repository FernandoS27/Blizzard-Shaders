// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `IGC_LSC3130_opaque_subsurface_pbr_doubleSided`: the IGC character without dye or
// blood, cut away by the props' dissolve (a map and a direction) with its coloured,
// glowing edge, and translucent where the subsurface mask is set.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// The colour map (TEXCOORD18.zw) at the translucency map's strength (18.xy), kept
/// above a floor, where the subsurface mask (14.zw) is set.
public struct IgcLsc3130Translucency : IActorTranslucency
{
    public static float3 color(Interpolants i)
    {
        float4 uv = i.texcoord18();
        float strength = saturate(max(sampleMap(tex104, uv.xy).x * mat(TranslucencyIntensity),
                                      mat(TranslucencyMinimumBrightness)));
        return sampleMap(tex11, uv.zw).rgb * strength;
    }
    public override static bool on(Interpolants i) { return sampleMap(tex145, i.texcoord14().zw).x > 0.5; }
};

/// Metal and albedo in TEXCOORD13, AO and the subsurface mask in 14, the dissolve map and
/// the normal in 15, the detail sets in 16 and 17.xy, the dye mask in 17.zw, the
/// translucency in 18 and the alpha map in 19; roughness and the emissive on 9 and 10.
public struct IgcLsc3130Dissolve : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 uv0 = float4(i.texcoord9().xy, i.texcoord10().xy);
        float4 tc13 = i.texcoord13(), tc14 = i.texcoord14(), tc15 = i.texcoord15(), tc16 = i.texcoord16(),
               tc17 = i.texcoord17();
        actor::DetailSets sets = actor::DetailSets(tc17.zw, tc16.xy, tc16.zw, tc17.xy);
        float3 n = sets.laidLastStepwise(unpackNormal(sampleMap(normal, tc15.zw).xy));
        float3 viewNormal = mul(n, i.tangentFrame());
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        // The dissolve and its edge: the edge's colour (flat, or along a gradient)
        // fades into the albedo, and its glow adds to the emissive mask.
        env::Dissolve dissolve = env::dissolve(i, tc15.xy);
        float keep = dissolve.value < dissolve.progress ? 1.0 : 0.0;
        float edge = saturate(mat(DissolveEdgeHarshness) * (dissolve.progress - dissolve.value));
        bool edgeOn = mat(UseDissolveEdge) > 0.5;
        float3 gradient = sampleMapWith(tex89, gradientSampler, float2(1.0 - edge, mat(AlphaDissolveEdgeColorGradientV))).xyz;
        float3 edgeColor = mat(DissolveEdgeColorMode) == EdgeColor.Gradient ? gradient : mat(AlphaDissolveEdgeColor).xyz;
        float4 albedoMap = sampleMap(albedo, tc13.zw);
        float3 color = edgeOn ? lerp(edgeColor, albedoMap.xyz, edge) : albedoMap.xyz;

        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        float metalness = sampleMap(metal, tc13.xy).x;
        color = hit.over(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Monster);
        color = actor::vertexColorTinted(color, i) * wet.darkening(metalness);

        float rough = sets.roughness(sampleMap(roughness, uv0.xy).x);
        float dither = fadeKept(i) ? 1.0 : 0.0;
        float shown = dither * keep;

        float death = actor::deathDarken(mat(DeathDarkenDuration), gActor[59].x);
        float3 highlight = actor::highlight(dot(viewVec, normalize(geomNormal)));
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy;
        float mask = sampleMap(tex86, uvEm).x;
        float glow = edgeOn ? mask + mat(DissolveEmissiveIntensity) * (1.0 - edge) : mask;
        glow = mat(ExposureCompensationEnabled) > 0.5 ? env::unexposed(glow) : glow;

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = rough * wet.smoothing(metalness);
        s.metal = boostedMetal(metalness);
        s.ao = sampleMap(ao, tc14.xy).x;
        s.viewNormal = viewNormal;
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         glow * shown + hit.emission()) /
                     readExposure(tex151, exposureSampler);
        s.visible = dither > 0.0;
        s.alpha = (shown * keep) * lerp(1.0, sampleMap(tex108, i.texcoord19().xy).x, mat(EnvColorTextureAlphaInfluence));
        return s;
    }
};
