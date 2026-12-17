// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The basic emissive surface's kin (env::basicEmissive): the world-dyed albedo,
// tinted along the gradient by an emissive map, without the brightness and
// Helltide.

#include "prelude.slangh"
__include "graphs/env/emissive/emissive";

/// `scene_debug_emissive`: the mask's glow always divided by the exposure, and
/// the gradient read at that; no dither, no alpha; the metal map unclamped.
public struct EnvSceneDebugEmissive : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        env::Uvs at = PropLayoutAt7.uvs(i);
        float4 base = sampleMap(albedo, at.albedo);
        float glow = unexposed(env::sharpenedMask(sampleMap(emissiveMaskMap, at.emissive).x) * mat(EnvEmissiveMultiplier));

        float3 color = env::dyedAlbedo(base.rgb, at.dyeMask, i);
        float3 ramp = sampleMapWith(env::rampMap, gradientSampler, float2(saturate(glow), 0.0)).xyz;
        float2 uv = at.standard();

        Surface s;
        s.albedo = lerp(color, mat(EmissiveColor).xyz * ramp, mat(EmissiveColorLerp) * saturate(glow));
        s.roughness = sampleMap(roughness, uv).x;
        s.metal = gbuffer::encodeMetalOver(sampleMap(metal, uv).x, mat(SpecularReflectance));
        s.ao = sampleMap(ao, at.occlusion(uv)).x;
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
/// The screen-space glow's own sets: metal and the occlusion's on TEXCOORD7, its
/// second and third sets on 8, the normal and the dye's mask on 9, the glow's offset
/// and the roughness on 10.
struct ScreenSpaceUvs
{
    env::OwnUvs own;
    float2 glowOffset;

    __init(Interpolants i)
    {
        split(i.texcoord7(), own.metal, own.ao);
        split(i.texcoord8(), own.maps.aoSecond, own.maps.aoThird);
        split(i.texcoord9(), own.normal, own.maps.dyeMask);
        split(i.texcoord10(), glowOffset, own.roughness);
    }
};

public struct EnvSceneScreenSpaceEmissive : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        ScreenSpaceUvs at = ScreenSpaceUvs(i);
        env::OwnUvs uv = at.own;
        float3 geomNormal = i.viewNormal();
        float keep = 1.0 - mat(EnvViewspaceEffectScale);
        float2 bend = float2(geomNormal.x * 2.0 * keep - 1.0, geomNormal.y * 2.0 * keep - 1.0);
        float2 suv = bend + scene::screenFromPixel(i.position().xy);
        float4 base = sampleMap(albedo, suv);
        float glow = sampleMap(emissiveMaskMap, suv + at.glowOffset).x * mat(EnvEmissiveMultiplier);

        float3 dyed = env::worldDyed(base.rgb, worldPosition(i), viewToWorld(geomNormal), uv.maps.dyeMask);
        float3 color = matOn(EnvWorldDyeActive) ? dyed : base.rgb;
        float3 ramp = sampleMapWith(env::rampMap, gradientSampler, float2(saturate(glow), 0.0)).xyz;
        bool screen = mat(StandardTextureUVType) == UvSet.First;

        Surface s;
        s.albedo = lerp(color, mat(EmissiveColor).xyz * ramp, mat(EmissiveColorLerp) * saturate(glow));
        s.roughness = sampleMap(roughness, screen ? suv : uv.roughness).x;
        s.metal = gbuffer::encodeMetal(sampleMap(metal, screen ? suv : uv.metal).x);
        s.ao = sampleMap(ao, uv.maps.occlusion(screen ? suv : uv.ao)).x;
        s.normal = unpackNormal(sampleMap(normal, screen ? suv : uv.normal).xy);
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
