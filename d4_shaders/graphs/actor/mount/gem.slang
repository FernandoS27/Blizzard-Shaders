// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' flowing gems (`mount_opaque_flowGem`, its alpha test and dithered blur):
// the item's gem over the mount's surface without detail sets.

#include "prelude.slangh"

struct MountFlowGemUvs
{
    float vertexMask;
    float2 metal, albedo, ao, normal, noise1, noise2, dyeMask, distortion, emissive, gemSparkle;
    float2 emissiveColor, gemMask;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord11().z;
        split(i.texcoord12(), metal, albedo);
        split(i.texcoord13(), ao, normal);
        split(i.texcoord14(), noise1, noise2);
        split(i.texcoord15(), dyeMask, distortion);
        split(i.texcoord16(), emissive, gemSparkle);
        split(i.texcoord17(), emissiveColor, gemMask);
    }
};

/// Metal and albedo in TEXCOORD12, AO and the normal in 13, the noises' UVs in 14, the dye
/// mask and the distortion in 15, the emissive map and translucency in 16, the emissive
/// colour and the gem mask in 17.
public struct MountFlowGem<O : IMountOpacity> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MountFlowGemUvs uv = MountFlowGemUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float4 tangent = i.viewTangent();
        float vertexMask = uv.vertexMask;
        float2 bounds = actor::boundsCylinderUv(px.objectPos);
        bool uvSets = mat(FlowGemUVMethod) == GemUv.UvSets;

        float alphaNoise = flowGemNoise(uvSets ? uv.distortion : bounds, uvSets ? uv.noise1 : bounds,
                                        uvSets ? uv.noise2 : bounds, px.viewPos, px.geomNormal, tangent,
                                        px.gDotV);

        // The base normal alone (the frost below folds its unpacking's offset).
        float2 baseRaw = sampleMap(normal, uv.normal).xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = normalZ(baseXy);
        float3 viewNormal = mul(float3(baseXy, baseZ), px.tbn);
        float fresnel = actor::fresnel(dot(px.viewVec, normalize(viewNormal)), mat(FresnelDoubleSided),
                                       mat(FresnelPower), mat(FresnelSlope));

        float3 grad = flowGemGradient(alphaNoise, px.objectPos);
        float4 albedoMap = sampleMap(albedo, uv.albedo);
        float gemMask = sampleMap(actor::gemMaskMap, uv.gemMask).x;
        float3 base = flowGemBase(albedoMap.xyz, gemMask, grad, sampleMap(actor::gemSparkleMap, uv.gemSparkle).x, fresnel);

        float ao = sampleMap(ao, uv.ao).x;
        float height = actor::boundsHeight(px.objectPos);

        // The dye: as the mount's, over the gem.
        float dyeMask = sampleMap(dyeMaskMap, uv.dyeMask).x;
        actor::Dye dye = actor::Dye(px.uv0.xy, dyeMask, base, sampleMap(roughness, px.uv0.xy).x);
        float metalness = matOn(UsesDyeOpacityPackedTexture) ? dye.tex.z : sampleMap(metal, uv.metal).x;

        // Emission: the mask with the gradient added, the fresnel-weighted map and the colour.
        float mask = (mat(EmissiveAddMultiplier) * grad.x) * gemMask +
                     sampleMap(emissiveMaskMap, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy).x;
        float emMap = actor::emissiveMap(uv.emissive, px.gDotV);
        float2 uvColor = mat(EmissiveColorTextureUV) == MapUv.BoundsCylinder ? bounds : uv.emissiveColor;
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == ColorSource.Texture ? sampleMap(actor::emissiveColorMap, matTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;

        // The override colour on the rim, before the vertex colour and the wetness.
        actor::Rim rim = actor::Rim(actor::rimGlow(normalize(viewNormal), height));
        float3 color = lerp(dye.over(base), emColor, emLerp);
        color = rim.over(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = actor::vertexColorTinted(color, i) * wet.darkening(metalness);

        // Frost: as the mount's, an ice tint and normal.
        actor::Frost frost = actor::Frost(actor::surfaceState().y *
                                          actor::frostCover(vertexMask, ao, px.objectPos, px.uv0.xy));
        float3 frostNormal = frost.normalFromRaw(baseRaw, baseXy, baseZ, px.objectPos);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(px.gDotV);

        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = frost.roughness(dye.roughness * wet.smoothing(metalness));
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(frostNormal, px.tbn);
        s.emission = actor::emitted(highlight, (mat(EmissiveTextureMultiplier) * (mask + emMap)) *
                                    mat(EmissiveMultiplier) + rim.glow);
        s.visible = fadeKept(i);
        s.alpha = O.alpha(albedoMap.w, i);
        return s;
    }
};
