// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The items' mirror (`item_opaque_parallax_textureLerp`): the item surface, its last colour
// laid over the mounts' parallax mirror (graphs/actor_mount_texture_lerp.slang).

implementing d4_shaders;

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
float3 itemMirror(float3 p, float3 g, float4 t, float4 uv0, float2 uvHeight)
{
    float2 dist = d4SampleWith(tex105, uvNoiseSampler,
                               d4MatTexTransform(D4_MATTEX_MIRROR_DISTORTION, float2(uv0.x, d4Time() * 0.100000001 + uv0.y)))
                      .xy;
    float2 uvM = float2((dist.x * 0.200000003 + -0.100000001) * mat(UVDistortionMirrorStrength) + uv0.z,
                        (dist.y * 0.200000003 + -0.100000001) * mat(UVDistortionMirrorStrength) + uv0.w);
    float h = clamp(d4Sample(tex98, uvHeight).x, 0.0, 1.0) * 0.200000003;
    float3 tv = crystalTangentView(-p, g, t);
    float rv = rsqrt(dot(tv, tv));
    float s1 = mat(LerpTexture1UVCenterScale), c1 = (s1 + -1.0) * 0.5;
    float bh1 = (mat(LerpTexture1BumpHeight) + h) + -1.10000002;
    float2 uv1 = float2((uvM.x * s1 - c1) + (tv.x * bh1) * rv, (uvM.y * s1 - c1) - (tv.y * bh1) * rv);
    float s2 = mat(LerpTexture2UVCenterScale), c2 = (s2 + -1.0) * 0.5;
    float bh2 = (h + -1.10000002) + mat(LerpTexture2BumpHeight);
    float2 uv2 = float2((uvM.x * s2 - c2) + (tv.x * bh2) * rv, (uvM.y * s2 - c2) - (tv.y * bh2) * rv);
    float4 l1 = d4SampleWith(tex43, lerpTextureSampler, uv1);
    float4 l2 = d4SampleWith(tex45, lerpTextureSampler, uv2);
    float background = d4Sample(tex100, float2(uvM.x - (tv.x * 1.5) * rv, (tv.y * 1.5) * rv + uvM.y)).x *
                       mat(BackgroundNoiseIntensity);
    float dissolve = d4SampleWith(tex46, uvNoiseSampler, uvM).x;
    float dissolveIn = mat(MirrorDissolveIn) * 2.0;
    float fadeIn = saturate((dissolveIn - 1.0) + dissolve);
    float fadeOut = saturate((dissolve - 1.0) + mat(MirrorDissolveOut) * 2.0);
    float3 mixed = lerp((l1.w * dissolveIn) * l1.xyz, l2.xyz * l2.w, fadeIn);
    // lerp(0.6, 1, x), its 0.4 folded in float.
    float k = asfloat(0x3ECCCCCCu);
    return mat(MirrorColor).xyz * ((background * (fadeIn * k + 0.600000024)) * (fadeOut * k + 0.600000024) + fadeOut * mixed);
}

/// Metal and albedo in TEXCOORD10, AO and the mirror's height in 11, the normal and the
/// first detail set in 12, the other two in 13, the dye mask in 14's xy, the emissive map
/// and its colour in 15. No dither, no sharpened mask; the roughness takes the material's
/// multiplier, and the colour, after the hostile tint, lies over the mirror by itself.
public struct ItemParallaxTextureLerp : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float4 obj = i.texcoord7(), uv0 = float4(i.texcoord8().xy, i.texcoord9().xy);
        float4 uvBase = i.texcoord10(), uvAo = i.texcoord11(), uvDetails = i.texcoord12(), uvDetails2 = i.texcoord13();
        float4 uvEm = i.texcoord15();

        // Which of three detail sets the dye mask's channel takes (CBAppearance 14..15).
        uint set = uint(d4DetailSetOfChannel(d4DyeChannel(d4Sample(tex54, i.texcoord14().xy).x)));
        float d1 = set == 1u ? 1.0 : 0.0, d2 = set == 2u ? 1.0 : 0.0, d3 = set == 3u ? 1.0 : 0.0;

        // Normal: the base map, then each detail set's map laid over it (the item's order).
        float2 n1 = d4Sample(tex212, uvDetails.zw).xy * 2.0 - 1.0;
        float2 n2 = d4Sample(tex213, uvDetails2.xy).xy * 2.0 - 1.0;
        float2 n3 = d4Sample(tex214, uvDetails2.zw).xy * 2.0 - 1.0;
        float2 nb = d4Sample(normal, uvDetails.xy).xy * 2.0 - 1.0;
        float z1 = (sqrt(max(1.0 - n1.x * n1.x - n1.y * n1.y, 0.0)) - 1.0) * d1 + 1.0;
        float zb = sqrt(max(1.0 - nb.x * nb.x - nb.y * nb.y, 0.0));
        float z2 = (sqrt(max(1.0 - n2.x * n2.x - n2.y * n2.y, 0.0)) - 1.0) * d2 + 1.0;
        float k1 = d1 * mat(NormalIntensityDetailMap1);
        float3 a = float3(nb.x * z1 + k1 * n1.x * zb, nb.y * z1 + k1 * n1.y * zb, zb * z1);
        float ra = rsqrt(dot(a, a));
        float za = ra * a.z;
        float z3 = (sqrt(max(1.0 - n3.x * n3.x - n3.y * n3.y, 0.0)) - 1.0) * d3 + 1.0;
        float k2 = d2 * mat(NormalIntensityDetailMap2);
        float3 b = float3((ra * z2) * a.x + k2 * n2.x * za, (ra * z2) * a.y + k2 * n2.y * za, za * z2);
        float rb = rsqrt(dot(b, b));
        float zb2 = b.z * rb;
        float k3 = mat(NormalIntensityDetailMap3) * d3;
        float3 c = float3((rb * z3) * b.x + k3 * n3.x * zb2, (rb * z3) * b.y + k3 * n3.y * zb2, zb2 * z3);
        float3 n = c * rsqrt(dot(c, c));

        float3 bitangent = cross(g, t.xyz) * t.w;
        float3x3 tbn = float3x3(t.xyz, bitangent, g);
        float3 nv = mul(n, tbn);

        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));

        // The hit flash's fresnel, the mapped normal leaning the geometric one by the influence.
        float3 hn = float3(nv.z * g.x + nv.x * g.z, nv.z * g.y + nv.y * g.z, nv.z * g.z);
        float3 flashN = (normalize(hn) - g) * mat(HitFlashNormalMapInfluence) + g;
        float flash = saturate(exp2(log2(abs(dot(vd, flashN))) * mat(HitFlashFresnelPower)) * mat(HitFlashFresnelSlope));

        // Emission: the mask, the fresnel-weighted map and the colour.
        float mask = d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy).x;
        float emFresnel = d4ActorFresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float emMap = d4Sample(tex201, uvEm.xy).x * (mat(FresnelInverseEmissive) * (emFresnel * -2.0 + 1.0) + emFresnel);
        float2 uvColor = mat(EmissiveColorTextureUV) == 1.0 ? float2(d4BoundsAngle(obj), 1.0 - d4BoundsAt(obj, 2)) : uvEm.zw;
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? d4Sample(tex11, d4MatTexTransform(D4_MATTEX_EMISSIVE, uvColor)).xyz
                                                         : mat(EmissiveColor).xyz;

        float blood = d4ActorBlood(tex159, obj, mat(BloodinessBias), mat(BloodColor).w);
        float4 hf = d4HitFlash();
        float flashAmount = (hf.w * exp2(log2(saturate(d4HitFlashByMode(hf.z, flash))) * hf.y)) * hf.x;
        float flashBoosted = d4Wetness().x * (flashAmount * (d4HitFlashTintShape().z + 1.0) - flashAmount) + flashAmount;
        float tintWeight = exp2(log2(saturate(d4HitFlashByMode(d4HitFlashTintShape().y, flash))) * hf.y);
        float highlightFresnel = exp2(log2(1.0 - gDotV) * hf.y);
        float metalMap = d4Sample(metal, uvBase.xy).x;
        float metalness = metalMap - metalMap * blood;
        float3 nfin = normalize(nv);
        float glow = d4ActorRimGlow(nfin, d4BoundsHeight(obj));
        float proximity = d4HitProximity(p, mat(UseHitFlashProximityMask), mat(HitFlashProximityDistance));
        float4 over = d4ActorOverrideColor();

        // Albedo: toward the emissive colour, then blood, the override colour on the rim,
        // the hit flash's tint and colour, and the highlight.
        float3 color = lerp(d4Sample(albedo, uvBase.zw).xyz, emColor, emLerp);
        color = lerp(color, mat(BloodColor).xyz, blood);
        color = lerp(color, over.xyz, over.w * glow);
        float flashMix = saturate(flashBoosted);
        float3 flashColor = mat(ColorHitflashEnabled) > 0.5 ? d4HitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 tinted = saturate((d4HitFlashTint() - 1.0) * tintWeight + 1.0) * color;
        float emission = ((((mat(EmissiveTextureMultiplier) * (mask + emMap)) * mat(EmissiveMultiplier)) *
                               (1.0 - clamp(blood, 0.0, 1.0) * 0.920000017) +
                           glow) +
                          proximity * flashBoosted +
                          d4LumaRec709(d4HighlightColor()) * highlightFresnel) /
                         d4Exposure(tex151, exposureSampler);
        float3 lit = ((((tinted - color) + (flashColor - tinted) * flashMix) * proximity) + color) +
                     (d4HighlightColor() * highlightFresnel) * d4HighlightAlbedoWeight();

        // A hostile player's item: red toward the rim and with its glow.
        float rim = 1.0 - abs(gDotV);
        float rim2 = rim * rim;
        float pvp = saturate(rim2 + emission * mat(PvPEmissiveTintFactor)) * d4PvpTint();
        float3 hostile = lerp(lit, float3(0.5, 0.00999999978, 0.00999999978), pvp);

        float roughDetail = saturate((((d4Sample(tex218, uvDetails.zw).x * 2.0 - 1.0) * d1) * mat(RoughnessIntensityDetailMap1) +
                                      ((d4Sample(tex219, uvDetails2.xy).x * 2.0 - 1.0) * d2) * mat(RoughnessIntensityDetailMap2)) +
                                     ((d4Sample(tex220, uvDetails2.zw).x * 2.0 - 1.0) * d3) * mat(RoughnessIntensityDetailMap3) +
                                     d4Sample(roughness, uv0.xy).x);
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));

        D4ActorSurface s;
        s.metal = saturate(metalness * 1.20000005);
        s.albedo = lerp(itemMirror(p, g, t, uv0, uvAo.zw), hostile, hostile);
        s.roughness = (lerp(roughDetail, 0.100000001, blood) * (wet * (metalness * 0.180000007 - 0.600000024) + 1.0)) *
                      mat(RoughnessIntensityMulitplyer);
        s.ao = d4Sample(ao, uvAo.xy).x * mat(AOMultiplier);
        s.viewNormal = nv;
        s.emission = (d4PvpTint() * rim2) * mat(PvPGlowIntensity) + emission;
        s.visible = true;
        s.alpha = 1.0;
        return s;
    }
};
