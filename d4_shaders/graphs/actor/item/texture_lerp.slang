// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The items' mirror (`item_opaque_parallax_textureLerp`): the item surface, its last colour
// laid over the mounts' parallax mirror (graphs/actor/mount/texture_lerp.slang).

#include "prelude.slangh"

/// The mirror: two bump-offset textures (43, 45) dissolving one into the other over a
/// background noise (100), read at 9's xy distorted by a map scrolled with the clock, and
/// tinted by the mirror's colour (the mounts', step for step).
float3 itemMirror(float3 viewPos, float3 geomNormal, float4 tangent, float4 uv0, float2 uvHeight)
{
    float2 warp = sampleMapWith(actor::distortionMap, uvNoiseSampler,
                               matTexTransform(D4_MATTEX_MIRROR_DISTORTION,
                                               float2(uv0.x, scene::time() * kLerpMirrorScroll + uv0.y)))
                      .xy;
    float2 uvMirror = float2((warp.x * kLerpWarpSpread + -kLerpWarpHalf) * mat(UVDistortionMirrorStrength) + uv0.z,
                             (warp.y * kLerpWarpSpread + -kLerpWarpHalf) * mat(UVDistortionMirrorStrength) + uv0.w);
    float height = clamp(sampleMap(actor::parallaxHeightMap, uvHeight).x, 0.0, 1.0) * kLerpHeightRange;
    float3 tanView = tangentView(-viewPos, geomNormal, tangent);
    float invLenView = rsqrt(dot(tanView, tanView));
    float scale1 = mat(LerpTexture1UVCenterScale), centre1 = (scale1 + -1.0) * 0.5;
    float bump1 = (mat(LerpTexture1BumpHeight) + height) + -kLerpBumpBase;
    float2 uv1 = float2((uvMirror.x * scale1 - centre1) + (tanView.x * bump1) * invLenView,
                        (uvMirror.y * scale1 - centre1) - (tanView.y * bump1) * invLenView);
    float scale2 = mat(LerpTexture2UVCenterScale), centre2 = (scale2 + -1.0) * 0.5;
    float bump2 = (height + -kLerpBumpBase) + mat(LerpTexture2BumpHeight);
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
    return mat(MirrorColor).xyz *
           ((background * (fadeIn * span + kLerpFadeFloor)) * (fadeOut * span + kLerpFadeFloor) + fadeOut * mixed);
}

struct ItemParallaxTextureLerpUvs
{
    float2 metal, albedo, ao, height, normal, detail1, detail2, detail3, dyeMask, emissive, emissiveColor;
    [ForceInline] __init(Interpolants i)
    {
        split(i.texcoord10(), metal, albedo);
        split(i.texcoord11(), ao, height);
        split(i.texcoord12(), normal, detail1);
        split(i.texcoord13(), detail2, detail3);
        dyeMask = i.texcoord14().xy;
        split(i.texcoord15(), emissive, emissiveColor);
    }
};

/// Metal and albedo in TEXCOORD10, AO and the mirror's height in 11, the normal and the
/// first detail set in 12, the other two in 13, the dye mask in 14's xy, the emissive map
/// and its colour in 15. No dither, no sharpened mask; the roughness takes the material's
/// multiplier, and the colour, after the hostile tint, lies over the mirror by itself.
public struct ItemParallaxTextureLerp : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        ItemParallaxTextureLerpUvs uv = ItemParallaxTextureLerpUvs(i);
        actor::Pixel px = actor::Pixel(i);
        float4 tangent = i.viewTangent();

        actor::DetailSets sets = actor::DetailSets(uv.dyeMask, uv.detail1, uv.detail2, uv.detail3);

        // Normal: the base map, then each detail set's map laid over it (the item's order).
        float3 n = sets.laid(unpackNormal(sampleMap(normal, uv.normal).xy));

        float3 viewNormal = mul(n, px.tbn);

        // Emission: the mask, the fresnel-weighted map and the colour.
        float mask = sampleMap(emissiveMaskMap, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? px.uv0.zw : px.uv0.xy).x;
        actor::Emissive em = actor::Emissive(mask, px, uv.emissive, uv.emissiveColor);

        actor::Blood blood = px.blood();
        float4 hitFlash = actor::hitFlash();
        actor::HitFlash hit = px.hit(viewNormal);
        float highlightFresnel = powExp2(1.0 - px.gDotV, hitFlash.y);
        float metalMap = sampleMap(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood.cover;
        float3 unitViewNormal = normalize(viewNormal);
        float glow = actor::rimGlow(unitViewNormal, actor::boundsHeight(px.objectPos));
        float4 overrideColor = actor::overrideColor();

        // Albedo: toward the emissive colour, then blood, the override colour on the rim,
        // the hit flash's tint and colour, and the highlight.
        float3 color = em.over(sampleMap(albedo, uv.albedo).xyz);
        color = blood.albedo(color);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        float emission = actor::itemEmission(mask + em.map, blood, glow, hit, highlightFresnel);
        float3 lit = hit.over(color) +
                     (actor::highlightColor() * highlightFresnel) * actor::highlightAlbedoWeight();

        // A hostile player's item: red toward the rim and with its glow.
        float rim = 1.0 - abs(px.gDotV);
        float rimSq = rim * rim;
        float pvp = saturate(rimSq + emission * mat(PvPEmissiveTintFactor)) * actor::pvpTint();
        float3 hostile = actor::pvpTinted(lit, pvp);

        float roughDetail = sets.roughness(sampleMap(roughness, px.uv0.xy).x);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Item);

        actor::Surface s;
        s.metal = boostedMetal(metalness);
        s.albedo = lerp(itemMirror(px.viewPos, px.geomNormal, tangent, px.uv0, uv.height), hostile, hostile);
        s.roughness = (blood.roughness(roughDetail) * wet.smoothing(metalness)) *
                      mat(RoughnessIntensityMulitplyer);
        s.ao = sampleMap(ao, uv.ao).x * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = (actor::pvpTint() * rimSq) * mat(PvPGlowIntensity) + emission;
        s.visible = true;
        s.alpha = 1.0;
        return s;
    }
};
