// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The vertex-animated directional blends (`*_blenddir_vertanim_banner_*`,
// `*_blenddir_vertAnim_buoyancy`): EnvBlendDir's layer over the world-dyed
// colour, no HSV shift, its sets moved up by the animation's.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// Where a blend's maps sit: the base's set, the AO overrides' (OverrideAOUVSet 1
/// and 2), the layer's and the dye's mask.
public interface IBlendDirSets
{
    static float2 base(Interpolants i);
    static float2 ao1(Interpolants i);
    static float2 ao2(Interpolants i);
    static float2 layer(Interpolants i);
    static float2 dyeMask(Interpolants i);
}

/// The banner's.
public struct BlendDirSetsBanner : IBlendDirSets
{
    static float2 base(Interpolants i) { return i.texcoord8().xy; }
    static float2 ao1(Interpolants i) { return i.texcoord9().zw; }
    static float2 ao2(Interpolants i) { return i.texcoord9().xy; }
    static float2 layer(Interpolants i) { return i.texcoord10().xy; }
    static float2 dyeMask(Interpolants i) { return i.texcoord10().zw; }
}

/// The buoyant scenes'.
public struct BlendDirSetsBuoyancy : IBlendDirSets
{
    static float2 base(Interpolants i) { return i.texcoord8().xy; }
    static float2 ao1(Interpolants i) { return i.texcoord9().xy; }
    static float2 ao2(Interpolants i) { return i.texcoord8().zw; }
    static float2 layer(Interpolants i) { return i.texcoord9().zw; }
    static float2 dyeMask(Interpolants i) { return i.texcoord10().xy; }
}

public struct EnvBlendDirNoHsv<S : IBlendDirSets> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float2 uv = S.base(i);
        float4 base = sampleMap(albedo, uv);
        float3 n = unpackNormal(sampleMap(normal, uv).xy);
        env::BlendLayer layer = env::blendLayer(S.layer(i));
        float blend = env::blendDirWeight(n, layer.albedo.w, i);

        float3 dyed = env::worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), S.dyeMask(i));
        float3 color = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;
        color = saturate(lerp(color, layer.albedo.rgb, blend) * mat(EnvAlbedoBrightness));

        float threshold = ditherThreshold(i.position().xy);
        Surface s;
        s.albedo = helltideDesaturate(color);
        s.roughness = roughnessLerp(lerp(sampleMap(roughness, uv).x, layer.roughness, blend), mat(EnvRoughnessLerp));
        s.metal = boostedMetal(lerp(sampleMap(metal, uv).x, layer.metal, blend));
        s.ao = lerp(sampleMap(ao, env::occlusionUv(uv, S.ao1(i), S.ao2(i))).x, layer.ao, blend);
        s.normal = lerp(n, layer.normal, blend);
        s.emission = threshold <= 0.0 ? kGlowFloor : 0.0;
        s.coverage = ditherVisible(i, threshold);
        s.alpha = base.a;
        return s;
    }
};

/// The props' blue-noise blends (`prop_def_gbuff_blenddir_bluenoise_alphatest*`).
public struct BlendDirSetsProp : IBlendDirSets
{
    static float2 base(Interpolants i) { return i.texcoord7().xy; }
    static float2 ao1(Interpolants i) { return i.texcoord8().xy; }
    static float2 ao2(Interpolants i) { return i.texcoord7().zw; }
    static float2 layer(Interpolants i) { return i.texcoord8().zw; }
    static float2 dyeMask(Interpolants i) { return i.texcoord9().xy; }
}

/// The same, its alpha worn away by the blue noise before the pass's test.
public struct EnvBlendDirBlueNoise<S : IBlendDirSets> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = EnvBlendDirNoHsv<S>.evaluate(i);
        s.alpha = saturate(blueNoiseAlphaCut(ditherNoise(i.position().xy)) + s.alpha);
        return s;
    }
};
