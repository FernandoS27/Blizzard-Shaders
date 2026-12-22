// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `global_keyhole`'s second pass, over the fog its first lays (graphs/vfx/actor_obscurer.slang): a
// pale surface clouded by two noises wrapped around the bounds, glowing on its rim. A front on
// graphs/vfx/actor_transparent.slang's VfxActorTransparent, in the simple light without shadow
// maps. Root: roots/vfx/particle_ps.slang.

#include "prelude.slangh"

__include "graphs/vfx/actor_transparent";

namespace diablo4::keyhole
{
/// The normal map's red and green push the noises by this, less a rest that is not their middle.
static const float kPushScale = 0.12;
static const float kPushRest = asfloat(0x3DB851EBu); // formula: 0.03 and half the scale, folded
/// How fast the slow noise (at half the tiling) scrolls, and the other falls.
static const float2 kSlowScroll = float2(0.03, 0.05);
static const float kFall = 0.1;
/// The colour between and in the clouds.
static const float3 kClearColor = float3(0.0657539964, 0.0846420005, 0.0891939998); // formula: the colour
static const float3 kCloudColor = float3(0.250009, 0.269098997, 0.254832); // formula: added to the clear one
/// The alpha: this, by the clouds and the rim, over a floor.
static const float kAlphaScale = 0.36;
static const float kAlphaFloor = 0.04;
} // namespace diablo4::keyhole

/// The keyhole's UV (TEXCOORD8.xy) and object position.
public struct VfxKeyholeColorLayout
{
    [ForceInline] public static float2 normal(Interpolants i) { return i.texcoord8().xy; }
    [ForceInline] public static float4 objectPosition(Interpolants i) { return i.texcoord7(); }
};

/// The keyhole's light: the simple light of every light whole, dimmed by the dimming lights.
public struct VfxLitSimpleUnshadowed : IVfxLitLight
{
    public static float3 shade(VfxLitSurface s, float3 P, float3 N)
    {
        return simplelight::shadeDimmedGlowing(P, N, s.albedo, s.emission, simplelight::unshadowed());
    }
};

/// The keyhole: the two noises' product clouds its colour and alpha; Keyhole Brightness glows on
/// its rim (Keyhole Fresnel Power).
public struct VfxLitFrontKeyhole : IVfxLitFront
{
    public static VfxLitSurface surface(Interpolants i)
    {
        float2 raw = sampleMap(normal, VfxKeyholeColorLayout.normal(i)).xy;
        float2 around = actor::boundsCylinderUv(VfxKeyholeColorLayout.objectPosition(i));
        float2 push = raw * keyhole::kPushScale - keyhole::kPushRest;
        float time = scene::time();
        float slow = sampleMap(vfx::keyholeSlowNoiseMap, (around * 0.5 + push) + time * keyhole::kSlowScroll).x;
        float2 falling = around + push;
        float cloud = sampleMap(vfx::keyholeNoiseMap, float2(falling.x, falling.y + time * keyhole::kFall)).x * slow;

        VfxLitSurface s;
        s.normal = tangentToView(unpackNormal(raw), i);
        float3 V = normalize(normalize(-i.viewPosition()));
        float rim = saturate(powExp2(1.0 - dot(V, normalize(s.normal)), mat(KeyholeFresnelPower)));
        s.albedo = saturate(saturate(cloud * 2.0) * keyhole::kCloudColor + keyhole::kClearColor);
        s.roughness = 1.0;
        s.metal = 0.0;
        s.ao = 1.0;
        s.emission = mat(KeyholeBrightness) * rim / viewExposure();
        s.alpha = saturate(toSigned(rim) + cloud) * keyhole::kAlphaScale + keyhole::kAlphaFloor;
        return s;
    }
};
