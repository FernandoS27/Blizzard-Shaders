// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The basic emissive surface's kin (d4BasicEmissive): the world-dyed albedo,
// tinted along the gradient by an emissive map, without the brightness and
// Helltide.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// `scene_debug_emissive`: the mask's glow always divided by the exposure, and
/// the gradient read at that; no dither, no alpha; the metal map unclamped.
public struct EnvSceneDebugEmissive : ID4ViewGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8();
        float4 base = d4Sample(albedo, uv01.xy);
        float glow = d4Unexposed(d4SharpenedMask(d4Sample(tex86, i.texcoord9().xy).x) * mat(EnvEmissiveMultiplier));

        float3 dyed = d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), uv23.zw);
        float3 color = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;
        float3 ramp = d4SampleWith(tex89, gradientSampler, float2(saturate(glow), 0.0)).xyz;
        float2 uv = mat(StandardTextureUVType) == 0.0 ? uv01.xy : float2(0.0, 0.0);

        D4Surface s;
        s.albedo = lerp(color, mat(EmissiveColor).xyz * ramp, mat(EmissiveColorLerp) * saturate(glow));
        s.roughness = d4Sample(roughness, uv).x;
        s.metal = round(d4Sample(metal, uv).x * 7.0) * 0.125490203 + round(mat(SpecularReflectance) * 31.0) * 0.00392156886;
        s.ao = d4Sample(ao, d4AoUv(uv, uv23.xy, uv01.zw)).x;
        s.normal = d4TangentToView(d4UnpackNormal(d4Sample(normal, uv).xy), i);
        s.emission = glow;
        s.coverage = 1.0;
        s.alpha = 1.0;
        return s;
    }
};

/// `scene_def_gbuff_screenSpace_emissive_uvscale`: the maps read in screen space,
/// bent by the vertex normal (less by EnvViewspaceEffectScale), unless
/// StandardTextureUVType picks a UV set per map; the map's normal is the view
/// normal as it is.
public struct EnvSceneScreenSpaceEmissive : ID4ViewGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8(), uv45 = i.texcoord9(), uv67 = i.texcoord10();
        float3 vn = i.viewNormal();
        float keep = 1.0 - mat(EnvViewspaceEffectScale);
        float2 bend = float2(vn.x * 2.0 * keep - 1.0, vn.y * 2.0 * keep - 1.0);
        float2 suv = bend + (gStatic[47].xy * i.position().xy - gStatic[46].yw) / gStatic[46].xz;
        float4 base = d4Sample(albedo, suv);
        float glow = d4Sample(tex86, suv + uv67.xy).x * mat(EnvEmissiveMultiplier);

        float3 dyed = d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(vn), uv45.zw);
        float3 color = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;
        float3 ramp = d4SampleWith(tex89, gradientSampler, float2(saturate(glow), 0.0)).xyz;
        bool screen = mat(StandardTextureUVType) == 0.0;

        D4Surface s;
        s.albedo = lerp(color, mat(EmissiveColor).xyz * ramp, mat(EmissiveColorLerp) * saturate(glow));
        s.roughness = d4Sample(roughness, screen ? suv : uv67.zw).x;
        s.metal = d4EncodeMetal(d4Sample(metal, screen ? suv : uv01.xy).x);
        s.ao = d4Sample(ao, d4AoUv(screen ? suv : uv01.zw, uv23.zw, uv23.xy)).x;
        s.normal = d4UnpackNormal(d4Sample(normal, screen ? suv : uv45.xy).xy);
        s.emission = glow;
        s.coverage = d4DitherVisible(i, d4DitherThreshold(i.position().xy));
        s.alpha = 1.0;
        return s;
    }
};

/// GlowStatic's glow, never divided by the exposure.
public struct GlowStaticUnexposed : IEmissiveGlow
{
    static float glow(float mask, D4Interpolants i) { return GlowStatic.glow(mask, i); }
    static float exposed(float glow) { return glow; }
    static float3 hitNormal(float3 n, D4Interpolants i) { return d4TangentToView(n, i); }
}

/// `scene_def_gbuff_basic_bluenoise_alphatest_emissive`: the scene's basic
/// emissive surface, unexposed, its alpha thinned by the blue noise after the
/// coverage took it.
public struct EnvSceneBlueNoiseEmissive : ID4ViewGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Surface s = d4BasicEmissive<GlowStaticUnexposed>(i);
        s.normal = d4TangentToView(s.normal, i);
        s.alpha = saturate(s.alpha + d4DitherNoise(i.position().xy) * -0.899999976 * mat(BluenoiseAlphaMult));
        return s;
    }
};
