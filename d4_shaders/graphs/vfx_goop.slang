// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The hollow's goop rope (`vfx_hollow_goop_liquid_rope`, P30, fork D): a tube of liquid
// drawn on a flat strip. The strip's cross-section (V about its middle, widened by the
// rope's length and the dissolve value) is read in polar form; a noise deforms its rim,
// and the normal is built from the rim's slope, turned about the tube.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// The goop's normal intensity is laid on in view space, after the frame; the normalise
/// is folded into the encode as (invLen * 8) * z.
public struct VfxGoopFacing : IFacing
{
    public static float2 encode(float3 normal, D4Interpolants i)
    {
        float strength = mat(NormalIntensity);
        float3 scaled = float3(strength * normal.x, strength * normal.y, strength * (normal.z + -1.0) + 1.0);
        float invLen = rsqrt(dot(scaled, scaled));
        return float2(invLen * scaled.x, invLen * scaled.y) / sqrt((invLen * 8.0) * scaled.z + 8.0) + 0.5;
    }
};

public struct VfxGoopRope : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 uv = i.texcoord7().xy;
        // Row 25's x of CBOther [inferred: the rope's length in V].
        float len = gOther[25].x;
        float vCentred = uv.y * 2.0 - 1.0;
        bool flip = mat(FlipV) > 0.5;
        float vFlipped = flip ? 1.0 - uv.y : uv.y;
        bool mirror = mat(ShapeMirror) > 0.5;
        float vMirrored = mirror ? (flip ? 1.0 - abs(vCentred) : abs(vCentred)) : vFlipped;
        float tip = 1.0 - vMirrored;
        float logTip = log2(tip);

        // The wobble: texture 105 along the rope, fading toward the tip.
        float2 distort = d4Sample(tex105, float2(mat(ShapeDistortionXScale) * uv.x,
                                                 d4Time() * mat(ShapeDistortionSpeed) +
                                                     (vFlipped * len) * mat(ShapeDistortionYScale))).xy;
        float wobble = ((1.0 - saturate(exp2(logTip * mat(ShapeDissolveTipPower)))) * mat(ShapeDistortionAmount)) *
                       exp2(logTip * mat(ShapeDissolvePower));
        float side = mirror ? float(sign(vCentred)) : 1.0;
        float offX = (mad(distort.x, 2.0, -1.0) * wobble) * side;
        float offY = (mad(distort.y, 2.0, -1.0) * wobble) * side;

        // The cross-section: V about the strip's middle over the dissolve value, inverted
        // where the reveal runs the other way; U and that V as the tube's slice.
        float centre = max(mat(ShapeDistortionAmount), 1.0) * (uv.y - 0.5);
        float reveal = saturate((saturate(ceil(i.texcoord8().y * 2.0) - 1.0) + -1.0) +
                                (mat(SahpeInverseReveal) > 0.5 ? 1.0 : 0.0));
        float vOffset = ((mat(ShapeVOffset) + 0.5) + offY) + (flip ? -centre : centre);
        float sliceV = saturate(d4InvertBy(vOffset, reveal) / i.texcoord3().x);
        float span = len * i.texcoord3().x;
        float sliceX = ((uv.x - 0.5) + offX) * 2.0;
        float twiceSpan = span * 2.0;
        float sliceY = saturate(1.0 - twiceSpan * sliceV) - saturate(1.0 - saturate(twiceSpan * (1.0 - sliceV)));
        float radius = sqrt(sliceX * sliceX + sliceY * sliceY);
        float angle = saturate(d4AngleTurns(sliceY, sliceX));

        // The rim: a noise (texture 97) scrolled along the rope, pulled to 0.5 at the slice's
        // sides, scaled by the deform and the taper.
        float along = d4Switch(sliceX) * 0.5 + sliceV * 2.0;
        float sides = d4Pow(sin(abs((angle + -0.5) * 2.0) * kD4Pi), 5.0);
        bool taperInverse = mat(ShapeTaperInverse) > 0.5;
        float taper = taperInverse ? vMirrored : tip;
        float scroll = -(d4Time() * mat(ShapeDeformBaseSpeed));
        float3 noise = d4SampleWith(tex97, vfxNoiseSampler,
                                    float2((taperInverse ? -1.0 : 1.0) * scroll + along * mat(ShapeDeformScale),
                                           frac(scroll))).xyz;
        float minDeform = saturate((taper * taper) * 5.0 + mat(ShapeMinDeform));
        float size = mat(ShapeSizeThreshold) * saturate(d4Pow(taper, mat(ShapeTaperPower)) + mat(ShapeMinThreshold));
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
        float slope = (0.0245436933 / mat(ShapeDeformScale)) * ((span + -1.0) * 1.27323949 + 1.0);
        float3 rimTangent = normalize(float3(slope, mid * deform, 0.0));
        float3 rimNormal = normalize(float3(-rimTangent.y, rimTangent.x, 0.0));
        float tilt = rimSat * -kD4HalfPi, spin = (angle + 0.25) * -kD4TwoPi;
        float tiltY = mad(rimNormal.y, cos(tilt), 0.0), axisZ = mad(rimNormal.y, -sin(tilt), 0.0);
        float axisX = mad(tiltY, sin(spin), cos(spin) * rimNormal.x), axisY = mad(tiltY, cos(spin), -(rimNormal.x * sin(spin)));
        float3 tubeT = normalize(float3(0.0, axisZ, -axisY));
        float3 tubeB = float3(tubeT.y * axisZ - tubeT.z * axisY, tubeT.z * axisX, -(axisX * tubeT.y));
        float invLenB = rsqrt(dot(tubeB, tubeB));

        // The surface's detail (47), its depth (108) and glow (99), squashed toward the rim.
        float squash = (1.0 - mat(SurfaceElasticity)) * (1.0 - edge) + edge;
        float2 detailUv = float2((mat(DetailSurfaceScale) * ((uv.x - 0.5) / squash) + offX) +
                                     d4Time() * mat(DetailSurfaceSpeedX),
                                 ((len * uv.y) * mat(DetailSurfaceScale) + offY) + d4Time() * mat(DetailSurfaceSpeedY));
        float up = saturate(d4Pow(1.0 - rimSat, 3.0) + mat(DetailNormalUPContribution));
        float3 detailRaw = d4UnpackNormal(d4Sample(tex47, detailUv).xy);
        float3 detailN = normalize(float3((1.0 - up) * detailRaw.x, (1.0 - up) * detailRaw.y, up + detailRaw.z));
        float3 normalTs = float3(mad(detailN.z, axisX, (invLenB * detailN.x) * tubeB.x),
                                 mad(detailN.z, axisY, mad(detailN.y, tubeT.y, (invLenB * detailN.x) * tubeB.y)),
                                 mad(detailN.z, axisZ, mad(detailN.y, tubeT.z, (detailN.x * tubeB.z) * invLenB)));

        // The fresnel, off the view normal the template builds.
        float lengthMask = saturate((tip * len) * (1.0 - mat(EmissiveLength)));
        float depth = mat(ShapeDepth) + lengthMask * mat(ShapeDepthAlongLenght);
        float4 tangent = i.viewTangent();
        float3 bitangent = cross(i.viewNormal(), tangent.xyz) * tangent.w;
        float3 nv = mul(normalTs, float3x3(tangent.xyz, bitangent, i.viewNormal()));
        float facing = dot(nv, mul((float3x3)d4View(), normalize(-i.viewPosition())));
        float deep = d4Pow(1.0 - d4Sample(tex108, detailUv).x, depth) * depth;
        float cube = d4Pow(d4Sample(tex99, detailUv).x, 3.0) * 10.0;
        float edgeGlow = mat(FresnelOverLenght) > 0.5 ? cube * (1.0 - lengthMask) : cube;
        float fresnel = ((mat(FresnelStrength) * d4Pow(abs(facing), mat(FresnelPower))) *
                         d4Pow(1.0 - saturate(deep), 5.0)) *
                        saturate(edgeGlow);
        float body = saturate(d4Pow(rim, (lengthMask * 1.5 + 0.5)) * deep) * (1.0 - lengthMask);

        float3 color = (mat(Color2).xyz - mat(Color).xyz) * body + mat(Color).xyz;
        color = ((mat(FresnelColor).xyz - color) * fresnel + color) * i.color0().xyz;

        // Saturation and intensity, the armour dye's first colour, the damage ramp.
        float luma = d4LumaRec709(color);
        float3 base = saturate(saturate((color - luma) * mat(ColorSaturation) + luma) * mat(ColorIntensity));
        float3 dyed = d4DyeRamp(uint(min(max(mat(VFXDyeGradient), 0.0), 1.0) + 8.5) * 3u).xyz;
        float dyeLuma = d4LumaRec709(dyed);
        float3 tinted = ((mat(VFXDyeColorSaturation) * (mat(VFXDyeColorIntensity) * dyed - dyeLuma) + dyeLuma) - base) *
                        ceil(dyeLuma) + base;
        base = mat(InheritArmorDyeColor) > 0.5 ? tinted : base;
        float3 hsv = d4RgbToHsv(base);
        float4 remap = d4SampleWith(tex91, rampSampler, float2(hsv.y, hsv.z));
        base = mat(EnableDamageRemap) > 0.5 ? (remap.xyz - base) * remap.w + base : base;

        float exposure = d4Exposure(tex151, exposureSampler);
        float ev = d4ExposureLevel(exposure);
        float alpha = saturate(((mat(HighEVAlpha) - mat(LowEVAlpha)) * ev + mat(LowEVAlpha)) * inside);
        alpha = saturate(alpha * mat(AlphaBrightnessGlobal)) * i.color0().w;
        alpha = (alpha < mat(AlphaTestThreshold) ? 0.0 : 1.0) * alpha;

        D4Surface s;
        s.albedo = vfxHostileTint(base);
        s.roughness = 0.3;
        s.metal = 0.0;
        s.ao = 1.0;
        s.normal = normalTs;
        s.emission = mat(RemotePlayerAlphaFadeValue) * ((body * i.texcoord8().x + fresnel) / exposure);
        s.coverage = 1.0;
        s.alpha = alpha * mat(RemotePlayerAlphaFadeValue);
        return s;
    }
};
