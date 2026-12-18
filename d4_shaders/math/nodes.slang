// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Nodes graphs of every family share. Each is spelled in the one float order
// all its callers' game programs have; a node the game's compiler reassociated
// differently from graph to graph is spelled by its graph instead.

#include "prelude.slangh"

namespace diablo4
{
/// Pi and its multiples; one over pi (a Lambert lobe's normalisation) and one over
/// two pi (an angle in radians to turns).
public static const float kPi = 3.1415927;
public static const float kHalfPi = 1.5707964;
public static const float kTwoPi = 6.2831855;
public static const float kInvPi = 0.31830987;
public static const float kInvTwoPi = 0.15915494;
/// Degrees to radians as the game spells it: a float above the nearest to pi / 180.
public static const float kDegreesToRadians = 0.017453294;
/// ln 2 (by its bits: the literal rounds a step off) and -log2(e): exp2(x · kNegLog2E) is
/// exp(-x), and log2(t) · kLn2 is ln t.
public static const float kLn2 = asfloat(0x3F317218u);
public static const float kNegLog2E = -1.442695;

/// The probe's order-1 SH with the cosine lobe folded in: pi Y00 and 2 pi / 3 Y1.
public static const float kShBand0 = 0.88622755;
public static const float kShBand1 = 1.0233277;

/// MJP's 5x5 shadow tent in nine bilinear compares: an axis's outer taps weigh 4 - 3s and
/// 1 + 3s and its middle 7, at (3 - 2s) / w0 - 2, (3 + s) / 7 and s / w2 + 2; the centre
/// weighs 7², and all of them 144.
public static const float kTentOuter = 4.0;
public static const float kTentSlope = 3.0;
public static const float kTentMiddle = 7.0;
public static const float kInvTentMiddle = 0.14285715;
public static const float kTentCentre = 49.0;
public static const float kInvTentSum = 0.0069444445;
/// The clouds' shadow is skipped below this strength.
public static const float kMinCloudShadow = 0.001;
/// The probes' cubes span roughness 0..1 over their mips to the seventh.
public static const float kCubeRoughestMip = 7.0;

/// Halves an interpolant that packs two UV sets: @p a its xy, @p b its zw.
[ForceInline] public void split(float4 v, out float2 a, out float2 b)
{
    a = v.xy;
    b = v.zw;
}

/// FLT_EPSILON: keeps a division or a power's base off zero.
public static const float kFloatEpsilon = 1.1920929e-07;

/// The faintest emission a graph writes; fainter glows dither to it or to none
/// (ditheredGlow).
public static const float kGlowFloor = 0.005;
public static const float kInvGlowFloor = 200.0;

/// The alpha a character's cutout keeps from, and the effect shape's (below a
/// thousandth discarded).
public static const float kAlphaCutoff = 0.25;
public static const float kShapeCutoff = 0.001;

/// pow(base, exponent) as the game's compiler lowered it, exp2(log2(base) * exponent):
/// spelled out, since HLSL's pow would let dxc pick its own expansion.
public float powExp2(float base, float exponent) { return exp2(log2(base) * exponent); }
public vector<float, N> powExp2<let N : int>(vector<float, N> base, float exponent) { return exp2(log2(base) * exponent); }

/// A smoothstep's curve of @p t, scaled by @p scale: t * t * scale * (3 - 2t).
public float smoothScaled(float t, float scale) { return t * t * scale * (3.0 - t * 2.0); }  // formula

/// smoothstep's curve of an already saturated @p t, in the game's order (slangc's
/// smoothstep nests the products the other way).
public float smoothCurve(float t) { return t * t * (3.0 - t * 2.0); }  // formula
public float3 smoothCurve(float3 t) { return t * t * (3.0 - t * 2.0); }  // formula

/// The angle of (@p x, @p y) about the origin in turns, 0..1 from the -x axis.
public float angleTurns(float y, float x) { return atan2(y, x) * kInvTwoPi + 0.5; }

/// An angle in @p turns mirrored at 0.25 and 0.75 into 0.25..0.75, so a gradient
/// along it has no seam where the turns wrap.
public float seamlessTurns(float turns)
{
    float folded = frac(turns);
    folded = (folded < 0.75 ? 0.0 : 1.0) * (folded * -2.0 + 1.5) + folded;  // formula
    return (folded > 0.25 ? 0.0 : 1.0) * (folded * -2.0 + 0.5) + folded;  // formula
}

/// How far the dither @p noise pulls a blue-noise material's alpha down: up to
/// 0.9 times BluenoiseAlphaMult.
public static const float kBlueNoiseAlphaCut = -0.9;
public float blueNoiseAlphaCut(float noise) { return noise * kBlueNoiseAlphaCut * mat(BluenoiseAlphaMult); }

/// The exposure's place between 1/8 and 2, 0..1, as the effects fade their glow by it.
public static const float kExposureLow = 0.125;
public static const float kExposureHigh = 2.0;
public static const float kInvExposureRange = 0.53333336;
public float exposureLevel(float exposure)
{
    return saturate((min(max(exposure, kExposureLow), kExposureHigh) - kExposureLow) * kInvExposureRange);
}

/// Whether the unit @p normal lies along the up axis (a planar projection's
/// tangent then falls back to another axis).
public static const float kAlongUpCosine = 0.9999;
public bool alongUp(float3 normal) { return abs(dot(normal, float3(0.0, 0.0, 1.0))) >= kAlongUpCosine; }

/// The game's hash of @p seed, 0..1: the cosine of a big number wrapped by its dot
/// with (e^pi, 2^sqrt 2).
public static const float kHashNumerator = 123456792.0;
public static const float2 kHashWeights = float2(23.140692, 2.6651442);
public static const float kHashSpread = 256.0;
public static const float kHashOffset = 1.00000001e-07;
public float hash(float2 seed)
{
    return frac(cos(fmod(kHashNumerator, dot(seed, kHashWeights) * kHashSpread + kHashOffset)));
}
public float hash(float seed) { return hash(float2(seed, seed)); }

/// How dark a surface gets as it turns down by @p down (1 - its world normal's z).
public static const float kDownDarkeningScale = 1.5;
public static const float kDownDarkeningPower = 5.0;
public float downDarkening(float down) { return saturate(powExp2(down * kDownDarkeningScale, kDownDarkeningPower)); }

/// @p value, or its inverse 1 - value as @p invert goes 0..1.
public float invertBy(float value, float invert) { return (value * -2.0 + 1.0) * invert + value; }

/// @p value lerped toward 1 by @p amount: (1 - value) amount + value, in that order.
[ForceInline] public float towardOne(float value, float amount) { return (1.0 - value) * amount + value; }

/// 1 where @p value is above 0, else 0: a material value read as a switch.
public float asSwitch(float value) { return saturate(ceil(value)); }

/// A @p glow under kGlowFloor dithered against @p threshold (0..1): the floor
/// where the glow reaches threshold's share of it, else none.
/// The graphs that spell it out inline are those whose dither the game's compiler
/// kept as a select, which a call does not reproduce.
public float ditheredGlow(float glow, float threshold)
{
    return glow > kGlowFloor ? glow : (glow * kInvGlowFloor >= threshold ? kGlowFloor : 0.0);
}

/// The template's roughness lerp: below 0.5 it scales the roughness, above it
/// lifts it towards 1.
public float roughnessLerp(float roughness, float lerpValue)
{
    float doubled = lerpValue * 2.0;
    return lerp(saturate(doubled) * roughness, 1.0, saturate(doubled - 1.0));
}

/// The metal the templates write: the map's, a fifth over, saturated.
public static const float kMetalBoost = 1.2;
public float boostedMetal(float metal) { return saturate(metal * kMetalBoost); }

/// A unit normal's z, rebuilt from its @p xy as a two-channel normal map's is.
public float normalZ(float2 xy) { return sqrt(max(1.0 - xy.x * xy.x - xy.y * xy.y, 0.0)); }

/// A tangent-space normal map's texel: xy from 0..1, z rebuilt.
public float3 unpackNormal(float2 texel)
{
    float2 xy = toSigned(texel);
    return float3(xy, normalZ(xy));
}

/// The tangent-space @p normal in view space, as the template transforms it.
public float3 tangentToView(float3 normal, Interpolants i) { return mul(normal, i.tangentFrame()); }

/// The view-space @p direction in the template's tangent space.
public float3 viewToTangent(float3 direction, Interpolants i) { return mul(i.tangentFrame(), direction); }

/// The view-space @p viewDir in the tangent frame of @p tangent (w: the bitangent's sign)
/// and @p normal, unnormalised, as the bumps and parallaxes read it (the bitangent's
/// first term associated as the game's compiler did).
public float3 tangentView(float3 viewDir, float3 normal, float4 tangent)
{
    float3 crossed = cross(normal, tangent.xyz);
    return float3(mad(tangent.z, viewDir.z, mad(tangent.y, viewDir.y, tangent.x * viewDir.x)),
                  mad(crossed.z * tangent.w, viewDir.z,
                      mad(crossed.y * tangent.w, viewDir.y, (tangent.w * viewDir.x) * crossed.x)),
                  mad(normal.z, viewDir.z, mad(normal.y, viewDir.y, normal.x * viewDir.x)));
}

/// tangentView in the template's interpolated frame.
public float3 tangentView(float3 viewDir, Interpolants i) { return tangentView(viewDir, i.viewNormal(), i.viewTangent()); }

/// A view-space @p direction in world space.
public float3 viewToWorld(float3 direction) { return mul((float3x3)scene::inverseView(), direction); }

/// This pixel's world position.
public float3 worldPosition(Interpolants i) { return mul(scene::inverseView(), float4(i.viewPosition(), 1.0)).xyz; }

/// @p color greyed by Helltide's desaturation, as much as the material takes
/// Helltide's mods.
public float3 helltideDesaturate(float3 color)
{
    return lerp(color, saturate(lumaRec709(color)), mat(EnvDoHelltideMods) * scene::helltideDesaturation());
}

/// A detail normal map's xy as one layer: its z faded toward flat by @p weight
/// (0 where its detail set is not taken), and its xy's strength.
public struct DetailLayer
{
    public float2 xy;
    public float z;
    public float strength;

    public __init(float2 detail, float weight, float intensity)
    {
        xy = detail;
        z = (normalZ(detail) - 1.0) * weight + 1.0;
        strength = weight * intensity;
    }
};

/// A normal with detail layers laid over it as the graphs lay them: each layer
/// scales the running normal's xy by its z and adds its own xy by its strength
/// and the running z. The sum is kept unnormalized, with its reciprocal length.
public struct DetailNormal
{
    public float3 laid;
    public float invLen;

    public __init(float3 sum)
    {
        laid = sum;
        invLen = rsqrt(dot(sum, sum));
    }

    /// The first @p layer over the unit normal @p base.
    public __init(float3 base, DetailLayer layer)
    {
        laid = float3(base.xy * layer.z + layer.strength * layer.xy * base.z, base.z * layer.z);
        invLen = rsqrt(dot(laid, laid));
    }

    /// The next @p layer, the running xy scaled by (invLen * layer.z).
    public DetailNormal over(DetailLayer layer)
    {
        float z = invLen * laid.z;
        return DetailNormal(float3((invLen * layer.z) * laid.xy + layer.strength * layer.xy * z, z * layer.z));
    }

    /// The next @p layer, the running xy scaled by layer.z and then by invLen: the
    /// graphs that spell it so round differently from over().
    public DetailNormal overStepwise(DetailLayer layer)
    {
        float z = invLen * laid.z;
        return DetailNormal(float3(laid.xy * layer.z * invLen + layer.strength * layer.xy * z, z * layer.z));
    }

    /// The laid normal, unit length.
    public float3 unit() { return invLen * laid; }
};
} // namespace diablo4
