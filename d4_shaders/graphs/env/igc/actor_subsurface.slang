// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `igc_actor_gbuff_lit_pbr_2sided_Subsurface` and `_Alpha`: the IGC actor's
// maps, the albedo scaled, and a translucency colour (tex11) at a strength from
// a thickness map (tex104) where subsurfaceMaskMap marks it.

#include "prelude.slangh"
__include "graphs/env/igc/igc";

/// Where the translucency's maps sit, and the alpha: the alpha map on
/// TEXCOORD11.zw pushes them up one pair.
public interface IIgcActorSubsurfaceSets
{
    static IgcUvs uvs(Interpolants i);
    static float alpha(float albedoAlpha, IgcUvs uv);
}

public struct IgcActorSubsurfaceOpaque : IIgcActorSubsurfaceSets
{
    public static IgcUvs uvs(Interpolants i) { return IgcUvs.actorSubsurface(i, false); }
    public static float alpha(float albedoAlpha, IgcUvs uv) { return albedoAlpha; }
};

public struct IgcActorSubsurfaceAlpha : IIgcActorSubsurfaceSets
{
    public static IgcUvs uvs(Interpolants i) { return IgcUvs.actorSubsurface(i, true); }
    public static float alpha(float albedoAlpha, IgcUvs uv) { return albedoAlpha * sampleMap(env::igcAlphaMap, uv.frame).x; }
};

public struct EnvIgcActorSubsurface<L : IIgcActorSubsurfaceSets> : actor::IGraph
{
    public static actor::Surface evaluate(Interpolants i)
    {
        IgcUvs uv = L.uvs(i);
        float4 base = sampleMap(albedo, uv.albedo);
        float2 emissiveUv = uv.switchedEmissive();

        actor::Surface s;
        s.albedo = base.rgb * mat(EnvAlbedoMultiplier);
        s.roughness = env::igcRoughness(uv.roughness);
        s.metal = sampleMap(metal, uv.metal).x;
        s.ao = sampleMap(ao, uv.ao).x;
        s.viewNormal = tangentToView(env::igcNormal(uv.normal), i);
        s.emission = sampleMap(emissiveMaskMap, emissiveUv).x;
        s.visible = true;
        s.alpha = L.alpha(base.a, uv);
        return s;
    }
};

public struct IgcActorSubsurfaceTranslucency<L : IIgcActorSubsurfaceSets> : IActorTranslucency
{
    public static float3 color(Interpolants i)
    {
        IgcUvs uv = L.uvs(i);
        float t = saturate(max(sampleMap(env::thicknessMap, uv.thickness).x * mat(TranslucencyIntensity),
                               mat(TranslucencyMinimumBrightness)));
        return sampleMap(env::translucencyColorMap, uv.translucency).rgb * t;
    }
    public override static bool on(Interpolants i) { return sampleMap(subsurfaceMaskMap, L.uvs(i).translucencyMask).x > 0.5; }
};
