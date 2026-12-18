// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `scene_def_gsoft_ice_parallax`: ice projected down the world's z, two layers each summing
// three channels read at three depths along the view, blended by a map; an edge glows where
// the ice meets what is behind it, and the soft edge, by the alpha scalar, covers.

#include "prelude.slangh"

namespace diablo4::soft
{
/// The first layer's three depth channels, its height, normal and roughness [inferred].
public property Texture2D<float4> iceDepthMap { get { return tex13; } }
public property Texture2D<float4> iceHeightMap { get { return tex106; } }
public property Texture2D<float4> iceNormalMap { get { return tex48; } }
public property Texture2D<float4> iceRoughnessMap { get { return tex113; } }
/// The second layer's height (its channels are the albedo's) [inferred].
public property Texture2D<float4> iceSecondHeightMap { get { return tex10; } }
/// The two layers' blend and the edge's mask [inferred].
public property Texture2D<float4> iceBlendMap { get { return tex108; } }
public property Texture2D<float4> iceEdgeMap { get { return tex15; } }

/// @p uv moved @p depth into the surface along the tangent-space view @p view (of inverse
/// length @p invLen), v up.
float2 iceDepthShift(float2 uv, float depth, float3 view, float invLen)
{
    return float2(uv.x - ((depth * view.x) * invLen), ((depth * view.y) * invLen) + uv.y);
}

/// A layer's x, y and z channels read at its UV and at two depths, summed.
float iceLayerSum(Texture2D<float4> map, float2 uv, float2 second, float2 third)
{
    return (sampleMap(map, uv).x + sampleMap(map, second).y) + sampleMap(map, third).z;
}
} // namespace diablo4::soft

/// The ice: the world's yx tiled per layer; each layer's channels read at its UV and at Env
/// Depth Distance 1-4 times its height map along the view, tinted (color, Color Add) and scaled
/// by Color Intensity 1 / 2; Power and Bias shape the blend map (offset by Env Offset U/V). The
/// edge map (shifted by Env Depth Distance 5 on the second height) adds color3, and toward the
/// G-buffer's depth (Env Edge Effect - Distance, - Power) the color turns to the edge's, as much
/// as Env Edge Effect - Influence. Env Roughness Lerp scales the roughness below 0.5 and lifts
/// it to 1 above; RT2.y holds Specular Reflectance in its low five bits. The normal is built in
/// view space for the blend root.
public struct EnvSoftIceParallax : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float2 world = worldPosition(i).yx;
        float2 uvFirst = world * mat(EnvWorldProjectionTiling2), uvSecond = world * mat(EnvWorldProjectionTiling1);
        float heightFirst = sampleMap(soft::iceHeightMap, uvFirst).x;
        float heightSecond = sampleMap(soft::iceSecondHeightMap, uvSecond).x;
        float3 view = tangentView(-i.viewPosition(), i);
        float invLen = rsqrt(dot(view, view));

        float sumFirst = soft::iceLayerSum(
            soft::iceDepthMap, uvFirst,
            soft::iceDepthShift(uvFirst, mat(EnvDepthDistance3) * heightFirst, view, invLen),
            soft::iceDepthShift(uvFirst, mat(EnvDepthDistance4) * heightFirst, view, invLen));
        float sumSecond = soft::iceLayerSum(
            albedo, uvSecond, soft::iceDepthShift(uvSecond, mat(EnvDepthDistance1) * heightSecond, view, invLen),
            soft::iceDepthShift(uvSecond, mat(EnvDepthDistance2) * heightSecond, view, invLen));
        float2 uvBlend = world * mat(EnvWorldProjectionTiling) + float2(mat(EnvOffsetU), mat(EnvOffsetV));
        float blend = saturate(powExp2(sampleMap(soft::iceBlendMap, uvBlend).x, mat(Power)) + mat(Bias));

        float3 colorFirst = (mat(Color2).rgb * sumFirst + mat(ColorAdd2).rgb) * mat(ColorIntensity2);
        float3 colorSecond = (mat(Color).rgb * sumSecond + mat(ColorAdd).rgb) * mat(ColorIntensity1);
        float3 normalFirst = unpackNormal(sampleMap(soft::iceNormalMap, uvFirst).xy);
        float3 normalSecond = unpackNormal(sampleMap(normal, uvSecond).xy);
        float roughFirst = sampleMap(soft::iceRoughnessMap, uvFirst).x;
        float roughSecond = sampleMap(roughness, uvSecond).x;

        float2 uvEdge = soft::iceDepthShift(world * mat(EnvWorldProjectionTiling3), mat(EnvDepthDistance5) * heightSecond,
                                            view, invLen);
        float3 edgeGlow = (sampleMap(soft::iceEdgeMap, uvEdge).x * mat(Color3).rgb) * mat(ColorIntensity);
        float3 tinted = lerp(colorSecond, colorFirst, blend) + edgeGlow;

        float gap = forward::depthGap(i.viewPosition().z, i.position().xy);
        float fade = powExp2(forward::softFade(gap, mat(EnvEdgeEffectDistance)), mat(EnvEdgeEffectPower));
        float3 edgeColor = mat(EnvEdgeEffectIntensity) * mat(EnvEdgeEffectColor).rgb;
        float3 edged = tinted + ((edgeColor - tinted) + (tinted - edgeColor) * fade) * mat(EnvEdgeEffectInfluence);

        float lerpScale = mat(EnvRoughnessLerp) * 2.0;
        float scaledRough = saturate(lerp(roughSecond, roughFirst, blend)) * saturate(lerpScale);

        Surface s;
        s.albedo = helltideDesaturate(saturate(saturate(edged) * mat(EnvAlbedoBrightness)));
        s.roughness = lerp(scaledRough, 1.0, saturate(lerpScale - 1.0));
        s.metal = gbuffer::byteLow5(mat(SpecularReflectance));
        s.ao = 1.0;
        s.normal = tangentToView(lerp(normalSecond, normalFirst, blend), i);
        s.emission = 0.0;
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = saturate(powExp2(forward::softFade(gap, mat(EnvSoftAlphaDistance)), mat(EnvSoftAlphaPower)) *
                           mat(AlphaScalar));
        return s;
    }
};
