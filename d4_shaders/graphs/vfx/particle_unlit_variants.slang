// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The unlit uber particle's variants (V5 round 2, fork E): `_emissive`, `_nearMask_noAA`,
// `IGC_..._alphaPower`, `_flow` and `DEPRECATED_..._dissolve_dist1` run the lit variants' graph
// and alphas (graphs/vfx/particle_variants.slang) unlit, with `_emissive`'s light and
// `_alphaPower`'s finish here.
// Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/particle_variants";

// The UV pairs are packed as the forward particle's, `_emissive`'s glow mask after noise 1
// (D4_VFX_PAIR_emissive); the values follow them (D4_VFX_FRESNEL - 1).

/// `_emissive`'s light: the unlit particle's, its emission by the glow mask (`201`, on its own
/// pair moved by UV Distortion Emissive Map Strength), under the fog and the vertex's fog volume.
public struct VfxUnlitShadeEmissive<D : IVfxParticleDistortion> : IVfxParticleShade
{
    public static float3 shade(Interpolants i, float3 color, float alpha, float exposure)
    {
        float3 rgb = matOn(ExposureCompensationEnabled) ? color / exposure : color;
        rgb = vfxParticleWater(rgb, alpha);
        float2 maskUv = D.move(vfxParticlePair(i, D4_VFX_PAIR_emissive), D.offset(i), mat(UVDistortionEmissiveMapStrength));
        float mask = sampleMap(vfx::emissiveGlowMask, maskUv).x;
        float emission = ((mask * VfxParticleLayout.values(i).x) * mat(EmissiveMultiplier)) * mat(RemotePlayerAlphaFadeValue);
        float3 lit = (scene::emissionScale() * emission + VfxParticleLayout.vertexLight(i)) * rgb;
        return forward::foggedVolume(lit, i.fog().x, VfxParticleLayout.fogDensity(i), i.viewPosition(),
                                     VfxParticleLayout.fogVolume(i));
    }
};

/// `IGC_..._alphaPower`: graph G's colour, its alpha raised to Alpha Power Tightness last.
public struct VfxUnlitAlphaPowered<G : IVfxForwardGraph> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float4 c = G.evaluate(i);
        return float4(c.xyz, powExp2(c.w, mat(AlphaPowerTightness)));
    }
};
