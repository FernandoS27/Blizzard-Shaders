// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `npc_mirage`'s colour, over the depth its passes before it cut
// (graphs/actor/monster/ghost.slang's ActorGhostMirage): a sandy tone up the body, thinned by
// noises drifting around its bounds, swept in by the actor. Its vertex half is
// graphs/vertex/vfx/actor_color_pass.slang's VfxMirageRaw. Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"

namespace diablo4::mirage
{
/// The body's glow face on: how sharply it falls to the silhouette, by how far a tile's middle
/// is, from a threshold that breathes with the time.
static const float kCorePower = 0.15;
static const float kCoreCenter = 0.75;
static const float kCoreThreshold = 0.4;
static const float kCoreBreath = 0.05;
static const float kCoreBreathCenter = 0.3;
/// The outline inside the silhouette, a band between two gains of one falloff.
static const float kOutlinePower = 0.15;
static const float kOutlineScale = 2.5;
static const float kOutlineSharpness = 1.25;
static const float kOutlineInner = 3.0;
static const float kOutlineOuter = 4.0;
/// The noises' drift, in tiles a second, and the gain of the first two.
static const float2 kWarpDrift = float2(-0.05, 0.213);
static const float kFallDrift = 0.174;
static const float kSmokeDrift = 0.05;
static const float kNoiseGain = 3.0;
/// The bias (towardFull) of the glow, then of the glow by the noise.
static const float kGlowBias = 0.33333337;  // formula: 1 / 0.6 - 2, negated
static const float kShownBias = 0.88888884;  // formula: 1 / 0.9 - 2, negated
/// The sweep's edge: its noise's tiling, and a smoothstep from 0.2 to 0.8 of what is shown.
static const float kSweepTiling = 0.92;
static const float kShownLow = 0.2;
static const float kShownScale = 1.6666666;
/// The light up the body: its fresnel's two powers.
static const float kLightRimPower = 0.23;
static const float kLightPower = 0.8;
/// The sand's tone at the feet and at the head.
static const float3 kLowColor = float3(0.163641, 0.051122, 0.003697);
static const float3 kHighColor = float3(0.44, 0.26, 0.078);

/// Schlick's bias: @p x, 0..1, pulled toward 1 the harder the nearer @p bias is to 1.
float towardFull(float x, float bias) { return x / (1.0 - (1.0 - x) * bias); }

/// A cubic ease in and out of @p x, 0..1.
float easeInOut(float x)
{
    return x >= 0.5 ? 1.0 - powExp2(2.0 - x * 2.0, 3.0) * 0.5 : ((x * x) * 4.0) * x; // formula: 4 x^3, mirrored
}

/// What the vertex passes: the object-space position (TEXCOORD7), the material's UV set
/// (TEXCOORD9), and of the body its light's lift by height, how far the actor has swept it in and
/// the height in the bounds (TEXCOORD10).
struct Layout
{
    [ForceInline] static float4 objectPosition(Interpolants i) { return i.texcoord7(); }
    [ForceInline] static float lift(Interpolants i) { return i.texcoord10().x; }
    [ForceInline] static float swept(Interpolants i) { return i.texcoord10().y; }
    [ForceInline] static float height(Interpolants i) { return i.texcoord10().z; }
    [ForceInline] static float2 uv(Interpolants i) { return i.texcoord9().xy; }
};

/// The UV around the actor's bounds, tiled a whole number of times by their size, and the
/// gradient a noise reads it by: untiled, with no seam where the turns wrap.
struct Wrap
{
    float2 at;
    float2 dx, dy;

    [ForceInline] __init(float4 objectPos)
    {
        float3 size = actor::boundsMax().xyz - actor::boundsMin().xyz;
        float2 around = actor::boundsCylinderUv(objectPos);
        float2 seamless = float2(seamlessTurns(around.x), around.y);
        at = around * float2(ceil(size.x), ceil(max(size.y, size.z)));
        dx = ddxCoarse(seamless);
        dy = ddyCoarse(seamless);
    }

    /// @p map's red at @p uv, by the untiled gradient.
    [ForceInline] float sample(Texture2D<float4> map, float2 uv) { return map.SampleGrad(d4Sampler0, uv, dx, dy).x; }
};

/// How bright the body glows @p rim off the camera's axis, at tiled UV @p at.
float glow(float rim, float2 at)
{
    float center = (abs(at.x - 0.5) + kCoreCenter) + abs(at.y - 0.5);
    float core = powExp2(rim, center * kCorePower);
    float threshold = (sin(scene::time()) - kCoreBreathCenter) * kCoreBreath + kCoreThreshold;
    float shown = saturate(core >= threshold ? core - threshold : 0.0);

    float falloff = powExp2(saturate((1.0 - saturate(powExp2(rim, kOutlinePower))) * kOutlineScale), kOutlineSharpness);
    float outline = saturate(falloff * kOutlineOuter) - saturate(falloff * kOutlineInner);
    return (saturate(falloff * 2.0) * shown) * mat(StealthInnerIntensity) + outline * 2.0;
}
} // namespace diablo4::mirage

public struct ActorMirageColor : IVfxForwardGraph
{
    public static float4 evaluate(Interpolants i)
    {
        float time = scene::time();
        float3 v = normalize(normalize(-i.viewPosition()));
        float rim = 1.0 - abs(dot(v, normalize(i.viewNormal())));
        mirage::Wrap wrap = mirage::Wrap(mirage::Layout.objectPosition(i));

        float warp = wrap.sample(actor::mirageWarpMap, wrap.at * 2.0 + time * mirage::kWarpDrift);
        float fall = wrap.sample(actor::mirageNoiseMap, float2(wrap.at.x, wrap.at.y - time * mirage::kFallDrift));
        float noise = saturate((warp * mirage::kNoiseGain) * fall);
        float glow = mirage::towardFull(mirage::glow(rim, wrap.at), mirage::kGlowBias) * noise;

        float edge = sampleMap(actor::mirageNoiseMap, wrap.at * mirage::kSweepTiling).x;
        float swept = saturate(((mirage::Layout.swept(i) * 2.0) * i.fade() - 1.0) + edge);
        float shown = saturate(mirage::towardFull(glow, mirage::kShownBias)) * swept;
        shown = saturate(smoothCurve(saturate((shown - mirage::kShownLow) * mirage::kShownScale)));
        float smoke = sampleMap(actor::mirageSmokeMap, float2(time * mirage::kSmokeDrift + wrap.at.x, wrap.at.y)).x;
        float body = saturate((sampleMap(albedo, mirage::Layout.uv(i)).w * shown) * smoke);
        float alpha = saturate(body * forward::exposureAlpha(viewExposure()));

        float light = powExp2(1.0 - saturate(powExp2(rim, mirage::kLightRimPower)), mirage::kLightPower);
        float lit = max(noise, 0.0) * max(mirage::easeInOut(light + mirage::Layout.lift(i)), 0.0);
        float exposure = viewExposure();
        float3 sand = mirage::Layout.height(i) * (mirage::kHighColor - mirage::kLowColor) + mirage::kLowColor;
        float3 color = matOn(ExposureCompensationEnabled) ? sand / exposure : sand;
        float emission = (lit * lit) * (1.0 / exposure);
        return float4(VfxBlendFogPlain.apply(i, (scene::emissionScale() * emission) * color + color), alpha);
    }
};
