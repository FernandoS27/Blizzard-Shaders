// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' mirror (`mount_opaque_alphatest_parallax_textureLerp`): the mount surface
// with a parallax "mirror" laid over its colour: two bump-offset textures (43, 45)
// dissolving one into the other by a noise, over a background noise (100), all read at a
// distorted UV and tinted by the mirror's colour.

implementing d4_shaders;
using namespace diablo4;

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
public struct MountParallaxTextureLerp<O : IMountOpacity> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 tangent = i.viewTangent();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvA = float4(i.texcoord12().xy, i.texcoord13().xy), uvB = float4(i.texcoord12().zw, i.texcoord14().xy);
        float4 uvC = float4(i.texcoord14().zw, i.texcoord15().xy), uvD = float4(i.texcoord15().zw, i.texcoord16().xy);
        float4 uvE = i.texcoord17();
        float vertexMask = i.texcoord11().z;

        actor::DetailSets sets = actor::DetailSets(uvD.zw, uvC.xy, uvC.zw, uvD.xy);

        // Normal: the base map, then each detail set's map laid over it.
        float3 n = sets.laid(unpackNormal(sampleMap(normal, uvB.zw).xy));

        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float ao = sampleMap(ao, uvB.xy).x;
        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));
        float height = actor::boundsHeight(objectPos);

        // The mirror's UV: 9's xy distorted by a map scrolled with the clock.
        float2 warp = sampleMapWith(tex105, uvNoiseSampler,
                                   matTexTransform(D4_MATTEX_MIRROR_DISTORTION, float2(uv0.x, scene::time() * 0.100000001 + uv0.y)))
                          .xy;
        float2 uvMirror = float2((warp.x * 0.200000003 + -0.100000001) * mat(UVDistortionMirrorStrength) + uv0.z,
                                 (warp.y * 0.200000003 + -0.100000001) * mat(UVDistortionMirrorStrength) + uv0.w);
        float mirrorHeight = clamp(sampleMap(tex98, i.texcoord13().zw).x, 0.0, 1.0) * 0.200000003;
        float3 tanView = tangentView(-viewPos, geomNormal, tangent);
        float invLenView = rsqrt(dot(tanView, tanView));
        float scale1 = mat(LerpTexture1UVCenterScale), centre1 = (scale1 + -1.0) * 0.5;
        float bump1 = (mat(LerpTexture1BumpHeight) + mirrorHeight) + -1.10000002;
        float2 uv1 = float2((uvMirror.x * scale1 - centre1) + (tanView.x * bump1) * invLenView,
                            (uvMirror.y * scale1 - centre1) - (tanView.y * bump1) * invLenView);
        float scale2 = mat(LerpTexture2UVCenterScale), centre2 = (scale2 + -1.0) * 0.5;
        float bump2 = (mirrorHeight + -1.10000002) + mat(LerpTexture2BumpHeight);
        float2 uv2 = float2((uvMirror.x * scale2 - centre2) + (tanView.x * bump2) * invLenView,
                            (uvMirror.y * scale2 - centre2) - (tanView.y * bump2) * invLenView);
        float4 layer1 = sampleMapWith(tex43, lerpTextureSampler, uv1);
        float4 layer2 = sampleMapWith(tex45, lerpTextureSampler, uv2);
        float background = sampleMap(tex100, float2(uvMirror.x - (tanView.x * 1.5) * invLenView,
                                                   (tanView.y * 1.5) * invLenView + uvMirror.y)).x *
                           mat(BackgroundNoiseIntensity);
        float dissolve = sampleMapWith(tex46, uvNoiseSampler, uvMirror).x;
        float dissolveIn = mat(MirrorDissolveIn) * 2.0;
        float fadeIn = saturate((dissolveIn - 1.0) + dissolve);
        float fadeOut = saturate((dissolve - 1.0) + mat(MirrorDissolveOut) * 2.0);
        float3 mixed = lerp((layer1.w * dissolveIn) * layer1.xyz, layer2.xyz * layer2.w, fadeIn);
        // lerp(0.6, 1, x), its 0.4 folded in float.
        float span = asfloat(0x3ECCCCCCu);
        float3 mirror = mat(MirrorColor).xyz *
                        ((background * (fadeIn * span + 0.600000024)) * (fadeOut * span + 0.600000024) + fadeOut * mixed);

        // The dye: as the hero's.
        float3 albedoMap = sampleMap(albedo, uvA.zw).xyz;
        actor::Dye dye = actor::Dye(uv0.xy, sets.mask, albedoMap, sampleMap(roughness, uv0.xy).x);
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dye.tex.z : sampleMap(metal, uvA.xy).x;

        // Emission: the mask, the fresnel-weighted map and the colour.
        float mask = sampleMap(tex86, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy).x;
        float emFresnel = actor::fresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float emMap = sampleMap(tex201, uvE.xy).x * invertBy(emFresnel, HeroEmissiveMapped.inverse());
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == ColorSource.Texture ? HeroEmissiveMapped.color(uvE.zw, objectPos, i) : mat(EmissiveColor).xyz;

        // The override colour on the rim, then the mirror, before the vertex colour and
        // the wetness.
        float glow = actor::rimGlow(normalize(viewNormal), height);
        float4 overrideColor = actor::overrideColor();
        float3 base = dye.over(albedoMap);
        float3 color = lerp(base, emColor, emLerp);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        color = lerp(mirror, color, color);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        color = actor::vertexColorTinted(color, i) * wet.darkening(metalness);

        // Frost: as the hero's, an ice tint and normal.
        actor::Frost frost = actor::Frost(actor::surfaceState().y * actor::frostCover(vertexMask, ao, objectPos, uv0.xy));
        float3 nFrost = frost.normal(n, objectPos);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(gDotV);

        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());
        float roughDetail = sets.roughnessMount(dye.roughness);

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = frost.roughness((roughDetail * wet.smoothing(metalness)) *
                               mat(RoughnessIntensityMulitplyer));
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nFrost, tbn);
        s.emission = mad(lumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul), HeroEmissiveMapped.term(mask, emMap, uvE) + glow) /
                     readExposure(tex151, exposureSampler);
        s.visible = fadeKept(i);
        s.alpha = O.alpha(sampleMap(albedo, uvA.zw).w, i);
        return s;
    }
};
