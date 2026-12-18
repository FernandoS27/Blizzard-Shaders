// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The Hatred surfaces laid over the G-buffer (`*_gsoft_hatred*`): the opaque ones' surfaces
// (graphs/env/hatred/), the dissolves cut by the coverage where the soft template cuts. The
// props' dissolve cuts as the world dissolves do: the vertex colour's alpha by the albedo's,
// behind the dissolve's front, no blue noise.

#include "prelude.slangh"
__include "graphs/env/hatred/scene_plain";
__include "graphs/env/hatred/world_sine";

namespace diablo4::soft
{
/// The world dissolves' alpha as the soft template's coverage, which nothing then tests.
Surface cutByAlpha(Surface s)
{
    s.coverage = s.alpha;
    s.alpha = 1.0;
    return s;
}
} // namespace diablo4::soft

/// EnvHatredDissolve with the world dissolves' cut as its coverage.
public struct EnvSoftHatredDissolve<L : IHatredVariant> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        HatredUvs uv = L.uvs(i);
        float4 base = sampleMap(albedo, uv.maps);
        float3 n = L.surfaceNormal(uv);

        float2 dissolveUv = uv.dissolve();
        bool flip = matOn(EnvFlipDirection);
        float along = env::dissolveDirection(i);
        float directional = 1.0;
        if (mat(DissolveDirectionalMethods) == DissolveDirection.Axis)
            directional = flip ? 1.0 - along : along;
        else if (mat(DissolveDirectionalMethods) == DissolveDirection.UvDown)
            directional = flip ? dissolveUv.y : 1.0 - dissolveUv.y;
        float value = directional * lerp(1.0, sampleMap(env::hatredDissolveMap, dissolveUv).x, mat(AlphaTextureDissolveContribution));
        float run = mat(DissolveAnimationMethod) == DissolveDriver.Value ? mat(DissolveContribution)
                                                         : saturate(appearance::age() * mat(Speed));
        float progress = matOn(EnvUseFadeIn) ? run : 1.0 - run;
        float edge = saturate(mat(DissolveEdgeHarshness) * (progress - value));

        float rim = env::hatredRim(i);
        float mask = env::hatredMask(uv.maps, uv.flicker, rim);

        float3 color = env::hatredColor(base.rgb, mask, rim);
        float3 edgeColor = env::dissolveEdgeColor(edge);
        bool edgeOn = matOn(UseDissolveEdge);
        color = edgeOn ? lerp(edgeColor, color, edge) : color;
        color = saturate(color * mat(EnvAlbedoBrightness));
        color = helltideDesaturate(color);

        float glow = mat(EnvEmissiveMultiplier) * mask;
        glow = edgeOn ? glow + mat(DissolveEmissiveIntensity) * (1.0 - edge) : glow;
        glow = dayNightEmissive() * glow;
        float threshold = ditherThreshold(i.position().xy);
        glow = glow > kGlowFloor ? glow : (glow * kInvGlowFloor >= threshold ? kGlowFloor : 0.0);

        float metalness = matOn(EnvUseMetalnessTexture) ? mat(Metalness) * sampleMap(metal, uv.maps).x : mat(Metalness);

        Surface s;
        s.albedo = color;
        s.roughness = roughnessLerp(sampleMap(roughness, uv.maps).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(metalness);
        s.ao = sampleMap(ao, uv.maps).x;
        s.normal = n;
        s.emission = glow;
        s.coverage = ditherVisible(i, threshold) *
                     saturate(((i.color0().x * env::kHatredAlphaGain) * base.a) * (value < progress ? 1.0 : 0.0));
        s.alpha = 1.0;
        env::propHitFlashOn(s, i);
        return s;
    }
};

/// EnvHatredDissolveWorld cut by its alpha.
public struct EnvSoftHatredDissolveWorld<L : IHatredVariant, W : IHatredWorldSet> : IGraph
{
    public static Surface evaluate(Interpolants i) { return soft::cutByAlpha(EnvHatredDissolveWorld<L, W>.evaluate(i)); }
};

/// HatredRunSine's wave across the variation's bounds whatever DissolveAnimationMethod says,
/// never exposed.
public struct HatredRunSceneSine : IHatredRun
{
    static float run(float4 set)
    {
        float a = lerp(mat(SineWithVarianceSpeedMin), mat(SineWithVarianceSpeedMax), set.x) *
                  (scene::time() + mat(EnvWorldSpaceVariationMultiplier) * set.x);
        float wave = sin(a);
        wave = lerp(wave, wave * mat(SineWithVarianceModifier), sin(a * 0.5) < 0.0 ? 0.0 : 1.0);
        return lerp(mat(DissolveVariationMin), mat(DissolveVariationMax), wave * 0.5 + 0.5);
    }

    static float emission(float glow) { return glow; }
}

/// `scene_def_gsoft_hatred_dissolve_world_sine`: the world dissolve on the scene's sine, no hit
/// flash, cut by its alpha.
public struct EnvSoftSceneHatredDissolveWorldSine<L : IHatredVariant, W : IHatredWorldSet> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        return soft::cutByAlpha(env::hatredWorld<L, W, HatredRunSceneSine>(i));
    }
};

/// `prop_def_gsoft_hatred`: the Hatred scenery's surface with the props' hit flash.
public struct EnvSoftPropHatred<V : IHatredVariant> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = EnvSceneHatredOf<V>.evaluate(i);
        env::propHitFlashOn(s, i);
        return s;
    }
};
