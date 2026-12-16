// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The props whose vertices are animated from a sub-normalized bounding box
// (`_va_sub_normalized`): the world-dyed surface with its maps raw, no
// brightness, no glow. The anisotropic one also hands the root a flow map.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

namespace diablo4::env
{
/// The surface, each map on its own set: @p aoUv is the default AO set, @p ao1 and
/// @p ao2 the overrides'; a non-standard UV type reads the others from their sets.
Surface vaSubSurface(Interpolants i, float2 uv, float2 aoUv, float2 ao1, float2 ao2, float2 normalUv,
                         float2 roughnessUv, float2 metalUv, float2 dyeUv)
{
    float4 base = sampleMap(albedo, uv);
    float3 dyed = worldDyed(base.rgb, worldPosition(i), viewToWorld(i.viewNormal()), dyeUv);
    bool standard = mat(StandardTextureUVType) == UvSet.First;
    float threshold = ditherThreshold(i.position().xy);

    Surface s;
    s.albedo = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;
    s.ao = sampleMap(ao, occlusionUv(standard ? uv : aoUv, ao1, ao2)).x;
    s.normal = unpackNormal(sampleMap(normal, standard ? uv : normalUv).xy);
    s.roughness = sampleMap(roughness, standard ? uv : roughnessUv).x;
    s.metal = sampleMap(metal, standard ? uv : metalUv).x;
    s.emission = 0.0;
    s.coverage = ditherVisible(i, threshold);
    s.alpha = base.a;
    return s;
}
} // namespace diablo4::env

/// `prop_def_gbuff_va_sub_normalized`.
public struct EnvPropVaSub : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8(), uv45 = i.texcoord9(), uv67 = i.texcoord10();
        return env::vaSubSurface(i, uv01.zw, uv23.xy, uv45.xy, uv23.zw, uv45.zw, uv67.zw, uv01.xy, uv67.xy);
    }
};

/// `prop_def_gbuff_aniso_va_sub_normalized`: the flow map (tex88) and the
/// anisotropy's strength (tex108) on the fourth set.
public struct EnvPropAnisoVaSub : IAnisoGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float4 uv01 = i.texcoord8(), uv23 = i.texcoord9(), uv45 = i.texcoord10(), uv89 = i.texcoord12();
        return env::vaSubSurface(i, uv23.xy, uv01.zw, uv23.zw, uv45.xy, uv45.zw, uv89.zw, uv01.xy, uv89.xy);
    }
    public static float3 flow(Interpolants i)
    {
        float4 uv67 = i.texcoord11();
        float2 flowDir = sampleMap(tex88, uv67.xy).xy * 2.0 - 1.0;
        return float3(flowDir, sampleMap(tex108, uv67.zw).x);
    }
};
