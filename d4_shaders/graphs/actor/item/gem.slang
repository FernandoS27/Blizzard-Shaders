// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The items' flowing gems (`item_opaque_flowGem` and its alpha test): two bump-offset
// noises, distorted, read a colour gradient that lights the gem with a translucent
// fresnel, fading along the height; the item's hit flash, highlight and PvP after.

#include "prelude.slangh"
struct ItemFlowGemUvs
{
    float2 metal, albedo, ao, normal, noise1, noise2, opacity, emissive, distortion, gemSparkle;
    float2 emissiveColor, gemMask;
    [ForceInline] __init(Interpolants i)
    {
        split(i.texcoord10(), metal, albedo);
        split(i.texcoord11(), ao, normal);
        split(i.texcoord12(), noise1, noise2);
        split(i.texcoord13(), opacity, emissive);
        split(i.texcoord14(), distortion, gemSparkle);
        split(i.texcoord15(), emissiveColor, gemMask);
    }
};

/// Metal and albedo in TEXCOORD10, AO and the normal in 11, the noises' UVs in 12, the
/// coverage and emissive map in 13, the distortion and translucency in 14, the emissive
/// colour and the gem mask in 15.
public struct ItemFlowGem : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        ItemFlowGemUvs uv = ItemFlowGemUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float4 tangent = i.viewTangent(), objectPos = px.objectPos;
        float2 bounds = actor::boundsCylinderUv(objectPos);
        bool uvSets = mat(FlowGemUVMethod) == GemUv.UvSets;

        float alphaNoise = flowGemNoise(uvSets ? uv.distortion : bounds, uvSets ? uv.noise1 : bounds,
                                        uvSets ? uv.noise2 : bounds, px.viewPos, px.geomNormal, tangent,
                                        px.gDotV);

        float3 bitangent = cross(px.geomNormal, tangent.xyz) * tangent.w;
        float3x3 tbn = float3x3(tangent.xyz, bitangent, px.geomNormal);
        float3 viewNormal = mul(unpackNormal(sampleMap(normal, uv.normal).xy), tbn);

        float3 unitViewNormal = normalize(viewNormal);
        float twoSided = mat(FresnelDoubleSided);
        float fresnel = actor::fresnel(dot(px.viewVec, unitViewNormal), twoSided, mat(FresnelPower), mat(FresnelSlope));

        // The gem: the gradient by the noise, the translucency by the fresnel, over the albedo where masked.
        float3 gradient = flowGemGradient(alphaNoise, objectPos);
        float4 albedoMap = sampleMap(albedo, uv.albedo);
        float gemMask = sampleMap(actor::gemMaskMap, uv.gemMask).x;
        float3 base = flowGemBase(albedoMap.xyz, gemMask, gradient,
                                  sampleMap(actor::gemSparkleMap, uv.gemSparkle).x, fresnel);

        // Emission: the mask with the gradient added, the fresnel-weighted map and the colour.
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy;
        float mask = (mat(EmissiveAddMultiplier) * gradient.x) * gemMask + sampleMap(emissiveMaskMap, uvEm).x;
        float emMap = actor::emissiveMap(uv.emissive, px.gDotV);
        float2 uvColor = mat(EmissiveColorTextureUV) == MapUv.BoundsCylinder ? bounds : uv.emissiveColor;
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == ColorSource.Texture ?
                         sampleMap(actor::emissiveColorMap, matTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;

        actor::Blood blood = actor::Blood(actor::bloodMap, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        float4 hitFlash = actor::hitFlash();
        actor::HitFlash hit = px.hit(viewNormal);
        float highlightFresnel = powExp2(1.0 - px.gDotV, hitFlash.y);
        float metalMap = sampleMap(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood.cover;
        float glow = actor::rimGlow(unitViewNormal, actor::boundsHeight(objectPos));
        float4 overrideColor = actor::overrideColor();

        float3 color = lerp(base, emColor, emLerp);
        color = blood.albedo(color);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        float emission = actor::itemEmission(mask + emMap, blood, glow, hit, highlightFresnel);
        float3 lit = hit.over(color) +
                     (actor::highlightColor() * highlightFresnel) * actor::highlightAlbedoWeight();

        // A hostile player's item: red toward the rim and with its glow.
        float rim = 1.0 - abs(px.gDotV);
        float rimSq = rim * rim;
        float pvp = saturate(rimSq + emission * mat(PvPEmissiveTintFactor)) * actor::pvpTint();
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Item);

        actor::Surface s;
        s.metal = boostedMetal(metalness);
        s.albedo = actor::pvpTinted(lit, pvp);
        s.roughness = blood.roughness(sampleMap(roughness, px.uv0.xy).x) * wet.smoothing(metalness);
        s.ao = sampleMap(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = (mat(PvPGlowIntensity) * rimSq) * actor::pvpTint() + emission;
        s.visible = sampleMap(actor::opacityMap, uv.opacity).x *
                    i.color0().x >= ditherThreshold(i.position().xy);
        s.alpha = albedoMap.w;
        return s;
    }
};
