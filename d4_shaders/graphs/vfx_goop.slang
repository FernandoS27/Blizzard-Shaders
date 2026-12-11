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
/// is folded into the encode as (r * 8) * z.
public struct VfxGoopFacing : IFacing
{
    public static float2 encode(float3 n, D4Interpolants i)
    {
        float k = mat(NormalIntensity);
        float3 m = float3(k * n.x, k * n.y, k * (n.z + -1.0) + 1.0);
        float r = rsqrt(dot(m, m));
        return float2(r * m.x, r * m.y) / sqrt((r * 8.0) * m.z + 8.0) + 0.5;
    }
};

public struct VfxGoopRope : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 uv = i.texcoord7().xy;
        // Row 25's x of CBOther [inferred: the rope's length in V].
        float len = gOther[25].x;
        float vc = uv.y * 2.0 - 1.0;
        bool flip = mat(FlipV) > 0.5;
        float vf = flip ? 1.0 - uv.y : uv.y;
        bool mirror = mat(ShapeMirror) > 0.5;
        float vm = mirror ? (flip ? 1.0 - abs(vc) : abs(vc)) : vf;
        float tip = 1.0 - vm;
        float logTip = log2(tip);

        // The wobble: texture 105 along the rope, fading toward the tip.
        float2 d = d4Sample(tex105, float2(mat(ShapeDistortionXScale) * uv.x,
                                           d4Time() * mat(ShapeDistortionSpeed) +
                                               (vf * len) * mat(ShapeDistortionYScale))).xy;
        float wobble = ((1.0 - saturate(exp2(logTip * mat(ShapeDissolveTipPower)))) * mat(ShapeDistortionAmount)) *
                       exp2(logTip * mat(ShapeDissolvePower));
        float side = mirror ? float(sign(vc)) : 1.0;
        float offX = (mad(d.x, 2.0, -1.0) * wobble) * side;
        float offY = (mad(d.y, 2.0, -1.0) * wobble) * side;

        // The cross-section: V about the strip's middle over the dissolve value, inverted
        // where the reveal runs the other way; U and that V as the tube's slice.
        float centre = max(mat(ShapeDistortionAmount), 1.0) * (uv.y - 0.5);
        float reveal = saturate((saturate(ceil(i.texcoord8().y * 2.0) - 1.0) + -1.0) +
                                (mat(SahpeInverseReveal) > 0.5 ? 1.0 : 0.0));
        float x = ((mat(ShapeVOffset) + 0.5) + offY) + (flip ? -centre : centre);
        float sv = saturate(((x * -2.0 + 1.0) * reveal + x) / i.texcoord3().x);
        float ld = len * i.texcoord3().x;
        float sx = ((uv.x - 0.5) + offX) * 2.0;
        float ld2 = ld * 2.0;
        float sy = saturate(1.0 - ld2 * sv) - saturate(1.0 - saturate(ld2 * (1.0 - sv)));
        float radius = sqrt(sx * sx + sy * sy);
        float angle = saturate(atan2(sy, sx) * 0.159154937 + 0.5);

        // The rim: a noise (texture 97) scrolled along the rope, pulled to 0.5 at the slice's
        // sides, scaled by the deform and the taper.
        float along = saturate(ceil(sx)) * 0.5 + sv * 2.0;
        float sides = exp2(log2(sin(abs((angle + -0.5) * 2.0) * 3.14159274)) * 5.0);
        bool taperInverse = mat(ShapeTaperInverse) > 0.5;
        float taper = taperInverse ? vm : tip;
        float scroll = -(d4Time() * mat(ShapeDeformBaseSpeed));
        float3 noise = d4SampleWith(tex97, vfxNoiseSampler,
                                    float2((taperInverse ? -1.0 : 1.0) * scroll + along * mat(ShapeDeformScale),
                                           frac(scroll))).xyz;
        float minDeform = saturate((taper * taper) * 5.0 + mat(ShapeMinDeform));
        float size = mat(ShapeSizeThreshold) * saturate(exp2(log2(taper) * mat(ShapeTaperPower)) + mat(ShapeMinThreshold));
        float nx = (0.5 - noise.x) * sides + noise.x;
        float nz = (0.5 - noise.z) * sides + noise.z;
        float deform = (mat(ShapeDeform) * minDeform) * (1.0 - size);
        float edge = deform * nx + size;
        float rim = exp2(log2(1.0 - radius / edge));
        float rimSat = saturate(rim);
        float inside = radius > edge ? 0.0 : 1.0;

        // The tube's frame: the rim's slope, turned down by how far in the pixel is and
        // about the tube by the angle.
        float ny = (-noise.y - (0.5 - noise.y) * sides) + nx;
        float mid = ((nz - nx) - ny) * 0.5 + ny;
        float slope = (0.0245436933 / mat(ShapeDeformScale)) * ((ld + -1.0) * 1.27323949 + 1.0);
        float3 t = normalize(float3(slope, mid * deform, 0.0));
        float3 u = normalize(float3(-t.y, t.x, 0.0));
        float a = rimSat * -1.57079637, b = (angle + 0.25) * -6.28318548;
        float p1 = mad(u.y, cos(a), 0.0), p2 = mad(u.y, -sin(a), 0.0);
        float q1 = mad(p1, sin(b), cos(b) * u.x), q2 = mad(p1, cos(b), -(u.x * sin(b)));
        float3 fa = normalize(float3(0.0, p2, -q2));
        float3 fb = float3(fa.y * p2 - fa.z * q2, fa.z * q1, -(q1 * fa.y));
        float rb = rsqrt(dot(fb, fb));

        // The surface's detail (47), its depth (108) and glow (99), squashed toward the rim.
        float squash = (1.0 - mat(SurfaceElasticity)) * (1.0 - edge) + edge;
        float2 detailUv = float2((mat(DetailSurfaceScale) * ((uv.x - 0.5) / squash) + offX) +
                                     d4Time() * mat(DetailSurfaceSpeedX),
                                 ((len * uv.y) * mat(DetailSurfaceScale) + offY) + d4Time() * mat(DetailSurfaceSpeedY));
        float up = saturate(exp2(log2(1.0 - rimSat) * 3.0) + mat(DetailNormalUPContribution));
        float3 dn = d4UnpackNormal(d4Sample(tex47, detailUv).xy);
        float3 nd = normalize(float3((1.0 - up) * dn.x, (1.0 - up) * dn.y, up + dn.z));
        float3 nt = float3(mad(nd.z, q1, (rb * nd.x) * fb.x), mad(nd.z, q2, mad(nd.y, fa.y, (rb * nd.x) * fb.y)),
                           mad(nd.z, p2, mad(nd.y, fa.z, (nd.x * fb.z) * rb)));

        // The fresnel, off the view normal the template builds.
        float lengthMask = saturate((tip * len) * (1.0 - mat(EmissiveLength)));
        float depth = mat(ShapeDepth) + lengthMask * mat(ShapeDepthAlongLenght);
        float4 tg = i.viewTangent();
        float3 bitangent = cross(i.viewNormal(), tg.xyz) * tg.w;
        float3 nv = mul(nt, float3x3(tg.xyz, bitangent, i.viewNormal()));
        float facing = dot(nv, mul((float3x3)d4View(), normalize(-i.viewPosition())));
        float deep = exp2(log2(1.0 - d4Sample(tex108, detailUv).x) * depth) * depth;
        float cube = exp2(log2(d4Sample(tex99, detailUv).x) * 3.0) * 10.0;
        float edgeGlow = mat(FresnelOverLenght) > 0.5 ? cube * (1.0 - lengthMask) : cube;
        float fresnel = ((mat(FresnelStrength) * exp2(log2(abs(facing)) * mat(FresnelPower))) *
                         exp2(log2(1.0 - saturate(deep)) * 5.0)) *
                        saturate(edgeGlow);
        float body = saturate(exp2(log2(rim) * (lengthMask * 1.5 + 0.5)) * deep) * (1.0 - lengthMask);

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
        float3 sv3 = d4RgbToHsv(base);
        float4 remap = d4SampleWith(tex91, rampSampler, float2(sv3.y, sv3.z));
        base = mat(EnableDamageRemap) > 0.5 ? (remap.xyz - base) * remap.w + base : base;

        float exposure = d4Exposure(tex151, exposureSampler);
        float ev = saturate((min(max(exposure, 0.125), 2.0) - 0.125) * 0.533333361);
        float alpha = saturate(((mat(HighEVAlpha) - mat(LowEVAlpha)) * ev + mat(LowEVAlpha)) * inside);
        alpha = saturate(alpha * mat(AlphaBrightnessGlobal)) * i.color0().w;
        alpha = (alpha < mat(AlphaTestThreshold) ? 0.0 : 1.0) * alpha;

        D4Surface s;
        s.albedo = vfxHostileTint(base);
        s.roughness = 0.3;
        s.metal = 0.0;
        s.ao = 1.0;
        s.normal = nt;
        s.emission = mat(RemotePlayerAlphaFadeValue) * ((body * i.texcoord8().x + fresnel) / exposure);
        s.coverage = 1.0;
        s.alpha = alpha * mat(RemotePlayerAlphaFadeValue);
        return s;
    }
};
