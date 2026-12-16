// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// More of `scene_opaque_emissive_mult_pbr`'s kin: plain maps on four UV sets and
// a glow tinting the albedo through a colour ramp.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// `prop_opaque_emissive_mult_pbr`: the scene's, with the second mask and the
/// normal map's sets swapped, and the props' hit flash.
public struct EnvPropEmissiveMultPbr : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8(), uv45 = i.texcoord9(), uv67 = i.texcoord10();
        float glow = saturate(sampleMap(tex12, uv45.zw).x * 2.0 * sampleMap(tex19, uv45.xy).x) *
                     mat(EmissiveMultiplier) * sampleMap(tex86, uv67.xy).x;
        float3 ramp = sampleMapWith(tex89, gradientSampler, float2(saturate(glow), 0.0)).xyz;

        Surface s;
        s.albedo = lerp(sampleMap(albedo, uv01.zw).xyz, mat(EmissiveColor).xyz * ramp, mat(EmissiveColorLerp) * saturate(glow));
        s.roughness = sampleMap(roughness, uv67.zw).x;
        s.metal = sampleMap(metal, uv01.xy).x;
        s.ao = sampleMap(ao, uv23.xy).x;
        s.normal = unpackNormal(sampleMap(normal, uv23.zw).xy);
        s.emission = glow;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = 1.0;
        env::propHitFlashOn(s, i);
        return s;
    }
};

/// `scene_def_gbuff_emissive_mult_campfire`: embers that glow from below, by how
/// far the world normal points down, within a pulsing sphere around the
/// object's fire (TEXCOORD7) and the masks; the occlusion is the glow's.
public struct EnvSceneEmissiveMultCampfire : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv01 = i.texcoord8(), uv23 = i.texcoord9(), uv45 = i.texcoord10(), uv67 = i.texcoord11();
        float pulse = cos(scene::time() * 1.5) * 0.2 + 0.8;
        float3 p = i.texcoord7().xyz * 3.0 * pulse;
        float mask = sampleMap(tex12, uv45.zw).x * 2.0 * sampleMap(tex19, uv45.xy).x;
        float q = -0.25 - p.z;
        float sphere = saturate(sqrt(p.x * p.x + p.y * p.y + q * q));
        float embers = (1.0 - sampleMap(ao, uv01.zw).x) + sampleMap(tex86, uv67.xy).x;
        float3 n = unpackNormal(sampleMap(normal, uv23.zw).xy);
        float down = 1.0 - viewToWorld(tangentToView(n, i)).z;
        float spread = (embers + (1.0 - sphere) * saturate(mask)) * 2.0 + (asfloat(0xBF4CCCCCu) - sphere);
        spread = spread * 0.5 + 0.5;
        float under = pow(down, 3.0);
        float hot = saturate(pow(down * 1.5, 5.0));
        float3 ramp = sampleMapWith(tex89, gradientSampler, float2(saturate(under) * 1.25 * spread, mat(ColorGradientV))).xyz;
        float3 base = sampleMap(albedo, uv23.xy).xyz;
        float glow = saturate(spread * under);
        float3 lit = (base * (mat(Color).xyz * ramp - hot) + base) * hot;

        Surface s;
        s.albedo = lerp(lit, ramp, glow);
        s.roughness = sampleMap(roughness, uv67.zw).x;
        s.metal = sampleMap(metal, uv01.xy).x;
        s.ao = saturate(hot * 50.0 + 0.25);
        s.normal = n;
        s.emission = glow * mat(EmissiveMultiplier);
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = 1.0;
        return s;
    }
};

/// `prop_def_gbuff_emissive_mult_mask_alphaTest_doublesided`: env::multMask as it
/// is, no hit flash; the albedo's alpha tested.
public struct EnvPropMultMaskTwoSided : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float darkening;
        return env::multMask(i, darkening);
    }
};
