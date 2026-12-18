// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The volumetric gradient (V5 round 3, fork U): `vfx_actor_unique_volumetric_gradient_mesh`, a
// flat colour over a mesh whose alpha fades across the appearance's bounds, by the fresnel and
// against the scene, and which glows by that alpha. The object position rides TEXCOORD7
// (VfxVolumeLayout). Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"

/// The volume's own interpolant: the object position, in the bounds' space.
struct VfxVolumeLayout
{
    [ForceInline] static float3 position(Interpolants i) { return i.texcoord7().xyz; }
};

namespace diablo4::volume
{
/// @p value raised to @p power, taken by @p contribution (1 where none).
float eased(float value, float power, float contribution)
{
    return (powExp2(value, power) - 1.0) * contribution + 1.0;
}
} // namespace diablo4::volume

/// The alpha whole at the bounds' centre along x and y and at their bottom along z, gone at
/// their sides and top; by the fresnel's facing and the soft fade against the scene; the colour
/// Color, glowing by the alpha.
public struct VfxActorVolumeGradient : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 low = actor::boundsMin().xyz;
        float3 t = (VfxVolumeLayout.position(i) - low) / (actor::boundsMax().xyz - low);
        float2 across = clamp(1.0 - abs(t.xy * 2.0 - 1.0), 0.0, 1.0);
        float up = clamp(1.0 - t.z, 0.0, 1.0);
        float3 v = -i.viewPosition();
        float facing = clamp(abs(dot(i.viewNormal(), rsqrt(dot(v, v)) * v)), 0.0, 1.0);
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);

        float alpha = volume::eased(across.x, mat(XAlphaPower), mat(XAlphaContribution)) *
                      volume::eased(across.y, mat(YAlphaPower), mat(YAlphaContribution));
        alpha = alpha * volume::eased(up, mat(ZAlphaPower), mat(ZAlphaContribution));
        alpha = alpha * volume::eased(facing, mat(FresnelPower), mat(FresnelContribution));
        alpha = (alpha * mat(AlphaBrightnessGlobal)) *
                volume::eased(forward::softFade(gap, mat(AlphaSoftDistance)), mat(DepthFadePower), mat(DepthFadeContribution));

        float exposure = viewExposure();
        float3 color = matOn(ExposureCompensationEnabled) ? mat(Color).xyz / exposure : mat(Color).xyz;
        float emission = (alpha * mat(EmissiveMultiplier)) * mat(RemotePlayerAlphaFadeValue);
        float3 lit = (scene::emissionScale() * emission) * color + color;
        return float4(VfxBlendFogPlain.apply(i, lit), clamp(alpha, 0.0, 1.0));
    }
};
