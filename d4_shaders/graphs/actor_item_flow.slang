// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `item_opaque_emissiveFlow` and its alpha test: the item surface with its emissive
// colour map dragged along a flow map and its mask pushed by a distortion map.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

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

/// ItemOpaque but for the emission: the mask at the first UV set pushed by the
/// distortion, the inverse a switch, and the colour map in two flow phases crossfaded.
public struct ItemEmissiveFlowing<O : IItemOpacity, S : IItemShading> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        ItemUvs uv = ItemLayoutFlow.uvs(i);
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;

        actor::DetailSets sets = actor::DetailSets(uv.mask, uv.detail1, uv.detail2, uv.detail3);

        float3 n = sets.laid(unpackNormal(sampleMap(normal, uv.normal).xy));

        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        float2 push = (sampleMap(tex106, i.texcoord14().xy).xy * 2.0 - 1.0) * mat(EmissiveDistortion);
        float emMask = sampleMap(tex86, push + uv0).x;
        float emFresnel = actor::fresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float emMap = sampleMap(tex201, uv.emissive).x * invertBy(emFresnel, asSwitch(mat(FresnelInverseEmissive)));
        float mask = actor::emissiveSharpen(emMask);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == ColorSource.Texture ? itemFlowColor(uv.emissiveColor, i.texcoord13().xy)
                                                         : mat(EmissiveColor).xyz;

        actor::Blood blood = actor::Blood(tex159, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        float4 hitFlash = actor::hitFlash();
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        float highlightFresnel = powExp2(1.0 - gDotV, hitFlash.y);
        float metalMap = sampleMap(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood.cover;
        float3 unitViewNormal = normalize(viewNormal);
        float glow = actor::rimGlow(unitViewNormal, actor::boundsHeight(objectPos));
        float4 overrideColor = actor::overrideColor();

        float3 color = lerp(sampleMap(albedo, uv.albedo).xyz, emColor, emLerp);
        color = blood.albedo(color);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        float emission = actor::itemEmission(mask + emMap, blood, glow, hit, highlightFresnel);
        float3 lit = hit.over(color) +
                     (actor::highlightColor() * highlightFresnel) * actor::highlightAlbedoWeight();

        float rim = 1.0 - abs(gDotV);
        float rimSq = rim * rim;
        float pvp = saturate(rimSq + emission * mat(PvPEmissiveTintFactor)) * actor::pvpTint();

        float roughDetail = sets.roughness(sampleMap(roughness, uv0).x);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Item);

        actor::Surface s;
        s.metal = boostedMetal(metalness);
        s.albedo = S.albedo(actor::pvpTinted(lit, pvp), viewDir, unitViewNormal, s.metal, i);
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
    float phase = mat(FlowSpeed) * 3.0 * scene::time();
    float phaseA = frac(phase), phaseB = frac(phase + 0.5);
    float2 flow = (sampleMap(tex88, uvFlow).xy * 2.0 - 1.0) * (mat(FlowPower) * -3.0);
    float3 colorA = sampleMap(tex11, float2(phaseA * flow.x + uv.x, phaseA * flow.y + uv.y)).xyz;
    float3 colorB = sampleMap(tex11, float2(phaseB * flow.x + uv.x, phaseB * flow.y + uv.y)).xyz;
    return lerp(colorA, colorB, abs((phaseA - 0.5) * 2.0));
}
