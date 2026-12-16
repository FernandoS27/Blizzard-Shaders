// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The basic emissive surface's kin (env::basicEmissive): the world-dyed albedo,
// tinted along the gradient by an emissive map, without the brightness and
// Helltide.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// `scene_debug_emissive`: the mask's glow always divided by the exposure, and
/// the gradient read at that; no dither, no alpha; the metal map unclamped.
public struct EnvSceneDebugEmissive : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8();
        float4 base = sampleMap(albedo, uv01.xy);
        float glow = env::unexposed(env::sharpenedMask(sampleMap(tex86, i.texcoord9().xy).x) * mat(EnvEmissiveMultiplier));

        float3 dyed = env::worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), uv23.zw);
        float3 color = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;
        float3 ramp = sampleMapWith(tex89, gradientSampler, float2(saturate(glow), 0.0)).xyz;
        float2 uv = mat(StandardTextureUVType) == UvSet.First ? uv01.xy : float2(0.0, 0.0);

        Surface s;
        s.albedo = lerp(color, mat(EmissiveColor).xyz * ramp, mat(EmissiveColorLerp) * saturate(glow));
        s.roughness = sampleMap(roughness, uv).x;
        s.metal = gbuffer::encodeMetalOver(sampleMap(metal, uv).x, mat(SpecularReflectance));
        s.ao = sampleMap(ao, env::occlusionUv(uv, uv23.xy, uv01.zw)).x;
        s.normal = tangentToView(unpackNormal(sampleMap(normal, uv).xy), i);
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
public struct EnvSceneScreenSpaceEmissive : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8(), uv45 = i.texcoord9(), uv67 = i.texcoord10();
        float3 geomNormal = i.viewNormal();
        float keep = 1.0 - mat(EnvViewspaceEffectScale);
        float2 bend = float2(geomNormal.x * 2.0 * keep - 1.0, geomNormal.y * 2.0 * keep - 1.0);
        float2 suv = bend + (gStatic[47].xy * i.position().xy - gStatic[46].yw) / gStatic[46].xz;
        float4 base = sampleMap(albedo, suv);
        float glow = sampleMap(tex86, suv + uv67.xy).x * mat(EnvEmissiveMultiplier);

        float3 dyed = env::worldDyed(base.rgb, worldPosition(i), viewToWorld(geomNormal), uv45.zw);
        float3 color = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;
        float3 ramp = sampleMapWith(tex89, gradientSampler, float2(saturate(glow), 0.0)).xyz;
        bool screen = mat(StandardTextureUVType) == UvSet.First;

        Surface s;
        s.albedo = lerp(color, mat(EmissiveColor).xyz * ramp, mat(EmissiveColorLerp) * saturate(glow));
        s.roughness = sampleMap(roughness, screen ? suv : uv67.zw).x;
        s.metal = gbuffer::encodeMetal(sampleMap(metal, screen ? suv : uv01.xy).x);
        s.ao = sampleMap(ao, env::occlusionUv(screen ? suv : uv01.zw, uv23.zw, uv23.xy)).x;
        s.normal = unpackNormal(sampleMap(normal, screen ? suv : uv45.xy).xy);
        s.emission = glow;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = 1.0;
        return s;
    }
};

/// GlowStatic's glow, never divided by the exposure.
public struct GlowStaticUnexposed : IEmissiveGlow
{
    static float glow(float mask, Interpolants i) { return GlowStatic.glow(mask, i); }
    static float exposed(float glow) { return glow; }
    static float3 hitNormal(float3 normal, Interpolants i) { return tangentToView(normal, i); }
}

/// `scene_def_gbuff_basic_bluenoise_alphatest_emissive`: the scene's basic
/// emissive surface, unexposed, its alpha thinned by the blue noise after the
/// coverage took it.
public struct EnvSceneBlueNoiseEmissive : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = env::basicEmissive<GlowStaticUnexposed>(i);
        s.normal = tangentToView(s.normal, i);
        s.alpha = saturate(s.alpha + blueNoiseAlphaCut(ditherNoise(i.position().xy)));
        return s;
    }
};
