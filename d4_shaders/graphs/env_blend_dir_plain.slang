// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The vertex-animated props' directional blend (`prop_def_gbuff_blenddir_vertanim_banner_*`,
// `prop_def_gbuff_blenddir_vertAnim_vat_rigid_body_dynamic`): EnvPropBlendDir
// without the HSV shift, its maps on the animation's own UV sets.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

namespace diablo4::env
{
/// The world-dyed base under the layer, the brightness and Helltide after the
/// blend, and the props' hit flash.
Surface blendDirPlain(Interpolants i, float2 uv, float2 layerUv, float2 maskUv, float2 aoUv)
{
    float4 base = sampleMap(albedo, uv);
    float3 n = unpackNormal(sampleMap(normal, uv).xy);
    BlendLayer layer = blendLayer(layerUv);
    float blend = blendDirWeight(n, layer.albedo.w, i);

    float3 dyed = worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), maskUv);
    float3 color = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;
    color = saturate(lerp(color, layer.albedo.rgb, blend) * mat(EnvAlbedoBrightness));

    float threshold = ditherThreshold(i.position().xy);
    Surface s;
    s.albedo = helltideDesaturate(color);
    s.roughness = roughnessLerp(lerp(sampleMap(roughness, uv).x, layer.roughness, blend), mat(EnvRoughnessLerp));
    s.metal = boostedMetal(lerp(sampleMap(metal, uv).x, layer.metal, blend));
    s.ao = lerp(sampleMap(ao, aoUv).x, layer.ao, blend);
    s.normal = lerp(n, layer.normal, blend);
    s.emission = threshold <= 0.0 ? kGlowFloor : 0.0;
    s.coverage = ditherVisible(i, threshold);
    s.alpha = base.a;
    propHitFlashOn(s, i);
    return s;
}
} // namespace diablo4::env

/// The banner's sets: the base on TEXCOORD8.xy, the occlusion's two others on
/// TEXCOORD9, the layer and the dye's mask on TEXCOORD10.
public struct EnvPropBlendDirBanner : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv8 = i.texcoord8(), uv9 = i.texcoord9(), uv10 = i.texcoord10();
        return env::blendDirPlain(i, uv8.xy, uv10.xy, uv10.zw, env::occlusionUv(uv8.xy, uv9.zw, uv9.xy));
    }
};

/// The props' sets in EnvBlendDir's places, on @p S.
public struct EnvPropBlendDirSets<S : IPropSets> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 set0 = S.set0(i), set1 = S.set1(i);
        return env::blendDirPlain(i, set0.xy, set1.zw, S.set2(i).xy, env::occlusionUv(set0.xy, set1.xy, set0.zw));
    }
};
