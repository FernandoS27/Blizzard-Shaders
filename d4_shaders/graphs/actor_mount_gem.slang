// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' flowing gems (`mount_opaque_flowGem`, its alpha test and dithered blur):
// the item's gem over the mount's surface without detail sets.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// Metal and albedo in TEXCOORD12, AO and the normal in 13, the noises' UVs in 14, the dye
/// mask and the distortion in 15, the emissive map and translucency in 16, the emissive
/// colour and the gem mask in 17.
public struct MountFlowGem<O : IMountOpacity> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 tangent = i.viewTangent();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float vertexMask = i.texcoord11().z;
        float2 bounds = actor::boundsCylinderUv(objectPos);
        bool uvSets = mat(FlowGemUVMethod) == GemUv.UvSets;

        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));
        float alphaNoise = flowGemNoise(uvSets ? i.texcoord15().zw : bounds, uvSets ? i.texcoord14().xy : bounds,
                                        uvSets ? i.texcoord14().zw : bounds, viewPos, geomNormal, tangent, gDotV);

        // The base normal alone (the frost below folds its unpacking's offset).
        float2 baseRaw = sampleMap(normal, i.texcoord13().zw).xy * 2.0;
        float2 baseXy = baseRaw - 1.0;
        float baseZ = normalZ(baseXy);
        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(float3(baseXy, baseZ), tbn);
        float fresnel = actor::fresnel(dot(viewVec, normalize(viewNormal)), mat(FresnelDoubleSided), mat(FresnelPower), mat(FresnelSlope));

        float3 grad = flowGemGradient(alphaNoise, objectPos);
        float4 albedoMap = sampleMap(albedo, i.texcoord12().zw);
        float gemMask = sampleMap(tex93, i.texcoord17().zw).x;
        float3 base = flowGemBase(albedoMap.xyz, gemMask, grad, sampleMap(tex203, i.texcoord16().zw).x, fresnel);

        float ao = sampleMap(ao, i.texcoord13().xy).x;
        float height = actor::boundsHeight(objectPos);

        // The dye: as the mount's, over the gem.
        float dyeMask = sampleMap(tex54, i.texcoord15().xy).x;
        actor::Dye dye = actor::Dye(uv0.xy, dyeMask, base, sampleMap(roughness, uv0.xy).x);
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : sampleMap(metal, i.texcoord12().xy).x;

        // Emission: the mask with the gradient added, the fresnel-weighted map and the colour.
        float mask = (mat(EmissiveAddMultiplier) * grad.x) * gemMask +
                     sampleMap(tex86, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy).x;
        float emMap = actor::emissiveMap(i.texcoord16().xy, gDotV);
        float2 uvColor = mat(EmissiveColorTextureUV) == MapUv.BoundsCylinder ? bounds : i.texcoord17().xy;
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == ColorSource.Texture ? sampleMap(tex11, matTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;

        // The override colour on the rim, before the vertex colour and the wetness.
        float glow = actor::rimGlow(normalize(viewNormal), height);
        float4 over = actor::overrideColor();
        float3 color = lerp(dye.over(base), emColor, emLerp);
        color = lerp(color, over.xyz, over.w * glow);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = actor::vertexColorTinted(color, i) * wet.darkening(metalness);

        // Frost: as the mount's, an ice tint and normal.
        actor::Frost frost = actor::Frost(actor::surfaceState().y * actor::frostCover(vertexMask, ao, objectPos, uv0.xy));
        float3 frostNormal = frost.normalFromRaw(baseRaw, baseXy, baseZ, objectPos);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(gDotV);

        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = frost.roughness(dye.roughness * wet.smoothing(metalness));
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(frostNormal, tbn);
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         (mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier) + glow) /
                     readExposure(tex151, exposureSampler);
        s.visible = fadeKept(i);
        s.alpha = O.alpha(albedoMap.w, i);
        return s;
    }
};
