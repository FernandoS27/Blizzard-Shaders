// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' flowing gems (`hero_opaque_flowGem`): the items' gem over the hero's
// surface, its gradient also lifting the emissive mask.

#include "prelude.slangh"

struct HeroFlowGemUvs
{
    float vertexMask;
    float2 metal, albedo, noise1, normal, noise2, emissive, distortion, emissiveColor, gemSparkle, ao;
    float2 detail1, detail2, dyeMask, detail3, gemMask;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord11().z;
        split(i.texcoord12(), metal, albedo);
        split(i.texcoord13(), noise1, normal);
        split(i.texcoord14(), noise2, emissive);
        split(i.texcoord15(), distortion, emissiveColor);
        split(i.texcoord16(), gemSparkle, ao);
        split(i.texcoord17(), detail1, detail2);
        split(i.texcoord18(), dyeMask, detail3);
        gemMask = i.texcoord19().xy;
    }
};

/// Metal and albedo in TEXCOORD12, the first noise's UV in 13's xy and the normal in its
/// zw, the second noise's UV in 14's xy and the emissive map in its zw, the distortion in
/// 15's xy and the emissive colour in its zw, translucency and AO in 16, detail sets 1
/// and 2 in 17, the dye mask and set 3 in 18, the gem mask in 19's xy.
public struct HeroFlowGem : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        HeroFlowGemUvs uv = HeroFlowGemUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float4 tangent = i.viewTangent();
        float vertexMask = uv.vertexMask;
        float2 bounds = actor::boundsCylinderUv(px.objectPos);
        bool uvSets = mat(FlowGemUVMethod) == GemUv.UvSets;

        actor::DetailSets sets = actor::DetailSets(uv.dyeMask, uv.detail1, uv.detail2, uv.detail3);

        // Normal: the base map, then each detail set's map laid over it.
        float2 baseXy = toSigned(sampleMap(normal, uv.normal).xy);
        float baseZ = normalZ(baseXy);
        float3 n = sets.laidStepwise(float3(baseXy, baseZ));

        float3 viewNormal = mul(n, px.tbn);

        float ao = sampleMap(ao, uv.ao).x;
        float nDotV = dot(px.viewVec, normalize(viewNormal));

        // The gem: its noise, its gradient, and the translucency by the base normal's fresnel.
        float alphaNoise = flowGemNoise(uvSets ? uv.distortion : bounds, uvSets ? uv.noise1 : bounds,
                                        uvSets ? uv.noise2 : bounds, px.viewPos, px.geomNormal, tangent,
                                        px.gDotV);
        float3 nvBase = mul(float3(baseXy, baseZ), px.tbn);
        float gemFresnel = actor::fresnel(dot(px.viewVec, normalize(nvBase)), mat(FresnelDoubleSided),
                                          mat(FresnelPower), mat(FresnelSlope));
        float3 grad = flowGemGradient(alphaNoise, px.objectPos);
        float gemMask = sampleMap(actor::gemMaskMap, uv.gemMask).x;

        // Frost: an ice tint and normal where the frozen state and the vertex mask allow.
        actor::Frost frost = actor::Frost(actor::surfaceState().y *
                                          actor::frostCover(vertexMask, ao, px.objectPos, px.uv0.xy));

        // The dye: a ramp coordinate from the dye texture by the material's levels,
        // the channel's ramp of three colours and its roughness offset.
        float3 albedoMap = flowGemBase(sampleMap(albedo, uv.albedo).xyz, gemMask, grad, sampleMap(actor::gemSparkleMap, uv.gemSparkle).x,
                                       gemFresnel);
        actor::Dye dye = actor::Dye(px.uv0.xy, sets.mask, albedoMap, sampleMap(roughness, px.uv0.xy).x);

        // Emission: the mask (optionally sharpened), the fresnel-weighted map and the colour.
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy;
        float sharpen = min(mat(EmissiveSharpenMiddleValue), mat(EmissiveSharpenWidth));
        float emMask = (mat(EmissiveAddMultiplier) * grad.x) * gemMask + sampleMap(emissiveMaskMap, uvEm).x;
        float twoSided = mat(FresnelDoubleSided);
        float2 uvColor = mat(EmissiveColorTextureUV) == MapUv.BoundsCylinder ? bounds : uv.emissiveColor;
        float mask = matOn(UseSharpen) ? saturate(((emMask - mat(EmissiveSharpenMiddleValue)) + sharpen) / (sharpen * 2.0))
                                           : emMask;
        float emMap = actor::emissiveMap(uv.emissive, px.gDotV);

        float roughDetail = sets.roughness(dye.roughness);
        float3 nFrosted = frost.normal(n, px.objectPos);
        float emLerp = mask * mat(EmissiveColorLerp) + emMap;
        float3 emColor = mat(EmissiveColorSource) == ColorSource.Texture ? sampleMap(actor::emissiveColorMap, matTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;
        float3 base = dye.over(albedoMap);
        float3 nvFrosted = mul(nFrosted, px.tbn);
        float chrFresnel =
            ((sampleMap(worldDyeMask, px.uv0.xy).x *
              actor::fresnel(nDotV, twoSided, mat(FresnelPower), mat(FresnelSlope))) * mat(FresnelStrength)) *
                           roughDetail;
        float3 color = lerp(base, emColor, emLerp);
        float3 nvFrostedUnit = normalize(nvFrosted);
        actor::Blood blood = px.blood();
        actor::HitFlash hit = px.hit(viewNormal);
        float metalMap = matOn(UsesDyeOpacityPackedTexture) ? dye.tex.z : sampleMap(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood.cover;
        color = saturate(color * chrFresnel * mat(CharacterFresnelToggle) + color);
        float height = actor::boundsHeight(px.objectPos);
        color = blood.albedo(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        float highlightFresnel = actor::highlightFresnel(px.gDotV);
        float3 highlight = actor::highlightColor() * highlightFresnel;
        color = hit.over(color) * wet.darkening(metalness);
        actor::Rim rim = actor::Rim(actor::rimGlow(nvFrostedUnit, height));
        float3 lit = actor::highlighted(frost.albedo(color), highlight);
        float roughWet = wet.smoothing(metalness) * blood.roughness(roughDetail);

        actor::Surface s;
        s.albedo = rim.over(lit);
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvFrosted;
        s.emission = actor::emitted(highlight,
                                    ((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) *
                                    blood.emissionScale() + hit.emission()) + rim.glow;
        s.visible = fadeKept(i);
        s.alpha = sampleMap(albedo, uv.albedo).w;
        return s;
    }
};
