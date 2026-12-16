// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// What the frame's lights share: UE4's deferred model as the game ships it.
// GGX (stretched along a tangent for the anisotropic model) with Smith-Schlick
// visibility, a Marschner-style hair, the sphere light's representative point
// and energy normalisation, and the local lights' falloffs.
//
// CBStatic 2 scales the result: x the diffuse, y the specular. Rows 6, 7 and 9
// are the hair's: 6 the lobes' weights (x R, z TT, w the scattered rest), 7.x the
// scattered rest's tint exponent and 7.yz the albedo luma range 9.xy blends over.

implementing d4_shaders;
using namespace diablo4;

namespace diablo4::brdf
{
/// GGX's alpha never drops below 0.089².
static const float kBrdfMinAlpha = 0.00792100001;

/// The direction to a light and the cosines the lobes take from it.
public struct LightDots
{
    public float3 L;
    public float NoV;
    public float NoL;
    public float VoL;
    public float NoH;
    public float VoH;
};

public LightDots lightDots(float3 N, float3 V, float3 L)
{
    LightDots d;
    d.L = L;
    d.NoV = dot(N, V);
    d.NoL = dot(N, L);
    d.VoL = dot(V, L);
    // The half vector's cosines without forming it: |V + L| = sqrt(2 + 2 V.L).
    float invLenH = rsqrt(d.VoL * 2.0 + 2.0);
    d.NoH = saturate(invLenH * (d.NoL + d.NoV));
    d.VoH = saturate(invLenH * d.VoL + invLenH);
    return d;
}

/// GGX's alpha and its square, and the share of the peak a sphere light keeps.
public struct Roughness
{
    public float a;
    public float a2;
    public float energy;
};

public Roughness roughness(float roughness)
{
    Roughness r;
    r.a = max(roughness * roughness, kBrdfMinAlpha);
    r.a2 = r.a * r.a;
    r.energy = 1.0;
    return r;
}

/// A sphere light's representative point: the direction to its centre moved
/// toward the reflection ray @p R, by at most @p radius.
public float3 sphereLightDirection(float3 toLight, float3 R, float radius)
{
    float3 centerToRay = R * dot(toLight, R) - toLight;
    return normalize(centerToRay * saturate(rsqrt(dot(centerToRay, centerToRay)) * radius) + toLight);
}

/// n.l of a sphere of angular radius asin(@p sinAlpha) partly below the horizon.
public float sphereHorizonNoL(float NoL, float sinAlpha)
{
    if (NoL < sinAlpha)
    {
        float x = sinAlpha + NoL;
        return min(x * x / (sinAlpha * 4.0), x * 0.5);
    }
    return NoL;
}

/// The sphere light's energy normalisation: its soft radius roughens the lobe,
/// its size widens it, and the peak keeps a2 / a2' of its height.
public Roughness sphereRoughness(Roughness r, float VoH, float sinAlpha, float sinAlphaSoft)
{
    if (sinAlphaSoft > 0.001)
    {
        r.a2 = saturate(sinAlphaSoft * sinAlphaSoft / (VoH * 3.6 + 0.4) + r.a2);
        r.a = sqrt(r.a2);
    }
    if (sinAlpha > 0.001)
        r.energy = r.a2 / (0.25 * sinAlpha * (r.a * 3.0 + sinAlpha) / (VoH + 0.001) + r.a2);
    return r;
}

/// GGX (Trowbridge-Reitz).
public float distributionGgx(float a2, float NoH)
{
    float d = (a2 * NoH - NoH) * NoH + 1.0;
    return a2 / (d * d * kPi);
}

/// GGX of alpha @p ax across the tangent and @p ay along it. The game keeps the
/// denominator's sum at 1 or more.
public float distributionGgxAniso(float ax, float ay, float NoH, float BoH, float ToH)
{
    float b = BoH / ax;
    float t = ToH / ay;
    float d = max(b * b + NoH * NoH + t * t, 1.0);
    return 1.0 / (d * d * (ax * kPi * ay));
}

public float3 fresnelSchlick(float3 f0, float VoH)
{
    float x = 1.0 - VoH;
    float x2 = x * x;
    return (1.0 - f0) * (x2 * x2 * x) + f0;
}

/// Smith's visibility, Schlick's approximation with k = a / 2: 1 / (G1(l) G1(v)).
public float visibilitySchlick(float a, float NoV, float NoL)
{
    float k = a * 0.5;
    float v = saturate(NoV) * (1.0 - k) + k;
    float l = saturate(NoL) * (1.0 - k) + k;
    return 1.0 / (l * v);
}

/// A light's two terms, kept apart: lights scale their specular on its own.
public struct LightResult
{
    public float3 specular;
    public float3 diffuse;
};

/// Hair's lobe: a Gaussian exp(-x² / 2) over @p norm, in base 2.
float hairLobe(float x, float norm) { return exp2(x * x * -0.721347511) / norm; }

/// Schlick's Fresnel of one channel, as the hair spells it.
float hairFresnel(float f0, float cosine)
{
    float x = 1.0 - cosine;
    float x2 = x * x;
    return x2 * x2 * (x * (1.0 - f0)) + f0;
}

/// The angles a fibre along T is lit in.
public struct HairAngles
{
    /// L and V projected into the plane across the fibre.
    public float3 Lp;
    public float3 Vp;
    /// sin(theta_l) + sin(theta_v).
    public float sinSum;
    public float cosHalfThetaD;
    public float cosPhi;
    public float cosHalfPhi;
};

public HairAngles hairAngles(float3 T, float3 V, float3 L)
{
    float sinL = dot(L, T);
    float sinV = dot(V, T);
    HairAngles h;
    h.Lp = normalize(L - sinL * T);
    h.Vp = normalize(V - sinV * T);
    float cosThetaD = dot(V, h.Vp) * dot(L, h.Lp) - sinV * sinL;
    h.cosHalfThetaD = sqrt(saturate(cosThetaD * 0.5 + 0.5));
    h.cosPhi = dot(h.Lp, h.Vp);
    h.cosHalfPhi = sqrt(saturate(h.cosPhi * 0.5 + 0.5));
    h.sinSum = sinV + sinL;
    return h;
}

/// R's longitudinal lobe, shifted toward the root.
public float hairLobeR(HairAngles h, float width, float shift)
{
    return hairLobe((h.sinSum + shift * 2.0) / width, width * 2.50662827);
}

/// TT, through the fibre: a lobe twice as wide, the Fresnel's complement on the
/// way in and out, the absorption along the path, spread in azimuth by
/// e^(17 cos(phi) - 16.78).
public float3 hairTransmission(HairAngles h, float width, float shift, float f0, float3 color)
{
    float m = hairLobe((h.sinSum - shift * 4.0) / (width * 2.0), width * 5.01325655);
    float f = hairFresnel(f0, h.cosHalfThetaD * 0.5);
    return m * ((1.0 - f) * (1.0 - f) * f) * pow(color, 0.8 / h.cosHalfThetaD) *
           exp2(h.cosPhi * 24.525816 - 24.2084236);
}

/// Where the albedo's luma sits in CBStatic 7.yz, 0..1: what rows 8 and 9 blend by.
public float hairLumaRamp(float luma)
{
    float4 range = gStatic[7];
    return saturate((luma - range.y) / (range.z - range.y));
}

/// The scattered rest's colour: (1 + cos) / 4pi, tinted toward the albedo's hue
/// as the light is occluded, times the albedo raised to CBStatic 7.x.
public float3 hairScatterColor(HairAngles h, float3 L, float3 color, float luma, float occlusion)
{
    float scatter = (dot(h.Vp, L) + 1.0) * 0.0795774683;
    return scatter * pow(color / max(luma, 1e-4), 1.0 - occlusion) * pow(color, gStatic[7].x);
}

/// The scattered rest's strength: the metalness bits doubled, times 9.xy blended by the ramp.
public float hairScatterStrength(D4GBufferPixel px, float ramp)
{
    return px.metal * 2.0 * ((gStatic[9].y - gStatic[9].x) * ramp + gStatic[9].x);
}

/// Hair under a local light: R and TT lobes in the longitudinal angle, of width
/// saturate(a + 0.2), and the scattered rest. @p f0 is the red channel of the
/// light's specular colour.
public LightResult shadeHair(D4GBufferPixel px, float3 V, LightDots d, Roughness r, float3 radiance,
                                 float f0)
{
    float shift = px.tangentParameter;
    float width = saturate(r.a + 0.2);
    HairAngles h = hairAngles(px.tangent, V, d.L);
    float3 color = px.diffuseColor;
    float luma = lumaRec709(color);

    float R = saturate(d.VoL + 1.0) * 0.25 * h.cosHalfPhi * hairLobeR(h, width, shift) *
              hairFresnel(f0, sqrt(d.VoL * 0.5 + 0.5));
    float3 TT = hairTransmission(h, width, shift, f0, color) * gStatic[6].z;
    float3 rest = hairScatterColor(h, d.L, color, luma, px.occlusion) * gStatic[6].w *
                  hairScatterStrength(px, hairLumaRamp(luma));

    float3 lit = radiance * px.occlusion;
    LightResult o;
    o.specular = max((TT + gStatic[6].x * R) * saturate(dot(h.Vp, d.L)), 0.0) * lit * gStatic[2].y;
    o.diffuse = max(rest, 0.0) * lit * gStatic[2].x;
    return o;
}

/// One light on a G-buffer pixel. @p radiance is the light's colour at the
/// pixel, its falloff applied; @p f0 the specular colour it lights.
public LightResult shadeLight(D4GBufferPixel px, float3 V, LightDots d, Roughness r, float3 radiance,
                                  float3 f0)
{
    [branch]
    if (px.model == gbuffer::ShadingModel.Hair)
        return shadeHair(px, V, d, r, radiance, f0.r);
    return shadeSurface(px, V, d, r, radiance, f0);
}

/// Every model but hair: GGX, anisotropic along the tangent where the model is,
/// and Lambert's diffuse, skin's wrapped.
public LightResult shadeSurface(D4GBufferPixel px, float3 V, LightDots d, Roughness r, float3 radiance,
                                    float3 f0)
{
    float D;
    [branch]
    if (px.model == gbuffer::ShadingModel.Anisotropic)
    {
        float3 H = normalize(d.L + V);
        float3 bitangent = normalize(cross(px.normal, px.tangent));
        float ay = (r.a - kBrdfMinAlpha) * (1.0 - px.tangentParameter) + kBrdfMinAlpha;
        D = distributionGgxAniso(r.a, ay, d.NoH, dot(bitangent, H), dot(px.tangent, H));
    }
    else
        D = distributionGgx(r.a2, d.NoH);
    float3 F = fresnelSchlick(f0, d.VoH);
    float3 specular = max(F * 0.25 * (D * r.energy) * visibilitySchlick(r.a, d.NoV, d.NoL), 0.0);

    // Skin wraps n.l by a tenth of CBStatic 3.y, normalised.
    float wrap = px.model == gbuffer::ShadingModel.Skin ? gStatic[3].y * 0.1 : 0.0;
    float3 lit = radiance * px.occlusion * saturate((wrap + d.NoL) / ((wrap + 1.0) * (wrap + 1.0)));
    LightResult o;
    o.specular = gStatic[2].y * specular * lit;
    o.diffuse = (1.0 - F) * (px.diffuseColor * kInvPi) * lit * gStatic[2].x;
    return o;
}

/// The window a local light fades to zero by at its radius: saturate(1 - (d/r)^4)^2.
public float radiusWindow(float dist, float invRadius)
{
    float x = invRadius * dist;
    float x2 = x * x;
    float w = saturate(1.0 - x2 * x2);
    return w * w;
}

/// Inverse-square falloff, kept finite by @p bias, within the window.
public float inverseSquareFalloff(float window, float dist, float bias)
{
    return window * (1.0 / (dist * dist + 1e-4 + bias * bias));
}

/// A light with an exponent fades by the window raised to it instead.
public float lightFalloff(float window, float dist, float bias, float exponent)
{
    [branch]
    if (exponent > 1e-4)
        return pow(window, exponent);
    return inverseSquareFalloff(window, dist, bias);
}
} // namespace diablo4::brdf
