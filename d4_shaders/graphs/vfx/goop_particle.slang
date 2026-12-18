// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The hollow's goop particles (`vfx_hollow_goop_liquid_proc_particle` and
// `vfx_hollow_goop_puddle_proc_particle`, V4): a blob of goop drawn on a particle's quad
// into the G-buffer. The quad's centred corner is read in polar form, a noise scrolled
// around it deforms the rim, ripples run out from the middle, and the normal is the rim's
// slope turned about the blob, as the goop rope's tube (graphs/vfx/goop.slang) builds it.
// Their root is roots/vfx/particle_gbuffer_ps.slang.

#include "prelude.slangh"

/// The goop's roughness.
static const float kGoopBlobRoughness = 0.3;
/// The rim noise's fine octave: four times the coarse one, its inverse to the fifth.
static const float kGoopFineScale = 4.0;
static const float kGoopFinePower = 5.0;
/// The deform fades in over the blob's first tenth of radius.
static const float kGoopDeformFadeIn = 10.0;
/// Shape Tension Size sharpens the dissolve's edge by up to 20.
static const float kGoopTensionRange = 19.0;
/// The tilt: the dissolve's edge by -pi / 10, a ripple's trough by pi / 4.
static const float kGoopDissolveTilt = -0.31415927;
static const float kGoopTroughTilt = 0.7853982;
/// The ripples' and the dissolve's soft edge come in with the aux alpha to the third.
static const float kGoopAlphaPower = 3.0;

/// The liquid: the record's UV scrolled through the distortion map by the deform's base
/// speed; the corner's detail UV 0.4 of the quad, scrolled 0.15 of the speed.
static const float2 kLiquidDistortionRate = float2(0.15, 0.045);
static const float kLiquidDetailScale = 0.4;
static const float kLiquidDistortionScale = 0.1;
/// The depth map's second read: the distortion by 3, the detail UV by 1.3, scrolled back.
static const float kLiquidDeepDistortion = 3.0;
static const float kLiquidDeepScale = 1.3;
static const float2 kLiquidDeepRate = float2(0.1, 0.075);
/// The depth map raises the shine to 1 past 1/10 of 1 + the spread's 2.
static const float kLiquidShineFloor = 10.0;
static const float kLiquidShineScale = 5.0;
/// The surface glow reads the distortion map scaled to +-0.1.
static const float kLiquidGlowScale = 0.2;
static const float kLiquidGlowOffset = -0.1;
/// The deep map lights the body by 3 over a floor, and the gradient's scroll and row.
static const float kLiquidDeepBody = 3.0;
static const float kLiquidDeepFloor = 0.3;
static const float kLiquidGradientRate = 0.1;
static const float kLiquidGradientRow = 0.5;
/// The aux alpha's power on the body's colour.
static const float kLiquidIntensityPower = 4.0;
/// The soft dissolve: its edge from 1 + half the aux alpha, over (0.49 + Hollow Goop Edge
/// Alpha Falloff) of it less half of it, plus 1 - 0.99 (by its bits).
static const float kLiquidSoftBase = 0.49;
static const float kLiquidSoftFloor = asfloat(0x3C23D700u);
/// The fade-in: smoothstep(1 - 1.1 a, 1.05 - 1.05 a, 0) of the aux alpha a to the 0.6.
static const float kLiquidFadePower = 0.6;
static const float kLiquidFadeLow = 1.1;
static const float kLiquidFadeHigh = 1.05;

/// The puddle: its warp's clock runs 10 seconds a seed, its map scrolls by (-0.034, 0.135)
/// of it, and its two lanes blend by a pulse of half the time's sine at twice the rate.
static const float kPuddleSeedTime = 10.0;
static const float2 kPuddleWarpRate = float2(0.034, 0.135);
static const float kPuddlePulseRate = 2.0;
/// The warp's spiral winds 4 radians a turn.
static const float kPuddleSpiral = 4.0;
/// The body: the rim² by 5; the fresnel's glow map³ by 10; the colour's aux alpha⁵.
static const float kPuddleBodyScale = 5.0;
static const float kPuddleGlowPower = 3.0;
static const float kPuddleGlowScale = 10.0;
static const float kPuddleColorPower = 5.0;

/// What both goop particles' vertex programs write besides the corner and the values.
public struct GoopParticleLayout
{
    [ForceInline] public static float3 viewPosition(Interpolants i) { return i.texcoord0().xyz; }
    /// The aux alpha (the record's COLOR1.w): the dissolve's.
    [ForceInline] public static float auxAlpha(Interpolants i) { return i.texcoord2().w; }

    /// A tangent-space @p normal in view space: TEXCOORD2 the normal, TEXCOORD3 the tangent
    /// (w the bitangent's sign).
    public static float3 toView(float3 normal, Interpolants i)
    {
        float4 tangent = i.texcoord3();
        float3 viewNormal = i.texcoord2().xyz;
        float3 bitangent = cross(viewNormal, tangent.xyz) * tangent.w;
        return mul(normal, float3x3(tangent.xyz, bitangent, viewNormal));
    }
};

/// The liquid's: the record's UV, the corner (0..1, v down), the flat values (the record's
/// TEXCOORD10: x the glow, w the seed) and the world phase (the draw's distance from the
/// origin by Shape Deform World Speed).
public struct GoopLiquidLayout
{
    [ForceInline] public static float2 uv(Interpolants i) { return i.texcoord7().xy; }
    [ForceInline] public static float2 corner(Interpolants i) { return i.texcoord8().xy; }
    [ForceInline] public static float4 values(Interpolants i) { return i.texcoord9(); }
    [ForceInline] public static float worldPhase(Interpolants i) { return i.texcoord10().x; }
};

/// The puddle's: the corner, the flat values, then the world phase with the corner's world
/// point beside it.
public struct GoopPuddleLayout
{
    [ForceInline] public static float2 corner(Interpolants i) { return i.texcoord7().xy; }
    [ForceInline] public static float4 values(Interpolants i) { return i.texcoord8(); }
    [ForceInline] public static float worldPhase(Interpolants i) { return i.texcoord9().x; }
    [ForceInline] public static float3 worldPosition(Interpolants i) { return i.texcoord9().yzw; }
};

/// How a goop particle's ripples shape it: the profile Ripple UV Effect squashes its UVs by,
/// and the ripple's lift of the tilt. @p crest peaks half way up a ripple's rise; @p wave is
/// the ripple's cosine front with its tail.
public interface IGoopRipple
{
    static float profile(float rim, float crest, float wave);
    static float lift(float rim, float crest);
}

public struct GoopLiquidRipple : IGoopRipple
{
    public static float profile(float rim, float crest, float wave) { return wave * rim; }
    public static float lift(float rim, float crest) { return (rim * mat(RippleDepth)) * crest; }
};

/// The puddle's crest is its profile, which the depth lifts.
public struct GoopPuddleRipple : IGoopRipple
{
    public static float profile(float rim, float crest, float wave) { return crest * rim; }
    public static float lift(float rim, float crest) { return (crest * rim) * mat(RippleDepth); }
};

/// The blob: how far a corner lies from the middle, where the deformed rim is, and the
/// frame its normal turns by.
public struct GoopBlob
{
    public float radius;
    /// The rim's radius, the noise's deform under it, and the radius pushed out past it.
    public float edge, deform, spread;
    /// 1 - spread, and the rim over the border (Shape Border, by the aux alpha³).
    public float rim, rimEdge;
    /// The ripples' profile, and 1 where Ripple Amount is 1 or more.
    public float ripple, hasRipple;
    /// 0 outside the rim.
    public float inside;
    /// The rim's normal, turned down by the tilt and about the blob by the angle.
    public float3 axis;
};

/// The 1 - |2 (t - 0.5)| triangle the ripples and the dissolve peak by.
float goopPeak(float t) { return 1.0 - abs((t - 0.5) * 2.0); }

/// The blob at the centred corner (@p x, @p y, -1..1, y up); @p bottom is the corner's
/// lower half (1 at the quad's foot), which Affected By Direction weighs the deform by.
GoopBlob goopBlob<R : IGoopRipple>(float x, float y, float bottom, float seed, float worldPhase, float auxAlpha)
{
    GoopBlob b;
    b.radius = sqrt(x * x + y * y);
    float angle = angleTurns(y, x);
    float along = frac(((seed + worldPhase) + mat(ShapeDeformOffset) * y) + mat(ShapeDeformTime) * mat(ShapeDeformBaseSpeed));

    // The rim's noise (97) around the blob: a coarse octave over the fine one's inverse⁵,
    // which Secondary Noise Input scales.
    float bottom2 = bottom * bottom;
    float3 fine = sampleMapWith(vfx::noiseMap1, vfxNoiseSampler,
                                float2(angle * kGoopFineScale, along * kGoopFineScale + seed)).xyz;
    float secondary = matOn(AffectedByDirection) ? mat(SecondaryNoiseInput) * bottom2 : mat(SecondaryNoiseInput);
    float3 coarse = sampleMapWith(vfx::noiseMap1, vfxNoiseSampler, float2(angle, along)).xyz;
    float3 noise = saturate(coarse + powExp2(1.0 - fine, kGoopFinePower) * secondary);

    float clock = matOn(ShapeDeformTimeIsShapeDeformTimeSpeed) ? scene::time() * mat(ShapeDeformTime) : mat(ShapeDeformTime);
    float border = matOn(AlphaParticle2ControlsOnlyDissolve) ? mat(ShapeBorder)
                                                             : mat(ShapeBorder) * powExp2(auxAlpha, kGoopAlphaPower);
    float deformBy = matOn(AffectedByDirection) ? mat(ShapeDeform) * bottom2 : mat(ShapeDeform);
    b.deform = ((1.0 - mat(ShapeSizeThreshold)) * deformBy) * saturate(b.radius * kGoopDeformFadeIn);
    b.edge = b.deform * noise.x + mat(ShapeSizeThreshold);
    float ratio = b.radius / b.edge;
    b.spread = (ratio * ratio) * (ratio - b.radius) + b.radius;
    b.rim = 1.0 - b.spread;

    // The ripples: a phase run out by Ripple Amount and in by Ripple Speed's clock, rising
    // over Ripple Size of it and falling over the rest.
    float phase = frac((1.0 - b.rim * b.rim) * mat(RippleAmount) - clock * mat(RippleSpeed));
    float rise = saturate(phase / mat(RippleSize));
    float fall = saturate((1.0 - phase) / (1.0 - mat(RippleSize)));
    float risen = 1.0 - ceil(1.0 - rise);
    float wave = risen * (1.0 - fall) + (cos(rise * kPi) + 1.0) * 0.5;
    float crest = goopPeak(rise);

    // The dissolve's edge: the spread over what the border leaves of the edge, sharpened by
    // the tension.
    float tension = (1.0 - mat(ShapeTensionSize)) * kGoopTensionRange + 1.0;
    float dissolve = saturate((1.0 - saturate(b.spread / (1.0 - border / b.edge))) * tension);
    b.rimEdge = saturate((b.rim * b.edge) / border);
    b.hasRipple = saturate(floor(mat(RippleAmount)));
    b.ripple = R.profile(b.rim, crest, wave);
    float tilt = ((mat(RippleDepth) * kGoopDissolveTilt) * goopPeak(dissolve) -
                  ((((mat(RippleDepth) * kGoopTroughTilt) * b.rim) * risen) * goopPeak(fall)) * b.hasRipple) +
                 (R.lift(b.rim, crest) * b.hasRipple - b.rimEdge) * kHalfPi;
    b.inside = b.radius > b.edge ? 0.0 : 1.0;

    // The frame: the noise's slope along the rim, as the goop rope's tube takes it.
    float slopeBase = noise.x - noise.y;
    float mid = ((noise.z - noise.x) - slopeBase) * 0.5 + slopeBase;
    float3 rimTangent = normalize(float3(vfx::kTubeSlope, mid * b.deform, 0.0));
    float3 rimNormal = normalize(float3(-rimTangent.y, rimTangent.x, 0.0));
    float spin = (angle + vfx::kTubeQuarterTurn) * -kTwoPi;
    float tiltY = mad(rimNormal.y, cos(tilt), 0.0);
    b.axis = float3(mad(tiltY, sin(spin), cos(spin) * rimNormal.x),
                    mad(tiltY, cos(spin), -(rimNormal.x * sin(spin))), mad(rimNormal.y, -sin(tilt), 0.0));
    return b;
}

/// What Surface Elasticity and the ripples squash the detail UV by toward the rim.
float goopSquash(GoopBlob b)
{
    return ((1.0 - mat(SurfaceElasticity)) * (1.0 - b.edge) + b.edge) + (b.ripple * mat(RippleUVEffect)) * b.hasRipple;
}

/// The detail normal (47) turned up by @p up: toward the axis as up goes to 1.
float3 goopDetail(float2 texel, float up)
{
    float3 raw = unpackNormal(texel);
    return normalize(float3((1.0 - up) * raw.x, (1.0 - up) * raw.y, up + raw.z));
}

/// The detail normal @p d laid on the frame whose normal is @p axis, as the goop rope turns
/// its detail about the tube.
float3 goopTurn(float3 axis, float3 d)
{
    float3 t = normalize(float3(0.0, axis.z, -axis.y));
    float3 b = float3(t.y * axis.z - t.z * axis.y, t.z * axis.x, -(axis.x * t.y));
    float invLenB = rsqrt(dot(b, b));
    return float3(mad(d.z, axis.x, (invLenB * d.x) * b.x),
                  mad(d.z, axis.y, mad(d.y, t.y, (invLenB * d.x) * b.y)),
                  mad(d.z, axis.z, mad(d.y, t.z, (d.x * b.z) * invLenB)));
}

/// The goop's colour finished as the rope's is: saturation and intensity, the armour dye's
/// first colour, the damage ramp, and a hostile player's tint.
float3 goopFinish(float3 color) { return vfxHostileTint(vfx::uberRecolorFirstDye(color)); }

/// The liquid blob: the record's UV through the distortion map (105) moves its detail and
/// lights its surface glow (99); the depth map (108) twice shines its body, and the
/// gradient (89) along the view's facing colours its fresnel.
public struct GoopLiquidParticle : IVfxParticleGBufferGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float2 corner = GoopLiquidLayout.corner(i);
        float4 values = GoopLiquidLayout.values(i);
        float auxAlpha = GoopParticleLayout.auxAlpha(i);
        float x0 = corner.x - 0.5;
        GoopBlob blob = goopBlob<GoopLiquidRipple>(x0 * 2.0, (0.5 - corner.y) * 2.0, saturate((1.0 - corner.y) * 2.0),
                                                   values.w, GoopLiquidLayout.worldPhase(i), auxAlpha);

        float scroll = scene::time() * mat(ShapeDeformBaseSpeed);
        float2 uv = GoopLiquidLayout.uv(i);
        float2 distort = sampleMap(vfx::distortionMap1, float2(uv.x - scroll * kLiquidDistortionRate.x,
                                                               scroll * kLiquidDistortionRate.y + uv.y)).xy;
        float squash = goopSquash(blob);
        float u = (x0 * kLiquidDetailScale) / squash;
        float v = ((corner.y - 0.5) * kLiquidDetailScale) / squash;
        float amount = mat(ShapeDistortionAmount) * kLiquidDistortionScale;
        float dx = amount * toSigned(distort.x), dy = amount * toSigned(distort.y);
        float2 detailUv = float2((u + (mat(ShapeDeformBaseSpeed) * kLiquidDistortionRate.x) * scene::time()) + dx, dy + v);
        float up = saturate(powExp2(1.0 - blob.rimEdge, vfx::kTubeDetailUpPower) + mat(DetailNormalUPContribution));
        float3 normal = GoopParticleLayout.toView(goopTurn(blob.axis, goopDetail(sampleMap(vfx::normalMap, detailUv).xy, up)), i);

        // The shine: the depth map past a floor the spread raises, by the aux alpha or by
        // Hollow Goop Color Intensity 2 where the aux alpha only dissolves.
        float depth = sampleMap(vfx::depthMap, detailUv).x;
        float spread2 = blob.spread * 2.0;
        float shineByAlpha = saturate(floor(depth * (spread2 * (1.0 - auxAlpha) + kLiquidShineFloor)));
        float shineByIntensity = saturate(floor(depth * ((1.0 - mat(HollowGoopColorIntensity2)) * spread2 + kLiquidShineFloor)));
        float2 deepUv = float2((dx * kLiquidDeepDistortion + u * kLiquidDeepScale) - scroll * kLiquidDeepRate.x,
                               (dy * kLiquidDeepDistortion + v * kLiquidDeepScale) - scroll * kLiquidDeepRate.y);
        float deep = sampleMap(vfx::depthMap, deepUv).x;
        float facing = dot(normal, normalize(-GoopParticleLayout.viewPosition(i)));
        bool onlyDissolve = matOn(AlphaParticle2ControlsOnlyDissolve);
        float shine = saturate((depth * kLiquidShineScale) * (onlyDissolve ? shineByIntensity : shineByAlpha));
        float glow = sampleMap(vfx::surfaceGlowMap, distort * kLiquidGlowScale + kLiquidGlowOffset).x;
        float intensity = onlyDissolve ? mat(HollowGoopColorIntensity2) : auxAlpha;
        float body = ((blob.rim * blob.rim) * shine) * saturate(deep * kLiquidDeepBody + kLiquidDeepFloor);
        float grazing = 1.0 - abs(facing);
        float fresnel = (powExp2(grazing, mat(FresnelPower)) * mat(FresnelStrength)) * saturate(shine + grazing * 2.0);
        float3 gradient = sampleMap(vfx::gradientMap, float2((facing + glow) - scene::time() * kLiquidGradientRate,
                                                             kLiquidGradientRow)).xyz;

        float3 color = (mat(Color2).xyz - mat(Color).xyz) * (saturate(powExp2(intensity, kLiquidIntensityPower)) * body) +
                       mat(Color).xyz;
        color = (gradient - color) * fresnel + color;
        color = (mat(ColorGlobalTint).xyz * i.color0().xyz) * color;

        float exposure = viewExposure();
        float emission = ((body * values.x) * intensity) * mat(EmissiveMultiplier);
        emission = matOn(ExposureCompensationEnabled) ? emission / exposure : emission;

        // The alpha: the shape's dissolve, hard or soft, then the aux alpha's fade-in.
        float level = saturate(1.0 - (blob.spread * 0.5) * shineByAlpha) +
                      ((1.0 - mat(DetailSurfaceOverShape)) * auxAlpha - mat(DetailSurfaceOverShape));
        float halfAlpha = auxAlpha * 0.5;
        float soft = smoothCurve(saturate((level - (halfAlpha + 1.0)) /
                                          ((kLiquidSoftFloor - halfAlpha) + (mat(HollowGoopEdgeAlphaFalloff) + kLiquidSoftBase) * auxAlpha)));
        bool softEdges = matOn(HollowGoopDissolveSoftEdges);
        float shaped = saturate(softEdges ? soft : floor(level)) * blob.inside;
        float fadeIn = min(max(powExp2(auxAlpha, kLiquidFadePower), 0.0), 1.0);
        float low = 1.0 - fadeIn * kLiquidFadeLow;
        float t = saturate(-low / ((kLiquidFadeHigh - fadeIn * kLiquidFadeHigh) - low));

        Surface s;
        s.albedo = goopFinish(color);
        s.roughness = kGoopBlobRoughness;
        s.metal = 0.0;
        s.ao = 1.0;
        s.normal = normal;
        s.emission = emission * mat(RemotePlayerAlphaFadeValue);
        s.coverage = 1.0;
        s.alpha = softEdges ? smoothScaled(t, shaped) : shaped;
        return s;
    }
};

/// The puddle blob: its rim warped by a map (10), a flow normal (47) turned about the
/// quad's centre and, by Normal Overlay, a second one scrolled by the corner's view-space
/// point laid over it; the depth map (108) and the surface glow (99) there light it.
public struct GoopPuddleParticle : IVfxParticleGBufferGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float2 corner = GoopPuddleLayout.corner(i);
        float4 values = GoopPuddleLayout.values(i);
        float auxAlpha = GoopParticleLayout.auxAlpha(i);

        // The warp: the map's lanes blended by the pulse push the corner along a spiral,
        // fading toward the quad's sides.
        float clock = scene::time() + values.w * kPuddleSeedTime;
        float x0 = corner.x - 0.5, y0 = corner.y - 0.5;
        float2 warpUv = float2(mat(ShapeDistortionScale) * x0 - clock * kPuddleWarpRate.x,
                               mat(ShapeDistortionScale) * y0 + clock * kPuddleWarpRate.y);
        float pulse = mad(sin(scene::time() * kPuddlePulseRate), 0.5, 1.0);
        float2 warpMap = sampleMap(vfx::rimWarpMap, warpUv).xy;
        float warp = (mat(ShapeDistortionAmount) * 2.0) * ((warpMap.x - 0.5) + (warpMap.y - warpMap.x) * pulse);
        float x = x0 * 2.0, y = (0.5 - corner.y) * 2.0;
        float turn = atan2(y, x) * kPuddleSpiral + scene::time();
        float wx = x - ((warp * cos(turn)) * (1.0 - abs(x))) * (1.0 - abs(y));
        float wy = y - ((warp * sin(turn)) * (1.0 - abs(x))) * (1.0 - abs(y));
        GoopBlob blob = goopBlob<GoopPuddleRipple>(wx, wy, saturate((1.0 - corner.y) * 2.0), values.w,
                                                   GoopPuddleLayout.worldPhase(i), auxAlpha);

        float squash = goopSquash(blob);
        float sx = mat(DetailSurfaceScale) * x0;
        float sy = (mat(DetailSurfaceScale) * y0) / squash;
        float up = saturate((powExp2(1.0 - blob.rimEdge, vfx::kTubeDetailUpPower) + mat(DetailNormalUPContribution)) +
                            powExp2(blob.rim, vfx::kTubeDetailUpPower));
        float2 flowUv = float2(scene::time() * mat(Normal2USpeed) + sx, sy + scene::time() * mat(Normal2VSpeed));
        float2 planar = mul((float3x3)scene::view(), GoopPuddleLayout.worldPosition(i)).xy;
        float2 overlayUv = float2(mat(Normal1VSpeed) * planar.x + sx, sy - mat(Normal1VSpeed) * planar.y);

        // The flow normal turned by the corner's U, laid on the blob; the overlay laid on that.
        float3 flow = goopDetail(sampleMap(vfx::normalMap, flowUv).xy, up);
        float spinUv = (x0 * kTwoPi) * mat(DetailSurfaceScale);
        float sn = sin(spinUv), cs = cos(spinUv);
        float3 normalTs = goopTurn(blob.axis, float3(mad(flow.y, sn, flow.x * cs), mad(flow.y, cs, -(sn * flow.x)), flow.z));
        float3 overlayRaw = unpackNormal(sampleMap(vfx::normalMap, overlayUv).xy);
        float3 overlay = normalize(float3(overlayRaw.x * (1.0 - up), overlayRaw.y * (1.0 - up), overlayRaw.z + up));
        normalTs = matOn(NormalOverlay) ? goopTurn(normalTs, overlay) : normalTs;
        float3 normal = GoopParticleLayout.toView(normalTs, i);

        float facing = abs(dot(normal, normalize(-GoopParticleLayout.viewPosition(i))));
        float glow = sampleMap(vfx::surfaceGlowMap, overlayUv).x;
        float depth = sampleMap(vfx::depthMap, overlayUv).x;
        float fresnel = saturate((powExp2(saturate(facing), mat(FresnelPower)) * mat(FresnelStrength)) *
                                 saturate(powExp2(glow, kPuddleGlowPower) * kPuddleGlowScale));
        float body = saturate((blob.rim * blob.rim) * kPuddleBodyScale) * saturate((1.0 - depth) * (1.0 - depth));
        float sheen = ((depth * depth) * fresnel) * (1.0 - body);

        float3 color = (mat(Color2).xyz - mat(Color).xyz) * (powExp2(auxAlpha, kPuddleColorPower) * body) + mat(Color).xyz;
        color = (mat(FresnelColor).xyz - color) * sheen + color;
        color = (mat(ColorGlobalTint).xyz * i.color0().xyz) * color;

        float exposure = viewExposure();
        float emission = mat(EmissiveMultiplier) * (sheen + body * values.x);
        emission = matOn(ExposureCompensationEnabled) ? emission / exposure : emission;

        Surface s;
        s.albedo = goopFinish(color);
        s.roughness = kGoopBlobRoughness;
        s.metal = 0.0;
        s.ao = 1.0;
        s.normal = normal;
        s.emission = emission * mat(RemotePlayerAlphaFadeValue);
        s.coverage = 1.0;
        s.alpha = saturate(floor(saturate(1.0 - depth * blob.spread) + auxAlpha)) * blob.inside;
        return s;
    }
};
