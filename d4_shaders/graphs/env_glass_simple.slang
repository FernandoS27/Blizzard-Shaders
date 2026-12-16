// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gbuff_glass_simple`: the world-dyed albedo turning to the
// emissive colour where the glass map is clear of metal, glowing there and in
// the flicker, and passing light through.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

namespace diablo4::env
{
/// How much of a texel is glass: the glass map squared, where it isn't metal.
float glassSimple(Interpolants i)
{
    bool standard = mat(StandardTextureUVType) == UvSet.First;
    float g = sampleMap(tex108, i.texcoord8().xy).x;
    return g * g * (1.0 - sampleMap(metal, standard ? i.texcoord8().xy : i.texcoord7().xy).x);
}
} // namespace diablo4::env

/// RT2.y packs the specular reflectance (the glass's share of it) under the
/// metal; the normal is scaled by EnvNormalIntensity.
public struct EnvGlassSimple : IViewTranslucentGraph
{
    public static Surface evaluate(Interpolants i)
    {
        bool standard = mat(StandardTextureUVType) == UvSet.First;
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8();
        float4 base = sampleMap(albedo, uv23.xy);
        float m = sampleMap(metal, standard ? uv23.xy : uv01.xy).x;
        float glass = env::glassSimple(i);
        float3 dyed = env::worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), i.texcoord10().zw);
        float3 color = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;
        float flicker = mat(EnvStaticUseFlicker) > 0.5 ? env::flicker(i.texcoord12().x) : 0.0;

        float k = mat(EnvNormalIntensity);
        float3 n = unpackNormal(sampleMap(normal, standard ? uv23.xy : i.texcoord9().zw).xy);
        n = float3(n.x * k, n.y * k, (n.z - 1.0) * k + 1.0);
        float4 tangent = i.viewTangent();
        float3 bitangent = cross(i.viewNormal(), tangent.xyz) * tangent.w;
        float spec = (mat(SpecularReflectance) - 0.5) * glass + 0.5;
        float glow = flicker * (1.0 - m) + (mat(EmissiveMultiplier) * glass) * sampleMap(tex86, i.texcoord10().xy).x;

        Surface s;
        s.albedo = lerp(color, mat(EmissiveColor).xyz, glass);
        s.roughness = sampleMap(roughness, standard ? uv23.xy : i.texcoord11().xy).x;
        s.metal = gbuffer::encodeMetalOver(m, spec);
        s.ao = sampleMap(ao, env::occlusionUv(standard ? uv23.xy : uv01.zw, uv23.zw, i.texcoord9().xy)).x;
        s.normal = mul(n, float3x3(tangent.xyz, bitangent, i.viewNormal()));
        s.emission = (1.0 / tex151.Sample(exposureSampler, float2(0.0, 0.0)).x) * glow;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = saturate(mat(EnvAlphaBias) + base.a);
        return s;
    }

    /// Mostly glass passes the translucency colour; RT1.w stays 0.
    public static float4 translucency(Surface s, Interpolants i)
    {
        float4 w = float4(0.0, 0.0, 0.0, 0.0);
        if (env::glassSimple(i) > 0.5)
            w = env::clearLight(mat(TranslucencyIntensity) * mat(TranslucencyColor).xyz);
        return w;
    }
};
