// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The hollow's goop rope (`vfx_hollow_goop_liquid_rope`, P30, fork D): a tube of liquid
// drawn on a flat strip. The strip's cross-section (V about its middle, widened by the
// rope's length and the dissolve value) is read in polar form; a noise deforms its rim,
// and the normal is built from the rim's slope, turned about the tube.

#include "prelude.slangh"

/// The spheremap's 8 (z + 1) under the encode's root, and the goop's roughness.
static const float kSpheremapEight = 8.0;
static const float kGoopRoughness = 0.3;

/// The goop's normal intensity is laid on in view space, after the frame; the normalise
/// is folded into the encode as (invLen * 8) * z.
public struct VfxGoopFacing : IFacing
{
    public static float2 encode(float3 normal, Interpolants i)
    {
        float strength = mat(NormalIntensity);
        float3 scaled = float3(strength * normal.x, strength * normal.y, strength * (normal.z + -1.0) + 1.0);
        float invLen = rsqrt(dot(scaled, scaled));
        return float2(invLen * scaled.x, invLen * scaled.y) / sqrt((invLen * kSpheremapEight) * scaled.z + kSpheremapEight) + 0.5;
    }
};

/// VfxGoopRope's interpolants: the strip's UV, and the rope's glow and reveal.
struct GoopRopeUvs
{
    float2 uv;
    float glow, reveal;
    [ForceInline] __init(Interpolants i)
    {
        uv = i.texcoord7().xy;
        glow = i.texcoord8().x;
        reveal = i.texcoord8().y;
    }
};

public struct VfxGoopRope : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        GoopRopeUvs rope = GoopRopeUvs(i);
        float2 uv = rope.uv;
        // Row 25's x of CBOther [inferred: the rope's length in V].
        float len = appearance::ropeLength();
        float vCentred = toSigned(uv.y);
        bool flip = matOn(FlipV);
        float vFlipped = flip ? 1.0 - uv.y : uv.y;
        bool mirror = matOn(ShapeMirror);
        float vMirrored = mirror ? (flip ? 1.0 - abs(vCentred) : abs(vCentred)) : vFlipped;
        float tip = 1.0 - vMirrored;
        float logTip = log2(tip);

        // The wobble: texture 105 along the rope, fading toward the tip.
        float2 distort = sampleMap(vfx::distortionMap1, float2(mat(ShapeDistortionXScale) * uv.x,
                                                 scene::time() * mat(ShapeDistortionSpeed) +
                                                     (vFlipped * len) * mat(ShapeDistortionYScale))).xy;
        float wobble = ((1.0 - saturate(exp2(logTip * mat(ShapeDissolveTipPower)))) * mat(ShapeDistortionAmount)) *
                       exp2(logTip * mat(ShapeDissolvePower));
        float side = mirror ? float(sign(vCentred)) : 1.0;
        float offX = (mad(distort.x, 2.0, -1.0) * wobble) * side;
        float offY = (mad(distort.y, 2.0, -1.0) * wobble) * side;

        // The cross-section: V about the strip's middle over the dissolve value, inverted
        // where the reveal runs the other way; U and that V as the tube's slice.
        float centre = max(mat(ShapeDistortionAmount), 1.0) * (uv.y - 0.5);
        float reveal = saturate((saturate(ceil(rope.reveal * 2.0) - 1.0) + -1.0) +
                                (matOn(SahpeInverseReveal) ? 1.0 : 0.0));
        float vOffset = ((mat(ShapeVOffset) + 0.5) + offY) + (flip ? -centre : centre);
        float sliceV = saturate(invertBy(vOffset, reveal) / VfxLayout.dissolveAmount(i));
        float span = len * VfxLayout.dissolveAmount(i);
        float sliceX = ((uv.x - 0.5) + offX) * 2.0;
        float twiceSpan = span * 2.0;
        float sliceY = saturate(1.0 - twiceSpan * sliceV) - saturate(1.0 - saturate(twiceSpan * (1.0 - sliceV)));
        float radius = sqrt(sliceX * sliceX + sliceY * sliceY);
        float angle = saturate(angleTurns(sliceY, sliceX));

        // The rim: a noise (texture 97) scrolled along the rope, pulled to 0.5 at the slice's
        // sides, scaled by the deform and the taper.
        float along = asSwitch(sliceX) * 0.5 + sliceV * 2.0;
        float sides = powExp2(sin(abs((angle + -0.5) * 2.0) * kPi), vfx::kTubeSidesPower);
        bool taperInverse = matOn(ShapeTaperInverse);
        float taper = taperInverse ? vMirrored : tip;
        float scroll = -(scene::time() * mat(ShapeDeformBaseSpeed));
        float3 noise = sampleMapWith(vfx::noiseMap1, vfxNoiseSampler,
                                    float2((taperInverse ? -1.0 : 1.0) * scroll + along * mat(ShapeDeformScale),
                                           frac(scroll))).xyz;
        float minDeform = saturate((taper * taper) * vfx::kTubeTaperDeform + mat(ShapeMinDeform));
        float size = mat(ShapeSizeThreshold) * saturate(powExp2(taper, mat(ShapeTaperPower)) + mat(ShapeMinThreshold));
        float rimNoiseX = (0.5 - noise.x) * sides + noise.x;
        float rimNoiseZ = (0.5 - noise.z) * sides + noise.z;
        float deform = (mat(ShapeDeform) * minDeform) * (1.0 - size);
        float edge = deform * rimNoiseX + size;
        float rim = exp2(log2(1.0 - radius / edge));
        float rimSat = saturate(rim);
        float inside = radius > edge ? 0.0 : 1.0;

        // The tube's frame: the rim's slope, turned down by how far in the pixel is and
        // about the tube by the angle.
        float rimNoiseY = (-noise.y - (0.5 - noise.y) * sides) + rimNoiseX;
        float mid = ((rimNoiseZ - rimNoiseX) - rimNoiseY) * 0.5 + rimNoiseY;
        float slope = (vfx::kTubeSlope / mat(ShapeDeformScale)) * ((span + -1.0) * vfx::kTubeSlopeSpan + 1.0);
        float3 rimTangent = normalize(float3(slope, mid * deform, 0.0));
        float3 rimNormal = normalize(float3(-rimTangent.y, rimTangent.x, 0.0));
        float tilt = rimSat * -kHalfPi, spin = (angle + vfx::kTubeQuarterTurn) * -kTwoPi;
        float tiltY = mad(rimNormal.y, cos(tilt), 0.0), axisZ = mad(rimNormal.y, -sin(tilt), 0.0);
        float axisX = mad(tiltY, sin(spin), cos(spin) * rimNormal.x), axisY = mad(tiltY, cos(spin), -(rimNormal.x * sin(spin)));
        float3 tubeT = normalize(float3(0.0, axisZ, -axisY));
        float3 tubeB = float3(tubeT.y * axisZ - tubeT.z * axisY, tubeT.z * axisX, -(axisX * tubeT.y));
        float invLenB = rsqrt(dot(tubeB, tubeB));

        // The surface's detail (47), its depth (108) and glow (99), squashed toward the rim.
        float squash = (1.0 - mat(SurfaceElasticity)) * (1.0 - edge) + edge;
        float2 detailUv = float2((mat(DetailSurfaceScale) * ((uv.x - 0.5) / squash) + offX) +
                                     scene::time() * mat(DetailSurfaceSpeedX),
                                 ((len * uv.y) * mat(DetailSurfaceScale) + offY) + scene::time() * mat(DetailSurfaceSpeedY));
        float up = saturate(powExp2(1.0 - rimSat, vfx::kTubeDetailUpPower) + mat(DetailNormalUPContribution));
        float3 detailRaw = unpackNormal(sampleMap(vfx::normalMap, detailUv).xy);
        float3 detailN = normalize(float3((1.0 - up) * detailRaw.x, (1.0 - up) * detailRaw.y, up + detailRaw.z));
        float3 normalTs = float3(mad(detailN.z, axisX, (invLenB * detailN.x) * tubeB.x),
                                 mad(detailN.z, axisY, mad(detailN.y, tubeT.y, (invLenB * detailN.x) * tubeB.y)),
                                 mad(detailN.z, axisZ, mad(detailN.y, tubeT.z, (detailN.x * tubeB.z) * invLenB)));

        // The fresnel, off the view normal the template builds.
        float lengthMask = saturate((tip * len) * (1.0 - mat(EmissiveLength)));
        float depth = mat(ShapeDepth) + lengthMask * mat(ShapeDepthAlongLenght);
        float4 tangent = i.viewTangent();
        float3 bitangent = cross(i.viewNormal(), tangent.xyz) * tangent.w;
        float3 viewNormal = mul(normalTs, float3x3(tangent.xyz, bitangent, i.viewNormal()));
        float facing = dot(viewNormal, mul((float3x3)scene::view(), normalize(-i.viewPosition())));
        float deep = powExp2(1.0 - sampleMap(vfx::depthMap, detailUv).x, depth) * depth;
        float cube = powExp2(sampleMap(vfx::surfaceGlowMap, detailUv).x, vfx::kTubeGlowPower) * vfx::kTubeGlowScale;
        float edgeGlow = matOn(FresnelOverLenght) ? cube * (1.0 - lengthMask) : cube;
        float fresnel = ((mat(FresnelStrength) * powExp2(abs(facing), mat(FresnelPower))) *
                         powExp2(1.0 - saturate(deep), vfx::kTubeDepthFresnelPower)) *
                        saturate(edgeGlow);
        float body = saturate(powExp2(rim, (lengthMask * vfx::kTubeBodyPower + 0.5)) * deep) * (1.0 - lengthMask);

        float3 color = (mat(Color2).xyz - mat(Color).xyz) * body + mat(Color).xyz;
        color = ((mat(FresnelColor).xyz - color) * fresnel + color) * i.color0().xyz;

        // Saturation and intensity, the armour dye's first colour, the damage ramp.
        float luma = lumaRec709(color);
        float3 base = saturate(saturate((color - luma) * mat(ColorSaturation) + luma) * mat(ColorIntensity));
        float3 dyed = actor::dyeRamp(uint(min(max(mat(VFXDyeGradient), 0.0), 1.0) + vfx::kDyeRampBase) * 3u).xyz;
        float dyeLuma = lumaRec709(dyed);
        float3 tinted = ((mat(VFXDyeColorSaturation) * (mat(VFXDyeColorIntensity) * dyed - dyeLuma) + dyeLuma) - base) *
                        ceil(dyeLuma) + base;
        base = matOn(InheritArmorDyeColor) ? tinted : base;
        float3 hsv = rgbToHsv(base);
        float4 remap = sampleMapWith(vfx::damageRampMap, rampSampler, float2(hsv.y, hsv.z));
        base = matOn(EnableDamageRemap) ? (remap.xyz - base) * remap.w + base : base;

        float exposure = viewExposure();
        float ev = exposureLevel(exposure);
        float alpha = saturate(((mat(HighEVAlpha) - mat(LowEVAlpha)) * ev + mat(LowEVAlpha)) * inside);
        alpha = saturate(alpha * mat(AlphaBrightnessGlobal)) * i.color0().w;
        alpha = (alpha < mat(AlphaTestThreshold) ? 0.0 : 1.0) * alpha;

        Surface s;
        s.albedo = vfxHostileTint(base);
        s.roughness = kGoopRoughness;
        s.metal = 0.0;
        s.ao = 1.0;
        s.normal = normalTs;
        s.emission = mat(RemotePlayerAlphaFadeValue) * ((body * rope.glow + fresnel) / exposure);
        s.coverage = 1.0;
        s.alpha = alpha * mat(RemotePlayerAlphaFadeValue);
        return s;
    }
};
