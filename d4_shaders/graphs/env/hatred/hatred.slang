// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The Hatred props' dissolve (`prop_def_gbuff_hatred_dissolve`): an emissive
// surface whose glow rides a fresnel and the vertex flicker, cut away by a
// dissolve with a glowing edge, its alpha eaten by the blue noise.

#include "prelude.slangh"

/// Where a Hatred variant keeps its sets: the maps', the dissolve map's two
/// candidates, the vertex flicker (the glow's scale and its flickered scale) and the
/// flowing normal's.
public struct HatredUvs
{
    public float2 maps, dissolveSecond, dissolveFirst, flicker, flow;

    /// The dissolve map's UV: the main set's other half, by zSwitchUVsetsUVDissolve.
    public float2 dissolve() { return mat(ZSwitchUVsetsUVDissolve) == UvSet.Second ? dissolveSecond : dissolveFirst; }

    /// The plain props': the maps on TEXCOORD9.zw, the dissolve on 9.xy or 10.xy,
    /// the flicker on 11.xy.
    public static HatredUvs plain(Interpolants i)
    {
        HatredUvs u;
        u.maps = i.texcoord9().zw;
        u.dissolveSecond = i.texcoord9().xy;
        u.dissolveFirst = i.texcoord10().xy;
        u.flicker = i.texcoord11().xy;
        return u;
    }

    /// The flowing props': the flow on TEXCOORD8.xy, the maps on 10.zw, the dissolve
    /// on 10.xy or 11.xy, the flicker on 12.xy.
    public static HatredUvs flowing(Interpolants i)
    {
        HatredUvs u;
        u.flow = i.texcoord8().xy;
        u.maps = i.texcoord10().zw;
        u.dissolveSecond = i.texcoord10().xy;
        u.dissolveFirst = i.texcoord11().xy;
        u.flicker = i.texcoord12().xy;
        return u;
    }

    /// The scenery's: the flow on TEXCOORD7.xy, the maps (and the dissolve) on 9.xy,
    /// the flicker on 10.xy.
    public static HatredUvs scene(Interpolants i)
    {
        HatredUvs u;
        u.flow = i.texcoord7().xy;
        u.maps = i.texcoord9().xy;
        u.dissolveSecond = u.maps;
        u.dissolveFirst = u.maps;
        u.flicker = i.texcoord10().xy;
        return u;
    }

    /// The plain scenery's: the maps (and the dissolve) on TEXCOORD8.xy, the flicker on 9.xy.
    public static HatredUvs scenePlain(Interpolants i)
    {
        HatredUvs u;
        u.maps = i.texcoord8().xy;
        u.dissolveSecond = u.maps;
        u.dissolveFirst = u.maps;
        u.flicker = i.texcoord9().xy;
        return u;
    }

    /// The world dissolves' sphere (centre xyz, radius w).
    public static float4 worldSphere(Interpolants i) { return i.texcoord7(); }
    /// The world dissolves' instance set after the maps': the variation (x) and the
    /// vertex flicker (yz).
    public static float4 world11(Interpolants i) { return i.texcoord11(); }
    public static float4 world12(Interpolants i) { return i.texcoord12(); }
};

namespace diablo4::env
{
/// What the vertex colour's alpha is scaled by before it cuts.
static const float kHatredAlphaGain = 10.0;

/// A detail normal (layerNormalMap) that the flow map drags along in two phases,
/// laid over the normal where flowNormalMaskMap says.
float3 flowNormal(float2 flowUv, float2 uv)
{
    float2 flow = toSigned(sampleMap(flowMap, flowUv).xy);
    float t = scene::time() * mat(FlowmapSpeed);
    float phaseA = frac(t + 0.5), phaseB = frac(t);
    float2 offset = float2(-(flow.x * mat(Layer1FlowPower)), mat(Layer1FlowPower) * flow.y);
    float2 layerUv = flowUv * float2(mat(Layer1UScale), mat(Layer1VScale)) * mat(LayeredTiling1);
    float3 a = unpackNormal(sampleMap(layerNormalMap, layerUv + phaseA * offset).xy);
    float3 b = unpackNormal(sampleMap(layerNormalMap, phaseB * offset + layerUv).xy);
    float3 layer = lerp(b, a, abs((0.5 - phaseB) * 2.0));

    float3 n = unpackNormal(sampleMap(normal, uv).xy);
    float k = mat(EnvNormalBlendOverwriteStrength);
    float3 blended = normalize(float3((layer.xy + n.xy) - k * n.xy, k * (layer.z - n.z) + n.z));
    return lerp(n, blended, sampleMap(flowNormalMaskMap, uv).x);
}

/// The glow's rim: FresnelContributionMethods 2 the fresnel, 1 its inverse, else none.
float hatredRim(Interpolants i)
{
    float gDotV = dot(normalize(normalize(-i.viewPosition())), normalize(i.viewNormal()));
    float fresnel = actor::fresnel(gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive), mat(FresnelSlopeEmissive));
    float rim = 1.0;
    if (mat(FresnelContributionMethods) == FresnelContribution.Fresnel)
        rim = fresnel;
    else if (mat(FresnelContributionMethods) == FresnelContribution.Inverse)
        rim = 1.0 - fresnel;
    return rim;
}

/// The glow's mask: the emissive map by the vertex @p flicker's scale and the rim,
/// towards its flickered scale by EnvFlickerContribution.
float hatredMask(float2 uv, float2 flicker, float rim)
{
    float mask = sampleMap(emissiveMaskMap, uv).x * flicker.x * rim;
    return lerp(mask, mask * flicker.y, mat(EnvFlickerContribution));
}

/// The albedo towards the emissive colours by the mask: the first at the rim, the
/// second where the rim is weak.
float3 hatredColor(float3 base, float mask, float rim)
{
    float3 rimColor = mat(EmissiveColor).xyz, innerColor = mat(EmissiveColor2).xyz;
    return base + saturate(mat(EmissiveColorContribution) * mask) *
                      ((innerColor - base) + (rimColor - innerColor) * pow(rim, mat(FresnelColorGradientFactor)));
}
} // namespace diablo4::env

/// A Hatred variant: where its sets sit and its surface's normal.
public interface IHatredVariant
{
    static HatredUvs uvs(Interpolants i);
    static float3 surfaceNormal(HatredUvs uv);
}

/// The plain variant: the normal map alone.
public struct HatredPlain : IHatredVariant
{
    public static HatredUvs uvs(Interpolants i) { return HatredUvs.plain(i); }
    public static float3 surfaceNormal(HatredUvs uv) { return unpackNormal(sampleMap(normal, uv.maps).xy); }
}

/// The flowing variant: env::flowNormal.
public struct HatredFlow : IHatredVariant
{
    public static HatredUvs uvs(Interpolants i) { return HatredUvs.flowing(i); }
    public static float3 surfaceNormal(HatredUvs uv) { return env::flowNormal(uv.flow, uv.maps); }
}

public struct EnvHatredDissolve<L : IHatredVariant> : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        HatredUvs uv = L.uvs(i);
        float4 base = sampleMap(albedo, uv.maps);
        float3 n = L.surfaceNormal(uv);

        // The dissolve: the map, weighted by a direction (the bounds' axis or
        // the map's V), against how far it has run.
        float2 dissolveUv = uv.dissolve();
        bool flip = matOn(EnvFlipDirection);
        float along = env::dissolveDirection(i);
        float directional = 1.0;
        if (mat(DissolveDirectionalMethods) == DissolveDirection.Axis)
            directional = flip ? 1.0 - along : along;
        else if (mat(DissolveDirectionalMethods) == DissolveDirection.UvDown)
            directional = flip ? dissolveUv.y : 1.0 - dissolveUv.y;
        float value = directional * lerp(1.0, sampleMap(env::hatredDissolveMap, dissolveUv).x, mat(AlphaTextureDissolveContribution));
        float run = mat(DissolveAnimationMethod) == DissolveDriver.Value ? mat(DissolveContribution)
                                                         : saturate(appearance::age() * mat(Speed));
        float progress = matOn(EnvUseFadeIn) ? run : 1.0 - run;
        float edge = saturate(mat(DissolveEdgeHarshness) * (progress - value));

        float rim = env::hatredRim(i);
        float mask = env::hatredMask(uv.maps, uv.flicker, rim);

        // The colour, then the edge's colour.
        float3 color = env::hatredColor(base.rgb, mask, rim);
        float3 edgeColor = env::dissolveEdgeColor(edge);
        bool edgeOn = matOn(UseDissolveEdge);
        color = edgeOn ? lerp(edgeColor, color, edge) : color;
        color = saturate(color * mat(EnvAlbedoBrightness));
        color = helltideDesaturate(color);

        // The glow, day or night, the edge's added; its faint values dithered.
        float glow = mat(EnvEmissiveMultiplier) * mask;
        glow = edgeOn ? glow + mat(DissolveEmissiveIntensity) * (1.0 - edge) : glow;
        glow = dayNightEmissive() * glow;
        float threshold = ditherThreshold(i.position().xy);
        glow = glow > kGlowFloor ? glow : (glow * kInvGlowFloor >= threshold ? kGlowFloor : 0.0);

        float metalness = matOn(EnvUseMetalnessTexture) ? mat(Metalness) * sampleMap(metal, uv.maps).x : mat(Metalness);
        float fade = saturate(base.a * i.color0().x + blueNoiseAlphaCut(ditherNoise(i.position().xy)));

        Surface s;
        s.albedo = color;
        s.roughness = roughnessLerp(sampleMap(roughness, uv.maps).x, mat(EnvRoughnessLerp));
        s.metal = boostedMetal(metalness);
        s.ao = sampleMap(ao, uv.maps).x;
        s.normal = n;
        s.emission = matOn(ENVEmissiveExposureCompensation) ? unexposed(glow) : glow;
        s.coverage = 1.0;
        s.alpha = ditherVisible(i, threshold) * saturate((value < progress ? env::kHatredAlphaGain : 0.0) * fade);
        env::propHitFlashOn(s, i);
        return s;
    }
};
