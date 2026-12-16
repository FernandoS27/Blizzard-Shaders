// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The items' unique wings (`item_opaque_pbr_unique_wings`): the item surface with the
// mounts' colour noise (graphs/actor_mount_color_noise.slang) laid over it under a mask:
// the noise colours the albedo through a gradient, lifts the emissive mask and bends the
// base normal toward a fifth normal map.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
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

/// Metal and albedo in TEXCOORD10, the normal in 11's zw, the emissive map in 12's xy, its
/// colour and AO in 13, detail sets 1 and 2 in 14's zw and 15's xy (the dye mask in 15's
/// zw), set 3 and the opacity mask in 16, the noise's mask in 17's xy; the vertex
/// animation's offset in 18.
public struct ItemUniqueWings : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvBase = i.texcoord10(), uvColorAo = i.texcoord13(), uvC = float4(i.texcoord14().zw, i.texcoord15().xy);
        float4 uvD = i.texcoord16();

        // The distortion, read where the noise lies (the graph places it twice).
        float2 distortion =
            sampleMap(tex10, matTexTransform(D4_MATTEX_CNOISE_DISTORTION, mountColorNoiseUv(uv0, objectPos))).xy * 2.0 - 1.0;
        float2 uvNoise = mountColorNoiseUv(uv0, objectPos);
        float2 offset = float2((mat(UVDistortion1UStrength) * distortion.x) * mat(UVDistortionGlobalStrength),
                               (distortion.y * mat(UVDistortion1VStrength)) * mat(UVDistortionGlobalStrength));

        actor::DetailSets sets = actor::DetailSets(i.texcoord15().zw, uvC.xy, uvC.zw, uvD.xy);
        float noiseMask = sampleMap(tex93, i.texcoord17().xy).x;

        // Normal: the base map leant toward the fifth under the mask, then each detail set's.
        float2 fifthXy = sampleMap(tex51, heroVfxMove(D4_MATTEX_CNOISE_NORMAL, uvNoise, offset)).xy * 2.0 - 1.0;
        float2 mapXy = sampleMap(normal, i.texcoord11().zw).xy * 2.0 - 1.0;
        float fifthZ = normalZ(fifthXy);
        float mapZ = normalZ(mapXy);
        float fifthWeight = mat(Normal5Influence) * noiseMask;
        float2 baseXy = (fifthXy - mapXy) * fifthWeight + mapXy;
        float baseZ = (fifthZ - mapZ) * fifthWeight + mapZ;
        float3 n = DetailNormal(float3(baseXy, baseZ), sets.normal1()).overStepwise(sets.normal2()).over(sets.normal3()).unit();

        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        // The noise, and its mask: the mask map leant toward the vertex animation's reach.
        float3 animOffset = i.texcoord18().xyz;
        float reach = sqrt((animOffset.y * animOffset.y + animOffset.x * animOffset.x) + animOffset.z * animOffset.z);
        float layer = mat(MaskStrength) * ((reach - noiseMask) * mat(EnableVertexAnimationInfluence) + noiseMask);
        float noise = sampleMapWith(tex99, uvNoiseSampler, heroVfxMove(D4_MATTEX_CNOISE_NOISE, uvNoise, offset)).x;

        // Emission: the mask leant toward the noise (optionally sharpened), the
        // fresnel-weighted map and the colour.
        float2 uvEm = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy;
        float emMask = lerp(sampleMap(tex86, uvEm).x, noise * mat(EmissiveAddMultiplier), layer);
        float emMap = actor::emissiveMap(i.texcoord12().xy, gDotV);
        float mask = actor::emissiveSharpen(emMask);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = actor::emissiveColor(objectPos, uvColorAo.xy, D4_MATTEX_EMISSIVE);

        actor::Blood blood = actor::Blood(tex159, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        float4 hitFlash = actor::hitFlash();
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        float highlightFresnel = powExp2(1.0 - gDotV, hitFlash.y);
        float metalMap = sampleMap(metal, uvBase.xy).x;
        float metalness = metalMap - metalMap * blood.cover;
        float3 unitViewNormal = normalize(viewNormal);
        float glow = actor::rimGlow(unitViewNormal, actor::boundsHeight(objectPos));
        float4 overrideColor = actor::overrideColor();

        // Albedo: toward the noise's gradient under its mask, then the emissive colour,
        // blood, the override colour on the rim, the hit flash's tint and colour, and the
        // highlight.
        float4 albedoMap = sampleMap(albedo, uvBase.zw);
        float3 gradient = sampleMapWith(tex89, dissolveSampler, float2(saturate(noise), mat(ColorGradientV))).xyz;
        float3 color = lerp(albedoMap.xyz, gradient, layer);
        color = lerp(color, emColor, emLerp);
        color = blood.albedo(color);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        float emission = actor::itemEmission(mask + emMap, blood, glow, hit, highlightFresnel);
        float3 lit = hit.over(color) +
                     (actor::highlightColor() * highlightFresnel) * actor::highlightAlbedoWeight();

        // A hostile player's item: red toward the rim and with its glow.
        float rim = 1.0 - abs(gDotV);
        float rimSq = rim * rim;
        float pvp = saturate(rimSq + emission * mat(PvPEmissiveTintFactor)) * actor::pvpTint();

        float roughDetail = sets.roughness(sampleMap(roughness, uv0.xy).x);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Item);

        actor::Surface s;
        s.metal = boostedMetal(metalness);
        s.albedo = actor::pvpTinted(lit, pvp);
        s.roughness = blood.roughness(roughDetail) * wet.smoothing(metalness);
        s.ao = sampleMap(ao, uvColorAo.zw).x * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = mat(PvPGlowIntensity) * rimSq * actor::pvpTint() + emission;
        s.visible = fadeKept(i);
        s.alpha = sampleMap(tex87, uvD.zw).x * albedoMap.w;
        return s;
    }
};
