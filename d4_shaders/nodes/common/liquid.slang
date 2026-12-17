// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The liquid fill's axes and its cylinder UV around them, which actors and the procedural
// scene pieces share.

#include "prelude.slangh"

/// The bounds' axes turned so the cylinder stands on the projection direction's.
float3 liquidAxes(float3 axes)
{
    float dir = mat(CylindricalUVProjectionDirection);
    return dir == CylinderAxis.Z ? axes.xyz
         : dir == CylinderAxis.Y ? axes.zxy
         : dir == CylinderAxis.X ? axes.yzx
         : axes.xyz;
}

/// The angle around the bounds' third axis and the height down it, 0..1.
float2 liquidCylinderUv(float3 position, float3 boundsMin, float3 boundsMax)
{
    float3 t = (position - boundsMin) / (boundsMax - boundsMin);
    float x = toSigned(t.x), y = toSigned(t.y);
    return float2(angleTurns(y, x), 1.0 - t.z);
}
