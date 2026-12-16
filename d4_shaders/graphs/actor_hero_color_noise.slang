// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' colour noise (`hero_opaque_colorNoise_emissive_vertanim_pulse` and its
// alpha test): the hero's surface with the mounts' distorted noise laid over it under
// the vertex colour's mask, and only the mask emitting.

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

/// Metal and AO in TEXCOORD12, albedo and the normal in 13, detail sets 1 and 2 in 15, set 3
/// and the dye mask in 16, the emissive map in 17's xy and its colour map in 18's xy; the
/// noise's mask in COLOR0's w and the vertex animation's offset in TEXCOORD19.
public struct HeroColorNoise : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = float4(i.texcoord12().xy, i.texcoord13().xy), uvB = float4(i.texcoord12().zw, i.texcoord13().zw);
        float4 uvC = i.texcoord15(), uvD = i.texcoord16();
        float4 uvE = float4(i.texcoord17().xy, i.texcoord18().xy);
        float vertexMask = i.texcoord11().z;
        float noiseMask = i.color0().w;

        // The distortion, read where the noise lies (the graph places it twice).
        float2 distortXy = sampleMap(tex10,
                                    matTexTransform(D4_MATTEX_CNOISE_DISTORTION, mountColorNoiseUv(uv0, objectPos))).xy * 2.0 - 1.0;
        float2 uvNoise = mountColorNoiseUv(uv0, objectPos);
        float2 offset = float2((mat(UVDistortion1UStrength) * distortXy.x) * mat(UVDistortionGlobalStrength),
                               (distortXy.y * mat(UVDistortion1VStrength)) * mat(UVDistortionGlobalStrength));

        actor::DetailSets sets = actor::DetailSets(uvD.zw, uvC.xy, uvC.zw, uvD.xy);

        // Normal: the base map leant toward the fifth under the mask, then each detail set's.
        float influence5 = mat(Normal5Influence) * noiseMask;
        float2 normal5Xy = sampleMap(tex51, heroVfxMove(D4_MATTEX_CNOISE_NORMAL, uvNoise, offset)).xy * 2.0 - 1.0;
        float2 mapXy = sampleMap(normal, uvB.zw).xy * 2.0 - 1.0;
        float normal5Z = normalZ(normal5Xy);
        float mapZ = normalZ(mapXy);
        float2 baseXy = (normal5Xy - mapXy) * influence5 + mapXy;
        float baseZ = (normal5Z - mapZ) * influence5 + mapZ;
        float3 n = sets.laidStepwise(float3(baseXy, baseZ));

        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float ao = sampleMap(ao, uvB.xy).x;
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float nDotV = dot(viewVec, normalize(viewNormal));
        float gDotV = dot(viewVec, normalize(geomNormal));

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        actor::Frost frost = actor::Frost(actor::surfaceState().y * actor::frostCover(vertexMask, ao, objectPos, uv0.xy));

        // The noise, and its layer: the vertex colour's mask leant toward the animation's reach.
        float noise = sampleMapWith(tex99, uvNoiseSampler, heroVfxMove(D4_MATTEX_CNOISE_NOISE, uvNoise, offset)).x;
        float3 vanimOffset = i.texcoord19().xyz;
        float reach = sqrt((vanimOffset.y * vanimOffset.y + vanimOffset.x * vanimOffset.x) + vanimOffset.z * vanimOffset.z);
        float layer = mat(MaskStrength) * ((reach - noiseMask) * mat(EnableVertexAnimationInfluence) + noiseMask);

        float3 gradient = sampleMapWith(tex89, dissolveSampler, float2(saturate(noise), mat(ColorGradientV))).xyz;
        float3 albedoMap = lerp(sampleMap(albedo, uvA.zw).xyz, gradient, layer);
        actor::Dye dye = actor::Dye(uv0.xy, sets.mask, albedoMap, sampleMap(roughness, uv0.xy).x);

        // The mask leant toward the noise: it emits as it is, and colours sharpened.
        float emitted = lerp(sampleMap(tex86, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy).x,
                             mat(EmissiveAddMultiplier) * noise, layer);
        float twoSided = mat(FresnelDoubleSided);
        float mask = actor::emissiveSharpen(emitted);
        float emMap = actor::emissiveMap(uvE.xy, gDotV);

        float roughDetail = sets.roughness(dye.roughness);
        float3 nFrosted = frost.normal(n, objectPos);
        float emLerp = mask * mat(EmissiveColorLerp) + emMap;
        float3 emColor = actor::emissiveColor(objectPos, uvE.zw, D4_MATTEX_EMISSIVE);
        float3 base = dye.over(albedoMap);
        float3 nvFrosted = mul(nFrosted, tbn);
        float chrFresnel = ((sampleMap(worldDyeMask, uv0.xy).x *
                             actor::fresnel(nDotV, twoSided, mat(FresnelPower), mat(FresnelSlope))) *
                            mat(FresnelStrength)) * roughDetail;
        float3 color = lerp(base, emColor, emLerp);
        float3 nvFrostedUnit = normalize(nvFrosted);
        actor::Blood blood = actor::Blood(tex159, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        float metalMap = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : sampleMap(metal, uvA.xy).x;
        float metalness = metalMap - metalMap * blood.cover;
        color = saturate(color * chrFresnel * mat(CharacterFresnelToggle) + color);
        float height = actor::boundsHeight(objectPos);
        color = blood.albedo(color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = hit.over(color) * wet.darkening(metalness);
        float3 highlight = actor::highlight(gDotV);
        float3 lit = actor::highlighted(frost.albedo(color), highlight);
        float roughWet = wet.smoothing(metalness) * blood.roughness(roughDetail);

        // The override colour on the rim.
        float overWeight = actor::rimOverrideWeight(actor::rimShape(nvFrostedUnit, height), height);

        actor::Surface s;
        s.albedo = lerp(lit, actor::overrideColor().xyz, overWeight);
        s.roughness = frost.roughness(roughWet);
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvFrosted;
        s.emission = emitted;
        s.visible = fadeKept(i);
        s.alpha = sampleMap(albedo, uvA.zw).w;
        return s;
    }
};
