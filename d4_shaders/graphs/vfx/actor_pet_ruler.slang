// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The spiritborn ruler pet's ethereal pass (pass 1 of `pet_spiritborn_ruler_dissolve`), over the
// physical body its G-buffer pass lays (graphs/actor/companion/pet_ruler.slang). The two share the
// transition: where that pass dithers the body away along the axis, this one fades the spirit in.
// Its colour runs along a gradient by two noises, under the hit flash and the uber's recolour; its
// alpha is the noises' and the albedo's, by the vertex's fresnel and its height cut.

#include "prelude.slangh"

__include "graphs/actor/companion/pet_ruler";

namespace diablo4::petruler
{
/// The CBMatTex rows of noise 1's and noise 2's transforms.
static const uint kNoise1Row = 0;
static const uint kNoise2Row = 8;
} // namespace diablo4::petruler

/// The ruler pet's interpolants: uv0 and uv1 (TEXCOORD8 and 9), the transforms' pairs from
/// TEXCOORD kFirst, and the vertex's alpha fresnel (x), height cut (y) and emissive fresnel (z).
struct VfxPetRulerLayout<let kFirst : int>
{
    [ForceInline] static float2 pair(Interpolants i, int j) { return vfxPackedPair(i, kFirst, j); }
    [ForceInline] static float2 albedo(Interpolants i) { return pair(i, 1); }
    [ForceInline] static float2 normal(Interpolants i) { return pair(i, 6); }
    [ForceInline] static float2 uv0(Interpolants i) { return i.texcoord8().xy; }
    [ForceInline] static float2 uv1(Interpolants i) { return i.texcoord9().xy; }
    [ForceInline] static float3 fresnel(Interpolants i) { return i.texcoord(D4_VFX_FRESNEL).xyz; }
    /// A noise's set: its uv0 pair, its uv1 pair, or the cylinder @p around the bounds through its
    /// transform (CBMatTex row @p row).
    static float2 noise(Interpolants i, float select, int first, int second, uint row, float2 around)
    {
        float2 wrapped = matTexTransform(row, around);
        return select == VeilUv.Second ? pair(i, second) : select == VeilUv.BoundsCylinder ? wrapped : pair(i, first);
    }
};

/// The ethereal pass, its noises and dissolve moved by the distortion D; its pairs start at
/// TEXCOORD kFirst.
public struct VfxPetRuler<D : IVfxDistortion, let kFirst : int> : IVfxForwardGraph
{
    /// How far this pixel is from the physical body, 0..1: along the transition's axis, pushed by
    /// the noise around the bounds and softened (the body's pass keeps the rest of it).
    static float ethereal(float3 position, float2 around)
    {
        float axis = mat(RulerTransitionDissolveAxis);
        float low = rulerBoundsAxis(actor::boundsMin(), axis);
        float along = (rulerBoundsAxis(float4(position, 1.0), axis) - low) / (rulerBoundsAxis(actor::boundsMax(), axis) - low);
        along = matOn(InvertRulerTransition) ? 1.0 - along : along;
        float noise = sampleMap(actor::rulerNoiseMap, matTexTransform(D4_MATTEX_RULER_NOISE, around)).x;
        float pushed = saturate(along + mat(RulerTransitionNoiseContribution) * toSigned(noise));
        float shown = saturate((1.0 - mat(RulerEtherealToPhysical) * 2.0) + pushed);
        return saturate((shown - (1.0 - mat(RulerTransitionMaskSoftness)) * 0.5) / mat(RulerTransitionMaskSoftness));
    }

    public static float4 evaluate(Interpolants i)
    {
        float3 position = ObjectLayout.objectPos(i).xyz;
        float3 extent;
        float3 at = rulerCylinderFrame(position, extent);
        float2 around = float2(angleTurns(toSigned(at.y), toSigned(at.x)), 1.0 - at.z);
        float2 offset = D.offset<VfxActorSkinned>(i, actor::vfxValues());
        float2 noise2Uv = VfxPetRulerLayout<kFirst>.noise(i, mat(Noise2UVSelect), 3, 5, petruler::kNoise2Row, around);
        float noise2 = sampleMapWith(vfx::noiseMap2, vfxNoiseSampler, D.move(noise2Uv, offset, mat(UVDistortionNoise2Strength))).x;
        float2 noise1Uv = VfxPetRulerLayout<kFirst>.noise(i, mat(Noise1UVSelect), 0, 2, petruler::kNoise1Row, around);
        float noise1 = sampleMapWith(vfx::noiseMap1, vfxNoiseSampler, D.move(noise1Uv, offset, mat(UVDistortionNoise1Strength))).x;

        // The colour: the gradient by the noises, flashed as an opaque pet is, then recoloured.
        float3 viewNormal = tangentToView(unpackNormal(sampleMap(normal, VfxPetRulerLayout<kFirst>.normal(i)).xy), i);
        float3 v = normalize(-i.viewPosition());
        actor::HitFlash hit = actor::HitFlash(actor::hitFlashFresnel(viewNormal, i.viewNormal(), v), i.viewPosition());
        float tone = saturate((noise2 * mat(AlphaNoiseMultiplier)) * noise1);
        float3 color = hit.over(sampleMapWith(vfx::gradientMap, gradientSampler, float2(tone, mat(ColorGradientV))).xyz);
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);

        // The alpha: the albedo's by the noises, the vertex's cut and fresnel, the dissolve and the
        // transition.
        float3 fresnel = VfxPetRulerLayout<kFirst>.fresnel(i);
        float alphaNoise = saturate((towardOne(noise2, mat(Noise2AlphaLerpToWhite)) * mat(AlphaNoiseMultiplier)) *
                                    towardOne(noise1, mat(Noise1AlphaLerpToWhite)));
        float mask = powExp2(sampleMap(albedo, VfxPetRulerLayout<kFirst>.albedo(i)).w * alphaNoise, mat(MaskPower));
        float2 dissolveUv = (mat(ZSwitchUVsetsUVDissolve) == UvSet.Second ? VfxPetRulerLayout<kFirst>.uv1(i)
                                                                          : VfxPetRulerLayout<kFirst>.uv0(i)) +
                            float2(mat(DissolveMaskUVOffsetX), mat(DissolveMaskUVOffsetY));
        dissolveUv = heroVfxMove(D4_MATTEX_RULER_DISSOLVE, dissolveUv, D.move(float2(0.0, 0.0), offset, mat(UVDistortionDissolveStrength)));
        float dissolveMap = sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, dissolveUv).x;
        float dissolve = vfx::uberDissolve(mat(AlphaDissolve) * VfxLayout.dissolveAmount(i), dissolveMap);
        float alphaFresnel = mat(ZSwitchActorFresnelAlphaMethod) == FresnelMethod.None ? 1.0 : fresnel.x;
        float shaped = smoothScaled(ethereal(position, around), ((mask * fresnel.y) * alphaFresnel) * dissolve);

        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float exposure = viewExposure();
        float glow = vfxGlow(mat(EmissiveMultiplier2), fresnel.z) + hit.emission();
        float alpha = vfxBlendAlpha(i, shaped, gap, exposure);
        return float4(VfxBlendFogPlain.apply(i, vfxBlendColor(recolored, shaped, glow, exposure)), alpha);
    }
};
