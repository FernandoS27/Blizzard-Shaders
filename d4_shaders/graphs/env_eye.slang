// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `NPC_Eye`: an eye on a sphere's UV. The iris is a parallax bulge seen through a
// refracting cornea, its pupil dilated (round or cat-shaped), its colour a ramp
// between two colours; the sclera a reddened, tinted map ringed by the limbus. A
// left eye (TEXCOORD7.y above 0) may take its own colours, and either eye may be
// blind.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

// The iris's colour ramp (44); its emission mask is 109, the world dye's mask's slot.
#ifdef D4_VK_BINDINGS
#define D4_EYE_ROLE(id) \
    [[vk::binding(D4_VK_T_tex##id, 1)]] Texture2D<float4> tex##id : register(D4_T_tex##id);
#else
#define D4_EYE_ROLE(id) \
    Texture2D<float4> tex##id : register(D4_T_tex##id);
#endif
#ifndef D4_T_tex44
#define D4_T_tex44 t0
#endif
D4_EYE_ROLE(44)

/// The sampler the sclera and the normal maps are read with.
#ifndef D4_S_eyeSampler
#define D4_S_eyeSampler s0
#endif
#ifdef D4_VK_BINDINGS
[[vk::binding(D4_VK_S_eyeSampler, 2)]]
#endif
SamplerState eyeSampler : register(D4_S_eyeSampler);

float eyeSmooth(float x) { return (x * x) * (3.0 - x * 2.0); }

/// @p uv about its centre, turned by @p degrees.
float2 eyeTurn(float2 uv, float degrees)
{
    // Not the nearest float to pi/180: the game's constant, one ulp above it.
    float a = degrees * asfloat(0x3C8EFA36u);
    float s = sin(a), c = cos(a);
    float2 q = uv - 0.5;
    return float2(dot(q, float2(c, -s)) + 0.5, dot(q, float2(s, c)) + 0.5);
}

public struct EnvNpcEye : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float2 uv = i.texcoord9().xy;
        float left = max(sign(i.texcoord7().y), 0.0);
        float override = mat(EyeOverrideLeftParams) * left;

        // The bulge: the iris's height, highest at its centre.
        float2 c = (mat(IrisSizeEye) * (uv - 0.5) + 0.5) * 2.0 - 1.0;
        float bulge = exp2(log2(saturate(1.0 - sqrt(c.x * c.x + c.y * c.y))) * 0.5);
        float height = saturate(bulge * 0.100000001);

        // The view in tangent space (its bitangent row reassociated as the game's).
        float3 v = -p;
        float3 cr = cross(g, t.xyz);
        float3 b = cr * t.w;
        float3 viewTs = float3(mad(t.z, v.z, mad(t.y, v.y, t.x * v.x)),
                               mad(b.z, v.z, mad(b.y, v.y, (t.w * v.x) * cr.x)),
                               mad(g.z, v.z, mad(g.y, v.y, g.x * v.x)));
        float r = rsqrt(dot(viewTs, viewTs));
        float2 puv = float2(uv.x - (viewTs.x * height) * r, (viewTs.y * height) * r + uv.y);
        float2 d = puv - 0.5;
        float radius = sqrt(d.x * d.x + d.y * d.y);
        float cat = abs(0.5 - puv.x) * 0.800000012 + abs(0.5 - puv.y) * exp2(log2(radius) * 0.800000012);

        // The pupil: round, or squeezed into a slit by the cat shape.
        float k = mat(PupilSizeEye) * 1.66666675;
        float irisRadius = 0.449999988 / mat(IrisSizeEye);
        float3 refr = refract(normalize(p), g, 0.666666687);
        float catShape = lerp(mat(EyeCatShapeRight), mat(EyeCatShapeLeft), left);
        float mask = lerp(eyeSmooth(saturate(radius / irisRadius)), eyeSmooth(saturate((cat * 1.29999995) / irisRadius)),
                          catShape);
        float dilate = exp2(log2(mask) * (5.0 - saturate(5.0 - k) * 4.80000019)) * (k - 4.0) + (5.0 - k);
        float sclera = (1.0 - mask) * 0.699999988;
        float refrT = mad(t.z, refr.z, mad(t.y, refr.y, refr.x * t.x));
        float refrB = mad(b.z, refr.z, mad(b.y, refr.y, b.x * refr.x));
        float scale = dilate * mat(IrisSizeEye);
        float2 irisUv = float2((scale * d.x + sclera * refrT) * 0.800000012 + 0.5,
                               (lerp(1.0, mask, catShape) * 0.800000012) * (scale * d.y - sclera * refrB) + 0.5);
        float limbusWidth = mat(IrisSizeEye) * mat(LimbusThicknessEye);
        float2 lq = float2(limbusWidth * d.x + sclera * refrT, limbusWidth * d.y - sclera * refrB) * 1.60000002;
        float limbusRadius = sqrt(lq.x * lq.x + lq.y * lq.y);

        float4 iris = d4Sample(albedo, eyeTurn(irisUv, mat(IrisRotationEye)));
        float2 redUv = eyeTurn(i.texcoord8().xy, mat(RednessRotationEye));
        float3 white = lerp(d4SampleWith(tex11, eyeSampler, redUv).xyz, d4SampleWith(tex13, eyeSampler, redUv).xyz,
                            mat(RednessAmountEye));
        float3 inner = lerp(mat(IrisInnerColorEye).xyz, mat(IrisInnerColorLeft).xyz, override);
        float3 outer = lerp(mat(IrisOuterColorEye).xyz, mat(IrisOuterColorLeft).xyz, override);
        float3 irisColor = d4LumaRec709(iris.xyz) * lerp(inner, outer, d4Sample(tex44, irisUv).x) * mat(IrisBrightnessEye);
        float limbus = eyeSmooth(saturate((exp2(log2(limbusRadius)) - mat(LimbusBlurEye)) / (1.0 - mat(LimbusBlurEye))));
        float3 whiteRing = lerp(mat(LimbusBrightnessEye) * mat(IrisOuterColorEye).xyz,
                                saturate(mat(ScleraBrightnessEye) * white), saturate(limbus));
        float3 tint = lerp(mat(EyeScleraTintColor).xyz, mat(EyeScleraTintColorLeft).xyz, override);
        float3 irisLit = saturate(irisColor) * saturate(d4Sample(tex89, irisUv).x + mat(IrisShadowIntensityEye));
        float3 color = lerp(whiteRing * tint, irisLit, iris.w);
        float blind = clamp(min(max((1.0 - radius) - mat(EyeBlindRadius), 0.0), 0.300000012) * 13.333333, 0.0, 1.0) *
                      lerp(mat(EyeBlindRight), mat(EyeBlindLeft), left);

        // The iris's normal, bulged along the view, under the sclera's.
        float lift = saturate(bulge) * 5.0;
        float2 nuv = float2((lift * viewTs.x) * r + i.texcoord10().x, i.texcoord10().y - (lift * viewTs.y) * r);
        float3 n1 = d4UnpackNormal(d4SampleWith(normal, eyeSampler, nuv).xy);
        float3 n2 = d4UnpackNormal(d4SampleWith(normal, eyeSampler, i.texcoord9().zw).xy);
        float irisN = iris.w * 0.100000001;
        float scleraN = mat(NormalIntensityEye) * (1.0 - iris.w);
        float n1z = (n1.z - 1.0) * irisN + 1.0;
        float n2z = (n2.z - 1.0) * scleraN + 1.0;
        float3 n = float3((n1.x * irisN) * n2z + (n1z * scleraN) * n2.x, (n1.y * irisN) * n2z + (n1z * scleraN) * n2.y,
                          n2z * n1z);

        D4Surface s;
        s.albedo = lerp(color, mat(EyeBlindColor).xyz, blind * mat(EyeBlindColor).w);
        s.roughness = lerp(mat(ScleraRoughnessEye), mat(IrisRoughnessEye), iris.w);
        s.metal = 0.0;
        s.ao = 1.0;
        s.normal = normalize(n);
        s.emission = d4Unexposed(d4Sample(worldDyeMask, irisUv).x *
                                 lerp(lerp(mat(ScleraEmissiveStrengthEye), mat(ScleraEmissiveStrengthLeft), override),
                                      lerp(mat(IrisEmissiveStrengthEye), mat(IrisEmissiveStrengthLeft), override), iris.w));
        s.coverage = d4DitherVisible(i, d4DitherThreshold(i.position().xy));
        s.alpha = 0.0;
        return s;
    }
};
