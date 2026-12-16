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
using namespace diablo4;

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

/// @p uv about its centre, turned by @p degrees.
float2 eyeTurn(float2 uv, float degrees)
{
    // Not the nearest float to pi/180: the game's constant, one ulp above it.
    float radians = degrees * asfloat(0x3C8EFA36u);
    float sinA = sin(radians), cosA = cos(radians);
    float2 centred = uv - 0.5;
    return float2(dot(centred, float2(cosA, -sinA)) + 0.5, dot(centred, float2(sinA, cosA)) + 0.5);
}

public struct EnvNpcEye : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float3 viewPos = i.viewPosition(), geomNormal = i.viewNormal();
        float4 tangent = i.viewTangent();
        float2 uv = i.texcoord9().xy;
        float left = max(sign(i.texcoord7().y), 0.0);
        float override = mat(EyeOverrideLeftParams) * left;

        // The bulge: the iris's height, highest at its centre.
        float2 irisPos = (mat(IrisSizeEye) * (uv - 0.5) + 0.5) * 2.0 - 1.0;
        float bulge = powExp2(saturate(1.0 - sqrt(irisPos.x * irisPos.x + irisPos.y * irisPos.y)), 0.5);
        float height = saturate(bulge * 0.100000001);

        // The view in tangent space.
        float3 bitangent = cross(geomNormal, tangent.xyz) * tangent.w;
        float3 tanView = tangentView(-viewPos, geomNormal, tangent);
        float invLen = rsqrt(dot(tanView, tanView));
        float2 parallaxUv = float2(uv.x - (tanView.x * height) * invLen, (tanView.y * height) * invLen + uv.y);
        float2 centred = parallaxUv - 0.5;
        float radius = sqrt(centred.x * centred.x + centred.y * centred.y);
        float cat = abs(0.5 - parallaxUv.x) * 0.800000012 + abs(0.5 - parallaxUv.y) * powExp2(radius, 0.800000012);

        // The pupil: round, or squeezed into a slit by the cat shape.
        float pupil = mat(PupilSizeEye) * 1.66666675;
        float irisRadius = 0.449999988 / mat(IrisSizeEye);
        float3 refr = refract(normalize(viewPos), geomNormal, 0.666666687);
        float catShape = lerp(mat(EyeCatShapeRight), mat(EyeCatShapeLeft), left);
        float mask = lerp(smoothCurve(saturate(radius / irisRadius)), smoothCurve(saturate((cat * 1.29999995) / irisRadius)),
                          catShape);
        float dilate = powExp2(mask, (5.0 - saturate(5.0 - pupil) * 4.80000019)) * (pupil - 4.0) + (5.0 - pupil);
        float sclera = (1.0 - mask) * 0.699999988;
        float refrT = mad(tangent.z, refr.z, mad(tangent.y, refr.y, refr.x * tangent.x));
        float refrB = mad(bitangent.z, refr.z, mad(bitangent.y, refr.y, bitangent.x * refr.x));
        float scale = dilate * mat(IrisSizeEye);
        float2 irisUv = float2((scale * centred.x + sclera * refrT) * 0.800000012 + 0.5,
                               (lerp(1.0, mask, catShape) * 0.800000012) * (scale * centred.y - sclera * refrB) + 0.5);
        float limbusWidth = mat(IrisSizeEye) * mat(LimbusThicknessEye);
        float2 limbusPos = float2(limbusWidth * centred.x + sclera * refrT,
                                  limbusWidth * centred.y - sclera * refrB) * 1.60000002;
        float limbusRadius = sqrt(limbusPos.x * limbusPos.x + limbusPos.y * limbusPos.y);

        float4 iris = sampleMap(albedo, eyeTurn(irisUv, mat(IrisRotationEye)));
        float2 redUv = eyeTurn(i.texcoord8().xy, mat(RednessRotationEye));
        float3 white = lerp(sampleMapWith(tex11, eyeSampler, redUv).xyz, sampleMapWith(tex13, eyeSampler, redUv).xyz,
                            mat(RednessAmountEye));
        float3 inner = lerp(mat(IrisInnerColorEye).xyz, mat(IrisInnerColorLeft).xyz, override);
        float3 outer = lerp(mat(IrisOuterColorEye).xyz, mat(IrisOuterColorLeft).xyz, override);
        float3 irisColor = lumaRec709(iris.xyz) * lerp(inner, outer, sampleMap(tex44, irisUv).x) * mat(IrisBrightnessEye);
        float limbus = smoothCurve(saturate((exp2(log2(limbusRadius)) - mat(LimbusBlurEye)) / (1.0 - mat(LimbusBlurEye))));
        float3 whiteRing = lerp(mat(LimbusBrightnessEye) * mat(IrisOuterColorEye).xyz,
                                saturate(mat(ScleraBrightnessEye) * white), saturate(limbus));
        float3 tint = lerp(mat(EyeScleraTintColor).xyz, mat(EyeScleraTintColorLeft).xyz, override);
        float3 irisLit = saturate(irisColor) * saturate(sampleMap(tex89, irisUv).x + mat(IrisShadowIntensityEye));
        float3 color = lerp(whiteRing * tint, irisLit, iris.w);
        float blind = clamp(min(max((1.0 - radius) - mat(EyeBlindRadius), 0.0), 0.300000012) * 13.333333, 0.0, 1.0) *
                      lerp(mat(EyeBlindRight), mat(EyeBlindLeft), left);

        // The iris's normal, bulged along the view, under the sclera's.
        float lift = saturate(bulge) * 5.0;
        float2 bulgeUv = float2((lift * tanView.x) * invLen + i.texcoord10().x, i.texcoord10().y - (lift * tanView.y) * invLen);
        float3 irisTn = unpackNormal(sampleMapWith(normal, eyeSampler, bulgeUv).xy);
        float3 scleraTn = unpackNormal(sampleMapWith(normal, eyeSampler, i.texcoord9().zw).xy);
        float irisN = iris.w * 0.100000001;
        float scleraN = mat(NormalIntensityEye) * (1.0 - iris.w);
        float irisZ = (irisTn.z - 1.0) * irisN + 1.0;
        float scleraZ = (scleraTn.z - 1.0) * scleraN + 1.0;
        float3 n = float3((irisTn.x * irisN) * scleraZ + (irisZ * scleraN) * scleraTn.x,
                          (irisTn.y * irisN) * scleraZ + (irisZ * scleraN) * scleraTn.y, scleraZ * irisZ);

        Surface s;
        s.albedo = lerp(color, mat(EyeBlindColor).xyz, blind * mat(EyeBlindColor).w);
        s.roughness = lerp(mat(ScleraRoughnessEye), mat(IrisRoughnessEye), iris.w);
        s.metal = 0.0;
        s.ao = 1.0;
        s.normal = normalize(n);
        s.emission = env::unexposed(sampleMap(worldDyeMask, irisUv).x *
                                 lerp(lerp(mat(ScleraEmissiveStrengthEye), mat(ScleraEmissiveStrengthLeft), override),
                                      lerp(mat(IrisEmissiveStrengthEye), mat(IrisEmissiveStrengthLeft), override), iris.w));
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = 0.0;
        return s;
    }
};
