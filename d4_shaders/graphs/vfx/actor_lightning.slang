// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The lightning on an actor (V5 round 3, fork C), `vfx_actor_unique_lightning_twoSided_noAA`:
// the unique particle's bolt (graphs/vfx/particle_unique_unlit.slang) on a rigid actor's values,
// mirrored at random per bolt, laid as the unlit uber's forward colour and alpha
// (nodes/vfx/actor_blend.slang). The UV pairs are packed from TEXCOORD8 (D4_VFX_PAIR_<role>).
// Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"
__include "graphs/vfx/particle_unique_unlit";

/// Where the actor's lightning finds what the rigid actor's values do not hold.
public struct VfxActorLightningLayout
{
    /// The bolt's seed, hashed twice to mirror it [inferred].
    [ForceInline] public static float seed(Interpolants i) { return i.texcoord7().w; }
    /// The bolt's alpha scale [inferred].
    [ForceInline] public static float alpha(Interpolants i) { return i.texcoord10().x; }
};

namespace diablo4::vfx
{
/// The bolt's UV: the distortion's throw @p thrown spread, less its pair @p pair, and mirrored
/// (1 - pair) on each axis whose @p keep is 0.
float2 boltUv(float2 thrown, float2 pair, float2 keep)
{
    return (thrown * vfx::kBoltSpan - pair) + keep * (pair - (1.0 - pair));
}
} // namespace diablo4::vfx

/// The lightning on an actor: the bolt (`108`) thrown about by the distortion map (`105`, by
/// the vertex's strength), mirrored along U and V by its seed's hashes where Bolt Random
/// Mirror (the shader's unnamed scalar) is on; dissolved, its colour from its gradient (`89`)
/// along it by Alpha Scalar, recoloured, then the unlit uber's tail with the fog, glowing by
/// the vertex's emissive value.
public struct VfxActorLightningForward : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float3 values = VfxActorVertex.values(i);
        float dissolveMap = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, vfxPair(i, D4_VFX_PAIR_dissolve)).x;
        float dissolve = vfx::uberDissolve((mat(AlphaDissolve) * VfxLayout.dissolveAmount(i)) * vfxBlendSoftness(gap), dissolveMap);
        float hashU = hash(VfxActorLightningLayout.seed(i));
        float hashV = hash(hashU);
        bool mirrors = matOn(BoltRandomMirror);
        float2 keep = float2(hashU > 0.5 && mirrors ? 0.0 : 1.0, hashV > 0.5 && mirrors ? 0.0 : 1.0);
        float2 thrown = (sampleMapWith(vfx::distortionMap1, vfxNoiseSampler, vfxPair(i, D4_VFX_PAIR_distortion)).xy - 0.5) *
                        values.y + 0.5;
        float bolt = sampleMap(vfx::boltMap, vfx::boltUv(thrown, vfxPair(i, D4_VFX_PAIR_bolt), keep)).x * dissolve;
        float along = saturate(bolt * mat(AlphaScalar));
        float3 color = sampleMapWith(vfx::gradientMap, gradientSampler, float2(along, 1.0 - values.z)).xyz;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorVertex>(color * mat(ColorGlobalTint).xyz);

        float shaped = saturate(bolt) * VfxActorLightningLayout.alpha(i);
        float exposure = viewExposure();
        float alpha = vfxBlendAlpha(i, shaped, gap, exposure);
        return float4(VfxBlendFogPlain.apply(i, vfxBlendColor(recolored, shaped, values.x, exposure)), alpha);
    }
};
