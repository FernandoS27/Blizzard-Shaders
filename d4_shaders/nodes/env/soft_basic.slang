// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// What the environment's soft surfaces (`*_gsoft_basic*`, `*_gsoft_blenddir*`) do apart
// from their G-buffer siblings: the HSV shift before the brightness and Helltide's
// desaturation, and the glow unexposed where the material says.

#include "prelude.slangh"

namespace diablo4::env
{
/// The soft forms' albedo from the (dyed) @p color: tinted and HSV-shifted, the shift
/// masked by the albedo's alpha @p mask where UseAlphaColorAsHSVMask says, then
/// brightened, saturated and greyed by Helltide.
public float3 softAlbedo(float3 color, float mask)
{
    float3 shifted = hsvToRgb(hsvShift(rgbToHsv(color * mat(ColorTint).xyz), mat(HSVHueShift), mat(HSVSaturation),
                                       mat(HSVValue)));
    color = lerp(color, shifted, lerp(1.0, mask, mat(UseAlphaColorAsHSVMask)));
    return helltideDesaturate(saturate(color * mat(EnvAlbedoBrightness)));
}

/// The soft edge (BlendSoftEdge's): 0 where the surface meets the G-buffer's depth behind
/// it, 1 from EnvSoftAlphaDistance on, raised to EnvSoftAlphaPower. The forms that test
/// their alpha fold it into the alpha.
public float softEdge(Interpolants i)
{
    float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
    return powExp2(forward::softFade(gap, mat(EnvSoftAlphaDistance)), mat(EnvSoftAlphaPower));
}

/// The standard colour as the soft forms without an HSV shift take it: @p color (dyed)
/// brightened, saturated and greyed by Helltide.
public float3 softPlainAlbedo(float3 color) { return helltideDesaturate(saturate(color * mat(EnvAlbedoBrightness))); }

/// Where a soft directional blend's layer shows (the G-buffer's blendDirWeight): where the
/// base's mapped @p baseNormal faces EnvDir, above the layer's @p height, which
/// EnvHeightMapInvert turns over.
public float softBlendDirWeight(float3 baseNormal, float height, Interpolants i)
{
    float3 dir = float3(mat(EnvDirX), mat(EnvDirY), mat(EnvDirZ));
    float facing = saturate((saturate(dot(dir, viewToWorld(tangentToView(baseNormal, i)))) + mat(EnvBlendBias)) * 2.0);
    float lifted = saturate(invertBy(height * mat(EnvHeightMapIntensity1), mat(EnvHeightMapInvert)));
    return saturate(saturate(saturate(facing - lifted) * mat(EnvBlendPower)));
}

/// Where sceneFuzzyOn's velvet edge shows on @p maps: its rim where the metal map is not.
public float fuzzyRimMask(Uvs maps, Interpolants i)
{
    float2 uv = maps.standard();
    float3 n = unpackNormal(sampleMap(normal, uv).xy);
    float ndv = dot(normalize(-i.viewPosition()), tangentToView(n, i));
    float facing = lerp(ndv, 1.0, mat(EnvFuzzyShadingDirectionalInfluence));
    float rim = pow(1.0 - saturate(facing), mat(EnvFuzzyShadingPower));
    return (1.0 - sampleMap(metal, uv).x) * rim;
}

/// @p glow divided by the view's exposure where ENVEmissiveExposureCompensation says.
public float softGlow(float glow) { return matOn(ENVEmissiveExposureCompensation) ? unexposed(glow) : glow; }

/// The terrain's virtual texture under this pixel, its two mips about the UV's footprint
/// blended (EnvBasicVtex's read): the albedo, the normal in the template's tangent frame,
/// roughness and metalness, and the occlusion.
public struct VirtualLayer
{
    public float3 albedo, normal;
    public float2 roughMetal;
    public float ao;
}

public VirtualLayer virtualLayer(Interpolants i)
{
    float2 vtUv = saturate(mul(float2x4(appearance::virtualTextureU(), appearance::virtualTextureV()),
                               float4(i.viewPosition(), 1.0)));
    float2 scaled = vtUv * appearance::virtualTexture().xy;
    float2 g = scene::gradientScale();
    float2 dx = g.x * ddxCoarse(scaled), dy = g.y * ddyCoarse(scaled);
    float lod = max(max(0.0, log2(min(dot(dx, dx), dot(dy, dy))) * 0.5), 0.0);
    float mipBlend = frac(lod);
    VirtualTexel fine = virtualTexel(vtUv, trunc(lod)), coarse = virtualTexel(vtUv, trunc(lod) + 1.0);

    VirtualLayer v;
    v.albedo = lerp(cacheAlbedo(fine.albedo()), cacheAlbedo(coarse.albedo()), mipBlend);
    v.normal = viewToTangent(mul((float3x3)scene::view(), cacheNormal(lerp(fine.normal(), coarse.normal(), mipBlend))), i);
    v.roughMetal = lerp(fine.roughMetal(), coarse.roughMetal(), mipBlend);
    v.ao = lerp(fine.flagsAo().y, coarse.flagsAo().y, mipBlend);
    return v;
}

/// Whether the draw has a virtual texture to lay on (CBAppearance 11.w).
public bool hasVirtualTexture() { return appearance::virtualTexture().w > 0.0; }
} // namespace diablo4::env
