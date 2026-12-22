// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// How the liquids that distort the scene (graphs/screen/liquid_reflection.slang) move their
// vertices (V6, fork L).

#include "prelude.slangh"

/// `actor_postDist_liquidReflection` and `_B`: VertexWindNoise's maps and values (nodes/vertex/
/// wind.slang), without its wind or its contrast. Noise 4 moves the vertex along its normal,
/// from -reach (0 under "Clamp Min to 0") to +reach; Noise 3 sways it along the material's
/// offset, either way; Mask 1 masks both.
public struct VertexLiquidPush<let kNoise4 : int, let kNoise3 : int, let kMask : int> : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        float3 offset = float3(mat(WorldXOffsetVertexAnim), mat(WorldYOffsetVertexAnim), mat(WorldZOffsetVertexAnim));
        offset = mat(ZSwitchActorOffsetSpace) == OffsetSpace.Object ? offset : WindNoiseDrawSpace.toObject(v, offset);
        float3 reach = mat(VertexNormalOffsetIntensityVertexAnimation) * normal;
        float3 low = matOn(VertexNormalClampMinTo0VertexAnim) ? float3(0.0, 0.0, 0.0) : -reach;

        float sway = toSigned(
            vertex::noise3Map.SampleLevel(d4Sampler1, windNoiseUv(v, mat(ZSwitchUVsetsNoise3), kNoise3), 0.0).x);
        float swell = vertex::noise4Map.SampleLevel(d4Sampler1, windNoiseUv(v, mat(ZSwitchUVsetsNoise4), kNoise4), 0.0).x;
        float mask = vertex::maskMap.SampleLevel(d4Sampler0, windNoiseUv(v, mat(ZSwitchUVsetsMask1), kMask), 0.0).x;
        position = mask * ((low + offset * sway) + (reach - low) * swell) + position;
    }
};
