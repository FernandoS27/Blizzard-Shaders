// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `duriel_body_intro`: env::actorPbr's surface on the sets after TEXCOORD7 (the
// object position), burnt where a dissolve opens: a pattern wrapped around the
// bounds' z axis and scrolling down it, rotated, gates a noise. The burn turns
// the colour a dark red, takes the metal and the emission away, roughens to
// 0.1 and bends the normal toward the pattern's own.

#include "prelude.slangh"

public struct EnvDurielBodyIntro : IGraph
{
    /// The pattern's wraps around the bounds, its height's scale and its scroll down them (per second).
    static const float kWraps = 20.0, kHeightScale = 0.6, kScroll = 0.1;
    /// The edge's power, gain and floor; the gate's height scale and offset.
    static const float kEdgePower = 4.0, kEdgeGain = 8.0, kEdgeFloor = 0.02, kGateScale = 1.8, kGateOffset = -0.9;
    /// The burn's power; the pattern normal's offset and gain.
    static const float kBurnPower = 4.0, kPatternOffset = -2.5, kPatternGain = 4.0;
    /// What the burn takes the colour's red and the roughness to.
    static const float kBurntRed = 0.015175, kBurntRoughness = 0.1;

    public static Surface evaluate(Interpolants i)
    {
        ActorPbrUvs uv = ActorPbrUvs.at8(i);
        float3 geomNormal = i.viewNormal();
        float3 rim = geomNormal - mat(HitFlashNormalMapInfluence) * geomNormal;
        float fresnel = saturate(pow(abs(dot(normalize(-i.viewPosition()), rim)), mat(HitFlashFresnelPower)) *
                                 mat(HitFlashFresnelSlope));
        env::PropHitFlash hit = env::propHitFlashAt(fresnel);
        float4 base = sampleMap(albedo, uv.albedo);
        float3 flashColor = matOn(ColorHitflashEnabled) ? actor::hitFlashColor() : float3(0.0, 0.0, 0.0);
        float3 color = clamp(mat(ColorIntensity), 1.0, env::kActorPbrMaxIntensity) * lerp(hit.tint * base.rgb, flashColor, saturate(hit.strength));
        float emission = sampleMap(emissiveMaskMap, uv.emissive).x * mat(EmissiveMultiplier) + hit.strength;

        float2 cylinder = env::boundsCylinder(ObjectLayout.objectPos(i).xyz);
        float u = cylinder.x, v = cylinder.y;
        float rotation = matOn(UseRandomRotation) ? 0.0 : mat(Rotation);
        float x = u * kWraps - 1.0, y = toSigned((v * kHeightScale - scene::time() * kScroll));
        float sn = sin(rotation), cs = cos(rotation);
        float2 at = float2(cs * x - sn * y, x * sn + cs * y) * 0.5 + 0.5;

        float edge = max(saturate(powExp2(sampleMap(actor::edgeNoiseMap, at).x, kEdgePower) * kEdgeGain), kEdgeFloor);
        float gate = saturate(sampleMap(env::dissolveMaskMap, float2(u, v * kGateScale + kGateOffset)).x + edge);
        float noise = saturate(pow(sampleMapWith(actor::dissolveSwipeMap, dissolveNoiseSampler, at).x, mat(AlphaDissolvePowerMax)));
        float burn = saturate(gate * powExp2(toSigned(mat(AlphaDissolve)) + noise, kBurnPower));

        // The pattern's normal: its raw texel over the map's, z its own.
        float4 nTexel = sampleMap(normal, uv.normal), pTexel = sampleMap(actor::overlayNormalMap, at);
        float3 n = unpackNormal(nTexel.xy);
        float3 pattern = normalize(float3((nTexel.xy + kPatternOffset) + pTexel.xy * kPatternGain, unpackNormal(pTexel.xy).z));
        float3 bent = normalize(lerp(pattern, n, mat(EnvNormalBlendOverwriteStrength)));

        float rough = sampleMap(roughness, uv.roughness).x, metalness = sampleMap(metal, uv.metal).x;

        Surface s;
        s.albedo = float3(lerp(color.x, kBurntRed, burn), color.y - color.y * burn, color.z - color.z * burn);
        s.roughness = lerp(rough, kBurntRoughness, burn);
        s.metal = metalness - metalness * burn;
        s.ao = sampleMap(ao, uv.ao).x;
        s.normal = lerp(n, bent, burn);
        s.emission = unexposed(emission - burn * emission);
        s.coverage = ditherVisible(i, ditherThreshold(i.position().xy));
        s.alpha = base.a;
        return s;
    }
};
