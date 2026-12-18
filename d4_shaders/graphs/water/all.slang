// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Layer 18's water graphs (roots/blend/water_blend_ps.slang). A slot loads this folder alone,
// and a file here includes what it uses from another folder.

#include "prelude.slangh"

__include "graphs/water/flat";
__include "graphs/water/golem";
__include "graphs/water/ice";
__include "graphs/water/ice_layered";
__include "graphs/water/ice_parallax";
__include "graphs/water/icicle";
__include "graphs/water/igc";
__include "graphs/water/igc_distorted";
__include "graphs/water/liquid";
__include "graphs/water/rippled";
__include "graphs/water/rising";
__include "graphs/water/vfx";
__include "graphs/water/world_uv";
