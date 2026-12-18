// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// What the flowing clouds share (V5 round 4, fork K; `cloud_2d_dynamic_nofade` and
// `cloud_2d_blizzcon2019`): their maps flowing along the wind, the forward pass's lights
// through them, and the sky's ambient on them.

#include "prelude.slangh"

namespace diablo4::sky
{
/// The clouds' phase for a light: Henyey-Greenstein's at g 0.3, its base 1 + g squared and its
/// slope 2g, over its scale [inferred: (1 - g squared) / 4 pi, doubled and some].
static const float kCloudPhaseScale = 0.18440454;
static const float kCloudPhaseBase = 1.09;
static const float kCloudPhaseSlope = 0.6;
static const float kCloudPhasePower = 1.5;
/// What the clouds' SH ambient is scaled by, 0.96 / pi.
static const float kCloudAmbientScale = 0.30557746;

/// Two reads of a map flowing along the wind, half a cycle apart, and how far toward the first
/// the pixel takes.
public struct CloudFlow
{
    public float2 first, second;
    public float blend;
};

/// The clouds' base UV: TEXCOORD8 moved by Env Sky U Offset, and its v scaled by Env Sky V
/// Scale about Env Sky V Scale Pivot and moved by Env Sky V Offset.
public float2 cloudUv(Interpolants i)
{
    float2 uv = SkyLayout.cloudUv(i);
    float pivot = mat(EnvSkyVScalePivot);
    return float2(mat(EnvSkyUOffset) + uv.x, ((uv.y - pivot) * mat(EnvSkyVScale) + pivot) + mat(EnvSkyVOffset));
}

/// @p uv flowing along the wind (in the card's tangent space) by @p power at @p speed.
public CloudFlow cloudFlow(Interpolants i, float2 uv, float power, float speed)
{
    float3 t = viewToTangent(normalize(SkyLayout.wind(i)), i);
    float2 flow = toSigned(saturate(float2(1.0 - t.x, t.y + 1.0))) * -power;
    float phase = scene::time() * speed;
    float a = frac(phase), b = frac(phase + 0.5);
    CloudFlow f;
    f.first = b * flow + uv;
    f.second = a * flow + uv;
    f.blend = abs((a - 0.5) * 2.0);
    return f;
}

/// @p map read at both of @p f's UVs and blended.
public float4 flowSample(Texture2D<float4> map, CloudFlow f)
{
    float4 first = sampleMap(map, f.first);
    float4 second = sampleMap(map, f.second);
    return (first - second) * f.blend + second;
}

/// The normal map's tangent-space normal at both of @p f's UVs, blended.
public float3 flowNormal(CloudFlow f)
{
    float3 first = unpackNormal(sampleMap(normal, f.first).xy);
    float3 second = unpackNormal(sampleMap(normal, f.second).xy);
    return (first - second) * f.blend + second;
}

/// The sky's SH ambient (scene::skyAmbientSh) on unit world normal @p world, as the clouds
/// scale it.
public float3 cloudAmbient(float3 world)
{
    float4 basis = float4(kShBand0, -kShBand1 * world.y, kShBand1 * world.z, -kShBand1 * world.x);
    float3 sh = float3(dot(basis, scene::skyAmbientSh(0)), dot(basis, scene::skyAmbientSh(1)),
                       dot(basis, scene::skyAmbientSh(2)));
    return sh * kCloudAmbientScale * scene::diffuseScale() * scene::ambientScale();
}

/// The phase of light toward the eye at @p mu, the cosine from the light's direction of travel
/// to the view ray.
public float cloudPhase(float mu) { return kCloudPhaseScale / powExp2(kCloudPhaseBase - mu * kCloudPhaseSlope, kCloudPhasePower); }

/// The forward pass's directional lights through the clouds at view point @p c: the sun, the
/// directional lights through their regions, the shadowed ones through theirs (unshadowed).
public float3 cloudLight(float3 c)
{
    float3 dir = normalize(c);
    frame::ForwardLightCounts count = frame::forwardLightCounts();
    float3 light = float3(0.0);
    if (count.sun != 0)
        light = cloudPhase(dot(-frame::directionalLightDirection(frame::kForwardSunRow), dir)) *
                frame::directionalLightColor(frame::kForwardSunRow).xyz;
    for (int k = 0; k < count.directional && k < 32; k++)
    {
        int row = frame::forwardDirectionalRow(k);
        // The game takes each one's region from the shadowed list's rows, not its own.
        float region = vertexlight::lightRegion(frame::forwardShadowedDirectionalRow(k), c);
        light = frame::directionalLightColor(row).xyz * region * cloudPhase(dot(-frame::directionalLightDirection(row), dir)) +
                light;
    }
    for (int k = 0; k < count.shadowedDirectional && k < 2; k++)
    {
        int row = frame::forwardShadowedDirectionalRow(k);
        light = frame::directionalLightColor(row).xyz * vertexlight::lightRegion(row, c) *
                    cloudPhase(dot(-frame::directionalLightDirection(row), dir)) +
                light;
    }
    return light;
}
} // namespace diablo4::sky
