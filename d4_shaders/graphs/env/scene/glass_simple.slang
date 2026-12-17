// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_glass_simple`: the world-dyed albedo turning to the
// emissive colour where the glass map is clear of metal, glowing there and in
// the flicker, and passing light through.

#include "prelude.slangh"
__include "graphs/env/scene/variants";

namespace diablo4::env
{
/// How much of a texel is glass: the glass map squared, where it isn't metal.
float glassSimple(OwnUvs uv)
{
    float g = sampleMap(glassMap, uv.maps.albedo).x;
    return g * g * (1.0 - sampleMap(metal, uv.pick(uv.metal)).x);
}
} // namespace diablo4::env

/// The flicker's phase, after GlassLayout's sets.
struct GlassSimpleLayout
{
    [ForceInline] static float flickerPhase(Interpolants i) { return i.texcoord12().x; }
};

/// RT2.y packs the specular reflectance (the glass's share of it) under the
/// metal; the normal is scaled by EnvNormalIntensity.
public struct EnvGlassSimple : IViewTranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        env::OwnUvs uv = GlassLayout.uvs(i);
        float4 base = sampleMap(albedo, uv.maps.albedo);
        float m = sampleMap(metal, uv.pick(uv.metal)).x;
        float glass = env::glassSimple(uv);
        float3 color = env::dyedAlbedo(base.rgb, uv.maps.dyeMask, i);
        float flicker = matOn(EnvStaticUseFlicker) ? env::flicker(GlassSimpleLayout.flickerPhase(i)) : 0.0;

        float k = mat(EnvNormalIntensity);
        float3 n = unpackNormal(sampleMap(normal, uv.pick(uv.normal)).xy);
        n = float3(n.x * k, n.y * k, (n.z - 1.0) * k + 1.0);
        float4 tangent = i.viewTangent();
        float3 bitangent = cross(i.viewNormal(), tangent.xyz) * tangent.w;
        float spec = (mat(SpecularReflectance) - 0.5) * glass + 0.5;
        float glow = flicker * (1.0 - m) + (mat(EmissiveMultiplier) * glass) * sampleMap(emissiveMaskMap, uv.maps.emissive).x;

        Surface s;
        s.albedo = lerp(color, mat(EmissiveColor).xyz, glass);
        s.roughness = sampleMap(roughness, uv.pick(uv.roughness)).x;
        s.metal = gbuffer::encodeMetalOver(m, spec);
        s.ao = sampleMap(ao, uv.maps.occlusion(uv.pick(uv.ao))).x;
        s.normal = mul(n, float3x3(tangent.xyz, bitangent, i.viewNormal()));
        s.emission = inverseExposure() * glow;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = saturate(mat(EnvAlphaBias) + base.a);
        return s;
    }

    /// Mostly glass passes the translucency colour; RT1.w stays 0.
    public static float4 translucency(Surface s, Interpolants i)
    {
        float4 w = float4(0.0, 0.0, 0.0, 0.0);
        if (env::glassSimple(GlassLayout.uvs(i)) > 0.5)
            w = env::clearLight(mat(TranslucencyIntensity) * mat(TranslucencyColor).xyz);
        return w;
    }
};
