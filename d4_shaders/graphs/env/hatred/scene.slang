// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The Hatred scenery (`scene_def_gbuff_hatred`, its flowing permutation): the
// Hatred props' emissive surface without their dissolve and hit flash.

#include "prelude.slangh"
__include "graphs/env/hatred/hatred";

/// The flowing scenery: env::flowNormal on its own sets.
public struct HatredScene : IHatredVariant
{
    public static HatredUvs uvs(Interpolants i) { return HatredUvs.scene(i); }
    public static float3 surfaceNormal(HatredUvs uv) { return env::flowNormal(uv.flow, uv.maps); }
}

/// The Hatred scenery on @p V: the props' glow and colour, cut by the vertex's alpha.
public struct EnvSceneHatredOf<V : IHatredVariant> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        HatredUvs uv = V.uvs(i);
        float4 base = sampleMap(albedo, uv.maps);
        float3 n = V.surfaceNormal(uv);

        float rim = env::hatredRim(i);
        float mask = env::hatredMask(uv.maps, uv.flicker, rim);

        float3 color = env::hatredColor(base.rgb, mask, rim);
        color = saturate(color * mat(EnvAlbedoBrightness));
        color = helltideDesaturate(color);

        float glow = mat(EnvEmissiveMultiplier) * mask;
        glow = dayNightEmissive() * glow;
        float threshold = ditherThreshold(i.position().xy);
        glow = glow > kGlowFloor ? glow : (glow * kInvGlowFloor >= threshold ? kGlowFloor : 0.0);

        float metalness = matOn(EnvUseMetalnessTexture) ? mat(Metalness) * sampleMap(metal, uv.maps).x : mat(Metalness);
        float cut = base.a * i.color0().x;

        Surface s;
        s.albedo = color;
        s.roughness = roughnessLerp(sampleMap(roughness, uv.maps).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(metalness);
        s.ao = sampleMap(ao, uv.maps).x;
        s.normal = n;
        s.emission = glow;
        s.coverage = cut;
        s.alpha = cut;
        return s;
    }
};

public typealias EnvSceneHatredFlow = EnvSceneHatredOf<HatredScene>;
