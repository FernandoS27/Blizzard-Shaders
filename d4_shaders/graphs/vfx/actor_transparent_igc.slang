// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The cinematics' (IGC) lit transparent surfaces fork E left (V5 round 3, fork L6), fronts on
// graphs/vfx/actor_transparent.slang's VfxActorTransparent: fully rough dielectrics of one colour
// on the vertex normal, glowing in it, lit by roughlight under the dimming lights (fork L5's
// VfxLitDimmedRoughGlowing, graphs/vfx/actor_extruded_glow.slang): `igc_atmo_gradient` and
// `igc_swipefx`.

#include "prelude.slangh"
__include "graphs/vfx/actor_transparent_folded";

/// The atmosphere gradient's mask [inferred], on the albedo's texture; the swipe's ramp, read
/// along the swipe [inferred].
public property Texture2D<float4> atmoMaskMap { get { return albedo; } }
public property Texture2D<float4> swipeRampMap { get { return tex19; } }

/// The swipe's edge: a ramp of no width, so a step at IGC UV Scale X.
static const float kVfxSwipeEdgeWidth = 0.0;

/// Where the flat surfaces' vertex programs leave their values: the atmosphere's gradient
/// (TEXCOORD7.x) and mask UV (8.xy); the swipe's place along it and across it (7.xy).
public struct VfxIgcFlatUvs
{
    [ForceInline] public static float gradient(Interpolants i) { return i.texcoord7().x; }
    [ForceInline] public static float2 mask(Interpolants i) { return i.texcoord8().xy; }
    [ForceInline] public static float2 swipe(Interpolants i) { return i.texcoord7().xy; }
};

/// The fully rough dielectric of colour @p color on the vertex normal, glowing by @p glowing; its
/// alpha @p alpha.
VfxLitSurface vfxLitFlat(Interpolants i, float3 color, float glowing, float alpha)
{
    VfxLitSurface s;
    s.albedo = saturate(color);
    s.normal = VfxLitSurfaceLayout.vertexNormal(i);
    s.roughness = 1.0;
    s.metal = 0.0;
    s.ao = 1.0;
    s.emission = s.albedo * glowing;
    s.alpha = alpha;
    return s;
}

/// `igc_atmo_gradient`: Color, glowing by Emissive; its alpha the vertex's gradient (TEXCOORD7's
/// x) toward the mask by Alpha 1, both to Mask Contrast's power, by Emissive Multiplier.
public struct VfxLitFrontAtmoGradient : IVfxLitFront
{
    public static VfxLitSurface surface(Interpolants i)
    {
        float contrast = mat(MaskContrast);
        float mask = powExp2(sampleMap(atmoMaskMap, VfxIgcFlatUvs.mask(i)).x, contrast);
        float gradient = powExp2(VfxIgcFlatUvs.gradient(i), contrast);
        float alpha = ((mask - gradient) * mat(Alpha1) + gradient) * mat(EmissiveMultiplier);
        return vfxLitFlat(i, mat(Color).rgb, mat(Emissive), alpha);
    }
};

/// `igc_swipefx`: past IGC UV Scale X along the swipe (TEXCOORD7's x), its ramp read across it
/// (TEXCOORD7's y) at the ramp's end, faded toward IGC UV Scale X's side; Base Color by the
/// faded ramp, glowing by the ramp and Emissive; alpha the faded ramp by Alpha 1.
public struct VfxLitFrontSwipe : IVfxLitFront
{
    public static VfxLitSurface surface(Interpolants i)
    {
        float2 uv = VfxIgcFlatUvs.swipe(i);
        float scale = mat(IGCUVScaleX);
        float along = uv.x - scale;
        float swiped = saturate(along / kVfxSwipeEdgeWidth) * saturate(-along / (1.0 - scale) + 1.0);
        float ramp = sampleMap(swipeRampMap, float2(uv.y, 1.0 - swiped)).x;
        float faded = ramp * swiped;
        return vfxLitFlat(i, mat(BaseColor).rgb * swiped * faded, mat(Emissive) * ramp, mat(Alpha1) * faded);
    }
};
