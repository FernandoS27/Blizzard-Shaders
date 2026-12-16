// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `item_opaque_emissiveFlow` and its alpha test: the item surface with its emissive
// colour map dragged along a flow map and its mask pushed by a distortion map.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// The base maps from TEXCOORD9, the opacity mask on TEXCOORD8; the flow map and the
/// emissive fresnel map in 13, the distortion and the colour map in 14.
public struct ItemLayoutFlow : IItemLayout
{
    public static ItemUvs uvs(D4Interpolants i)
    {
        return itemUvs(i.texcoord9(), i.texcoord10(), i.texcoord11(), i.texcoord12(), i.texcoord8().xy,
                       i.texcoord13().zw, i.texcoord14().zw);
    }
};

/// ItemOpaque but for the emission: the mask at the first UV set pushed by the
/// distortion, the inverse a switch, and the colour map in two flow phases crossfaded.
public struct ItemEmissiveFlowing<O : IItemOpacity, S : IItemShading> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        ItemUvs uv = ItemLayoutFlow.uvs(i);
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7();
        float2 uv0 = i.texcoord8().xy;

        D4DetailSets sets = D4DetailSets(uv.mask, uv.detail1, uv.detail2, uv.detail3);

        float3 n = sets.laid(d4UnpackNormal(d4Sample(normal, uv.normal).xy));

        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);

        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        float flash = d4HitFlashFresnel(nv, g, vd);

        float2 push = (d4Sample(tex106, i.texcoord14().xy).xy * 2.0 - 1.0) * mat(EmissiveDistortion);
        float emMask = d4Sample(tex86, push + uv0).x;
        float emFresnel = d4ActorFresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float emMap = d4Sample(tex201, uv.emissive).x * d4InvertBy(emFresnel, d4Switch(mat(FresnelInverseEmissive)));
        float mask = d4EmissiveSharpen(emMask);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? itemFlowColor(uv.emissiveColor, i.texcoord13().xy)
                                                         : mat(EmissiveColor).xyz;

        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        float4 hitFlash = d4HitFlash();
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);
        float highlightFresnel = d4Pow(1.0 - gDotV, hitFlash.y);
        float metalMap = d4Sample(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood;
        float3 nvUnit = normalize(nv);
        float glow = d4ActorRimGlow(nvUnit, d4BoundsHeight(obj));
        float4 overrideColor = d4ActorOverrideColor();

        float3 color = lerp(d4Sample(albedo, uv.albedo).xyz, emColor, emLerp);
        color = lerp(color, mat(BloodColor).xyz, blood);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        float emission = d4ItemEmission(mask + emMap, blood, glow, hit, highlightFresnel);
        float3 lit = hit.over(color) +
                     (d4HighlightColor() * highlightFresnel) * d4HighlightAlbedoWeight();

        float rim = 1.0 - abs(gDotV);
        float rimSq = rim * rim;
        float pvp = saturate(rimSq + emission * mat(PvPEmissiveTintFactor)) * d4PvpTint();

        float roughDetail = sets.roughness(d4Sample(roughness, uv0).x);
        float wet = d4ActorWetness();

        D4ActorSurface s;
        s.metal = d4BoostedMetal(metalness);
        s.albedo = S.albedo(d4PvpTinted(lit, pvp), vd, nvUnit, s.metal, i);
        s.roughness = d4BloodiedRoughness(roughDetail, blood) * d4WetRoughnessItem(metalness, wet);
        s.ao = d4Sample(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = nv;
        s.emission = S.emission(emission, rimSq);
        s.visible = d4FadeKept(i);
        s.alpha = O.alpha(d4Sample(albedo, uv.albedo).w, uv, i);
        return s;
    }
};

/// The colour map dragged along the flow map in two phases half a period apart, crossfaded.
float3 itemFlowColor(float2 uv, float2 uvFlow)
{
    float phase = mat(FlowSpeed) * 3.0 * d4Time();
    float phaseA = frac(phase), phaseB = frac(phase + 0.5);
    float2 flow = (d4Sample(tex88, uvFlow).xy * 2.0 - 1.0) * (mat(FlowPower) * -3.0);
    float3 colorA = d4Sample(tex11, float2(phaseA * flow.x + uv.x, phaseA * flow.y + uv.y)).xyz;
    float3 colorB = d4Sample(tex11, float2(phaseB * flow.x + uv.x, phaseB * flow.y + uv.y)).xyz;
    return lerp(colorA, colorB, abs((phaseA - 0.5) * 2.0));
}
