// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `NPC_Eye`: an eye on a sphere's UV. The iris is a parallax bulge seen through a
// refracting cornea, its pupil dilated (round or cat-shaped), its colour a ramp
// between two colours; the sclera a reddened, tinted map ringed by the limbus. A
// left eye (TEXCOORD7.y above 0) may take its own colours, and either eye may be
// blind.

#include "prelude.slangh"

/// The eyes' sets: the iris's and the sclera's normal (TEXCOORD9), the redness's (8.xy), the
/// iris's normal (10.xy), and the side (7.y, above 0 on a left eye).
public struct EyeUvs
{
    public float2 iris, scleraNormal, redness, irisNormal;
    public float side;

    [ForceInline] public __init(Interpolants i)
    {
        split(i.texcoord9(), iris, scleraNormal);
        redness = i.texcoord8().xy;
        irisNormal = i.texcoord10().xy;
        side = i.texcoord7().y;
    }
};

/// The eye's shape: the iris's parallax height, the cat pupil's squash (also its radius's power),
/// the pupil's scale and the iris's radius at size 1, the cornea's index ratio, the cat's reach.
static const float kEyeBulgeHeight = 0.1, kEyeCatSquash = 0.8, kEyePupilScale = 1.6666667;
static const float kEyeIrisRadius = 0.45, kEyeCorneaRatio = 0.6666667, kEyeCatReach = 1.3;
/// The pupil's dilation: its widest, its range and its pivot.
static const float kEyeDilateTop = 5.0, kEyeDilateRange = 4.8, kEyeDilatePivot = 4.0;
/// How far the sclera's refraction shifts the iris, the iris UV's scale, and the limbus's.
static const float kEyeScleraShift = 0.7, kEyeIrisScale = 0.8, kEyeLimbusScale = 1.6;
/// A blind eye's edge width and its gain (its inverse).
static const float kEyeBlindEdge = 0.3, kEyeBlindGain = 13.333333;
/// The bulge's lift on the iris's normal, and the normals' strength.
static const float kEyeBulgeLift = 5.0, kEyeNormalStrength = 0.1;

/// @p uv about its centre, turned by @p degrees.
float2 eyeTurn(float2 uv, float degrees)
{
    float radians = degrees * kDegreesToRadians;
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
        EyeUvs sets = EyeUvs(i);
        float2 uv = sets.iris;
        float left = max(sign(sets.side), 0.0);
        float override = mat(EyeOverrideLeftParams) * left;

        // The bulge: the iris's height, highest at its centre.
        float2 irisPos = toSigned((mat(IrisSizeEye) * (uv - 0.5) + 0.5));
        float bulge = powExp2(saturate(1.0 - sqrt(irisPos.x * irisPos.x + irisPos.y * irisPos.y)), 0.5);
        float height = saturate(bulge * kEyeBulgeHeight);

        // The view in tangent space.
        float3 bitangent = cross(geomNormal, tangent.xyz) * tangent.w;
        float3 tanView = tangentView(-viewPos, geomNormal, tangent);
        float invLen = rsqrt(dot(tanView, tanView));
        float2 parallaxUv = float2(uv.x - (tanView.x * height) * invLen, (tanView.y * height) * invLen + uv.y);
        float2 centred = parallaxUv - 0.5;
        float radius = sqrt(centred.x * centred.x + centred.y * centred.y);
        float cat = abs(0.5 - parallaxUv.x) * kEyeCatSquash + abs(0.5 - parallaxUv.y) * powExp2(radius, kEyeCatSquash);

        // The pupil: round, or squeezed into a slit by the cat shape.
        float pupil = mat(PupilSizeEye) * kEyePupilScale;
        float irisRadius = kEyeIrisRadius / mat(IrisSizeEye);
        float3 refr = refract(normalize(viewPos), geomNormal, kEyeCorneaRatio);
        float catShape = lerp(mat(EyeCatShapeRight), mat(EyeCatShapeLeft), left);
        float mask = lerp(smoothCurve(saturate(radius / irisRadius)), smoothCurve(saturate((cat * kEyeCatReach) / irisRadius)),
                          catShape);
        float dilate = powExp2(mask, (kEyeDilateTop - saturate(kEyeDilateTop - pupil) * kEyeDilateRange)) * (pupil - kEyeDilatePivot) + (kEyeDilateTop - pupil);
        float sclera = (1.0 - mask) * kEyeScleraShift;
        float refrT = mad(tangent.z, refr.z, mad(tangent.y, refr.y, refr.x * tangent.x));
        float refrB = mad(bitangent.z, refr.z, mad(bitangent.y, refr.y, bitangent.x * refr.x));
        float scale = dilate * mat(IrisSizeEye);
        float2 irisUv = float2((scale * centred.x + sclera * refrT) * kEyeIrisScale + 0.5,
                               (lerp(1.0, mask, catShape) * kEyeIrisScale) * (scale * centred.y - sclera * refrB) + 0.5);
        float limbusWidth = mat(IrisSizeEye) * mat(LimbusThicknessEye);
        float2 limbusPos = float2(limbusWidth * centred.x + sclera * refrT,
                                  limbusWidth * centred.y - sclera * refrB) * kEyeLimbusScale;
        float limbusRadius = sqrt(limbusPos.x * limbusPos.x + limbusPos.y * limbusPos.y);

        float4 iris = sampleMap(albedo, eyeTurn(irisUv, mat(IrisRotationEye)));
        float2 redUv = eyeTurn(sets.redness, mat(RednessRotationEye));
        float3 white = lerp(sampleMapWith(env::scleraMap, eyeSampler, redUv).xyz, sampleMapWith(env::scleraRedMap, eyeSampler, redUv).xyz,
                            mat(RednessAmountEye));
        float3 inner = lerp(mat(IrisInnerColorEye).xyz, mat(IrisInnerColorLeft).xyz, override);
        float3 outer = lerp(mat(IrisOuterColorEye).xyz, mat(IrisOuterColorLeft).xyz, override);
        float3 irisColor = lumaRec709(iris.xyz) * lerp(inner, outer, sampleMap(env::irisGradientMap, irisUv).x) * mat(IrisBrightnessEye);
        float limbus = smoothCurve(saturate((exp2(log2(limbusRadius)) - mat(LimbusBlurEye)) / (1.0 - mat(LimbusBlurEye))));
        float3 whiteRing = lerp(mat(LimbusBrightnessEye) * mat(IrisOuterColorEye).xyz,
                                saturate(mat(ScleraBrightnessEye) * white), saturate(limbus));
        float3 tint = lerp(mat(EyeScleraTintColor).xyz, mat(EyeScleraTintColorLeft).xyz, override);
        float3 irisLit = saturate(irisColor) * saturate(sampleMap(env::irisShadowMap, irisUv).x + mat(IrisShadowIntensityEye));
        float3 color = lerp(whiteRing * tint, irisLit, iris.w);
        float blind = clamp(min(max((1.0 - radius) - mat(EyeBlindRadius), 0.0), kEyeBlindEdge) * kEyeBlindGain, 0.0, 1.0) *
                      lerp(mat(EyeBlindRight), mat(EyeBlindLeft), left);

        // The iris's normal, bulged along the view, under the sclera's.
        float lift = saturate(bulge) * kEyeBulgeLift;
        float2 bulgeUv = float2((lift * tanView.x) * invLen + sets.irisNormal.x, sets.irisNormal.y - (lift * tanView.y) * invLen);
        float3 irisTn = unpackNormal(sampleMapWith(normal, eyeSampler, bulgeUv).xy);
        float3 scleraTn = unpackNormal(sampleMapWith(normal, eyeSampler, sets.scleraNormal).xy);
        float irisN = iris.w * kEyeNormalStrength;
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
        s.emission = unexposed(sampleMap(worldDyeMask, irisUv).x *
                                 lerp(lerp(mat(ScleraEmissiveStrengthEye), mat(ScleraEmissiveStrengthLeft), override),
                                      lerp(mat(IrisEmissiveStrengthEye), mat(IrisEmissiveStrengthLeft), override), iris.w));
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = 0.0;
        return s;
    }
};
