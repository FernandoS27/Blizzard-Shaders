// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `item_opaque_emissiveFlow` and its alpha test: the item surface with its emissive
// colour map dragged along a flow map and its mask pushed by a distortion map.

#include "prelude.slangh"
__include "graphs/actor/item/item";

/// The base maps from TEXCOORD9, the opacity mask on TEXCOORD8; the flow map and the
/// emissive fresnel map in 13, the distortion and the colour map in 14.
public struct ItemLayoutFlow : IItemLayout
{
    public static ItemUvs uvs(Interpolants i)
    {
        return itemUvs(i.texcoord9(), i.texcoord10(), i.texcoord11(), i.texcoord12(), i.texcoord8().xy,
                       i.texcoord13().zw, i.texcoord14().zw);
    }
};

struct ItemEmissiveFlowingUvs
{
    float2 flow, emissiveDistortion;
    [ForceInline] __init(Interpolants i)
    {
        flow = i.texcoord13().xy;
        emissiveDistortion = i.texcoord14().xy;
    }
};

/// ItemOpaque but for the emission: the mask at the first UV set pushed by the
/// distortion, the inverse a switch, and the colour map in two flow phases crossfaded.
public struct ItemEmissiveFlowing<O : IItemOpacity, S : IItemShading> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        ItemEmissiveFlowingUvs uvs = ItemEmissiveFlowingUvs(i);
        ItemUvs uv = ItemLayoutFlow.uvs(i);
        actor::Pixel px = actor::Pixel(i);

        actor::DetailSets sets = actor::DetailSets(uv.mask, uv.detail1, uv.detail2, uv.detail3);

        float3 n = sets.laid(unpackNormal(sampleMap(normal, uv.normal).xy));

        float3 viewNormal = mul(n, px.tbn);

        float2 push = toSigned(sampleMap(actor::emissiveDistortionMap, uvs.emissiveDistortion).xy) * mat(EmissiveDistortion);
        float emMask = sampleMap(emissiveMaskMap, push + px.uv0.xy).x;
        float emFresnel = actor::fresnel(px.gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive),
                                         mat(FresnelSlopeEmissive));
        float emMap = sampleMap(actor::emissiveTextureMap, uv.emissive).x *
                      invertBy(emFresnel, asSwitch(mat(FresnelInverseEmissive)));
        float mask = actor::emissiveSharpen(emMask);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == ColorSource.Texture ?
                         itemFlowColor(uv.emissiveColor, uvs.flow)
                                                         : mat(EmissiveColor).xyz;

        actor::Blood blood = px.blood();
        float4 hitFlash = actor::hitFlash();
        actor::HitFlash hit = px.hit(viewNormal);
        float highlightFresnel = powExp2(1.0 - px.gDotV, hitFlash.y);
        float metalMap = sampleMap(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood.cover;
        float3 unitViewNormal = normalize(viewNormal);
        float glow = actor::rimGlow(unitViewNormal, actor::boundsHeight(px.objectPos));
        float4 overrideColor = actor::overrideColor();

        float3 color = lerp(sampleMap(albedo, uv.albedo).xyz, emColor, emLerp);
        color = blood.albedo(color);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        float emission = actor::itemEmission(mask + emMap, blood, glow, hit, highlightFresnel);
        float3 lit = hit.over(color) +
                     (actor::highlightColor() * highlightFresnel) * actor::highlightAlbedoWeight();

        float rim = 1.0 - abs(px.gDotV);
        float rimSq = rim * rim;
        float pvp = saturate(rimSq + emission * mat(PvPEmissiveTintFactor)) * actor::pvpTint();

        float roughDetail = sets.roughness(sampleMap(roughness, px.uv0.xy).x);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Item);

        actor::Surface s;
        s.metal = boostedMetal(metalness);
        s.albedo = S.albedo(actor::pvpTinted(lit, pvp), px.viewDir, unitViewNormal, s.metal, i);
        s.roughness = blood.roughness(roughDetail) * wet.smoothing(metalness);
        s.ao = sampleMap(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = S.emission(emission, rimSq);
        s.visible = fadeKept(i);
        s.alpha = O.alpha(sampleMap(albedo, uv.albedo).w, uv, i);
        return s;
    }
};

/// The colour map dragged along the flow map in two phases half a period apart, crossfaded.
float3 itemFlowColor(float2 uv, float2 uvFlow)
{
    float phase = mat(FlowSpeed) * kFlowPhaseScale * scene::time();
    float phaseA = frac(phase), phaseB = frac(phase + 0.5);
    float2 flow = toSigned(sampleMap(flowMap, uvFlow).xy) * (mat(FlowPower) * -kFlowPhaseScale);
    float3 colorA = sampleMap(actor::flowColorMap, float2(phaseA * flow.x + uv.x, phaseA * flow.y + uv.y)).xyz;
    float3 colorB = sampleMap(actor::flowColorMap, float2(phaseB * flow.x + uv.x, phaseB * flow.y + uv.y)).xyz;
    return lerp(colorA, colorB, abs((phaseA - 0.5) * 2.0));
}
