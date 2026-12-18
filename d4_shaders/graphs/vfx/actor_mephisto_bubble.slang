// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Mephisto's bubbles and veins (V5 round 5, fork M): `vfx_actor_unique_mephisto_bubble`, its
// cinematic copies, and the `IGC_BLB_FX_vein_actor_unique_mephisto_bubble` family. The skinned lit
// uber's dissolve, shape, colour and recolour (graphs/vfx/actor_blend_lit.slang), its two noises
// offset along the view by the bump height, a rim light over the colour, lit under the dimming
// lights, then fogged with the volumes. The bubbles light with the profiled lights' specular
// (nodes/vfx/actor_lighting_profiled.slang). The veins grow by the IGC scalar frame: tinted,
// glowing and opaque where they have reached, their own normal over the surface's; the UDIM veins
// (`_vat`) read theirs from six tiles at uv2 and light by their reflectance
// (nodes/vfx/actor_lighting.slang). Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/actor_blend_lit_folded";

#ifndef D4_VFX_PAIR_veinOverdrive
#define D4_VFX_PAIR_veinOverdrive 0
#endif
#ifndef D4_VFX_PAIR_veinGlow
#define D4_VFX_PAIR_veinGlow 0
#endif
#ifndef D4_VFX_PAIR_veinDetail
#define D4_VFX_PAIR_veinDetail 0
#endif
#ifndef D4_VFX_PAIR_veinMask
#define D4_VFX_PAIR_veinMask 0
#endif
#ifndef D4_VFX_PAIR_veinPulse
#define D4_VFX_PAIR_veinPulse 0
#endif
#ifndef D4_VFX_PAIR_veinNormal
#define D4_VFX_PAIR_veinNormal 0
#endif
#ifndef D4_VFX_PAIR_veinHeight
#define D4_VFX_PAIR_veinHeight 0
#endif

namespace diablo4::mephisto
{
/// The veins' glow frame runs this far behind the offset; the UDIM veins' tertiary frame this far.
static const float kVeinGlowLead = 0.02;
static const float kVeinTertLead = 0.04;
/// The wipes behind the frames: the glow's (1 - reached) cubed, the body's (and the tertiary
/// veins') to 0.8 by 3.
static const float kVeinGlowWipePower = 3.0;
static const float kVeinBodyWipePower = 0.8;
static const float kVeinBodyWipeScale = 3.0;
/// The tint where a vein is: its mask by the body, by 1.5.
static const float kVeinTintScale = 1.5;
/// The vein glow: IGC Emissive Vein Anim by 20000, by the pulse map's dark to the 5th and the
/// overdrive map lifted toward 1 (0.3, the UDIM veins' 0.1) to the 4th; the share it takes, the
/// mask by the glow frame to the 1.2.
static const float kVeinGlowScale = 20000.0;
static const float kVeinPulsePower = 5.0;
static const float kVeinOverdriveLift = 0.3;
static const float kUdimVeinOverdriveLift = 0.1;
static const float kVeinOverdrivePower = 4.0;
static const float kVeinGlowSharePower = 1.2;
/// Where the vein body darkens the emission: its glow map to the 1.1 by 2.5.
static const float kVeinBodyGlowPower = 1.1;
static const float kVeinBodyGlowScale = 2.5;
/// The UDIM veins' colour: the HSV shift kept where their maps are dark (cubed), toward Color Tint
/// by A to the 0.3, and by the glow and A to the 0.8 by 5.
static const float kVeinDarkPower = 3.0;
static const float kVeinBodyTintPower = 0.3;
static const float kVeinGlowTintPower = 0.8;
static const float kVeinGlowTintScale = 5.0;
/// The UDIM veins' outer glow: A to the 5th by 1.2.
static const float kVeinOuterPower = 5.0;
static const float kVeinOuterScale = 1.2;
/// The UDIM veins' normal leans by the tertiary mask, B and A at 5 times the tint mask's slope.
static const float kVeinSlopeScale = 5.0;
/// The UDIM veins' emission is kept near the scene by a soft edge this deep.
static const float kNearMaskSoftDistance = 0.7;

/// UV @p uv moved along the unnormalised tangent-space view @p tv (1 / its length @p inv) by
/// @p offset: u forward, v back.
float2 bumpOffset(float2 uv, float offset, float3 tv, float inv)
{
    return float2(uv.x + (offset * tv.x) * inv, uv.y - (offset * tv.y) * inv);
}

/// The normal map's @p texel at Normal Intensity twice, unnormalised, as the game's compiler
/// folded it: lerped from (0.5, 0.5, 1) by the intensity, then scaled about +z by it
/// (vfxNormalIntensity).
float3 foldedNormal(float2 texel)
{
    float3 n = unpackNormal(texel);
    float k = mat(NormalIntensity);
    float x = (texel.x * 2.0 - 1.5) * k + 0.5; // formula: lerp(0.5, 2t - 1, k)
    float y = (texel.y * 2.0 - 1.5) * k + 0.5; // formula: lerp(0.5, 2t - 1, k)
    return float3(k * x, k * y, (k * k) * (n.z - 1.0) + 1.0);
}

/// What the bubbles and veins share before their colour's tint: the actor's values and the
/// distortion's offset, the view point and direction, how far the surface turns away (facing),
/// the depth gap, the unnormalised tangent-space view (1 / its length), the dissolve, the rim
/// light and the colour under it.
struct BubbleFront
{
    float3 values;
    float2 offset;
    float3 P;
    float3 V;
    float facing;
    float gap;
    float3 tv;
    float inv;
    float dissolve;
    float rim;
    float3 rimmed;
};

/// The front's start: all but the rim, the dissolve the vertex's.
BubbleFront startFront(Interpolants i)
{
    BubbleFront f;
    f.values = VfxActorSkinned.values(i);
    f.offset = VfxDistortionMapped.offset<VfxActorSkinned>(i, f.values);
    f.P = i.viewPosition();
    f.V = normalize(-f.P);
    f.facing = exp2(log2(1.0 - dot(normalize(f.V), normalize(i.viewNormal()))));
    f.gap = forward::depthGap(f.P.z, i.position().xy);
    f.tv = tangentView(-f.P, i);
    f.inv = rsqrt(dot(f.tv, f.tv));
    f.dissolve = VfxLayout.dissolveAmount(i);
    f.rim = 0.0;
    f.rimmed = 0.0;
    return f;
}

/// The two noises, offset along the view by the bump height (the more toward the rim), by Alpha
/// Noise Multiplier.
float bumpedNoise(Interpolants i, BubbleFront f)
{
    float lift = (f.facing - 1.0) * mat(BumpOffsetFresnelContribution) + 1.0;
    float bump = mat(BumpHeight) - 0.5;
    float2 noise2Uv = VfxDistortionMapped.move(vfxPair(i, D4_VFX_PAIR_noise2), f.offset, mat(UVDistortionNoise2Strength));
    float2 noise1Uv = VfxDistortionMapped.move(vfxPair(i, D4_VFX_PAIR_noise1), f.offset, mat(UVDistortionNoise1Strength));
    noise2Uv = bumpOffset(noise2Uv, bump * (mat(Noise2BumpOffset) * lift), f.tv, f.inv);
    noise1Uv = bumpOffset(noise1Uv, bump * (mat(Noise1BumpOffset) * lift), f.tv, f.inv);
    return saturate((VfxNoiseTwo.sample(noise2Uv) * mat(AlphaNoiseMultiplier)) *
                    sampleMapWith(vfx::noiseMap1, vfxNoiseSampler, noise1Uv).x);
}

/// The colour gradient's point: across by @p shaped toward its dissolve, down by the actor's
/// values.
float2 gradientPoint(BubbleFront f, float shaped)
{
    return float2((shaped * f.dissolve - shaped) * mat(ColorDissolveInfluence) + shaped, 1.0 - mat(ColorGradientV) * f.values.z);
}

/// The colour map by Color Method: at the gradient's point @p at, its v toward the colour mask and
/// kept inside the map, or at the colour set moved by the distortion's @p offset.
float3 maskedColor(Interpolants i, float2 offset, float2 at)
{
    float colorMask = sampleMap(vfx::colorMaskMap, vfxPair(i, D4_VFX_PAIR_colorMask)).x;
    float2 gradient = vfxGradientClamp(float2(at.x, (colorMask - at.y) * mat(ColorMaskAmountOnGradientV) + at.y));
    float2 colorUv = VfxDistortionMapped.move(vfxPair(i, D4_VFX_PAIR_color), offset, mat(UVDistortionColorStrength));
    bool graded = mat(ZSwitchActorColorMethod) == ColorMethod.Gradient;
    return sampleMapWith(vfx::colorMap, vfxNoiseSampler, graded ? gradient : colorUv).xyz;
}

/// @p f with its rim light over colour @p base.
BubbleFront rimLit(BubbleFront f, float3 base)
{
    f.rim = powExp2(saturate(f.facing), mat(RimlightPower));
    f.rimmed = saturate(((base + mat(RimlightColorAdd).xyz * f.rim) +
                         (mat(RimlightColorReplace).xyz - base) * (mat(RimlightColorLerp) * f.rim)) +
                        mat(RimlightIntensity) * f.rim);
    return f;
}

/// The bubbles' front: the dissolve map's (softened by the second soft distance), the shape's
/// clip, and the masked colour.
BubbleFront front(Interpolants i)
{
    BubbleFront f = startFront(i);
    float fade = matOn(UseAlpha2SoftDistance) ? forward::softFade(f.gap, mat(Alpha2SoftDistance)) : 1.0;
    float softness = matOn(InvertSoftAlpha2) ? 1.0 - fade : fade;
    float noise = bumpedNoise(i, f);
    float2 dissolveUv = VfxDistortionMapped.move(vfxPair(i, D4_VFX_PAIR_dissolve), f.offset, mat(UVDistortionDissolveStrength));
    f.dissolve = vfx::uberDissolve((mat(AlphaDissolve) * f.dissolve) * softness,
                                   sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, dissolveUv).x);
    float2 shapeUv = mat(ZSwitchUVsetsAlpha1) == UvSet.Second ? vfxPair(i, D4_VFX_PAIR_shapeAlt) : vfxPair(i, D4_VFX_PAIR_shape);
    shapeUv = VfxDistortionMapped.move(shapeUv, f.offset, mat(UVDistortionShapeStrength));
    float shape = vfx::shapeMap.SampleBias(vfxShapeSampler, shapeUv, scene::mipBias() - 2.0).x;
    portableClip(shape - kShapeCutoff);
    float shaped = saturate((shape * noise) * mat(AlphaShapeNoiseMultiplier));
    return rimLit(f, maskedColor(i, f.offset, gradientPoint(f, shaped)));
}

/// Colour @p tinted by the vertex colour and the global tint, recoloured.
float3 recolor(Interpolants i, float3 tinted)
{
    float3 c = matOn(UseVertexColor) ? tinted * i.color0().xyz : tinted;
    return vfxRecolor<VfxActorSkinned>(c * mat(ColorGlobalTint).xyz);
}

/// The alpha of the dissolve and the vertex's, faded near the scene, by the vertex fresnel's
/// @p fresnelAlpha where it is on.
float fadedAlpha(Interpolants i, BubbleFront f, float fresnelAlpha)
{
    float faded = saturate((mat(AlphaBrightnessGlobal) * mat(DruidHumanFormAlpha)) *
                           max(mat(AlphaSoftFloor), forward::softFade(f.gap, mat(AlphaSoftDistance))));
    return ((f.dissolve * i.color1().x) * faded) *
           (mat(ZSwitchActorFresnelAlphaMethod) == FresnelMethod.None ? 1.0 : fresnelAlpha);
}

/// The normal map's set, moved by the distortion.
float2 normalUv(Interpolants i, BubbleFront f)
{
    return VfxDistortionMapped.move(vfxPair(i, D4_VFX_PAIR_normal), f.offset, mat(UVDistortionNormal1Strength));
}

/// The hostile tint of @p recolored, toward Helltide's water.
float3 albedoOf(float3 recolored) { return saturate(vfxWaterAlbedo(vfxHostileTint(recolored))); }

/// The lit @p color fogged with the volumes; alpha @p alpha.
float4 fogged(Interpolants i, BubbleFront f, float3 color, float alpha)
{
    // The fog volumes' far depth shares the exposure's sampler.
    return float4(forward::foggedVolumes(color, f.P, i.fog().x, VfxForwardLayout.fogDensity(i), i.position().xy,
                                         passSampler1, exposureSampler),
                  alpha);
}

/// The pixel of @p recolored's albedo, unit tangent-space normal @p n, Roughness and Metalness,
/// lit by the profiled lights with @p emission and fogged; alpha @p alpha.
float4 lit(Interpolants i, BubbleFront f, float3 recolored, float emission, float alpha, float3 n)
{
    float3 albedo = albedoOf(recolored);
    pixellight::Pixel px = pixellight::pixel(f.P, normalize(tangentToView(n, i)), f.V, albedo, saturate(mat(Metalness)),
                                             saturate(vfxWaterRoughness(mat(Roughness))));
    return fogged(i, f, profiledlight::shadeDimmed(px, albedo * emission, vfxNoiseSampler), alpha);
}

/// How far @p reached is behind frame @p frame: 1 less their ratio (saturated) to @p power.
float behind(float reached, float frame, float power) { return powExp2(1.0 - saturate(reached / frame), power); }

/// The glow's wipe at @p reached, behind its frame.
float glowWipe(float reached)
{
    float frame = saturate((mat(IGCScalarFrameOffset) - kVeinGlowLead) + mat(IGCScalarFrameEmissive));
    return saturate(behind(reached, frame, kVeinGlowWipePower));
}

/// The body's wipe (and the tertiary veins') at @p reached, behind @p frame.
float bodyWipe(float reached, float frame)
{
    return saturate(behind(reached, frame, kVeinBodyWipePower) * kVeinBodyWipeScale);
}

/// The body's frame: the scalar frame and its offset.
float bodyFrame() { return mat(IGCScalarFrame) + mat(IGCScalarFrameOffset); }

/// The overdrive: IGC Scalar Frame Over Drive, signed, and the overdrive map; saturated.
float drive(Interpolants i)
{
    return saturate(toSigned(mat(IGCScalarFrameOverDrive)) + sampleMap(vfx::veinOverdriveMap, vfxPair(i, D4_VFX_PAIR_veinOverdrive)).x);
}

/// @p wipe lifted by the overdrive @p lift where IGC Scalar Frame Over Drive Toggle is on;
/// saturated.
float driven(float wipe, float lift) { return saturate(matOn(IGCScalarFrameOverDriveToggle) ? lift + wipe : wipe); }

/// Where the veins' body is: the larger of its glow map (to the 1.1, by 2.5) at @p glowUv and its
/// detail at @p detailUv.
float veinBodyMaps(float2 glowUv, float2 detailUv)
{
    float glowMap = saturate(powExp2(sampleMap(vfx::veinGlowMap, glowUv).x, kVeinBodyGlowPower) * kVeinBodyGlowScale);
    float detail = saturate(exp2(log2(sampleMap(vfx::veinDetailMap, detailUv).x)));
    return max(glowMap, detail);
}

/// The veins' glow, pulsed by @p P, by the overdrive map lifted @p lift toward 1.
float veinGlow<P : IVfxVeinPulse>(Interpolants i, float lift)
{
    float map = sampleMap(vfx::veinOverdriveMap, vfxPair(i, D4_VFX_PAIR_veinOverdrive)).x;
    return P.pulsed(i, mat(IGCEmissiveVeinAnim) * kVeinGlowScale) * powExp2((1.0 - map) * lift + map, kVeinOverdrivePower);
}

/// Normal @p m over the unnormalised @p surface, by their partial derivatives; unit.
float3 pdBlend(float3 m, float3 surface)
{
    float r = rsqrt(dot(surface, surface));
    float z = r * surface.z;
    float3 b = float3(m.x * z + (m.z * surface.x) * r, m.y * z + (m.z * surface.y) * r, z * m.z);
    return rsqrt(dot(b, b)) * b;
}

/// What the scalar frame leaves of the veins: where their body (opaque, tinted) and glow have
/// reached, the overdrive map lifting both where IGC Scalar Frame Over Drive Toggle is on; the
/// mask's glow (green); and the tint, the mask's blue by the body.
struct VeinFrames
{
    float body;
    float glow;
    float glowMask;
    float tint;
};

VeinFrames veins(Interpolants i)
{
    float reached = sampleMap(vfx::veinFrameMap, VfxVeinLayout.uv0(i)).x;
    float lift = drive(i);
    float2 mask = sampleMap(vfx::veinMaskMap, vfxPair(i, D4_VFX_PAIR_veinMask)).yz;
    VeinFrames v;
    v.body = driven(bodyWipe(reached, bodyFrame()), lift);
    v.glow = driven(glowWipe(reached), lift);
    v.glowMask = mask.x;
    v.tint = saturate(exp2(log2(mask.y * v.body)) * kVeinTintScale);
    return v;
}

/// @p emission toward the veins' glow where it shows, darkened where their body is.
float veinEmission(Interpolants i, VeinFrames v, float emission)
{
    float shown = (veinGlow<VfxVeinPulsed>(i, kVeinOverdriveLift) - emission) *
                  saturate(powExp2(v.glowMask * v.glow, kVeinGlowSharePower)) + emission;
    float body = veinBodyMaps(vfxPair(i, D4_VFX_PAIR_veinGlow), vfxPair(i, D4_VFX_PAIR_veinDetail)) * v.body;
    return shown - body * shown;
}

/// The veins' normal (its @p texel, scaled about +z by twice the tint @p tint) over the surface's
/// unnormalised @p surface; unit.
float3 veinNormal(float3 surface, float2 texel, float tint)
{
    float3 n = unpackNormal(texel);
    float k = tint * 2.0;
    return pdBlend(float3(n.x * k, n.y * k, (n.z - 1.0) * k + 1.0), surface);
}

/// One more UDIM tile: @p t toward @p next by how far the tile number @p tile is past @p k (0..1).
float4 nextTile(float4 t, float4 next, float tile, int k)
{
    float low = float(k);
    return (next - t) * (min(max(tile, low), low + 1.0) - low) + t;
}

/// A UDIM tile's channel @p x above @p low (0..1 again) to 1 / @p gamma.
float udimRemap(float x, float low, float gamma)
{
    return powExp2(min(max(x - low, 0.0) / (1.0 - low), 1.0), 1.0 / gamma);
}

/// The UDIM veins: their tile's texel (red the tint's mask, green B, blue how far along a vein,
/// alpha A), its A and B remapped, the height map's texel, the frames' tertiary, glow and body
/// wipes, where the body's maps are and the tertiary veins' share of them, and the tint.
struct UdimVeins
{
    float4 texel;
    float a;
    float b;
    float height;
    float tert;
    float glow;
    float body;
    float maps;
    float tertMask;
    float tint;
};

UdimVeins udimVeins(Interpolants i, BubbleFront f)
{
    UdimVeins v;
    v.height = exp2(log2(sampleMap(vfx::veinHeightMap, vfxPair(i, D4_VFX_PAIR_veinHeight)).x));
    // The tiles: uv2's whole u picks one, its fraction reads it; offset along the view.
    float2 uv2 = VfxUdimVeinLayout.uv2(i);
    float tile = floor(uv2.x);
    float2 uv = bumpOffset(float2(frac(uv2.x), uv2.y), (v.height * mat(IgcMephistoBumpoffsetStrUdimVein)) * 0.5, f.tv, f.inv);
    float4 t = sampleMap(vfx::veinTileMap0, uv);
    t = (sampleMap(vfx::veinTileMap1, uv) - t) * tile + t;
    t = nextTile(t, sampleMap(vfx::veinTileMap2, uv), tile, 1);
    t = nextTile(t, sampleMap(vfx::veinTileMap3, uv), tile, 2);
    t = nextTile(t, sampleMap(vfx::veinTileMap4, uv), tile, 3);
    t = nextTile(t, sampleMap(vfx::veinTileMap5, uv), tile, 4);
    v.texel = t;
    v.b = udimRemap(t.y, mat(IgcMephistoUdimBMin), mat(IgcMephistoUdimBGamma));
    v.a = udimRemap(t.w, mat(IgcMephistoUdimAMin), mat(IgcMephistoUdimAGamma));
    float lift = drive(i);
    float tertFrame = saturate((mat(IGCScalarFrameOffset) - kVeinTertLead) + mat(IGCScalarFrame));
    v.tert = driven(bodyWipe(t.z, tertFrame), lift);
    v.glow = driven(glowWipe(t.z), lift);
    v.body = driven(bodyWipe(t.z, bodyFrame()), lift);
    float bump = saturate(v.height * mat(IgcMephistoBumpoffsetStrTertVein)) * 0.5;
    v.maps = veinBodyMaps(bumpOffset(vfxPair(i, D4_VFX_PAIR_veinGlow), bump, f.tv, f.inv),
                          bumpOffset(vfxPair(i, D4_VFX_PAIR_veinDetail), bump, f.tv, f.inv));
    v.tertMask = v.tert * v.maps;
    v.tint = saturate(exp2(log2(v.body * t.x)));
    return v;
}

/// The UDIM veins' colour over @p rimmed: toward its HSV shift where the tertiary veins reach (the
/// less where the body's maps are), then toward Color Tint by A and the body, by the glow and A,
/// and by the tint.
float3 udimColor(float3 rimmed, UdimVeins v)
{
    float3 shifted = hsvToRgb(hsvShift(rgbToHsv(rimmed), mat(HSVHueShift), mat(HSVSaturation), mat(HSVValue)));
    float dark = saturate(powExp2(1.0 - v.maps, kVeinDarkPower));
    float3 c = ((shifted - rimmed) + (rimmed - shifted) * dark) * v.tert + rimmed;
    float3 toward = mat(ColorTint).xyz;
    c = (toward - c) * (saturate(powExp2(v.a, kVeinBodyTintPower)) * saturate(exp2(log2(v.body)))) + c;
    c = (toward - c) * saturate(powExp2(v.glow * v.a, kVeinGlowTintPower) * kVeinGlowTintScale) + c;
    return (toward - c) * v.tint + c;
}

/// The UDIM veins' emission: the cinematic glow and the rim's, kept near the scene by Near Mask
/// Emis Mask; toward the height where the tertiary veins are, toward the veins' glow (pulsed by
/// @p P) by B, and the outer glow by A.
float udimEmission<P : IVfxVeinPulse>(Interpolants i, BubbleFront f, UdimVeins v, float fresnel)
{
    float glow = VfxBubbleGlowCinematic.glow(i, f.values, fresnel) + mat(RimlightIntensity) * f.rim;
    float nearby = powExp2(max(0.0, forward::softFade(f.gap, kNearMaskSoftDistance)) * i.color1().x, 0.5);
    float e = VfxBubbleGlowCinematic.emission(glow * saturate((1.0 - mat(IgcMephistoNearMaskEmisMask)) + nearby), viewExposure());
    e = (saturate(v.height) * mat(IgcMephistoTertEmisNoiseMult) - e) * v.tertMask + e;
    e = saturate(powExp2(v.glow * v.b, kVeinGlowSharePower)) * (veinGlow<P>(i, kUdimVeinOverdriveLift) - e) + e;
    return e + (saturate(powExp2(v.a, kVeinOuterPower) * kVeinOuterScale) * saturate(exp2(log2(v.glow)))) *
               mat(IgcMephistoOuterEmisMult);
}

/// The UDIM veins' alpha: @p alpha raised where the tertiary veins are, then toward 1 by the tint.
float udimAlpha(UdimVeins v, float alpha)
{
    float raised = saturate(saturate(powExp2(v.tertMask, mat(IgcMephistoTertAlphaPow)) * mat(IgcMephistoTertAlphaMult)) *
                            mat(IgcMephistoTertAlphaMax) + alpha);
    return (1.0 - raised) * v.tint + raised;
}

/// The UDIM veins' normal: leaning by the coarse slopes of the tint's mask (by Vein Global N Mult
/// and the tint), the tertiary mask, B and A (5 times as much), under the unit surface normal @p m.
float3 udimNormal(float3 m, UdimVeins v)
{
    float k = mat(IgcMephistoVeinGlobalNMult) * v.tint;
    float steep = k * kVeinSlopeScale;
    float a0 = ddxCoarse(v.texel.x) * k + steep * ddxCoarse(v.tertMask);
    float b0 = ddyCoarse(v.texel.x) * k + ddyCoarse(v.tertMask) * steep;
    float r = rsqrt(dot(float3(a0, b0, 1.0), float3(a0, b0, 1.0)));
    float3 c = float3(r * (ddxCoarse(v.b) * steep + a0), r * (ddyCoarse(v.b) * steep + b0), r);
    float3 e = rsqrt(dot(c, c)) * c;
    float3 d = float3((ddxCoarse(v.a) * steep) * e.z + e.x, (ddyCoarse(v.a) * steep) * e.z + e.y, e.z);
    return pdBlend(m, d);
}

/// @p base toward the veins' @p vein by the tint @p tint, saturated.
float towardVein(float base, float vein, float tint) { return saturate((vein - base) * tint + base); }
} // namespace diablo4::mephisto

/// The bubbles' and veins' vertex fresnel: its emissive (x) and alpha (y).
public struct VfxBubbleLayout
{
    public static float2 fresnel(Interpolants i) { return i.texcoord(D4_VFX_FRESNEL).xy; }
};

/// The veins' mesh UV (uv0), which their frame map is read at.
public struct VfxVeinLayout
{
    [ForceInline] public static float2 uv0(Interpolants i) { return i.texcoord7().xy; }
};

/// The UDIM veins' last interpolant: their uv2 (its whole u the tile) and the vertex fresnel's
/// emissive (z) and alpha (w).
public struct VfxUdimVeinLayout
{
    [ForceInline] public static float2 uv2(Interpolants i) { return i.texcoord(D4_VFX_FRESNEL).xy; }
    [ForceInline] public static float2 fresnel(Interpolants i) { return i.texcoord(D4_VFX_FRESNEL).zw; }
};

/// What a bubble's glow is, and how the glow with the rim's becomes the emission.
public interface IVfxBubbleGlow
{
    /// The glow of the emissive mask (by the actor's @p values) and vertex fresnel @p fresnel.
    static float glow(Interpolants i, float3 values, float fresnel);
    /// The emission of @p glow, over @p exposure where compensated.
    static float emission(float glow, float exposure);
}

/// `vfx_actor_unique_mephisto_bubble`: vfxGlow's glow, saturated with the rim's.
public struct VfxBubbleGlowUber : IVfxBubbleGlow
{
    public static float glow(Interpolants i, float3 values, float fresnel)
    {
        return vfxGlow(vfxEmissiveMask(i, values), fresnel);
    }
    public static float emission(float glow, float exposure)
    {
        float exposed = saturate(glow) * mat(EmissiveMultiplier);
        return (matOn(ExposureCompensationEnabled) ? exposed / exposure : exposed) * mat(RemotePlayerAlphaFadeValue);
    }
};

/// The cinematic copies (`igc_blb_`, `igc_mbv_`, `_vat3_sbd`) and the veins:
/// VfxBlendLitCylinderGlow's glow, unsaturated; the emission kept from going negative.
public struct VfxBubbleGlowCinematic : IVfxBubbleGlow
{
    public static float glow(Interpolants i, float3 values, float fresnel)
    {
        return VfxBlendLitCylinderGlow.glowOf(i, values, fresnel);
    }
    public static float emission(float glow, float exposure)
    {
        float exposed = mat(EmissiveMultiplier) * glow;
        return max((matOn(ExposureCompensationEnabled) ? exposed / exposure : exposed) * mat(RemotePlayerAlphaFadeValue),
                   0.0);
    }
};

/// Whether the veins' glow pulses.
public interface IVfxVeinPulse
{
    /// @p glow, pulsed.
    static float pulsed(Interpolants i, float glow);
}

/// The frame map read on the veins' own set: its dark to the 5th.
public struct VfxVeinPulsed : IVfxVeinPulse
{
    public static float pulsed(Interpolants i, float glow)
    {
        return glow * powExp2(1.0 - sampleMap(vfx::veinFrameMap, vfxPair(i, D4_VFX_PAIR_veinPulse)).x, mephisto::kVeinPulsePower);
    }
};

/// `_vat_static`: steady.
public struct VfxVeinSteady : IVfxVeinPulse
{
    public static float pulsed(Interpolants i, float glow) { return glow; }
};

/// How a UDIM vein reads its colour map.
public interface IVfxVeinColor
{
    /// The colour at the gradient's point @p at, or where the distortion's @p offset moves it.
    static float3 color(Interpolants i, float2 offset, float2 at);
}

/// `_vat`: at the gradient's point as it is, through the gradient's sampler.
public struct VfxVeinColorGradient : IVfxVeinColor
{
    public static float3 color(Interpolants i, float2 offset, float2 at)
    {
        return sampleMapWith(vfx::colorMap, gradientSampler, at).xyz;
    }
};

/// `_vat_static`: the bubbles' masked colour.
public struct VfxVeinColorMasked : IVfxVeinColor
{
    public static float3 color(Interpolants i, float2 offset, float2 at) { return mephisto::maskedColor(i, offset, at); }
};

/// The bubble, its glow @p G.
public struct VfxActorMephistoBubble<G : IVfxBubbleGlow> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        mephisto::BubbleFront f = mephisto::front(i);
        float3 recolored = mephisto::recolor(i, f.rimmed);
        float2 fresnel = VfxBubbleLayout.fresnel(i);
        float emission = G.emission(G.glow(i, f.values, fresnel.x) + mat(RimlightIntensity) * f.rim, viewExposure());
        float3 m = mephisto::foldedNormal(sampleMap(vfx::normalMap, mephisto::normalUv(i, f)).xy);
        return mephisto::lit(i, f, recolored, emission, mephisto::fadedAlpha(i, f, fresnel.y), rsqrt(dot(m, m)) * m);
    }
};

/// `IGC_BLB_FX_vein_actor_unique_mephisto_bubble`: the cinematic bubble with its veins: the
/// colour toward Color Tint by their tint, the emission toward their glow, the alpha toward 1 by
/// the tint, and their normal over the surface's.
public struct VfxActorMephistoVein : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        mephisto::BubbleFront f = mephisto::front(i);
        mephisto::VeinFrames v = mephisto::veins(i);
        float3 recolored = mephisto::recolor(i, (mat(ColorTint).xyz - f.rimmed) * v.tint + f.rimmed);
        float2 fresnel = VfxBubbleLayout.fresnel(i);
        float glow = VfxBubbleGlowCinematic.glow(i, f.values, fresnel.x) + mat(RimlightIntensity) * f.rim;
        float emission = mephisto::veinEmission(i, v, VfxBubbleGlowCinematic.emission(glow, viewExposure()));
        float alpha = mephisto::fadedAlpha(i, f, fresnel.y);
        float3 surface = mephisto::foldedNormal(sampleMap(vfx::normalMap, mephisto::normalUv(i, f)).xy);
        float3 n = mephisto::veinNormal(surface, sampleMap(vfx::veinNormalMap, vfxPair(i, D4_VFX_PAIR_veinNormal)).xy, v.tint);
        return mephisto::lit(i, f, recolored, emission, (1.0 - alpha) * v.tint + alpha, n);
    }
};

/// The UDIM veins (`IGC_BLB_FX_vein_actor_unique_mephisto_bubble_vat`, `_vat_static`): the
/// bubble's front without its dissolve map or shape, its colour read by @p C, the veins' colour,
/// emission (pulsed by @p P), alpha and normal, the surface toward the veins' roughness,
/// reflectance and metal by the tint, lit by the reflectance.
public struct VfxActorMephistoUdimVein<C : IVfxVeinColor, P : IVfxVeinPulse> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        mephisto::BubbleFront f = mephisto::startFront(i);
        float shaped = saturate(mat(AlphaShapeNoiseMultiplier) * mephisto::bumpedNoise(i, f));
        f = mephisto::rimLit(f, C.color(i, f.offset, mephisto::gradientPoint(f, shaped)));
        mephisto::UdimVeins v = mephisto::udimVeins(i, f);
        float3 albedo = mephisto::albedoOf(mephisto::recolor(i, mephisto::udimColor(f.rimmed, v)));
        float2 fresnel = VfxUdimVeinLayout.fresnel(i);
        float emission = mephisto::udimEmission<P>(i, f, v, fresnel.x);
        float alpha = mephisto::udimAlpha(v, mephisto::fadedAlpha(i, f, fresnel.y));
        float3 m = mephisto::foldedNormal(sampleMap(vfx::normalMap, mephisto::normalUv(i, f)).xy);
        float3 n = mephisto::udimNormal(rsqrt(dot(m, m)) * m, v);
        float roughness = mephisto::towardVein(vfxWaterRoughness(mat(Roughness)), mat(IgcMephistoVeinRoughness), v.tint);
        float reflectance = mephisto::towardVein(mat(SpecularReflectance), mat(IgcMephistoVeinSpecReflect), v.tint);
        float metal = mephisto::towardVein(mat(Metalness), mat(IgcMephistoVeinMetalness), v.tint);
        pixellight::Pixel px = actorlight::pixel(f.P, normalize(tangentToView(n, i)), f.V, albedo, metal, roughness, reflectance);
        return mephisto::fogged(i, f, actorlight::shadeDimmed(px, albedo * emission, vfxNoiseSampler), alpha);
    }
};
