// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The skinned vertex pushed along its skinned normal by Vertex Normal Offset Intensity - Vertex Animation, this
// pose and the last (`procgen_lava_monster_opaque_pbr_rock`).

#include "prelude.slangh"

public struct VertexNormalOffset : vertex::IAnim
{
    public static void displace(VertexIn v, bool last, inout float3 position, inout float3 normal)
    {
        position = mat(VertexNormalOffsetIntensityVertexAnimation) * normal + position;
    }
};
