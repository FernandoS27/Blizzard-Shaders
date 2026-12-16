// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' mirror (`mount_opaque_alphatest_parallax_textureLerp`): the mount surface
// with a parallax "mirror" laid over its colour: two bump-offset textures (43, 45)
// dissolving one into the other by a noise, over a background noise (100), all read at a
// distorted UV and tinted by the mirror's colour.

implementing d4_shaders;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif
// The CBMatTex row of the mirror's distortion map (105).
#ifndef D4_MATTEX_MIRROR_DISTORTION
#define D4_MATTEX_MIRROR_DISTORTION 0
#endif

// The sampler the two mirror textures are read with (its register per slot).
#ifndef D4_S_lerpTextureSampler
#define D4_S_lerpTextureSampler s0
#endif
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_S_lerpTextureSampler, 2)]]
#endif
SamplerState lerpTextureSampler : register(D4_S_lerpTextureSampler);

/// Metal and AO in TEXCOORD12, albedo and the mirror's height in 13, the normal and the
/// first detail set in 14, the other two in 15, the dye mask in 16's xy, the emissive
/// map and its colour in 17; the mirror's UV on 9's xy.
public struct MountParallaxTextureLerp<O : IMountOpacity> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = float4(i.texcoord12().xy, i.texcoord13().xy), uvB = float4(i.texcoord12().zw, i.texcoord14().xy);
        float4 uvC = float4(i.texcoord14().zw, i.texcoord15().xy), uvD = float4(i.texcoord15().zw, i.texcoord16().xy);
        float4 uvE = i.texcoord17();
        float vertexMask = i.texcoord11().z;

        D4DetailSets sets = D4DetailSets(uvD.zw, uvC.xy, uvC.zw, uvD.xy);

        // Normal: the base map, then each detail set's map laid over it.
        float3 n = sets.laid(d4UnpackNormal(d4Sample(normal, uvB.zw).xy));

        float3x3 tbn = i.tangentFrame();
        float3 nv = mul(n, tbn);

        float ao = d4Sample(ao, uvB.xy).x;
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));
        float height = d4BoundsHeight(obj);

        // The mirror's UV: 9's xy distorted by a map scrolled with the clock.
        float2 warp = d4SampleWith(tex105, uvNoiseSampler,
                                   d4MatTexTransform(D4_MATTEX_MIRROR_DISTORTION, float2(uv0.x, d4Time() * 0.100000001 + uv0.y)))
                          .xy;
        float2 uvMirror = float2((warp.x * 0.200000003 + -0.100000001) * mat(UVDistortionMirrorStrength) + uv0.z,
                                 (warp.y * 0.200000003 + -0.100000001) * mat(UVDistortionMirrorStrength) + uv0.w);
        float mirrorHeight = clamp(d4Sample(tex98, i.texcoord13().zw).x, 0.0, 1.0) * 0.200000003;
        float3 tanView = d4TangentView(-p, g, t);
        float invLenView = rsqrt(dot(tanView, tanView));
        float scale1 = mat(LerpTexture1UVCenterScale), centre1 = (scale1 + -1.0) * 0.5;
        float bump1 = (mat(LerpTexture1BumpHeight) + mirrorHeight) + -1.10000002;
        float2 uv1 = float2((uvMirror.x * scale1 - centre1) + (tanView.x * bump1) * invLenView,
                            (uvMirror.y * scale1 - centre1) - (tanView.y * bump1) * invLenView);
        float scale2 = mat(LerpTexture2UVCenterScale), centre2 = (scale2 + -1.0) * 0.5;
        float bump2 = (mirrorHeight + -1.10000002) + mat(LerpTexture2BumpHeight);
        float2 uv2 = float2((uvMirror.x * scale2 - centre2) + (tanView.x * bump2) * invLenView,
                            (uvMirror.y * scale2 - centre2) - (tanView.y * bump2) * invLenView);
        float4 layer1 = d4SampleWith(tex43, lerpTextureSampler, uv1);
        float4 layer2 = d4SampleWith(tex45, lerpTextureSampler, uv2);
        float background = d4Sample(tex100, float2(uvMirror.x - (tanView.x * 1.5) * invLenView,
                                                   (tanView.y * 1.5) * invLenView + uvMirror.y)).x *
                           mat(BackgroundNoiseIntensity);
        float dissolve = d4SampleWith(tex46, uvNoiseSampler, uvMirror).x;
        float dissolveIn = mat(MirrorDissolveIn) * 2.0;
        float fadeIn = saturate((dissolveIn - 1.0) + dissolve);
        float fadeOut = saturate((dissolve - 1.0) + mat(MirrorDissolveOut) * 2.0);
        float3 mixed = lerp((layer1.w * dissolveIn) * layer1.xyz, layer2.xyz * layer2.w, fadeIn);
        // lerp(0.6, 1, x), its 0.4 folded in float.
        float span = asfloat(0x3ECCCCCCu);
        float3 mirror = mat(MirrorColor).xyz *
                        ((background * (fadeIn * span + 0.600000024)) * (fadeOut * span + 0.600000024) + fadeOut * mixed);

        // The dye: as the hero's.
        float3 albedoMap = d4Sample(albedo, uvA.zw).xyz;
        D4Dye dye = D4Dye(uv0.xy, sets.mask, albedoMap, d4Sample(roughness, uv0.xy).x);
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : d4Sample(metal, uvA.xy).x;

        // Emission: the mask, the fresnel-weighted map and the colour.
        float mask = d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy).x;
        float emFresnel = d4ActorFresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float emMap = d4Sample(tex201, uvE.xy).x * d4InvertBy(emFresnel, HeroEmissiveMapped.inverse());
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? HeroEmissiveMapped.color(uvE.zw, obj, i) : mat(EmissiveColor).xyz;

        // The override colour on the rim, then the mirror, before the vertex colour and
        // the wetness.
        float glow = d4ActorRimGlow(normalize(nv), height);
        float4 overrideColor = d4ActorOverrideColor();
        float3 base = dye.over(albedoMap);
        float3 color = lerp(base, emColor, emLerp);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        color = lerp(mirror, color, color);
        float wet = d4ActorWetness();
        color = d4VertexColorTinted(color, i) * d4WetDarken(metalness, wet);

        // Frost: as the hero's, an ice tint and normal.
        float frost = d4ActorSurfaceState().y * d4FrostCover(vertexMask, ao, obj, uv0.xy);
        float3 nFrost = d4FrostNormal(n, frost, obj);
        color = d4Frosted(color, frost);
        float3 highlight = d4ActorHighlight(gDotV);

        float death = d4DeathDarken(mat(DeathDarkenDuration), d4Bloodiness());
        float roughDetail = sets.roughnessMount(dye.roughness);

        D4ActorSurface s;
        s.albedo = d4DarkenAndHighlight(color, death, highlight);
        s.roughness = d4FrostedRoughness((roughDetail * d4WetRoughness(metalness, wet)) *
                               mat(RoughnessIntensityMulitplyer), frost);
        s.metal = d4FrostedMetal(metalness, frost);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nFrost, tbn);
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul), HeroEmissiveMapped.term(mask, emMap, uvE) + glow) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = d4FadeKept(i);
        s.alpha = O.alpha(d4Sample(albedo, uvA.zw).w, i);
        return s;
    }
};
