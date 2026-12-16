// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `IGC_LSC3130_opaque_subsurface_pbr_doubleSided`: the IGC character without dye or
// blood, cut away by the props' dissolve (a map and a direction) with its coloured,
// glowing edge, and translucent where the subsurface mask is set.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// The colour map (TEXCOORD18.zw) at the translucency map's strength (18.xy), kept
/// above a floor, where the subsurface mask (14.zw) is set.
public struct IgcLsc3130Translucency : IActorTranslucency
{
    public static float3 color(D4Interpolants i)
    {
        float4 uv = i.texcoord18();
        float strength = saturate(max(d4Sample(tex104, uv.xy).x * mat(TranslucencyIntensity),
                                      mat(TranslucencyMinimumBrightness)));
        return d4Sample(tex11, uv.zw).rgb * strength;
    }
    public override static bool on(D4Interpolants i) { return d4Sample(tex145, i.texcoord14().zw).x > 0.5; }
};

/// Metal and albedo in TEXCOORD13, AO and the subsurface mask in 14, the dissolve map and
/// the normal in 15, the detail sets in 16 and 17.xy, the dye mask in 17.zw, the
/// translucency in 18 and the alpha map in 19; roughness and the emissive on 9 and 10.
public struct IgcLsc3130Dissolve : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 uv0 = float4(i.texcoord9().xy, i.texcoord10().xy);
        float4 tc13 = i.texcoord13(), tc14 = i.texcoord14(), tc15 = i.texcoord15(), tc16 = i.texcoord16(),
               tc17 = i.texcoord17();
        D4DetailSets sets = D4DetailSets(tc17.zw, tc16.xy, tc16.zw, tc17.xy);
        float3 n = sets.laidLastStepwise(d4UnpackNormal(d4Sample(normal, tc15.zw).xy));
        float3 nv = mul(n, i.tangentFrame());
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float flash = d4HitFlashFresnel(nv, g, vd);

        // The dissolve and its edge: the edge's colour (flat, or along a gradient)
        // fades into the albedo, and its glow adds to the emissive mask.
        D4Dissolve dissolve = d4Dissolve(i, tc15.xy);
        float keep = dissolve.value < dissolve.progress ? 1.0 : 0.0;
        float edge = saturate(mat(DissolveEdgeHarshness) * (dissolve.progress - dissolve.value));
        bool edgeOn = mat(UseDissolveEdge) > 0.5;
        float3 gradient = d4SampleWith(tex89, gradientSampler, float2(1.0 - edge, mat(AlphaDissolveEdgeColorGradientV))).xyz;
        float3 edgeColor = mat(DissolveEdgeColorMode) == 1.0 ? gradient : mat(AlphaDissolveEdgeColor).xyz;
        float4 albedoMap = d4Sample(albedo, tc13.zw);
        float3 color = edgeOn ? lerp(edgeColor, albedoMap.xyz, edge) : albedoMap.xyz;

        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);
        float metalness = d4Sample(metal, tc13.xy).x;
        color = hit.over(color);
        float wet = d4ActorWetness();
        color = d4VertexColorTinted(color, i) * d4WetDarkenMonster(metalness, wet);

        float rough = sets.roughness(d4Sample(roughness, uv0.xy).x);
        float dither = d4FadeKept(i) ? 1.0 : 0.0;
        float shown = dither * keep;

        float death = d4DeathDarken(mat(DeathDarkenDuration), gActor[59].x);
        float3 highlight = d4ActorHighlight(dot(v, normalize(g)));
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy;
        float mask = d4Sample(tex86, uvEm).x;
        float glow = edgeOn ? mask + mat(DissolveEmissiveIntensity) * (1.0 - edge) : mask;
        glow = mat(ExposureCompensationEnabled) > 0.5 ? d4Unexposed(glow) : glow;

        D4ActorSurface s;
        s.albedo = d4DarkenAndHighlight(color, death, highlight);
        s.roughness = rough * d4WetRoughnessMonster(metalness, wet);
        s.metal = d4BoostedMetal(metalness);
        s.ao = d4Sample(ao, tc14.xy).x;
        s.viewNormal = nv;
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         glow * shown + hit.emission()) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = dither > 0.0;
        s.alpha = (shown * keep) * lerp(1.0, d4Sample(tex108, i.texcoord19().xy).x, mat(EnvColorTextureAlphaInfluence));
        return s;
    }
};
