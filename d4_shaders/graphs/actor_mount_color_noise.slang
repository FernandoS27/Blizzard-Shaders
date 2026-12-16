// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' colour noise (`mount_opaque_colorNoise_emissive` and its dithered blur):
// the mount's surface with a distorted noise laid over it under a mask, colouring the
// albedo through a gradient, lifting the emissive mask and bending the base normal
// toward a fifth normal map.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

// The noise's distortion map (10).
#ifndef D4_T_tex10
#define D4_T_tex10 t0
#endif
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_T_tex10, 1)]] Texture2D<float4> tex10 : register(D4_T_tex10);
#else
Texture2D<float4> tex10 : register(D4_T_tex10);
#endif

// The CBMatTex rows of the distortion (10), the fifth normal (51), the noise (99) and
// the emissive colour map (11).
#ifndef D4_MATTEX_CNOISE_DISTORTION
#define D4_MATTEX_CNOISE_DISTORTION 0
#endif
#ifndef D4_MATTEX_CNOISE_NORMAL
#define D4_MATTEX_CNOISE_NORMAL 0
#endif
#ifndef D4_MATTEX_CNOISE_NOISE
#define D4_MATTEX_CNOISE_NOISE 0
#endif
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif

/// The noise's UV: around the bounds for type 2, else the first set.
float2 mountColorNoiseUv(float4 uv0, float4 obj)
{
    return mat(ColorEmissiveNoiseType) == 2.0 ? actor::boundsCylinderUv(obj) : uv0.xy;
}

/// Metal and AO in TEXCOORD12, albedo and the normal in 13, detail sets 1 and 2 in 15, set 3
/// and the dye mask in 16, the emissive map in 17's xy, its colour map in 18's xy and the
/// noise's mask in 18's zw; the vertex animation's offset in 19.
public struct MountColorNoise<O : IMountOpacity> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = float4(i.texcoord12().xy, i.texcoord13().xy), uvB = float4(i.texcoord12().zw, i.texcoord13().zw);
        float4 uvC = i.texcoord15(), uvD = i.texcoord16();
        float4 uvE = float4(i.texcoord17().xy, i.texcoord18().xy);
        float vertexMask = i.texcoord11().z;

        // The distortion, read where the noise lies (the graph places it twice).
        float2 distortion =
            sampleMap(tex10, matTexTransform(D4_MATTEX_CNOISE_DISTORTION, mountColorNoiseUv(uv0, objectPos))).xy * 2.0 - 1.0;
        float2 uvNoise = mountColorNoiseUv(uv0, objectPos);
        float2 offset = float2((mat(UVDistortion1UStrength) * distortion.x) * mat(UVDistortionGlobalStrength),
                               (distortion.y * mat(UVDistortion1VStrength)) * mat(UVDistortionGlobalStrength));

        actor::DetailSets sets = actor::DetailSets(uvD.zw, uvC.xy, uvC.zw, uvD.xy);
        float noiseMask = sampleMap(tex93, i.texcoord18().zw).x;

        // Normal: the base map leant toward the fifth under the mask, then each detail set's.
        float2 fifthXy = sampleMap(tex51, heroVfxMove(D4_MATTEX_CNOISE_NORMAL, uvNoise, offset)).xy * 2.0 - 1.0;
        float2 mapXy = sampleMap(normal, uvB.zw).xy * 2.0 - 1.0;
        float fifthZ = normalZ(fifthXy);
        float mapZ = normalZ(mapXy);
        float fifthWeight = mat(Normal5Influence) * noiseMask;
        float2 baseXy = (fifthXy - mapXy) * fifthWeight + mapXy;
        float baseZ = (fifthZ - mapZ) * fifthWeight + mapZ;
        float3 n = DetailNormal(float3(baseXy, baseZ), sets.normal1()).overStepwise(sets.normal2()).over(sets.normal3()).unit();

        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float ao = sampleMap(ao, uvB.xy).x;
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));
        float height = actor::boundsHeight(objectPos);

        // The noise, and its mask: the mask map leant toward the vertex animation's reach.
        float noise = sampleMapWith(tex99, uvNoiseSampler, heroVfxMove(D4_MATTEX_CNOISE_NOISE, uvNoise, offset)).x;
        float3 animOffset = i.texcoord19().xyz;
        float reach = sqrt((animOffset.y * animOffset.y + animOffset.x * animOffset.x) + animOffset.z * animOffset.z);
        float layer = mat(MaskStrength) * ((reach - noiseMask) * mat(EnableVertexAnimationInfluence) + noiseMask);

        // The dye: as the hero's.
        float3 gradient = sampleMapWith(tex89, dissolveSampler, float2(saturate(noise), mat(ColorGradientV))).xyz;
        float3 albedoMap = lerp(sampleMap(albedo, uvA.zw).xyz, gradient, layer);
        actor::Dye dye = actor::Dye(uv0.xy, sets.mask, albedoMap, sampleMap(roughness, uv0.xy).x);
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : sampleMap(metal, uvA.xy).x;

        // Emission: the mask leant toward the noise, the fresnel-weighted map and the colour.
        float mask = lerp(sampleMap(tex86, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy).x,
                          mat(EmissiveAddMultiplier) * noise, layer);
        float emMap = actor::emissiveMap(uvE.xy, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == ColorSource.Texture ? HeroEmissiveMapped.color(uvE.zw, objectPos, i) : mat(EmissiveColor).xyz;

        // The override colour on the rim, before the vertex colour and the wetness.
        float glow = actor::rimGlow(normalize(viewNormal), height);
        float4 overrideColor = actor::overrideColor();
        float3 base = dye.over(albedoMap);
        float3 color = lerp(base, emColor, emLerp);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = actor::vertexColorTinted(color, i) * wet.darkening(metalness);

        // Frost: as the hero's, an ice tint and normal.
        actor::Frost frost = actor::Frost(actor::surfaceState().y * actor::frostCover(vertexMask, ao, objectPos, uv0.xy));
        float3 nFrost = frost.normal(n, objectPos);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(gDotV);

        // Dead: darker over the darkening's duration, unless held off (row 59's x).
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());
        float roughDetail = sets.roughnessMount(dye.roughness);

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = frost.roughness(roughDetail * wet.smoothing(metalness));
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nFrost, tbn);
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul),
                         HeroEmissiveMapped.term(mask, emMap, uvE) + glow) /
                     readExposure(tex151, exposureSampler);
        s.visible = fadeKept(i);
        s.alpha = O.alpha(0.0, i);
        return s;
    }
};
