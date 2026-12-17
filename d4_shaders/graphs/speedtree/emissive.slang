// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// SpeedTree's emissive foliage (`speed_tree_8_alpha_emissive_pbr`, one program
// with 9's): the alpha foliage glowing by a mask, brighter or dimmer near the
// player, the glow and its colour pushed by a force-sim map projected over the world.

#include "prelude.slangh"

namespace diablo4::speedtree
{
/// The force sim's push at @p world: its length, faded out over the map's
/// outer tenth, by EnvForceSimMultiplier; negative where EnvForceSimMaskInvert says.
float forceSim(float3 world)
{
    float4 q = mul(appearance::forceSimProjection(), float4(world, 1.0));
    float2 uv = q.xy / q.w;
    // Read with the pigment's sampler: the programs bind one sampler there.
    float2 push = forceSimMap.SampleLevel(pigmentSampler, uv, 1.0).xy * forceSimFade(uv);
    return (matOn(EnvForceSimMaskInvert) ? -1.0 : 1.0) *
           saturate(sqrt(push.x * push.x + push.y * push.y) * mat(EnvForceSimMultiplier));
}

/// The glow's scale by the distance to the player: far to close intensity over
/// EmissiveToPlayerDistance (reversed where EnvPlayerProximityMaskInvert says),
/// by EmissiveDistanceToPlayer.
float playerProximity(Interpolants i)
{
    float4x4 v = scene::inverseView();
    float3 d = (float3(v[0].w, v[1].w, v[2].w) - scene::playerPosition()) + viewToWorld(i.viewPosition());
    float near = min(sqrt(d.x * d.x + d.y * d.y + d.z * d.z) / mat(EmissiveToPlayerDistance), 1.0);
    float t = matOn(EnvPlayerProximityMaskInvert) ? near : 1.0 - near;
    return mat(EmissiveDistanceToPlayer) *
               ((mat(EmissiveDistanceToPlayerFarIntensity) - 1.0) +
                (mat(EmissiveDistanceToPlayerCloseIntensity) - mat(EmissiveDistanceToPlayerFarIntensity)) * t) +
           1.0;
}

/// The alpha foliage glowing by a mask; the alpha as `speed_tree_9_alpha_pbr`'s.
Surface emissive(Interpolants i, bool blended)
{
    EmissiveUvs uv = EmissiveUvs(i);
    float4 pigment = pigmentAt(uv.pigment);
    float3 mapped = tangentToView(unpackNormal(sampleMap(normal, uv.maps).xy), i);
    float2 rough = sampleMap(roughness, uv.maps).xy;

    float4 base = sampleMap(albedo, uv.maps);
    float3 color = foliageDye(base.rgb, i, uv.dyeMask);
    float roughnessValue = rough.x;
    if (blended)
    {
        float blend = mat(EnvBlendOpacity) * sampleMap(worldDyeMask, uv.dyeMask).x * envDirBlend(viewToWorld(mapped));
        color = lerp(color, mat(EnvBlendColor).xyz, blend);
        roughnessValue = envDirRoughness(rough.x, blend);
    }
    float weight = pigmentWeight(uv.height);
    color = lerp(color, pigment.rgb, weight);
    color = foliageHelltide(foliageGradient(uv.height) * lerp(color, float3(weight, weight, weight), mat(DebugPigment)));

    float proximity = playerProximity(i);
    float mask = sampleMap(emissiveMaskMap, uv.glowMask).x;
    float glow = mask * mat(EmissiveTextureMultiplier) * mat(EmissiveMultiplier) * proximity;
    float colorShare = mat(EmissiveColorLerp) * mask * proximity;
    if (matOn(EnvUseSpeedTreeEmissiveForceSim))
    {
        float force = forceSim(worldPosition(i));
        glow = max(force + glow, 0.0);
        colorShare = max(force + colorShare, 0.0);
    }
    float3 sourced = sampleMap(glowColorMap, uv.glowColor).rgb;
    float3 glowColor = mat(EmissiveColorSource) == ColorSource.Texture ? sourced : mat(EmissiveColor).xyz;

    float farAlpha = foliageFarAlpha(i, base.a);

    return foliage(lerp(color, glowColor, colorShare), roughnessValue, foliageAo(rough), foliageNormal(mapped), glow,
                   clutterCoverageAt(i, pigment, uv.clutter), thinnedFoliage(farAlpha),
                   sampleMap(translucencyMap, uv.maps).rgb * mat(TranslucencyScale), true);
}
} // namespace diablo4::speedtree

public struct SpeedTreeEmissive<let kBlended : bool> : speedtree::IGraph
{
    public static speedtree::Surface evaluate(Interpolants i) { return speedtree::emissive(i, kBlended); }
};
