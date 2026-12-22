// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The frame's screen vertex program: one triangle over the screen from the
// vertex id alone. The lights' and the split sum's pass a white COLOR0 and the
// screen uv in every TEXCOORD; DisplayMap's carry it as (u, v, 0, 1). Each
// semantic keeps the lanes its slot declares. The distortion's copy moves each
// TEXCOORD's uv by its own offset.

#include "prelude.slangh"

namespace diablo4::screen
{
float2 corner(VertexIn v)
{
    uint id = v.vertexId().x;
    return float2(float((id << 1) & 2), float(id & 2));
}

Interpolants triangle(float2 corner, float2 offsets[4])
{
    float4 uv = float4(corner.x, 1.0 - corner.y, 0.0, 1.0);

    Interpolants o;
    o.setPosition(float4(toSigned(corner), 0.0, 1.0));
    o.setColor0(float4(1.0, 1.0, 1.0, 0.0));
    o.setTexcoord0(uv + float4(offsets[0], 0.0, 0.0));
    o.setTexcoord1(uv + float4(offsets[1], 0.0, 0.0));
    o.setTexcoord2(uv + float4(offsets[2], 0.0, 0.0));
    o.setTexcoord3(uv + float4(offsets[3], 0.0, 0.0));
    return o;
}
} // namespace diablo4::screen

[shader("vertex")]
public Interpolants frame_screen_vs_main(VertexIn v)
{
    float2 none[4] = { 0.0, 0.0, 0.0, 0.0 };
    return screen::triangle(screen::corner(v), none);
}

[shader("vertex")]
public Interpolants frame_screen_offset_vs_main(VertexIn v)
{
    float2 offsets[4] = {
        frame::screenUvOffset(0), frame::screenUvOffset(1), frame::screenUvOffset(2), frame::screenUvOffset(3)
    };
    return screen::triangle(screen::corner(v), offsets);
}
