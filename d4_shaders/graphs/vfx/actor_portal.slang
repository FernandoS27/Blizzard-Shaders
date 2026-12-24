// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The uber portal (V5 round 3, fork U): `vfx_actor_uber_portal` and `_noDOF`. Three rings scroll
// across the portal's disc, sunk by a parallax height that deepens up close and at grazing
// views; two noises, polar about the disc's centre where asked and moved by the same height,
// take the alpha; the noise and the rings each read a colour gradient, the rings' laid over the
// colour by Ring Color Blend Mode; the shape is polar where asked; the glow is the scene's
// intersection and the emissive mask by the noise. The UV pairs are packed from TEXCOORD8
// (D4_VFX_PAIR_<role>), the world position after them (D4_PORTAL_WORLD). Root:
// roots/vfx/particle_ps.slang.
//
// The hell portal (`vfx_actor_unique_hellPortal`) shares the rings' read and the parallax: a
// base ring and three scrolling ones over the clock by Flow Speed, faded toward the rim, the
// colour map sunk by the height, and embers over the screen; it glows where it meets the scene.

#include "prelude.slangh"

#ifndef D4_VFX_PAIR_height1
#define D4_VFX_PAIR_height1 0
#endif
#ifndef D4_VFX_PAIR_height2
#define D4_VFX_PAIR_height2 0
#endif
#ifndef D4_VFX_PAIR_ring
#define D4_VFX_PAIR_ring 0
#endif
#ifndef D4_VFX_PAIR_emberMask
#define D4_VFX_PAIR_emberMask 0
#endif
#ifndef D4_VFX_PAIR_index
#define D4_VFX_PAIR_index 0
#endif
#ifndef D4_PORTAL_WORLD
#define D4_PORTAL_WORLD 17
#endif
// The noises' and the shape's CBMatTex rows.
#ifndef D4_MATTEX_PORTAL_NOISE1
#define D4_MATTEX_PORTAL_NOISE1 0
#endif
#ifndef D4_MATTEX_PORTAL_NOISE2
#define D4_MATTEX_PORTAL_NOISE2 4
#endif
#ifndef D4_MATTEX_PORTAL_SHAPE
#define D4_MATTEX_PORTAL_SHAPE 32
#endif

/// The portal's own interpolants: the mesh's first two UV sets as they are, and the world
/// position.
struct VfxPortalLayout
{
    [ForceInline] static float2 uv0(Interpolants i) { return i.texcoord7().xy; }
    [ForceInline] static float2 uv1(Interpolants i) { return i.texcoord8().xy; }
    [ForceInline] static float3 world(Interpolants i) { return i.texcoord(D4_PORTAL_WORLD).xyz; }
};

/// The hell portal's own interpolants: its origin, whose distance from the eye zooms the
/// embers, and the world position, packed after it.
struct VfxHellPortalLayout
{
    [ForceInline] static float3 origin(Interpolants i) { return i.texcoord16().xyz; }
    [ForceInline] static float3 world(Interpolants i) { return float3(i.texcoord16().w, i.texcoord17().xy); }
};

/// The hell portal topper's: the same, packed from TEXCOORD13.
struct VfxPortalTopperLayout
{
    [ForceInline] static float3 origin(Interpolants i) { return i.texcoord13().xyz; }
    [ForceInline] static float3 world(Interpolants i) { return float3(i.texcoord13().w, i.texcoord14().xy); }
};

namespace diablo4::portal
{
/// The rings' phases: the first leads the clock by 0.7 of a cycle, the second by 0.35.
static const float kRingLead1 = 0.7;
static const float kRingLead2 = 0.35;
/// A ring's UV scale: Env Wave Width's 0.8, less 0.2 over what is left of its cycle.
static const float kRingWidth = 0.8;
static const float kRingSpread = 0.2;
/// How deep a ring sinks over its cycle, and the colour's depth, in parallax depths.
static const float kRingSink = -0.7;
static const float kColorSink = -0.8;
/// The parallax depth's scale: 6 over a fifth of the eye's distance, held to 7..20.
static const float kDepthScale = 6.0;
static const float kDistanceScale = 0.2;
static const float kNearDistance = 7.0;
static const float kFarDistance = 20.0;
/// The noises' centre mask: its radius before Polar UV Center Mask, and its sharpness.
static const float kCenterRadius = 0.2;
static const float kCenterSharpness = 5.0;
/// The rim's radius scale (the UV square's corner at 1), and the rim fade's sharpness.
static const float kCornerScale = 1.414214;
static const float kRimSharpness = 10.0;

/// @p uv stepped by @p amount along the tangent-space view @p view (its length's inverse
/// @p inverse): u forward, v back.
float2 shifted(float2 uv, float amount, float3 view, float inverse)
{
    return float2(uv.x + (amount * view.x) * inverse, uv.y - (amount * view.y) * inverse);
}

/// The eye's distance from @p at, summed as the game sums it.
float eyeDistance(float3 at)
{
    float3 d = scene::vfxEyePosition() - at;
    return sqrt((d.x * d.x + d.y * d.y) + d.z * d.z);
}

/// The parallax depth: Env Pom Height by 6 over a fifth of the eye's distance from @p world
/// (held to 7..20), by how far the surface turns from the eye ((1 - facing) * 2 + 0.5).
float depth(Interpolants i, float3 world)
{
    float3 v = i.viewPosition();
    float3 n = i.viewNormal();
    float3 eye = scene::vfxEyePosition();
    float3 toEye, normal;
    [ForceUnroll]
    for (uint axis = 0; axis < 3; axis++)
    {
        float4 row = scene::inverseViewRow(axis);
        toEye[axis] = (-row.w - mad(row.z, v.z, mad(row.y, v.y, row.x * v.x))) + eye[axis];
        normal[axis] = mad(row.z, n.z, mad(row.y, n.y, row.x * n.x));
    }
    float facing = dot(normal, rsqrt(dot(toEye, toEye)) * toEye);
    float turned = (1.0 - facing) * 2.0 + 0.5;
    return ((kDepthScale / clamp(eyeDistance(world) * kDistanceScale, kNearDistance, kFarDistance)) * turned) *
           mat(EnvPomHeight);
}

/// A ring's weight at cycle @p phase: faded in over Ring Blend Factor and out over its last
/// Ring Blend Factor, each smoothed.
float ringWeight(float phase)
{
    float fadeOut = saturate((phase - 1.0) / -mat(RingBlendFactor));
    float fadeIn = saturate(phase / mat(RingBlendFactor));
    float both = fadeOut * fadeIn;
    return ((3.0 - fadeIn * 2.0) * (3.0 - fadeOut * 2.0)) * (both * both);  // formula
}

/// The ring map at cycle @p phase: on its pair, scaled about the centre by its width and sunk
/// by @p height's parallax at @p parallaxDepth.
float ringRead(Interpolants i, float phase, float height, float parallaxDepth, float3 view, float inverse)
{
    float width = mat(EnvWaveWidth) * kRingWidth - (1.0 - phase) * kRingSpread;
    float2 uv = (1.0 - width) * 0.5 + width * vfxPair(i, D4_VFX_PAIR_ring);
    uv = shifted(uv, height * ((phase * kRingSink) * parallaxDepth), view, inverse);
    return sampleMap(vfx::portalRingMap, uv).x;
}

/// One ring at cycle @p phase, by its weight.
float ring(Interpolants i, float phase, float height, float parallaxDepth, float3 view, float inverse)
{
    return ringWeight(phase) * ringRead(i, phase, height, parallaxDepth, view, inverse);
}

/// The polar point of @p uv about the UV square's centre: the radius (x) and the turns (y).
float2 polar(float2 uv)
{
    float2 p = toSigned(uv);
    return float2(sqrt(p.y * p.y + p.x * p.x), angleTurns(p.y, p.x));
}

/// @p map read at @p uv with the gradients of @p at, its turns (v) folded seamless.
float4 polarRead(Texture2D<float4> map, SamplerState mapSampler, float2 at, float2 uv)
{
    float2 g = float2(at.x, seamlessTurns(at.y));
    return map.SampleGrad(mapSampler, uv, ddxCoarse(g), ddyCoarse(g));
}

/// A noise on the first UV set (polar where @p polarUv) through CBMatTex row @p row, moved by
/// @p amount's parallax.
float noiseRead(Interpolants i, Texture2D<float4> map, bool polarUv, uint row, float amount, float3 view, float inverse)
{
    float2 uv0 = VfxPortalLayout.uv0(i);
    float2 uv = matTexTransform(row, polarUv ? polar(uv0) : uv0);
    return polarRead(map, d4Sampler0, uv, shifted(uv, amount, view, inverse)).x;
}

/// The noises' centre mask at @p radius from the centre: 0 inside 0.2 less Polar UV Center Mask,
/// rising over a fifth.
float centerMask(float radius)
{
    return smoothCurve(saturate(((kCenterRadius - mat(PolarUVCenterMask)) + radius) * kCenterSharpness));
}

/// The two noises' alphas joined by Noise Blend Mode (else multiplied).
float noiseBlend(float first, float second)
{
    float mode = mat(NoiseBlendMode);
    if (mode == PortalNoiseBlend.Add)
        return first + second;
    if (mode == PortalNoiseBlend.Subtract)
        return first - second;
    if (mode == PortalNoiseBlend.SubtractFrom)
        return second - first;
    if (mode == PortalNoiseBlend.Screen)
        return (1.0 - first) * second + first;
    return first * second;
}

/// The rings' fade at the rim, from Ring Edge Taper inside the corner radius @p corner, and
/// at the centre, from Ring Inner Fade; sharpened tenfold and smoothed.
float rimFade(float corner)
{
    return smoothCurve(saturate((saturate((corner - 1.0) + mat(RingEdgeTaper)) + saturate(mat(RingInnerFade) - corner)) *
                                kRimSharpness));
}

/// The rings' gradient @p gradient laid over @p base by Ring Color Blend Mode, by its alpha
/// and the rings' @p rings (else added).
float3 ringColor(float3 base, float4 gradient, float rings)
{
    float k = gradient.w * rings;
    float mode = mat(RingColorBlendMode);
    if (mode == PortalRingBlend.Lerp)
        return (gradient.xyz - base) * k + base;
    if (mode == PortalRingBlend.Multiply)
        return (k * (gradient.xyz - 1.0) + 1.0) * base;
    if (mode == PortalRingBlend.Subtract)
        return base - k * gradient.xyz;
    return k * gradient.xyz + base;
}

/// The hell portal's height: its second map's inverse by 0.8 over 0.2, plus its first by 1.2;
/// the rings and the colour take two thirds of it, less half.
static const float kHellSunkWeight = 0.8;
static const float kHellSunkFloor = 0.2;
static const float kHellHeightWeight = 1.2;
static const float kHellHeightScale = 0.6666667; // 2 / 3
/// The hell portal's base ring: Env Wave Width's 0.6 about the centre, sunk by a fifteenth of
/// the height less a tenth.
static const float kBaseWidth = 0.6;
static const float kBaseHalfWidth = 0.3;
static const float kBaseSink = asfloat(0x3D888889u); // 1 / 15
static const float kBaseLift = -0.1;
/// The rings' fade toward the rim: whole inside 0.8 of the radius, eased by a third.
static const float kHellRimRadius = 0.8;
static const float kHellRimEase = asfloat(0x3EAAAAACu); // 1 / 3, rounded up
/// The colour's lift by the centre's falloff.
static const float kFalloffLift = 0.05;
/// The embers: sunk by 0.7 of the parallax depth over the second height's inverse, less it;
/// their mask moved by 0.3 of the view; the first noise's gain and bias, the second's; a tenth
/// of their masked product is kept.
static const float kEmberSink = 0.7;
static const float kEmberMaskShift = 0.3;
static const float kEmberGain1 = 15.3;
static const float kEmberBias1 = asfloat(0xBFE66667u); // -1.8, an ulp further
static const float kEmberGain2 = 1.75;
static const float kEmberBias2 = -0.55;
static const float kEmberStrength = 0.1;

/// A hell portal ring at cycle @p phase, by what is left of its cycle over 1 + twice the cycle.
float hellRing(Interpolants i, float phase, float height, float parallaxDepth, float3 view, float inverse)
{
    return ringRead(i, phase, height, parallaxDepth, view, inverse) * ((1.0 - phase) / (phase * 2.0 + 1.0));
}

/// The hell portal's rings' fade toward the rim at @p radius from the centre.
float hellRimFade(float radius)
{
    float inside = saturate(kHellRimRadius - radius);
    return inside / (1.0 - (1.0 - inside) * kHellRimEase);
}

/// The hell portal's embers: two noises over the screen, the first zoomed about its centre by
/// the eye's distance @p distance from the origin and scrolled by the clock, the second zoomed
/// half as much and scrolled along u; both sunk by @p amount's parallax (u back, v forward).
/// Their product is masked by the world dye mask's blue.
float embers(Interpolants i, float distance, float amount, float3 view, float inverse)
{
    float2 screen = scene::screenFromPixel(i.position().xy);
    float spread = distance * 0.175; // formula
    float2 uv1 = ((distance * 0.35 + 1.0) * screen + (0.5 - spread)) + scene::time() * 0.1; // formula
    float2 uv2 = screen * (spread + 0.5) + (0.25 - distance * 0.0875); // formula
    uv2.x = uv2.x + scene::time() * 0.05; // formula
    float first = sampleMap(vfx::portalEmberMap1, shifted(uv1, -amount, view, inverse)).x;
    float second = sampleMap(vfx::portalEmberMap2, shifted(uv2, -amount, view, inverse)).x;
    float2 maskUv = shifted(vfxPair(i, D4_VFX_PAIR_emberMask), -kEmberMaskShift, view, inverse);
    float masked = ((first * kEmberGain1 + kEmberBias1) * (second * kEmberGain2 + kEmberBias2)) *
                   sampleMap(worldDyeMask, maskUv).z;
    return saturate(masked) * kEmberStrength;
}

/// The hell portal topper: the hell portal's rings at a whole Env Wave Width, as the game folds
/// them; its base ring twice as strong and sunk a fifth as far.
static const float kTopperBaseWeight = 4.0;
static const float kTopperBaseOffset = asfloat(0x3E4CCCCCu); // 0.5 - 0.3, folded
static const float kTopperBaseSink = asfloat(0x3C5A740Eu); // 1 / 75
static const float kTopperBaseLift = -0.02;
static const float kTopperRingDrift = 0.1; // kRingSpread / 2
static const float kTopperRingOffset = asfloat(0x3DCCCCCCu); // (1 - 0.8) / 2, folded
/// Its embers sink 1.5 parallax depths, their mask a tenth of the view the other way; the mask
/// eased and held to a tenth.
static const float kTopperEmberDepth = -1.5;
static const float kTopperEmberMaskShift = asfloat(0x3DCCCCD0u); // 1 - 0.9
static const float kTopperEmberMaskEase = 0.8;
static const float kTopperEmberMaskFloor = 0.1;
static const float kTopperEmberBias1 = kEmberBias1;
/// The embers' zoom by the eye's distance: 0.09 for the first, half that for the second and
/// its centre, a quarter for the second's centre, each an ulp short as the game folds them.
static const float kTopperZoom = asfloat(0x3DB851EBu); // 0.09
static const float kTopperZoomHalf = asfloat(0x3D3851EBu); // 0.045
static const float kTopperZoomQuarter = asfloat(0x3CB851EBu); // 0.0225
/// Its colour's gain, and its alpha's by the colour.
static const float kTopperColorGain = 10.0;
static const float kTopperAlphaGain = 10.0;

/// A topper ring at cycle @p phase: ringRead at a whole width, by hellRing's weight.
float topperRing(Interpolants i, float phase, float height, float parallaxDepth, float3 view, float inverse)
{
    float left = 1.0 - phase;
    float width = kRingWidth - left * kRingSpread;
    float2 uv = width * vfxPair(i, D4_VFX_PAIR_ring) + (left * kTopperRingDrift + kTopperRingOffset);
    uv = shifted(uv, height * ((phase * kRingSink) * parallaxDepth), view, inverse);
    return sampleMap(vfx::portalRingMap, uv).x * (left / (phase * 2.0 + 1.0));
}

/// The topper's embers: the hell portal's two screen noises, zoomed less by the eye's distance
/// @p distance from the origin, lifted by the height's @p lift, the second scrolled along u and
/// back along v; sunk by @p sink of the parallax depth @p parallaxDepth. Their product is masked
/// by the world dye mask's blue's inverse, eased.
float topperEmbers(Interpolants i, float distance, float lift, float sink, float parallaxDepth, float3 view, float inverse)
{
    float2 screen = scene::screenFromPixel(i.position().xy);
    float zoom1 = distance * kTopperZoom + 1.0;
    float center1 = 0.5 - distance * kTopperZoomHalf;
    float zoom2 = distance * kTopperZoomHalf + 0.5;
    float center2 = 0.25 - distance * kTopperZoomQuarter; // formula
    float scroll1 = scene::time() * 0.1; // formula
    float scroll2 = scene::time() * 0.05; // formula
    float deep = parallaxDepth * kTopperEmberDepth;
    float sunk = deep * sink;
    float2 uv1 = float2(((((zoom1 * screen.x + center1) + scroll1) + lift) + ((view.x * sink) * deep) * inverse),
                        ((((zoom1 * screen.y + center1) + scroll1) + lift) - (sunk * view.y) * inverse));
    float2 uv2 = float2(((((screen.x * zoom2 + center2) + scroll2) + lift) + (sunk * view.x) * inverse),
                        ((lift + ((screen.y * zoom2 + center2) - scroll2)) - (sunk * view.y) * inverse));
    float2 maskUv = vfxPair(i, D4_VFX_PAIR_emberMask);
    maskUv = float2(maskUv.x - (view.x * kTopperEmberMaskShift) * inverse, (view.y * kTopperEmberMaskShift) * inverse + maskUv.y);
    float mask = clamp(powExp2(1.0 - sampleMap(worldDyeMask, maskUv).z, kTopperEmberMaskEase), kTopperEmberMaskFloor, 1.0);
    float first = sampleMap(vfx::portalEmberMap1, uv1).x;
    float second = sampleMap(vfx::portalEmberMap2, uv2).x;
    return saturate(((first * kEmberGain1 + kTopperEmberBias1) * (second * kEmberGain2 + kEmberBias2)) * mask) * kEmberStrength;
}
} // namespace diablo4::portal

/// `vfx_actor_uber_portal`: the skinned actor's values, its dissolve moved by distortion @p D.
public struct VfxActorPortal<D : IVfxDistortion> : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float3 values = VfxActorSkinned.values(i);
        float2 offset = D.offset<VfxActorSkinned>(i, values);
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float parallaxDepth = portal::depth(i, VfxPortalLayout.world(i));
        float clock = scene::time() * mat(EnvWaveWidth);
        float3 view = tangentView(-i.viewPosition(), i);
        float inverse = rsqrt(dot(view, view));
        float height = mat(ParallaxIntensity) * (sampleMap(vfx::portalHeightMap2, vfxPair(i, D4_VFX_PAIR_height2)).x +
                                                 sampleMap(vfx::portalHeightMap1, vfxPair(i, D4_VFX_PAIR_height1)).x) - 0.5;
        float rings = saturate((portal::ring(i, frac(clock + portal::kRingLead1), height, parallaxDepth, view, inverse) +
                                portal::ring(i, frac(clock + portal::kRingLead2), height, parallaxDepth, view, inverse)) +
                               portal::ring(i, frac(clock), height, parallaxDepth, view, inverse));

        float2 uv0 = VfxPortalLayout.uv0(i);
        float2 centered = uv0 - 0.5;
        float radius = sqrt(centered.y * centered.y + centered.x * centered.x);
        float center = portal::centerMask(radius);
        float noise2 = portal::noiseRead(i, vfx::noiseMap2, matOn(Noise2UsePolarUV), D4_MATTEX_PORTAL_NOISE2,
                                         mat(Noise2ParallaxIntensity) * height, view, inverse);
        float noise1 = portal::noiseRead(i, vfx::noiseMap1, matOn(Noise1UsePolarUV), D4_MATTEX_PORTAL_NOISE1,
                                         mat(Noise1ParallaxIntensity) * height, view, inverse);
        float noise = saturate(portal::noiseBlend(towardOne(noise1, mat(Noise1AlphaLerpToWhite) * center),
                                                  towardOne(noise2, center * mat(Noise2AlphaLerpToWhite)))) *
                      mat(AlphaNoiseMultiplier);
        float ringAlpha = saturate(mat(RingOpacity) * (rings - portal::rimFade(radius * portal::kCornerScale)));

        float2 colorUv = portal::shifted(vfxPair(i, D4_VFX_PAIR_color), height * (parallaxDepth * portal::kColorSink), view, inverse);
        float3 color = sampleMapWith(vfx::colorMap, portalColorSampler, colorUv).xyz * mat(ColorIntensity1);
        float3 noiseColor = sampleMapWith(vfx::portalNoiseGradientMap, rampSampler, float2(noise, mat(ColorGradientV))).xyz;
        float4 ringGradient = sampleMapWith(vfx::portalRingGradientMap, rampSampler, float2(ringAlpha, mat(ColorGradientV)));
        color = portal::ringColor(saturate(noiseColor + color), ringGradient, ringAlpha);
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);

        float shapeSet = mat(ZSwitchUVsetsAlpha1);
        float2 shapeUv = shapeSet == UvSet.First ? uv0 : shapeSet == UvSet.Second ? VfxPortalLayout.uv1(i) : float2(0.0, 0.0);
        shapeUv = matTexTransform(D4_MATTEX_PORTAL_SHAPE, matOn(Alpha1UsePolarUV) ? portal::polar(shapeUv) : shapeUv);
        float shape = portal::polarRead(vfx::shapeMap, vfxNoiseSampler, shapeUv, shapeUv).x *
                      (mat(Noise1AlphaContribution) * (noise - 1.0) + 1.0);
        float2 dissolveUv = D.move(vfxPair(i, D4_VFX_PAIR_dissolve), offset, mat(UVDistortionDissolveStrength));
        float dissolve = vfx::uberDissolve((mat(AlphaDissolve) * VfxLayout.dissolveAmount(i)) * vfxBlendSoftness(gap),
                                           sampleMapWith(vfx::dissolveMap, vfxNoiseSampler, dissolveUv).x);
        float shaped = shape * dissolve;
        float exposure = viewExposure();
        float alpha = vfxBlendAlpha(i, shaped, gap, exposure);
        float intersection = smoothScaled(saturate(1.0 - forward::softFade(gap, mat(IntersectHighlightWidth))),
                                          mat(IntersectHighlightIntensity));
        float glow = intersection + sampleMapWith(emissiveMaskMap, vfxNoiseSampler, vfxPair(i, D4_VFX_PAIR_mask)).x * noise;
        return float4(VfxBlendFogPlain.apply(i, vfxBlendColor(recolored, shaped, glow, exposure)), alpha);
    }
};

/// `vfx_actor_unique_hellPortal`: the base ring and three scrolling rings, faded toward the rim,
/// over the colour map sunk by the height and lifted by the centre's falloff, plus the embers;
/// the alpha the shape's; the glow noise 1 by the falloff and the emissive mask, and the edge.
public struct VfxActorHellPortal : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float parallaxDepth = portal::depth(i, VfxHellPortalLayout.world(i));
        float3 view = tangentView(-i.viewPosition(), i);
        float inverse = rsqrt(dot(view, view));
        float sunk = 1.0 - sampleMap(vfx::portalHeightMap2, vfxPair(i, D4_VFX_PAIR_height2)).x;
        float raised = (sunk * portal::kHellSunkWeight + portal::kHellSunkFloor) +
                       sampleMap(vfx::portalHeightMap1, vfxPair(i, D4_VFX_PAIR_height1)).x * portal::kHellHeightWeight;
        float height = raised * portal::kHellHeightScale - 0.5;

        float wave = mat(EnvWaveWidth);
        float2 baseUv = (wave * portal::kBaseWidth) * vfxPair(i, D4_VFX_PAIR_ring) + (0.5 - wave * portal::kBaseHalfWidth);
        baseUv = portal::shifted(baseUv, raised * portal::kBaseSink + portal::kBaseLift, view, inverse);
        float clock = scene::time() * mat(FlowSpeed);
        float rings = sampleMap(vfx::portalRingMap, baseUv).x * 2.0;
        rings = rings + portal::hellRing(i, frac(clock), height, parallaxDepth, view, inverse);
        rings = rings + portal::hellRing(i, frac(wave * portal::kRingLead2 + clock), height, parallaxDepth, view, inverse);
        rings = rings + portal::hellRing(i, frac(wave * portal::kRingLead1 + clock), height, parallaxDepth, view, inverse);
        float2 centered = VfxPortalLayout.uv0(i) - 0.5;
        float rimFade = portal::hellRimFade(sqrt(centered.y * centered.y + centered.x * centered.x));

        float falloff = powExp2(sampleMap(vfx::noiseMap2, vfxPair(i, D4_VFX_PAIR_noise2)).x, mat(CenterFalloffPower));
        float2 colorUv = portal::shifted(vfxPair(i, D4_VFX_PAIR_color), height * (parallaxDepth * portal::kColorSink), view, inverse);
        float3 color = saturate(sampleMapWith(vfx::colorMap, vfxNoiseSampler, colorUv).xyz + falloff * portal::kFalloffLift);
        float emberSink = parallaxDepth * (sunk * portal::kEmberSink - portal::kEmberSink);
        color = (color + portal::embers(i, portal::eyeDistance(VfxHellPortalLayout.origin(i)), emberSink, view, inverse)) +
                saturate(mat(ColorIntensity1) * rings) * rimFade;
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);

        float shape = sampleMapWith(vfx::shapeMap, vfxNoiseSampler, vfxPair(i, D4_VFX_PAIR_shape)).x;
        float exposure = viewExposure();
        float alpha = vfxBlendAlpha(i, shape, gap, exposure);
        float glow = (sampleMap(vfx::noiseMap1, vfxPair(i, D4_VFX_PAIR_noise1)).x * falloff) *
                     sampleMapWith(emissiveMaskMap, emissiveMaskSampler, vfxPair(i, D4_VFX_PAIR_mask)).x;
        return float4(VfxBlendFogPlain.apply(i, vfx::edgeLitColor(recolored, shape, glow, exposure, gap)), alpha);
    }
};

/// `IGC_BLB_vfx_actor_unique_hellPortal_topper`: the hell portal's base ring and three scrolling
/// rings, plus its embers, as one grey; the colour that grey's, tenfold, through a gradient at
/// its index map; the alpha the shape's by the grey tenfold; no glow.
public struct VfxActorHellPortalTopper : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float parallaxDepth = portal::depth(i, VfxPortalTopperLayout.world(i));
        float3 view = tangentView(-i.viewPosition(), i);
        float inverse = rsqrt(dot(view, view));
        float sunk = 1.0 - sampleMap(vfx::portalHeightMap2, vfxPair(i, D4_VFX_PAIR_height2)).x;
        float raised = (sunk * portal::kHellSunkWeight + portal::kHellSunkFloor) +
                       sampleMap(vfx::portalHeightMap1, vfxPair(i, D4_VFX_PAIR_height1)).x * portal::kHellHeightWeight;
        float lift = raised * portal::kHellHeightScale;
        float height = lift - 0.5;

        float2 baseUv = vfxPair(i, D4_VFX_PAIR_ring) * portal::kBaseWidth + portal::kTopperBaseOffset;
        baseUv = portal::shifted(baseUv, raised * portal::kTopperBaseSink + portal::kTopperBaseLift, view, inverse);
        float clock = scene::time() * mat(FlowSpeed);
        float rings = sampleMap(vfx::portalRingMap, baseUv).x * portal::kTopperBaseWeight;
        rings = rings + portal::topperRing(i, frac(clock), height, parallaxDepth, view, inverse);
        rings = rings + portal::topperRing(i, frac(clock + portal::kRingLead2), height, parallaxDepth, view, inverse);
        rings = rings + portal::topperRing(i, frac(clock + portal::kRingLead1), height, parallaxDepth, view, inverse);
        float emberSink = sunk * portal::kEmberSink - portal::kEmberSink;
        float grey = saturate(rings * mat(ColorIntensity1)) +
                     portal::topperEmbers(i, portal::eyeDistance(VfxPortalTopperLayout.origin(i)), lift, emberSink, parallaxDepth,
                                          view, inverse);
        float3 color = float3(grey, grey, grey);
        color = matOn(UseVertexColor) ? color * i.color0().xyz : color;
        float3 recolored = vfxRecolor<VfxActorSkinned>(color * mat(ColorGlobalTint).xyz);

        float shape = sampleMapWith(vfx::shapeMap, vfxNoiseSampler, vfxPair(i, D4_VFX_PAIR_shape)).x;
        float exposure = viewExposure();
        float alpha = vfxBlendAlpha(i, shape, gap, exposure) * saturate(grey * portal::kTopperAlphaGain);
        float index = sampleMapWith(vfx::portalTopperIndexMap, portalIndexSampler, vfxPair(i, D4_VFX_PAIR_index)).x;
        float3 gradient = sampleMapWith(vfx::gradientMap, vfxNoiseSampler, float2(index, 1.0)).xyz;
        float3 lit = (vfx::wetColor(recolored, vfx::darkenedSea(shape), exposure) * portal::kTopperColorGain) * gradient;
        return float4(VfxBlendFogPlain.apply(i, lit), alpha);
    }
};
