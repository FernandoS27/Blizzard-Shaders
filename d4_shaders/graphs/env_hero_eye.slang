// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `Hero_Eye`: NPC_Eye's eye (graphs/env_eye.slang), its look taken from the hero's
// customisation in CBActor instead of the material, the sclera's normal at a fixed
// 0.1, and the iris's glow blinking with the clock.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

// The iris's emission mask (233).
#ifdef D4_VK_BINDINGS
#define D4_HERO_EYE_ROLE(id) \
    [[vk::binding(D4_VK_T_tex##id, 1)]] Texture2D<float4> tex##id : register(D4_T_tex##id);
#else
#define D4_HERO_EYE_ROLE(id) \
    Texture2D<float4> tex##id : register(D4_T_tex##id);
#endif
#ifndef D4_T_tex233
#define D4_T_tex233 t0
#endif
D4_HERO_EYE_ROLE(233)

// The hero's eye, CBActor rows 13-18 (inferred: they take NPC_Eye's named values' places):
//   13 iris inner colour, 14 iris outer colour;
//   15 iris brightness, rotation (degrees), roughness, shadow;
//   16 iris size, iris emission, limbus blur, limbus brightness;
//   17 limbus thickness, redness amount, redness rotation (degrees), sclera brightness;
//   18 sclera roughness, sclera emission, pupil size.
float4 heroEye(int row) { return gActor[row]; }

public struct EnvHeroEye : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float3 p = i.viewPosition(), g = i.viewNormal();
        float4 t = i.viewTangent();
        float2 uv = i.texcoord9().xy;
        float left = max(sign(i.texcoord7().y), 0.0);
        float override = mat(EyeOverrideLeftParams) * left;
        float irisSize = heroEye(16).x;

        // The bulge: the iris's height, highest at its centre.
        float2 irisPos = (irisSize * (uv - 0.5) + 0.5) * 2.0 - 1.0;
        float bulge = d4Pow(saturate(1.0 - sqrt(irisPos.x * irisPos.x + irisPos.y * irisPos.y)), 0.5);
        float height = saturate(bulge * 0.100000001);

        // The view in tangent space.
        float3 bitangent = cross(g, t.xyz) * t.w;
        float3 viewTs = d4TangentView(-p, g, t);
        float invLen = rsqrt(dot(viewTs, viewTs));
        float2 parallaxUv = float2(uv.x - (viewTs.x * height) * invLen, (viewTs.y * height) * invLen + uv.y);
        float2 centred = parallaxUv - 0.5;
        float radius = sqrt(centred.x * centred.x + centred.y * centred.y);
        float cat = abs(0.5 - parallaxUv.x) * 0.800000012 + abs(0.5 - parallaxUv.y) * d4Pow(radius, 0.800000012);

        // The pupil: round, or squeezed into a slit by the cat shape.
        float pupil = lerp(heroEye(18).z, mat(PupilSizeLeft), override) * 1.66666675;
        float irisRadius = 0.449999988 / irisSize;
        float3 refr = refract(normalize(p), g, 0.666666687);
        float catShape = lerp(mat(EyeCatShapeRight), mat(EyeCatShapeLeft), left);
        float mask = lerp(d4SmoothCurve(saturate(radius / irisRadius)), d4SmoothCurve(saturate((cat * 1.29999995) / irisRadius)),
                          catShape);
        float dilate = d4Pow(mask, (5.0 - saturate(5.0 - pupil) * 4.80000019)) * (pupil - 4.0) + (5.0 - pupil);
        float sclera = (1.0 - mask) * 0.699999988;
        float refrT = mad(t.z, refr.z, mad(t.y, refr.y, refr.x * t.x));
        float refrB = mad(bitangent.z, refr.z, mad(bitangent.y, refr.y, bitangent.x * refr.x));
        float scale = dilate * irisSize;
        float2 irisUv = float2((scale * centred.x + sclera * refrT) * 0.800000012 + 0.5,
                               (lerp(1.0, mask, catShape) * 0.800000012) * (scale * centred.y - sclera * refrB) + 0.5);
        float limbusWidth = heroEye(17).x * irisSize;
        float2 limbusPos = float2(limbusWidth * centred.x + sclera * refrT,
                                  limbusWidth * centred.y - sclera * refrB) * 1.60000002;
        float limbusRadius = sqrt(limbusPos.x * limbusPos.x + limbusPos.y * limbusPos.y);

        float4 iris = d4Sample(albedo, eyeTurn(irisUv, heroEye(15).y));
        float2 redUv = eyeTurn(i.texcoord8().xy, heroEye(17).z);
        float3 white = lerp(d4SampleWith(tex11, eyeSampler, redUv).xyz, d4SampleWith(tex13, eyeSampler, redUv).xyz,
                            heroEye(17).y);
        float3 inner = lerp(heroEye(13).xyz, mat(IrisInnerColorLeft).xyz, override);
        float3 outer = lerp(heroEye(14).xyz, mat(IrisOuterColorLeft).xyz, override);
        float3 irisColor = d4LumaRec709(iris.xyz) * lerp(inner, outer, d4Sample(tex44, irisUv).x) * heroEye(15).x;
        float limbusBlur = heroEye(16).z;
        float limbus = d4SmoothCurve(saturate((exp2(log2(limbusRadius)) - limbusBlur) / (1.0 - limbusBlur)));
        float3 whiteRing = lerp(heroEye(14).xyz * heroEye(16).w, saturate(heroEye(17).w * white), saturate(limbus));
        float3 tint = lerp(mat(EyeScleraTintColor).xyz, mat(EyeScleraTintColorLeft).xyz, override);
        float3 irisLit = saturate(irisColor) * saturate(heroEye(15).w + d4Sample(tex89, irisUv).x);
        float3 color = lerp(whiteRing * tint, irisLit, iris.w);
        float blind = clamp(min(max((1.0 - radius) - mat(EyeBlindRadius), 0.0), 0.300000012) * 13.333333, 0.0, 1.0) *
                      lerp(mat(EyeBlindRight), mat(EyeBlindLeft), left);

        // The iris's normal, bulged along the view, under the sclera's.
        float lift = saturate(bulge) * 5.0;
        float2 bulgeUv = float2((lift * viewTs.x) * invLen + i.texcoord10().x, i.texcoord10().y - (lift * viewTs.y) * invLen);
        float3 irisTn = d4UnpackNormal(d4SampleWith(normal, eyeSampler, bulgeUv).xy);
        float3 scleraTn = d4UnpackNormal(d4SampleWith(normal, eyeSampler, i.texcoord9().zw).xy);
        float irisN = iris.w * 0.100000001;
        float scleraN = (1.0 - iris.w) * 0.100000001;
        float irisZ = (irisTn.z - 1.0) * irisN + 1.0;
        float scleraZ = (scleraTn.z - 1.0) * scleraN + 1.0;
        float3 n = float3((irisTn.x * irisN) * scleraZ + (irisZ * scleraN) * scleraTn.x,
                          (irisTn.y * irisN) * scleraZ + (irisZ * scleraN) * scleraTn.y, scleraZ * irisZ);

        // The iris's glow blinks: |sin(time * speed)| raises it by up to its intensity.
        float irisGlow = lerp(heroEye(16).y, mat(IrisEmissiveStrengthLeft), override);
        irisGlow = abs(sin(d4Time() * mat(IrisEmissiveStrengthBlinkingSpeed))) * mat(IrisEmissiveStrengthBlinkingIntensity) *
                       irisGlow + irisGlow;

        D4Surface s;
        s.albedo = lerp(color, mat(EyeBlindColor).xyz, blind * mat(EyeBlindColor).w);
        s.roughness = lerp(heroEye(18).x, heroEye(15).z, iris.w);
        s.metal = 0.0;
        s.ao = 1.0;
        s.normal = normalize(n);
        s.emission = d4Unexposed(d4Sample(tex233, irisUv).x * lerp(heroEye(18).y, irisGlow, iris.w));
        s.coverage = d4DitherVisible(i, d4DitherThreshold(i.position().xy));
        s.alpha = 0.0;
        return s;
    }
};
