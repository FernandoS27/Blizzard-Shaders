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

static const float kD4BrdfPi = 3.14159274;
static const float kD4BrdfInvPi = 0.318309873;
/// GGX's alpha never drops below 0.089².
static const float kD4BrdfMinAlpha = 0.00792100001;

/// The direction to a light and the cosines the lobes take from it.
public struct D4LightDots
{
    public float3 L;
    public float NoV;
    public float NoL;
    public float VoL;
    public float NoH;
    public float VoH;
};

public D4LightDots d4LightDots(float3 N, float3 V, float3 L)
{
    D4LightDots d;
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
public struct D4Roughness
{
    public float a;
    public float a2;
    public float energy;
};

public D4Roughness d4Roughness(float roughness)
{
    D4Roughness r;
    r.a = max(roughness * roughness, kD4BrdfMinAlpha);
    r.a2 = r.a * r.a;
    r.energy = 1.0;
    return r;
}

/// A sphere light's representative point: the direction to its centre moved
/// toward the reflection ray @p R, by at most @p radius.
public float3 d4SphereLightDirection(float3 toLight, float3 R, float radius)
{
    float3 centerToRay = R * dot(toLight, R) - toLight;
    return normalize(centerToRay * saturate(rsqrt(dot(centerToRay, centerToRay)) * radius) + toLight);
}

/// n.l of a sphere of angular radius asin(@p sinAlpha) partly below the horizon.
public float d4SphereHorizonNoL(float NoL, float sinAlpha)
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
public D4Roughness d4SphereRoughness(D4Roughness r, float VoH, float sinAlpha, float sinAlphaSoft)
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
public float d4DistributionGgx(float a2, float NoH)
{
    float d = (a2 * NoH - NoH) * NoH + 1.0;
    return a2 / (d * d * kD4BrdfPi);
}

/// GGX of alpha @p ax across the tangent and @p ay along it. The game keeps the
/// denominator's sum at 1 or more.
public float d4DistributionGgxAniso(float ax, float ay, float NoH, float BoH, float ToH)
{
    float b = BoH / ax;
    float t = ToH / ay;
    float d = max(b * b + NoH * NoH + t * t, 1.0);
    return 1.0 / (d * d * (ax * kD4BrdfPi * ay));
}

public float3 d4FresnelSchlick(float3 f0, float VoH)
{
    float x = 1.0 - VoH;
    float x2 = x * x;
    return (1.0 - f0) * (x2 * x2 * x) + f0;
}

/// Smith's visibility, Schlick's approximation with k = a / 2: 1 / (G1(l) G1(v)).
public float d4VisibilitySchlick(float a, float NoV, float NoL)
{
    float k = a * 0.5;
    float v = saturate(NoV) * (1.0 - k) + k;
    float l = saturate(NoL) * (1.0 - k) + k;
    return 1.0 / (l * v);
}

/// A light's two terms, kept apart: lights scale their specular on its own.
public struct D4LightResult
{
    public float3 specular;
    public float3 diffuse;
};

/// Hair's lobe: a Gaussian exp(-x² / 2) over @p norm, in base 2.
float d4HairLobe(float x, float norm) { return exp2(x * x * -0.721347511) / norm; }

/// Schlick's Fresnel of one channel, as the hair spells it.
float d4HairFresnel(float f0, float cosine)
{
    float x = 1.0 - cosine;
    float x2 = x * x;
    return x2 * x2 * (x * (1.0 - f0)) + f0;
}

/// The angles a fibre along T is lit in.
public struct D4HairAngles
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

public D4HairAngles d4HairAngles(float3 T, float3 V, float3 L)
{
    float sinL = dot(L, T);
    float sinV = dot(V, T);
    D4HairAngles h;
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
public float d4HairLobeR(D4HairAngles h, float width, float shift)
{
    return d4HairLobe((h.sinSum + shift * 2.0) / width, width * 2.50662827);
}

/// TT, through the fibre: a lobe twice as wide, the Fresnel's complement on the
/// way in and out, the absorption along the path, spread in azimuth by
/// e^(17 cos(phi) - 16.78).
public float3 d4HairTransmission(D4HairAngles h, float width, float shift, float f0, float3 color)
{
    float m = d4HairLobe((h.sinSum - shift * 4.0) / (width * 2.0), width * 5.01325655);
    float f = d4HairFresnel(f0, h.cosHalfThetaD * 0.5);
    return m * ((1.0 - f) * (1.0 - f) * f) * pow(color, 0.8 / h.cosHalfThetaD) *
           exp2(h.cosPhi * 24.525816 - 24.2084236);
}

/// Where the albedo's luma sits in CBStatic 7.yz, 0..1: what rows 8 and 9 blend by.
public float d4HairLumaRamp(float luma)
{
    float4 range = gStatic[7];
    return saturate((luma - range.y) / (range.z - range.y));
}

/// The scattered rest's colour: (1 + cos) / 4pi, tinted toward the albedo's hue
/// as the light is occluded, times the albedo raised to CBStatic 7.x.
public float3 d4HairScatterColor(D4HairAngles h, float3 L, float3 color, float luma, float occlusion)
{
    float scatter = (dot(h.Vp, L) + 1.0) * 0.0795774683;
    return scatter * pow(color / max(luma, 1e-4), 1.0 - occlusion) * pow(color, gStatic[7].x);
}

/// The scattered rest's strength: the metalness bits doubled, times 9.xy blended by the ramp.
public float d4HairScatterStrength(D4GBufferPixel px, float ramp)
{
    return px.metal * 2.0 * ((gStatic[9].y - gStatic[9].x) * ramp + gStatic[9].x);
}

/// Hair under a local light: R and TT lobes in the longitudinal angle, of width
/// saturate(a + 0.2), and the scattered rest. @p f0 is the red channel of the
/// light's specular colour.
public D4LightResult d4ShadeHair(D4GBufferPixel px, float3 V, D4LightDots d, D4Roughness r, float3 radiance,
                                 float f0)
{
    float shift = px.tangentParameter;
    float width = saturate(r.a + 0.2);
    D4HairAngles h = d4HairAngles(px.tangent, V, d.L);
    float3 color = px.diffuseColor;
    float luma = d4LumaRec709(color);

    float R = saturate(d.VoL + 1.0) * 0.25 * h.cosHalfPhi * d4HairLobeR(h, width, shift) *
              d4HairFresnel(f0, sqrt(d.VoL * 0.5 + 0.5));
    float3 TT = d4HairTransmission(h, width, shift, f0, color) * gStatic[6].z;
    float3 rest = d4HairScatterColor(h, d.L, color, luma, px.occlusion) * gStatic[6].w *
                  d4HairScatterStrength(px, d4HairLumaRamp(luma));

    float3 lit = radiance * px.occlusion;
    D4LightResult o;
    o.specular = max((TT + gStatic[6].x * R) * saturate(dot(h.Vp, d.L)), 0.0) * lit * gStatic[2].y;
    o.diffuse = max(rest, 0.0) * lit * gStatic[2].x;
    return o;
}

/// One light on a G-buffer pixel. @p radiance is the light's colour at the
/// pixel, its falloff applied; @p f0 the specular colour it lights.
public D4LightResult d4ShadeLight(D4GBufferPixel px, float3 V, D4LightDots d, D4Roughness r, float3 radiance,
                                  float3 f0)
{
    [branch]
    if (px.model == kD4ShadingHair)
        return d4ShadeHair(px, V, d, r, radiance, f0.r);
    return d4ShadeSurface(px, V, d, r, radiance, f0);
}

/// Every model but hair: GGX, anisotropic along the tangent where the model is,
/// and Lambert's diffuse, skin's wrapped.
public D4LightResult d4ShadeSurface(D4GBufferPixel px, float3 V, D4LightDots d, D4Roughness r, float3 radiance,
                                    float3 f0)
{
    float D;
    [branch]
    if (px.model == kD4ShadingAnisotropic)
    {
        float3 H = normalize(d.L + V);
        float3 bitangent = normalize(cross(px.normal, px.tangent));
        float ay = (r.a - kD4BrdfMinAlpha) * (1.0 - px.tangentParameter) + kD4BrdfMinAlpha;
        D = d4DistributionGgxAniso(r.a, ay, d.NoH, dot(bitangent, H), dot(px.tangent, H));
    }
    else
        D = d4DistributionGgx(r.a2, d.NoH);
    float3 F = d4FresnelSchlick(f0, d.VoH);
    float3 specular = max(F * 0.25 * (D * r.energy) * d4VisibilitySchlick(r.a, d.NoV, d.NoL), 0.0);

    // Skin wraps n.l by a tenth of CBStatic 3.y, normalised.
    float wrap = px.model == kD4ShadingSkin ? gStatic[3].y * 0.1 : 0.0;
    float3 lit = radiance * px.occlusion * saturate((wrap + d.NoL) / ((wrap + 1.0) * (wrap + 1.0)));
    D4LightResult o;
    o.specular = gStatic[2].y * specular * lit;
    o.diffuse = (1.0 - F) * (px.diffuseColor * kD4BrdfInvPi) * lit * gStatic[2].x;
    return o;
}

/// The window a local light fades to zero by at its radius: saturate(1 - (d/r)^4)^2.
public float d4RadiusWindow(float dist, float invRadius)
{
    float x = invRadius * dist;
    float x2 = x * x;
    float w = saturate(1.0 - x2 * x2);
    return w * w;
}

/// Inverse-square falloff, kept finite by @p bias, within the window.
public float d4InverseSquareFalloff(float window, float dist, float bias)
{
    return window * (1.0 / (dist * dist + 1e-4 + bias * bias));
}

/// A light with an exponent fades by the window raised to it instead.
public float d4LightFalloff(float window, float dist, float bias, float exponent)
{
    [branch]
    if (exponent > 1e-4)
        return pow(window, exponent);
    return d4InverseSquareFalloff(window, dist, bias);
}
