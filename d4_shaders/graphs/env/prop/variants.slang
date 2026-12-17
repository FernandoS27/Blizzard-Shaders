// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The props' surfaces beyond the standard one: the blue-noise alpha test and
// the variants that differ from `prop_def_gbuff_basic` in a node or two.

#include "prelude.slangh"
__include "graphs/env/prop/basic";
__include "graphs/env/prop/dissolve";
__include "graphs/env/scene/world_dye";

/// `prop_def_gbuff_basic_bluenoise_alphatest`: the props' colour and hit flash
/// (its rim from the normal taken through the tangent frame twice), the
/// emissive map, and an alpha the blue noise eats into.
public struct EnvPropBlueNoise : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        env::Uvs uv = PropLayoutAt7.uvs(i);
        float4 base = sampleMap(albedo, uv.albedo);
        Surface s = env::standardMaps(uv, uv.standard());
        s.albedo = env::propAlbedo(base, uv.dyeMask, i);

        float threshold = ditherThreshold(i.position().xy);
        s.emission = env::propGlow(uv.emissive, threshold);
        s.coverage = ditherVisible(i, threshold);
        s.alpha = saturate(blueNoiseAlphaCut(ditherNoise(i.position().xy)) + base.a);
        env::propHitFlashWith(s, tangentToView(tangentToView(s.normal, i), i), i);
        return s;
    }
};

namespace diablo4::env
{
/// `actor_opaque_pbr` and its blockout: a plain PBR surface whose colour is
/// scaled by ColorIntensity, clamped to @p lowest..100, after the hit flash
/// (always on; its rim the vertex normal, shrunk by HitFlashNormalMapInfluence).
Surface actorPbr(Interpolants i, float lowest)
{
    ActorPbrUvs uv = ActorPbrUvs.standard(i);
    float3 viewNormal = i.viewNormal();
    float3 rim = viewNormal - mat(HitFlashNormalMapInfluence) * viewNormal;
    float fresnel = saturate(pow(abs(dot(normalize(-i.viewPosition()), rim)), mat(HitFlashFresnelPower)) *
                             mat(HitFlashFresnelSlope));
    PropHitFlash hit = propHitFlashAt(fresnel);
    float4 base = sampleMap(albedo, uv.albedo);
    float3 flashColor = matOn(ColorHitflashEnabled) ? actor::hitFlashColor() : float3(0.0, 0.0, 0.0);

    Surface s;
    s.albedo = clamp(mat(ColorIntensity), lowest, kActorPbrMaxIntensity) * lerp(hit.tint * base.rgb, flashColor, saturate(hit.strength));
    s.roughness = sampleMap(roughness, uv.roughness).x;
    s.metal = sampleMap(metal, uv.metal).x;
    s.ao = sampleMap(ao, uv.ao).x;
    s.normal = unpackNormal(sampleMap(normal, uv.normal).xy);
    s.emission = (sampleMap(emissiveMaskMap, uv.emissive).x * mat(EmissiveMultiplier) + hit.strength) / viewExposure();
    s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
    s.alpha = base.a;
    return s;
}
} // namespace diablo4::env

/// The vertex-animated props (`*_vat_rigid_body_dynamic*`, `*_vrig_flutter`):
/// the world-dyed surface and the emissive map.
public struct EnvPropDyed<S : IPropLayout> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        env::Uvs uv = S.uvs(i);
        float threshold = ditherThreshold(i.position().xy);
        Surface s = env::standardSurface(uv, i, threshold);
        s.emission = env::propGlow(uv.emissive, threshold);
        return s;
    }
};

/// `*_vat_soft_body_deformation`: EnvPropDyed's surface with the hit flash.
public struct EnvPropDyedFlash<S : IPropLayout> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = EnvPropDyed<S>.evaluate(i);
        env::propHitFlashOn(s, i);
        return s;
    }
};

/// `scene_def_gbuff_basic_vertexAnim_buoyancy`: the world-dyed surface without a glow.
public struct EnvSceneDyed<S : IPropLayout> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        return env::standardSurface(S.uvs(i), i, ditherThreshold(i.position().xy));
    }
};

public struct EnvActorPbr : IGraph
{
    public static Surface evaluate(Interpolants i) { return env::actorPbr(i, 1.0); }
};

public struct EnvActorBlockout : IGraph
{
    public static Surface evaluate(Interpolants i) { return env::actorPbr(i, 0.0); }
};

/// `prop_def_gbuff_basic_bluenoise_alphatest_dissolve`: the props' world-dyed
/// colour (no HSV shift) and hit flash, cut by the dissolve (EnvPropDissolve's,
/// without its edge) and eaten into by the blue noise.
public struct EnvPropBlueNoiseDissolve : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        DissolvePropUvs uv = PropDissolveBasic.uvs(i);
        env::Dissolve dissolve = env::dissolve(i, uv.dissolve);
        float keep = dissolve.value < dissolve.progress ? 1.0 : 0.0;
        float threshold = ditherThreshold(i.position().xy);

        Surface s = env::standardSurface(uv.maps, i, threshold);
        s.emission = env::propGlow(uv.maps.emissive, threshold);
        s.coverage = s.coverage * keep;
        s.alpha = saturate(blueNoiseAlphaCut(ditherNoise(i.position().xy)) +
                           lerp(1.0, s.alpha, mat(EnvColorTextureAlphaInfluence)) * keep);
        env::propHitFlashOn(s, i);
        return s;
    }
};

/// `prop_def_gbuff_basic_alphatest_doublesided`: the scenes' world-dyed, HSV
/// shifted surface (EnvWorldDyeHsv) with the props' hit flash.
public struct EnvPropWorldDyeHsv : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        Surface s = EnvWorldDyeHsv.evaluate(i);
        env::propHitFlashOn(s, i);
        return s;
    }
};
