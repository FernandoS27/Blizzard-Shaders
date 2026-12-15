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

        // Which of three detail sets the dye mask's channel takes (CBAppearance 14..15).
        uint set = uint(d4DetailSetOfChannel(d4DyeChannel(d4Sample(tex54, uvD.zw).x)));
        float d1 = set == 1u ? 1.0 : 0.0, d2 = set == 2u ? 1.0 : 0.0, d3 = set == 3u ? 1.0 : 0.0;

        // Normal: the base map, then each detail set's map laid over it.
        float2 n1 = d4Sample(tex212, uvC.xy).xy * 2.0 - 1.0;
        float2 n2 = d4Sample(tex213, uvC.zw).xy * 2.0 - 1.0;
        float2 n3 = d4Sample(tex214, uvD.xy).xy * 2.0 - 1.0;
        float2 nb = d4Sample(normal, uvB.zw).xy * 2.0 - 1.0;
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

        float ao = d4Sample(ao, uvB.xy).x;
        float3 vd = normalize(-p);
        float3 v = normalize(vd);
        float gDotV = dot(v, normalize(g));
        float height = d4BoundsHeight(obj);

        // The mirror's UV: 9's xy distorted by a map scrolled with the clock.
        float2 dist = d4SampleWith(tex105, uvNoiseSampler,
                                   d4MatTexTransform(D4_MATTEX_MIRROR_DISTORTION, float2(uv0.x, d4Time() * 0.100000001 + uv0.y)))
                          .xy;
        float2 uvM = float2((dist.x * 0.200000003 + -0.100000001) * mat(UVDistortionMirrorStrength) + uv0.z,
                            (dist.y * 0.200000003 + -0.100000001) * mat(UVDistortionMirrorStrength) + uv0.w);
        float h = clamp(d4Sample(tex98, i.texcoord13().zw).x, 0.0, 1.0) * 0.200000003;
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
        float3 mirror = mat(MirrorColor).xyz *
                        ((background * (fadeIn * k + 0.600000024)) * (fadeOut * k + 0.600000024) + fadeOut * mixed);

        // The dye: as the hero's.
        float4 dyeTex = d4Sample(tex56, uv0.xy);
        float lo = (dyeTex.x - mat(DyeRampLevelsMin)) * 0.5 / (mat(DyeRampLevelsMid) - mat(DyeRampLevelsMin));
        float hi = (dyeTex.x - mat(DyeRampLevelsMid)) * 0.5 / (mat(DyeRampLevelsMax) - mat(DyeRampLevelsMid)) + 0.5;
        float ramp = lerp(lo, hi, dyeTex.x);
        float rough = d4Sample(roughness, uv0.xy).x;
        float3 albedoMap = d4Sample(albedo, uvA.zw).xyz;
        float metalness = mat(UsesDyeOpacityPackedTexture) > 0.5 ? dyeTex.z : d4Sample(metal, uvA.xy).x;
        float3 dyed = albedoMap;
        float dyedRough = rough;
        uint channel = (d4Sample(tex54, uvD.zw).x <= 0.0 || !d4DyesOn()) ? 0u
                                                                           : (uint(d4Sample(tex54, uvD.zw).x * 255.0) >> 5) + 1u;
        if (channel != 0u)
        {
            uint dye = channel - 1u;
            uint row = dye * 3u;
            float t2 = ramp * 2.0;
            if (ramp > 0.5)
                dyed = lerp(d4DyeRamp(row + 1u).xyz, d4DyeRamp(row + 2u).xyz, t2 - 1.0);
            else
                dyed = lerp(d4DyeRamp(row).xyz, d4DyeRamp(row + 1u).xyz, t2);
            dyedRough = saturate(d4DyeRoughness(dye) + rough);
        }

        // Emission: the mask, the fresnel-weighted map and the colour.
        float mask = d4Sample(tex86, mat(ZSwitchUVsetsEmissive) == 1.0 ? uv0.zw : uv0.xy).x;
        float emFresnel = d4ActorFresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
        float emMap = d4Sample(tex201, uvE.xy).x * (HeroEmissiveMapped.inverse() * (emFresnel * -2.0 + 1.0) + emFresnel);
        float emLerp = mat(EmissiveColorLerp) * mask + emMap;
        float3 emColor = mat(EmissiveColorSource) == 1.0 ? HeroEmissiveMapped.color(uvE.zw, obj, i) : mat(EmissiveColor).xyz;

        // The override colour on the rim, then the mirror, before the vertex colour and
        // the wetness.
        float glow = d4ActorRimGlow(normalize(nv), height);
        float4 over = d4ActorOverrideColor();
        float3 base = lerp(albedoMap, dyed, mat(UsesDyeOpacityPackedTexture) > 0.5 ? dyeTex.y : 1.0);
        float3 color = lerp(base, emColor, emLerp);
        color = lerp(color, over.xyz, over.w * glow);
        color = lerp(mirror, color, color);
        float wet = saturate(d4ActorSurfaceState().x + mat(WetnessBias));
        float wetDarken = (saturate(0.800000012 - metalness * 0.24000001) * -0.649999976) * wet + 1.0;
        if (mat(UseVertexColor) > 0.5)
            color = (mat(VertexColorInfluence) * (i.color0().xyz - 1.0) + 1.0) * color;
        color = color * wetDarken;

        // Frost: as the hero's, an ice tint and normal.
        float frostLow = saturate((vertexMask - 0.100000001) * 2.0);
        float frostHigh = exp2(log2(saturate((saturate(vertexMask) - 0.349999994) * 2.0)) * 5.0);
        float frostFine = frostLow * d4Sample(tex46, obj.xy * 1.25).x;
        float frostCoarse = d4Sample(tex46, obj.xy * 2.5).x *
                            saturate(saturate(1.0 - exp2(log2(ao) * 15.0)) * frostHigh + frostHigh);
        float frostBase = d4Sample(tex46, mad(uv0.xy, 2.0, d4FrostScroll())).x;
        float frost = d4ActorSurfaceState().y *
                      saturate(frostBase * (frostCoarse + frostLow * 0.699999988 * (frostFine * frostFine)) *
                               saturate(exp2(log2(d4BoundsAt(obj, 2) * 1.25) * 10.0)));
        float2 ice = d4Sample(tex49, obj.xy * 3.0).xy;
        float2 iceN = ice * 2.0 - 1.0;
        float3 nf = float3(frost * ((-0.200000003 - n.x) + ice.x * 0.400000006) + n.x,
                           frost * ((-0.200000003 - n.y) + ice.y * 0.400000006) + n.y,
                           frost * ((1.0 - n.z) + (sqrt(max(1.0 - iceN.x * iceN.x - iceN.y * iceN.y, 0.0)) - 1.0) * 0.200000003) + n.z);
        color = lerp(color, float3(0.267358005, 0.363604009, 0.388909996), frost);
        float3 highlight = d4HighlightColor() * exp2(log2(1.0 - gDotV) * mat(ChrHighlightFresnelPower));

        float dying = saturate(d4AppearanceAge() / mat(DeathDarkenDuration));
        float death = saturate(dying * dying * (3.0 - dying * 2.0)) * (1.0 - floor(saturate(d4Bloodiness() * 10000.0)));
        float roughDetail = saturate(((((d4Sample(tex219, uvC.zw).x * 2.0 - 1.0) * d2) * mat(RoughnessIntensityDetailMap2) +
                                       dyedRough) +
                                      ((d4Sample(tex218, uvC.xy).x * 2.0 - 1.0) * d1) * mat(RoughnessIntensityDetailMap1)) +
                                     ((d4Sample(tex220, uvD.xy).x * 2.0 - 1.0) * d3) * mat(RoughnessIntensityDetailMap3));
        float metalSat = saturate(metalness * 1.20000005);

        D4ActorSurface s;
        s.albedo = mad(0.25, highlight, lerp(color, mat(DeathDarkenMultiplier) * color, death));
        s.roughness = lerp((roughDetail * (wet * (metalness * 0.0840000138 - 0.280000031) + 1.0)) *
                               mat(RoughnessIntensityMulitplyer),
                           0.800000012, frost);
        s.metal = metalSat - metalSat * frost;
        s.ao = mat(AOMultiplier) * ao;
        s.viewNormal = mul(nf, tbn);
        s.emission = mad(d4LumaRec709(highlight), mat(ChrHighlightFresnelEmissiveMul), HeroEmissiveMapped.term(mask, emMap, uvE) + glow) /
                     d4Exposure(tex151, exposureSampler);
        s.visible = i.color1().x >= d4DitherThreshold(i.position().xy);
        s.alpha = O.alpha(d4Sample(albedo, uvA.zw).w, i);
        return s;
    }
};
