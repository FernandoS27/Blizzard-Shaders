// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The heroes' colour noise (`hero_opaque_colorNoise_emissive_vertanim_pulse` and its
// alpha test): the hero's surface with the mounts' distorted noise laid over it under
// the vertex colour's mask, and only the mask emitting.

implementing d4_shaders;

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
public struct HeroColorNoise : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = float4(i.texcoord12().xy, i.texcoord13().xy), uvB = float4(i.texcoord12().zw, i.texcoord13().zw);
        float4 uvC = i.texcoord15(), uvD = i.texcoord16();
        float4 uvE = float4(i.texcoord17().xy, i.texcoord18().xy);
        float vertexMask = i.texcoord11().z;
        float noiseMask = i.color0().w;

        // The distortion, read where the noise lies (the graph places it twice).
        float2 distortXy = d4Sample(tex10,
                                    d4MatTexTransform(D4_MATTEX_CNOISE_DISTORTION, mountColorNoiseUv(uv0, obj))).xy * 2.0 - 1.0;
        float2 uvNoise = mountColorNoiseUv(uv0, obj);
        float2 offset = float2((mat(UVDistortion1UStrength) * distortXy.x) * mat(UVDistortionGlobalStrength),
                               (distortXy.y * mat(UVDistortion1VStrength)) * mat(UVDistortionGlobalStrength));

        D4DetailSets sets = D4DetailSets(uvD.zw, uvC.xy, uvC.zw, uvD.xy);

        // Normal: the base map leant toward the fifth under the mask, then each detail set's.
        float influence5 = mat(Normal5Influence) * noiseMask;
        float2 normal5Xy = d4Sample(tex51, heroVfxMove(D4_MATTEX_CNOISE_NORMAL, uvNoise, offset)).xy * 2.0 - 1.0;
        float2 mapXy = d4Sample(normal, uvB.zw).xy * 2.0 - 1.0;
        float normal5Z = d4NormalZ(normal5Xy);
        float mapZ = d4NormalZ(mapXy);
        float2 baseXy = (normal5Xy - mapXy) * influence5 + mapXy;
        float baseZ = (normal5Z - mapZ) * influence5 + mapZ;
        float3 n = sets.laidStepwise(float3(baseXy, baseZ));

        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);

        float ao = d4Sample(ao, uvB.xy).x;
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float nDotV = dot(v, normalize(nv));
        float gDotV = dot(v, normalize(g));

        float flash = d4HitFlashFresnel(nv, g, vd);

        float frost = d4ActorSurfaceState().y * d4FrostCover(vertexMask, ao, obj, uv0.xy);

        // The noise, and its layer: the vertex colour's mask leant toward the animation's reach.
        float noise = d4SampleWith(tex99, uvNoiseSampler, heroVfxMove(D4_MATTEX_CNOISE_NOISE, uvNoise, offset)).x;
        float3 vanimOffset = i.texcoord19().xyz;
        float reach = sqrt((vanimOffset.y * vanimOffset.y + vanimOffset.x * vanimOffset.x) + vanimOffset.z * vanimOffset.z);
        float layer = mat(MaskStrength) * ((reach - noiseMask) * mat(EnableVertexAnimationInfluence) + noiseMask);

        float3 gradient = d4SampleWith(tex89, dissolveSampler, float2(saturate(noise), mat(ColorGradientV))).xyz;
        float3 albedoMap = lerp(d4Sample(albedo, uvA.zw).xyz, gradient, layer);
        D4Dye dye = D4Dye(uv0.xy, sets.mask, albedoMap, d4Sample(roughness, uv0.xy).x);

        // The mask leant toward the noise: it emits as it is, and colours sharpened.
        float emitted = lerp(d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy).x,
                             mat(EmissiveAddMultiplier) * noise, layer);
        float twoSided = mat(FresnelDoubleSided);
        float mask = d4EmissiveSharpen(emitted);
        float emMap = d4ActorEmissiveMap(uvE.xy, gDotV);

        float roughDetail = sets.roughness(dye.roughness);
        float3 nFrosted = d4FrostNormal(n, frost, obj);
        float emLerp = mask * mat(EmissiveColorLerp) + emMap;
        float3 emColor = d4ActorEmissiveColor(obj, uvE.zw, D4_MATTEX_EMISSIVE);
        float3 base = dye.over(albedoMap);
        float3 nvFrosted = mul(nFrosted, tbn);
        float chrFresnel = ((d4Sample(worldDyeMask, uv0.xy).x *
                             d4ActorFresnel(nDotV, twoSided, mat(FresnelPower), mat(FresnelSlope))) *
                            mat(FresnelStrength)) * roughDetail;
        float3 color = lerp(base, emColor, emLerp);
        float3 nvFrostedUnit = normalize(nvFrosted);
        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        D4ActorHitFlash hit = D4ActorHitFlash(flash, p);
        float metalMap = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : d4Sample(metal, uvA.xy).x;
        float metalness = metalMap - metalMap * blood;
        color = saturate(color * chrFresnel * mat(CharacterFresnelToggle) + color);
        float height = d4BoundsHeight(obj);
        color = lerp(color, mat(BloodColor).xyz, blood);
        float wet = d4ActorWetness();
        color = hit.over(color) * d4WetDarken(metalness, wet);
        float3 highlight = d4ActorHighlight(gDotV);
        float3 lit = d4Highlighted(d4Frosted(color, frost), highlight);
        float roughWet = d4WetRoughness(metalness, wet) * d4BloodiedRoughness(roughDetail, blood);

        // The override colour on the rim.
        float overWeight = d4RimOverrideWeight(d4RimShape(nvFrostedUnit, height), height);

        D4ActorSurface s;
        s.albedo = lerp(lit, d4ActorOverrideColor().xyz, overWeight);
        s.roughness = d4FrostedRoughness(roughWet, frost);
        s.metal = d4FrostedMetal(metalness, frost);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = nvFrosted;
        s.emission = emitted;
        s.visible = d4FadeKept(i);
        s.alpha = d4Sample(albedo, uvA.zw).w;
        return s;
    }
};
