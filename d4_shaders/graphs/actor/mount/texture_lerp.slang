// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The mounts' mirror (`mount_opaque_alphatest_parallax_textureLerp`): the mount surface
// with a parallax "mirror" laid over its colour: two bump-offset textures (43, 45)
// dissolving one into the other by a noise, over a background noise (100), all read at a
// distorted UV and tinted by the mirror's colour.

#include "prelude.slangh"

struct MountParallaxTextureLerpUvs
{
    float vertexMask;
    float2 metal, ao, albedo, parallaxHeight, normal, detail1, detail2, detail3, dyeMask, emissive;
    float2 emissiveTexture, emissiveColor;
    [ForceInline] __init(Interpolants i)
    {
        vertexMask = i.texcoord11().z;
        split(i.texcoord12(), metal, ao);
        split(i.texcoord13(), albedo, parallaxHeight);
        split(i.texcoord14(), normal, detail1);
        split(i.texcoord15(), detail2, detail3);
        dyeMask = i.texcoord16().xy;
        split(i.texcoord17(), emissive, emissiveColor);
        emissiveTexture = i.texcoord17().xy;
    }
};

/// Metal and AO in TEXCOORD12, albedo and the mirror's height in 13, the normal and the
/// first detail set in 14, the other two in 15, the dye mask in 16's xy, the emissive
/// map and its colour in 17; the mirror's UV on 9's xy.
public struct MountParallaxTextureLerp<O : IMountOpacity> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        MountParallaxTextureLerpUvs uv = MountParallaxTextureLerpUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float4 tangent = i.viewTangent();
        float vertexMask = uv.vertexMask;

        actor::DetailSets sets = actor::DetailSets(uv.dyeMask, uv.detail1, uv.detail2, uv.detail3);

        // Normal: the base map, then each detail set's map laid over it.
        float3 n = sets.laid(unpackNormal(sampleMap(normal, uv.normal).xy));

        float3 viewNormal = mul(n, px.tbn);

        float ao = sampleMap(ao, uv.ao).x;
        float height = actor::boundsHeight(px.objectPos);

        // The mirror's UV: 9's xy distorted by a map scrolled with the clock.
        float2 warp = sampleMapWith(actor::distortionMap, uvNoiseSampler,
                                    matTexTransform(D4_MATTEX_MIRROR_DISTORTION,
                                                    float2(px.uv0.x, scene::time() * kLerpMirrorScroll +
                                                           px.uv0.y))) .xy;
        float2 uvMirror = float2((warp.x * kLerpWarpSpread + -kLerpWarpHalf) * mat(UVDistortionMirrorStrength) +
                                 px.uv0.z,
                                 (warp.y * kLerpWarpSpread + -kLerpWarpHalf) * mat(UVDistortionMirrorStrength) +
                                     px.uv0.w);
        float mirrorHeight = clamp(sampleMap(actor::parallaxHeightMap, uv.parallaxHeight).x, 0.0, 1.0) *
                             kLerpHeightRange;
        float3 tanView = tangentView(-px.viewPos, px.geomNormal, tangent);
        float invLenView = rsqrt(dot(tanView, tanView));
        float scale1 = mat(LerpTexture1UVCenterScale), centre1 = (scale1 + -1.0) * 0.5;
        float bump1 = (mat(LerpTexture1BumpHeight) + mirrorHeight) + -kLerpBumpBase;
        float2 uv1 = float2((uvMirror.x * scale1 - centre1) + (tanView.x * bump1) * invLenView,
                            (uvMirror.y * scale1 - centre1) - (tanView.y * bump1) * invLenView);
        float scale2 = mat(LerpTexture2UVCenterScale), centre2 = (scale2 + -1.0) * 0.5;
        float bump2 = (mirrorHeight + -kLerpBumpBase) + mat(LerpTexture2BumpHeight);
        float2 uv2 = float2((uvMirror.x * scale2 - centre2) + (tanView.x * bump2) * invLenView,
                            (uvMirror.y * scale2 - centre2) - (tanView.y * bump2) * invLenView);
        float4 layer1 = sampleMapWith(actor::lerpLayer1Map, lerpTextureSampler, uv1);
        float4 layer2 = sampleMapWith(actor::lerpLayer2Map, lerpTextureSampler, uv2);
        float background = sampleMap(actor::backgroundMap,
                                     float2(uvMirror.x - (tanView.x * kLerpBackgroundDepth) * invLenView,
                                                   (tanView.y * kLerpBackgroundDepth) * invLenView + uvMirror.y)).x *
                           mat(BackgroundNoiseIntensity);
        float dissolve = sampleMapWith(actor::dissolveMap, uvNoiseSampler, uvMirror).x;
        float dissolveIn = mat(MirrorDissolveIn) * 2.0;
        float fadeIn = saturate((dissolveIn - 1.0) + dissolve);
        float fadeOut = saturate((dissolve - 1.0) + mat(MirrorDissolveOut) * 2.0);
        float3 mixed = lerp((layer1.w * dissolveIn) * layer1.xyz, layer2.xyz * layer2.w, fadeIn);
        // lerp(0.6, 1, x), its 0.4 folded in float.
        float span = kLerpFadeSpan;
        float3 mirror = mat(MirrorColor).xyz *
                        ((background * (fadeIn * span + kLerpFadeFloor)) * (fadeOut * span + kLerpFadeFloor) + fadeOut *
                         mixed);

        // The dye: as the hero's.
        float3 albedoMap = sampleMap(albedo, uv.albedo).xyz;
        actor::Dye dye = actor::Dye(px.uv0.xy, sets.mask, albedoMap, sampleMap(roughness, px.uv0.xy).x);
        float metalness = matOn(UsesDyeOpacityPackedTexture) ? dye.tex.z : sampleMap(metal, uv.metal).x;

        // Emission: the mask, the fresnel-weighted map and the colour.
        float mask = sampleMap(emissiveMaskMap, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy).x;
        float emFresnel = actor::fresnel(px.gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive),
                                         mat(FresnelSlopeEmissive));
        float emMap = sampleMap(actor::emissiveTextureMap, uv.emissiveTexture).x *
                      invertBy(emFresnel, HeroEmissiveMapped.inverse());
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == ColorSource.Texture ?
                         HeroEmissiveMapped.color(uv.emissiveColor, px.objectPos, i) : mat(EmissiveColor).xyz;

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
        actor::Frost frost = actor::Frost(actor::surfaceState().y *
                                          actor::frostCover(vertexMask, ao, px.objectPos, px.uv0.xy));
        float3 nFrost = frost.normal(n, px.objectPos);
        color = frost.albedo(color);
        float3 highlight = actor::highlight(px.gDotV);

        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());
        float roughDetail = sets.roughnessMount(dye.roughness);

        actor::Surface s;
        s.albedo = actor::darkenAndHighlight(color, death, highlight);
        s.roughness = frost.roughness((roughDetail * wet.smoothing(metalness)) *
                               mat(RoughnessIntensityMulitplyer));
        s.metal = frost.metal(metalness);
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nFrost, px.tbn);
        s.emission = actor::emitted(highlight, HeroEmissiveMapped.term(mask, emMap, uv.emissive) + glow);
        s.visible = fadeKept(i);
        s.alpha = O.alpha(sampleMap(albedo, uv.albedo).w, i);
        return s;
    }
};
