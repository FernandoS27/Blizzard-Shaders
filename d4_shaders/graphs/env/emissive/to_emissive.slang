// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `*_basic_to_emissive_mult_mask`: the world-dyed surface turning, as EnvFadeTime
// runs, into the charred glow (EnvSceneMult's); past the turn the charred maps
// replace the plain ones. The scene's turns through a band of the colour ramp, the
// faded ones blend straight across.

#include "prelude.slangh"

/// The turning surfaces' sets: the object position on TEXCOORD7, the props' maps on
/// 8-10 with the burn on 9.zw and the second mask on 10.xy.
public struct ToEmissiveUvs
{
    public env::Uvs maps;
    public float3 objectPos;
    public float2 burn, mask;

    public __init(Interpolants i)
    {
        objectPos = i.texcoord7().xyz;
        split(i.texcoord8(), maps.albedo, maps.aoSecond);
        split(i.texcoord9(), maps.aoThird, burn);
        split(i.texcoord10(), mask, maps.dyeMask);
    }
};

namespace diablo4::env
{
/// The charring a surface turns into, and the world-dyed colour it turns from.
public struct Charring
{
    public float occlusion;  ///< the charred occlusion map's
    public float3 normal;    ///< the charred normal map's, tangent space
    public float glow, darkening, fade;
    public float4 base;      ///< the plain albedo map
    public float3 color;     ///< the plain albedo, world-dyed
    public float3 ramp, glowing;
}

public Charring charring(ToEmissiveUvs uv, Interpolants i)
{
    Charring c;
    float edge = charredEdge(uv.objectPos, kCharPulseRate);
    c.occlusion = sampleMap(charredAoMap, uv.maps.albedo).x;
    float m12 = sampleMap(emissiveMask2Map, uv.mask).x;
    float mask1b = (1.0 - m12) * mat(EnvEmissiveMask1BInfluence) + m12;
    float burn = saturate(mask1b * 2.0 * sampleMap(burnMap, uv.burn).x);
    float aoTerm = matOn(EnvStaticSimpleAO) ? 0.0 : (1.0 - c.occlusion) * 2.0 - 1.0;
    c.normal = unpackNormal(sampleMap(charredNormalMap, uv.maps.albedo).xy);
    float down = 1.0 - viewToWorld(tangentToView(c.normal, i)).z;
    float spread = charredSpread(edge, burn, aoTerm, c.occlusion, down);
    c.glow = pow(spread, mat(CharredPower)) * i.color0().w;
    c.darkening = downDarkening(down) * i.color0().w;

    c.base = sampleMap(albedo, uv.maps.albedo);
    c.color = dyedAlbedo(c.base.rgb, uv.maps.dyeMask, i);

    float3 burnt = sampleMap(charredAlbedoMap, uv.maps.albedo).rgb;
    float3 dark = lerp(mat(EnvAlbedoDarkeningColor).xyz, burnt, c.darkening);
    c.fade = sampleMap(charredFadeMap, uv.maps.albedo).x;
    float3 charredColor = lerp(burnt, dark * dark, c.fade * mat(EnvFadeTime));
    c.ramp = sampleMapWith(rampMap, gradientSampler, float2(c.glow, 0.0)).xyz;
    c.glowing = lerp(charredColor, mat(Color).xyz * c.ramp, c.glow);
    return c;
}
} // namespace diablo4::env

/// How a surface turns: its albedo, glow, charred occlusion and how far the charred
/// maps have replaced the plain ones; and its alpha.
public interface IToEmissive
{
    static void turn(env::Charring c, out float3 turned, out float emission, out float charredAo, out float m);
    static float alpha(env::Charring c);
}

/// The scene's: past 0.9 the charred glow; the ramp's band just before it.
public struct ToEmissiveBand : IToEmissive
{
    static const float kDoneAt = 0.9;
    static const float kBandEnd = -0.50625;
    static const float kBandEndScale = asfloat(0x41D5554Cu);
    static const float kBandStart = -0.45625;
    static const float kBandStartScale = asfloat(0x41D55558u);
    /// The charred maps replace the plain ones over the first fifth.
    static const float kMapsTurn = 5.0;

    public static void turn(env::Charring c, out float3 turned, out float emission, out float charredAo, out float m)
    {
        float t = saturate(c.fade + toSigned(mat(EnvFadeTime)));
        float done = t < kDoneAt ? 0.0 : 1.0;
        float k1 = saturate((t + kBandEnd) * kBandEndScale);
        float k2 = saturate((t + kBandStart) * kBandStartScale);
        float band = smoothCurve(k2) - smoothCurve(k1);
        turned = lerp(lerp(c.color, c.glowing, done), c.ramp, band);
        emission = lerp(band * mat(TransitionEmissiveMultiplier), saturate(c.glow), done);
        charredAo = matOn(EnvStaticSimpleAO) ? c.occlusion : saturate(c.darkening * env::kDarkeningAoSlope + env::kDarkeningAoBase);
        m = saturate(t * kMapsTurn);
        m = smoothCurve(m);
    }

    public static float alpha(env::Charring c) { return 1.0; }
}

/// `prop_def_gbuff_basic_to_emissive_mult_mask` and
/// `scene_def_gbuff_basic_to_emissive_mult_mask_alphatest`: EnvFadeTime blends straight
/// from the plain surface to the charred glow; the alpha scaled.
public struct ToEmissiveFaded : IToEmissive
{
    public static void turn(env::Charring c, out float3 turned, out float emission, out float charredAo, out float m)
    {
        m = mat(EnvFadeTime);
        turned = lerp(c.color, c.glowing, m);
        emission = saturate(c.glow) * m;
        charredAo = matOn(EnvStaticSimpleAO) ? c.occlusion : saturate(c.darkening * env::kDarkeningAoSlope + env::kDarkeningAoBase);
    }

    public static float alpha(env::Charring c) { return saturate(mat(AlphaScalar) * c.base.a); }
}

public struct EnvToEmissiveOf<P : IToEmissive> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        ToEmissiveUvs at = ToEmissiveUvs(i);
        env::Charring c = env::charring(at, i);
        float3 turned;
        float emission, charredAo, m;
        P.turn(c, turned, emission, charredAo, m);

        float threshold = ditherThreshold(i.position().xy);
        emission = emission > kGlowFloor ? emission : (emission * kInvGlowFloor >= threshold ? kGlowFloor : 0.0);
        float2 uv = at.maps.standard();
        float3 lit = saturate(mat(EnvAlbedoBrightness) * turned);

        Surface s;
        s.albedo = helltideDesaturate(lit);
        s.roughness = roughnessLerp(lerp(sampleMap(roughness, uv).x, sampleMap(env::charredRoughnessMap, at.maps.albedo).x, m),
                                    mat(EnvRoughnessLerp));
        s.metal = boostedMetal(lerp(sampleMap(metal, uv).x, sampleMap(env::charredMetalMap, at.maps.albedo).x, m));
        s.ao = lerp(sampleMap(ao, at.maps.occlusion(uv)).x, charredAo, m);
        s.normal = lerp(unpackNormal(sampleMap(normal, uv).xy), c.normal, m);
        s.emission = inverseExposure() * emission;
        s.coverage = i.color1().x >= threshold ? 1.0 : 0.0;
        s.alpha = P.alpha(c);
        return s;
    }
};

public typealias EnvSceneToEmissiveMultMask = EnvToEmissiveOf<ToEmissiveBand>;
public typealias EnvToEmissiveMultMaskFaded = EnvToEmissiveOf<ToEmissiveFaded>;
