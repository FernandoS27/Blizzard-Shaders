// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The image-based lights' frame programs: the split-sum table a probe's
// specular reads (the environment BRDF of Karis' "Real Shading in UE4"), and
// the probe's ambient over the G-buffer, by spherical harmonics or by its cube.

#include "prelude.slangh"

namespace diablo4::ibl
{
static const uint kSplitSumSamples = 1024;
/// Past this |n.z| the tangent frame is built from x, not z.
static const float kUpLimit = 0.999;
/// The order-1 SH with the cosine lobe folded in: pi Y00 and 2 pi / 3 Y1.
static const float kShBand0 = 0.88622755;
static const float kShBand1 = 1.0233277;
/// The cube's mips span roughness 0..1 over seven.
static const float kCubeRoughestMip = 7.0;
/// The split sum's alpha floor, Schlick's power, and the glass model 5 refracts through.
static const float kSplitSumMinAlpha = 0.001;
static const float kSchlickPower = 5.0;
static const float kGlassIor = 1.5;

// ---- The split sum

/// A GGX-distributed half vector about the normal n, for the sample pair xi
/// and a2 the squared GGX alpha; n's tangent frame is the course notes'.
float3 importanceSampleGgx(float2 xi, float a2, float3 n)
{
    float phi = kTwoPi * xi.x;
    float cosTheta = sqrt((1.0 - xi.y) / (1.0 + (a2 - 1.0) * xi.y));
    float sinTheta = sqrt(1.0 - cosTheta * cosTheta);
    float3 h = float3(sinTheta * cos(phi), sinTheta * sin(phi), cosTheta);

    float3 up = abs(n.z) < kUpLimit ? float3(0.0, 0.0, 1.0) : float3(1.0, 0.0, 0.0);
    float3 tangentX = normalize(cross(up, n));
    float3 tangentY = cross(n, tangentX);
    return tangentX * h.x + tangentY * h.y + n * h.z;
}

/// Schlick-Smith's G1 with k = a / 2, as Karis fits it for image-based light.
float smithG1(float nDotX, float k)
{
    return nDotX / ((1.0 - k) * nDotX + k);
}

/// The probe's irradiance about a world-space normal from its order-1 SH
/// (CBCommon 45..47, a colour a row: L0, L1y, L1z, L1x), the cosine lobe's
/// convolution folded into the basis (pi·Y00 and 2pi/3·Y1).
float3 shIrradiance(float3 n)
{
    float4 basis = float4(kShBand0, n.y * -kShBand1, n.z * kShBand1, n.x * -kShBand1);
    return float3(dot(basis, frame::shCoefficients(0)), dot(basis, frame::shCoefficients(1)), dot(basis, frame::shCoefficients(2)));
}

/// The probe's cube along a view-space direction, at the roughness's mip
/// (seven mips span roughness 0..1).
float3 cube(float3 direction, float roughness)
{
    return pass9.SampleLevel(passSampler2, scene::probeCoord(mul(frame::viewRotationToWorld(), direction)), roughness * kCubeRoughestMip).rgb;
}

/// The split-sum table (slot 19): F0's scale and bias for a roughness and a cosine.
float2 splitSum(float roughness, float cosine)
{
    return pass19.SampleLevel(passSampler1, float2(roughness, cosine), 0.0).xy;
}

/// 1 - the specular colour, as the game spells it: (1 - F0) less the metal's
/// share. The rounding differs from 1 - specularColor, so this re-derives the
/// dielectric F0 and the colours' metal the decode keeps to itself.
float3 specularComplement(D4GBufferPixel px)
{
    float dielectric = px.model == gbuffer::ShadingModel.Skin ? gbuffer::kSkinF0 : px.reflectance * px.reflectance * gbuffer::kReflectanceToF0;
    float metal = px.model == gbuffer::ShadingModel.Hair ? 0.0 : px.metal;
    return (1.0 - dielectric) - (px.albedo - dielectric) * metal;
}

/// A unit-area Gaussian of standard deviation width, at x.
float gaussian(float x, float width)
{
    float t = x / width;
    return exp2(t * t * brdf::kNegHalfLog2e) / (width * brdf::kSqrtTwoPi);
}

/// Schlick's Fresnel for a cosine, the fifth power by squares.
float schlick(float cosine, float f0)
{
    float x = 1.0 - cosine;
    float x2 = x * x;
    return x2 * x2 * (x * (1.0 - f0)) + f0;
}

/// Hair's ambient (shading model 3): the SH irradiance through UE4's hair
/// shading with the light along the normal: Marschner's R and TRT lobes, and
/// Kajiya-Kay's wrapped diffuse, scaled as CBStatic rows 6, 7 and 9 say. The
/// tangent runs along the strand, its parameter tilts the cuticle's scales,
/// and the metalness bits are the multiple scattering's strength.
float3 hair(D4GBufferPixel px, float3 v, float nDotV)
{
    float3 n = px.normal;
    float3 tangent = px.tangent;
    float shift = px.tangentParameter;
    float3 diffuse = px.diffuseColor;
    float f0 = px.specularColor.r;

    float width = saturate(max(px.roughness * px.roughness, brdf::kBrdfMinAlpha) + brdf::kHairMinWidth);
    float sinThetaL = dot(n, tangent);
    float sinThetaV = dot(v, tangent);
    float sinThetaSum = sinThetaV + sinThetaL;
    float3 lp = normalize(n - sinThetaL * tangent);
    float3 vp = normalize(v - sinThetaV * tangent);
    float cosThetaD = sqrt(saturate((dot(v, vp) * dot(n, lp) - sinThetaV * sinThetaL) * 0.5 + 0.5));
    float cosPhi = dot(lp, vp);
    float cosHalfPhi = sqrt(saturate(cosPhi * 0.5 + 0.5));

    float reflected = saturate(nDotV + 1.0) * brdf::kHairRWeight * cosHalfPhi * gaussian(sinThetaSum + shift * 2.0, width)
                      * schlick(sqrt(nDotV * 0.5 + 0.5), f0);

    float fresnelTrt = schlick(cosThetaD * 0.5, f0);
    float attenuationTrt = (1.0 - fresnelTrt) * (1.0 - fresnelTrt) * fresnelTrt;
    float azimuthTrt = exp2(cosPhi * brdf::kHairAzimuthScale - brdf::kHairAzimuthBias);
    float3 trt = gaussian(sinThetaSum - shift * brdf::kHairTtShift, width * 2.0) * attenuationTrt
                 * pow(diffuse, brdf::kHairAbsorption / cosThetaD) * azimuthTrt * scene::hairTransmissionScale();

    float wrap = (dot(vp, n) + 1.0) * (brdf::kHairScatterQuarter * kInvPi);
    float2 range = scene::hairLumaRange();
    float scatterByLuma = saturate((lumaRec709(diffuse) - range.x) / (range.y - range.x));
    float3 scattered = pow(diffuse, scene::hairAlbedoPower()) * wrap * scene::hairScatterScale()
                       * (px.metal * 2.0 * lerp(scene::hairScatterDark(), scene::hairScatterBright(), scatterByLuma));

    float3 specular = (trt + scene::hairReflectionScale() * reflected) * saturate(dot(vp, n));
    float3 irradiance = shIrradiance(mul(frame::viewRotationToWorld(), n));
    return (scene::diffuseScale() * max(scattered, 0.0) + scene::specularScale() * max(specular, 0.0)) * irradiance;
}

/// Model 5's profile colour, the light it lets through: RT0.w's and RT3.w's
/// top nibbles and RT2.w, gamma 2.2.
float3 profileColor(D4GBufferPixel px)
{
    float3 encoded = float3(gbuffer::topNibble(px.extras.x) * gbuffer::kNibbleStep, px.extras.y,
                            gbuffer::topNibble(px.extras.z) * gbuffer::kNibbleStep);
    return pow(encoded, kGamma);
}
} // namespace diablo4::ibl

/// The split sum's second term for a roughness (u) and N·V (v): the scale (r)
/// and bias (g) of F0 in the integral of the specular BRDF over the hemisphere.
/// The sample pairs are the Hammersley texture's (slot 1), one per column,
/// read at the column's centre.
[shader("fragment")]
public float4 splitsum_ps_main(Interpolants i) : SV_Target
{
    float roughness = i.texcoord0().x;
    float nDotV = i.texcoord0().y;
    float3 v = float3(sqrt(1.0 - nDotV * nDotV), 0.0, nDotV);
    float a = roughness * roughness;

    float scale = 0.0;
    float bias = 0.0;
    float u = 0.5 / ibl::kSplitSumSamples;
    for (uint s = 0; s < ibl::kSplitSumSamples; ++s)
    {
        float2 xi = pass1.Sample(passSampler0, float2(u, 0.0)).xy;
        float3 h = ibl::importanceSampleGgx(xi, a * a, float3(0.0, 0.0, 1.0));
        float vDotHRaw = dot(v, h);
        float3 l = 2.0 * vDotHRaw * h - v;
        float nDotL = saturate(l.z);
        float vDotH = saturate(vDotHRaw);
        if (nDotL > 0.0)
        {
            float nDotH = saturate(h.z);
            float k = max(a, ibl::kSplitSumMinAlpha) * 0.5;
            float gVis = ibl::smithG1(nDotV, k) * vDotH * ibl::smithG1(nDotL, k) / (nDotH * nDotV);
            float fresnel = pow(1.0 - vDotH, ibl::kSchlickPower);
            scale += (1.0 - fresnel) * gVis;
            bias += fresnel * gVis;
        }
        u += 1.0 / ibl::kSplitSumSamples;
    }
    return float4(scale / ibl::kSplitSumSamples, bias / ibl::kSplitSumSamples, 0.0, 0.0);
}

// ---- The probe's ambient

/// The SH program: the probe's diffuse ambient, the diffuse colour less what
/// the specular takes, by the irradiance over pi.
[shader("fragment")]
public float4 light_ibl_sh_ps_main(Interpolants i) : SV_Target
{
    D4GBufferPixel px = gbuffer::readGBuffer(i.texcoord0().xy);
    float3 irradiance = ibl::shIrradiance(mul(frame::viewRotationToWorld(), px.normal));
    float3 ambient = px.occlusion * kInvPi * px.diffuseColor * ibl::specularComplement(px) * irradiance;
    return float4(ambient * scene::diffuseScale() * scene::ambientScale(), 1.0);
}

/// The cube program: the probe's specular from its cube and the split sum (for
/// hair, its whole ambient from the SH), plus the light model 5 lets through,
/// refracted as by glass.
[shader("fragment")]
public float4 light_ibl_env_ps_main(Interpolants i) : SV_Target
{
    float2 uv = i.texcoord0().xy;
    D4GBufferPixel px = gbuffer::readGBuffer(uv);
    float3 position = gbuffer::viewPositionFromDepth(uv, pass39.SampleLevel(passSampler3, uv, 0.0).x);
    float3 v = normalize(-position);
    float nDotV = dot(px.normal, v);

    float3 color;
    if (px.model == gbuffer::ShadingModel.Hair)
    {
        color = ibl::hair(px, v, nDotV);
    }
    else
    {
        // The split sum's cosine is biased by CBStatic 3.z (0 in route B).
        float3 env = ibl::cube(-reflect(v, px.normal), px.roughness);
        float2 brdf = ibl::splitSum(px.roughness, saturate(nDotV - scene::splitSumBias()));
        color = env * px.occlusion * scene::specularScale() * (px.specularColor * brdf.x + brdf.y);
    }

    if (px.model == gbuffer::ShadingModel.ProfiledFull)
    {
        float3 through = refract(normalize(position), px.normal, 1.0 / ibl::kGlassIor);
        float3 env = ibl::cube(through, px.roughness);
        float2 brdf = ibl::splitSum(px.roughness, saturate(dot(through, v)));
        color += ibl::profileColor(px) * px.occlusion * env * (brdf.x + brdf.y) * scene::transmissionScale();
    }
    return float4(color, 1.0);
}
