// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The vertex-animated props' directional blend (`prop_def_gbuff_blenddir_vertanim_banner_*`,
// `prop_def_gbuff_blenddir_vertAnim_vat_rigid_body_dynamic`): EnvPropBlendDir
// without the HSV shift, its maps on the animation's own UV sets.

#include "prelude.slangh"
__include "graphs/env/blend_dir/blend_dir";

namespace diablo4::env
{
/// The world-dyed base under the layer, the brightness and Helltide after the
/// blend, and the props' hit flash.
Surface blendDirPlain(Interpolants i, BlendDirLayout uv, float2 aoUv)
{
    float4 base = sampleMap(albedo, uv.maps.albedo);
    float3 n = unpackNormal(sampleMap(normal, uv.maps.albedo).xy);
    BlendLayer layer = blendLayer(uv.layer);
    float blend = blendDirWeight(n, layer.albedo.w, i);

    float3 color = dyedAlbedo(base.rgb, uv.maps.dyeMask, i);
    color = saturate(lerp(color, layer.albedo.rgb, blend) * mat(EnvAlbedoBrightness));

    float threshold = ditherThreshold(i.position().xy);
    Surface s;
    s.albedo = helltideDesaturate(color);
    s.roughness = roughnessLerp(lerp(sampleMap(roughness, uv.maps.albedo).x, layer.roughness, blend), mat(EnvRoughnessLerp));
    s.metal = boostedMetal(lerp(sampleMap(metal, uv.maps.albedo).x, layer.metal, blend));
    s.ao = lerp(sampleMap(ao, aoUv).x, layer.ao, blend);
    s.normal = lerp(n, layer.normal, blend);
    s.emission = threshold <= 0.0 ? kGlowFloor : 0.0;
    s.coverage = ditherVisible(i, threshold);
    s.alpha = base.a;
    propHitFlashOn(s, i);
    return s;
}
} // namespace diablo4::env

/// On the banner's sets (BlendDirLayout.banner).
public struct EnvPropBlendDirBanner : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        BlendDirLayout uv = BlendDirLayout.banner(i);
        return env::blendDirPlain(i, uv, uv.maps.occlusion(uv.maps.albedo));
    }
};

/// The props' sets in EnvBlendDir's places, on @p S.
public struct EnvPropBlendDirSets<S : IPropLayout> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        BlendDirLayout uv = BlendDirLayout.props(S.uvs(i));
        return env::blendDirPlain(i, uv, uv.maps.occlusion(uv.maps.albedo));
    }
};
