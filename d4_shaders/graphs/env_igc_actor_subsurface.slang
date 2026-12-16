// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `igc_actor_gbuff_lit_pbr_2sided_Subsurface` and `_Alpha`: the IGC actor's
// maps, the albedo scaled, and a translucency colour (tex11) at a strength from
// a thickness map (tex104) where tex145 marks it.

implementing d4_shaders;
using namespace diablo4;

#define mat(name) D4_MAT_##name

/// Where the translucency's maps sit, and the alpha: the alpha map (tex87) on
/// TEXCOORD11.zw pushes them up one pair.
public interface IIgcActorSubsurfaceSets
{
    static float2 thicknessUv(Interpolants i);
    static float2 colorUv(Interpolants i);
    static float alpha(float albedoAlpha, Interpolants i);
}

public struct IgcActorSubsurfaceOpaque : IIgcActorSubsurfaceSets
{
    public static float2 thicknessUv(Interpolants i) { return i.texcoord11().zw; }
    public static float2 colorUv(Interpolants i) { return i.texcoord12().xy; }
    public static float alpha(float albedoAlpha, Interpolants i) { return albedoAlpha; }
};

public struct IgcActorSubsurfaceAlpha : IIgcActorSubsurfaceSets
{
    public static float2 thicknessUv(Interpolants i) { return i.texcoord12().xy; }
    public static float2 colorUv(Interpolants i) { return i.texcoord12().zw; }
    public static float alpha(float albedoAlpha, Interpolants i)
    {
        return albedoAlpha * sampleMap(tex87, i.texcoord11().zw).x;
    }
};

public struct EnvIgcActorSubsurface<L : IIgcActorSubsurfaceSets> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        float4 uv9 = i.texcoord9(), uv10 = i.texcoord10();
        float4 base = sampleMap(albedo, uv10.xy);
        float2 emissiveUv = mat(ZSwitchUVsetsEmissive) == UvSet.Second ? i.texcoord8().xy : i.texcoord7().xy;

        actor::Surface s;
        s.albedo = base.rgb * mat(EnvAlbedoMultiplier);
        s.roughness = env::igcRoughness(i.texcoord7().xy);
        s.metal = sampleMap(metal, uv9.xy).x;
        s.ao = sampleMap(ao, uv9.zw).x;
        s.viewNormal = tangentToView(env::igcNormal(i.texcoord11().xy), i);
        s.emission = sampleMap(tex86, emissiveUv).x;
        s.visible = true;
        s.alpha = L.alpha(base.a, i);
        return s;
    }
};

public struct IgcActorSubsurfaceTranslucency<L : IIgcActorSubsurfaceSets> : IActorTranslucency
{
    public static float3 color(Interpolants i)
    {
        float t = saturate(max(sampleMap(tex104, L.thicknessUv(i)).x * mat(TranslucencyIntensity),
                               mat(TranslucencyMinimumBrightness)));
        return sampleMap(tex11, L.colorUv(i)).rgb * t;
    }
    public override static bool on(Interpolants i) { return sampleMap(tex145, i.texcoord10().zw).x > 0.5; }
};
