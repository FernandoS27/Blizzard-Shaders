// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The items' mirror (`item_opaque_parallax_textureLerp`): the item surface, its last colour
// laid over the mounts' parallax mirror (graphs/actor_mount_texture_lerp.slang).

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name
#ifndef D4_MATTEX_EMISSIVE
#define D4_MATTEX_EMISSIVE 0
#endif
#ifndef D4_MATTEX_MIRROR_DISTORTION
#define D4_MATTEX_MIRROR_DISTORTION 0
#endif

/// The mirror: two bump-offset textures (43, 45) dissolving one into the other over a
/// background noise (100), read at 9's xy distorted by a map scrolled with the clock, and
/// tinted by the mirror's colour (the mounts', step for step).
float3 itemMirror(float3 viewPos, float3 geomNormal, float4 tangent, float4 uv0, float2 uvHeight)
{
    float2 warp = sampleMapWith(tex105, uvNoiseSampler,
                               matTexTransform(D4_MATTEX_MIRROR_DISTORTION, float2(uv0.x, scene::time() * 0.100000001 + uv0.y)))
                      .xy;
    float2 uvMirror = float2((warp.x * 0.200000003 + -0.100000001) * mat(UVDistortionMirrorStrength) + uv0.z,
                             (warp.y * 0.200000003 + -0.100000001) * mat(UVDistortionMirrorStrength) + uv0.w);
    float height = clamp(sampleMap(tex98, uvHeight).x, 0.0, 1.0) * 0.200000003;
    float3 tanView = tangentView(-viewPos, geomNormal, tangent);
    float invLenView = rsqrt(dot(tanView, tanView));
    float scale1 = mat(LerpTexture1UVCenterScale), centre1 = (scale1 + -1.0) * 0.5;
    float bump1 = (mat(LerpTexture1BumpHeight) + height) + -1.10000002;
    float2 uv1 = float2((uvMirror.x * scale1 - centre1) + (tanView.x * bump1) * invLenView,
                        (uvMirror.y * scale1 - centre1) - (tanView.y * bump1) * invLenView);
    float scale2 = mat(LerpTexture2UVCenterScale), centre2 = (scale2 + -1.0) * 0.5;
    float bump2 = (height + -1.10000002) + mat(LerpTexture2BumpHeight);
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
    return mat(MirrorColor).xyz *
           ((background * (fadeIn * span + 0.600000024)) * (fadeOut * span + 0.600000024) + fadeOut * mixed);
}

/// Metal and albedo in TEXCOORD10, AO and the mirror's height in 11, the normal and the
/// first detail set in 12, the other two in 13, the dye mask in 14's xy, the emissive map
/// and its colour in 15. No dither, no sharpened mask; the roughness takes the material's
/// multiplier, and the colour, after the hostile tint, lies over the mirror by itself.
public struct ItemParallaxTextureLerp : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 tangent = i.viewTangent();
        float4 objectPos = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvBase = i.texcoord10(), uvAo = i.texcoord11(), uvDetails = i.texcoord12(), uvDetails2 = i.texcoord13();
        float4 uvEm = i.texcoord15();

        actor::DetailSets sets = actor::DetailSets(i.texcoord14().xy, uvDetails.zw, uvDetails2.xy, uvDetails2.zw);

        // Normal: the base map, then each detail set's map laid over it (the item's order).
        float3 n = sets.laid(unpackNormal(sampleMap(normal, uvDetails.xy).xy));

        float3x3 tbn = i.tangentFrame();
        float3 viewNormal = mul(n, tbn);

        float3 viewDir = normalize(-viewPos);
        float3 viewVec = normalize(viewDir);
        float gDotV = dot(viewVec, normalize(geomNormal));

        float flash = actor::hitFlashFresnel(viewNormal, geomNormal, viewDir);

        // Emission: the mask, the fresnel-weighted map and the colour.
        float mask = sampleMap(tex86, mat(ZSwitchUVsetsEmissive) == UvSet.Second ? uv0.zw : uv0.xy).x;
        float emMap = actor::emissiveMap(uvEm.xy, gDotV);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = actor::emissiveColor(objectPos, uvEm.zw, D4_MATTEX_EMISSIVE);

        actor::Blood blood = actor::Blood(tex159, objectPos, mat(BloodinessBias), mat(BloodColor).w);
        float4 hitFlash = actor::hitFlash();
        actor::HitFlash hit = actor::HitFlash(flash, viewPos);
        float highlightFresnel = powExp2(1.0 - gDotV, hitFlash.y);
        float metalMap = sampleMap(metal, uvBase.xy).x;
        float metalness = metalMap - metalMap * blood.cover;
        float3 unitViewNormal = normalize(viewNormal);
        float glow = actor::rimGlow(unitViewNormal, actor::boundsHeight(objectPos));
        float4 overrideColor = actor::overrideColor();

        // Albedo: toward the emissive colour, then blood, the override colour on the rim,
        // the hit flash's tint and colour, and the highlight.
        float3 color = lerp(sampleMap(albedo, uvBase.zw).xyz, emColor, emLerp);
        color = blood.albedo(color);
        color = lerp(color, overrideColor.xyz, overrideColor.w * glow);
        float emission = actor::itemEmission(mask + emMap, blood, glow, hit, highlightFresnel);
        float3 lit = hit.over(color) +
                     (actor::highlightColor() * highlightFresnel) * actor::highlightAlbedoWeight();

        // A hostile player's item: red toward the rim and with its glow.
        float rim = 1.0 - abs(gDotV);
        float rimSq = rim * rim;
        float pvp = saturate(rimSq + emission * mat(PvPEmissiveTintFactor)) * actor::pvpTint();
        float3 hostile = actor::pvpTinted(lit, pvp);

        float roughDetail = sets.roughness(sampleMap(roughness, uv0.xy).x);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Item);

        actor::Surface s;
        s.metal = boostedMetal(metalness);
        s.albedo = lerp(itemMirror(viewPos, geomNormal, tangent, uv0, uvAo.zw), hostile, hostile);
        s.roughness = (blood.roughness(roughDetail) * wet.smoothing(metalness)) *
                      mat(RoughnessIntensityMulitplyer);
        s.ao = sampleMap(ao, uvAo.xy).x * mat(AOMultiplier);
        s.viewNormal = viewNormal;
        s.emission = (actor::pvpTint() * rimSq) * mat(PvPGlowIntensity) + emission;
        s.visible = true;
        s.alpha = 1.0;
        return s;
    }
};
