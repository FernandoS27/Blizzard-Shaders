// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `procgen_firechain_opaque`: two noises scrolled up a cylinder around the
// bounds (PropLiquidFill's projection), one warped by a third, read along a
// colour ramp for the albedo and lit at the rim, faded by the cylinder's radius
// and, where EnableOverrideFalloff says, by the depth.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

// Material slots 193 and 199: the fire's colour ramp and its warp.
#ifndef D4_T_tex193
#define D4_T_tex193 t0
#endif
#ifndef D4_T_tex199
#define D4_T_tex199 t0
#endif
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_T_tex193, 1)]]
#endif
Texture2D<float4> tex193 : register(D4_T_tex193);
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_T_tex199, 1)]]
#endif
Texture2D<float4> tex199 : register(D4_T_tex199);

public struct EnvProcgenFireChain : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float3 p = liquidAxes(i.texcoord7().xyz);
        p = mat(InvertCylindricalUVs) > 0.5 ? -p : p;
        float3 lo = liquidAxes(actor::boundsMin().xyz), hi = liquidAxes(actor::boundsMax().xyz);
        float2 cyl = liquidCylinderUv(p, lo, hi);
        float2 q = (p.xy - lo.xy) / (hi.xy - lo.xy) - 0.5;
        float time = scene::time();
        float2 warp = sampleMapWith(tex199, vfxNoiseSampler, cyl).xy * 1.70000005;
        float2 at = float2(cyl.x * 2.0 + -0.850000024 + warp.x, (cyl.y + time * 0.300000012) * 2.0 + -0.850000024 + warp.y);
        float noise = sampleMapWith(tex197, vfxNoiseSampler, at).x *
                      sampleMapWith(tex198, vfxNoiseSampler, float2(cyl.x * 3.0, (cyl.y + time * 0.200000003) * 3.0)).x;

        float depth = (i.texcoord8().z - i.texcoord11().x) / i.texcoord8().w * 0.5 + 0.5;
        float bias = 1.0 - mat(OverrideFalloffBias);
        float f = saturate((depth - bias) / ((1.0 - mat(OverrideFalloffHeight)) - bias));
        float falloff = mat(EnableOverrideFalloff) > 0.5 ? saturate(1.0 - f * f * (3.0 - f * 2.0)) : 1.0;
        float ring = saturate(((1.0 - sqrt(q.y * q.y + q.x * q.x)) * i.texcoord11().y + -0.5) * 2.0);
        float opacity = saturate(mat(OverrideOpacity) * (1.0 - smoothCurve(ring)) * falloff);
        float nDotV = dot(normalize(normalize(-i.viewPosition())), normalize(i.viewNormal()));
        float rim = saturate(powExp2(1.0 - nDotV, 1.75));
        float glow = saturate(rim * 3.0 * powExp2(noise, 1.5));
        float2 uv = mat(StandardTextureUVType) == UvSet.First ? i.texcoord9().xy : float2(0.0, 0.0);

        Surface s;
        s.albedo = sampleMapWith(tex193, gradientSampler, float2(boostedMetal(noise), 0.99)).xyz;
        s.roughness = roughnessLerp(sampleMap(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(sampleMap(metal, uv).x);
        s.ao = sampleMap(ao, env::occlusionUv(uv, i.texcoord10().xy, i.texcoord9().zw)).x;
        s.normal = unpackNormal(sampleMap(normal, uv).xy);
        s.emission = saturate(glow * opacity) * 5.0;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = sampleMap(albedo, i.texcoord9().xy).w;
        return s;
    }
};
