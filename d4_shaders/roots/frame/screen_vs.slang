// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The frame's screen vertex program: one triangle over the screen from the
// vertex id alone. The lights' and the split sum's pass a white COLOR0 and the
// screen uv in every TEXCOORD; DisplayMap's carry it as (u, v, 0, 1). Each
// semantic keeps the lanes its slot declares.

implementing d4_shaders;
using namespace diablo4;

[shader("vertex")]
public Interpolants frame_screen_vs_main(VertexIn v)
{
    uint id = v.vertexId().x;
    float x = float((id << 1) & 2);
    float y = float(id & 2);
    float4 uv = float4(x, 1.0 - y, 0.0, 1.0);

    Interpolants o;
    o.setPosition(float4(x * 2.0 - 1.0, y * 2.0 - 1.0, 0.0, 1.0));
    o.setColor0(float4(1.0, 1.0, 1.0, 0.0));
    o.setTexcoord0(uv);
    o.setTexcoord1(uv);
    o.setTexcoord2(uv);
    o.setTexcoord3(uv);
    return o;
}
