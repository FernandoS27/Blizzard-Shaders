// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `igc_actor_gbuff_lit_pbr_2sided_Subsurface` and `_Alpha`: the IGC actor's
// maps, the albedo scaled, and a translucency colour (tex11) at a strength from
// a thickness map (tex104) where tex145 marks it.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// Where the translucency's maps sit, and the alpha: the alpha map (tex87) on
/// TEXCOORD11.zw pushes them up one pair.
public interface IIgcActorSubsurfaceSets
{
    static float2 thicknessUv(D4Interpolants i);
    static float2 colorUv(D4Interpolants i);
    static float alpha(float albedoAlpha, D4Interpolants i);
}

public struct IgcActorSubsurfaceOpaque : IIgcActorSubsurfaceSets
{
    public static float2 thicknessUv(D4Interpolants i) { return i.texcoord11().zw; }
    public static float2 colorUv(D4Interpolants i) { return i.texcoord12().xy; }
    public static float alpha(float albedoAlpha, D4Interpolants i) { return albedoAlpha; }
};

public struct IgcActorSubsurfaceAlpha : IIgcActorSubsurfaceSets
{
    public static float2 thicknessUv(D4Interpolants i) { return i.texcoord12().xy; }
    public static float2 colorUv(D4Interpolants i) { return i.texcoord12().zw; }
    public static float alpha(float albedoAlpha, D4Interpolants i)
    {
        return albedoAlpha * d4Sample(tex87, i.texcoord11().zw).x;
    }
};

public struct EnvIgcActorSubsurface<L : IIgcActorSubsurfaceSets> : ID4ActorGraph
{
    public static D4ActorSurface evaluate(D4Interpolants i)
    {
        float4 uv9 = i.texcoord9(), uv10 = i.texcoord10();
        float4 base = d4Sample(albedo, uv10.xy);
        float2 emissiveUv = mat(ZSwitchUVsetsEmissive) == 1.0 ? i.texcoord8().xy : i.texcoord7().xy;

        D4ActorSurface s;
        s.albedo = base.rgb * mat(EnvAlbedoMultiplier);
        s.roughness = d4IgcRoughness(i.texcoord7().xy);
        s.metal = d4Sample(metal, uv9.xy).x;
        s.ao = d4Sample(ao, uv9.zw).x;
        s.viewNormal = d4TangentToView(d4IgcNormal(i.texcoord11().xy), i);
        s.emission = d4Sample(tex86, emissiveUv).x;
        s.visible = true;
        s.alpha = L.alpha(base.a, i);
        return s;
    }
};

public struct IgcActorSubsurfaceTranslucency<L : IIgcActorSubsurfaceSets> : IActorTranslucency
{
    public static float3 color(D4Interpolants i)
    {
        float t = saturate(max(d4Sample(tex104, L.thicknessUv(i)).x * mat(TranslucencyIntensity),
                               mat(TranslucencyMinimumBrightness)));
        return d4Sample(tex11, L.colorUv(i)).rgb * t;
    }
    public override static bool on(D4Interpolants i) { return d4Sample(tex145, i.texcoord10().zw).x > 0.5; }
};
