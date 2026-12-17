// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// What a forward program writes: the transparent particles, trails, ropes and
// model surfaces, one colour that the pass's blend lays over the scene.

#include "prelude.slangh"

public struct D4Forward
{
    public float4 color : SV_Target0;
};
