// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The env emissive graphs. A slot loads this folder alone, and a file here includes what it
// uses from another folder.

#include "prelude.slangh"

__include "graphs/env/emissive/ambient";
__include "graphs/env/emissive/ambient_sun";
__include "graphs/env/emissive/breathing";
__include "graphs/env/emissive/coin_glow";
__include "graphs/env/emissive/emissive";
__include "graphs/env/emissive/extruded_glow";
__include "graphs/env/emissive/flicker";
__include "graphs/env/emissive/flicker_dissolve";
__include "graphs/env/emissive/fresnel";
__include "graphs/env/emissive/fresnel_noise";
__include "graphs/env/emissive/mult";
__include "graphs/env/emissive/mult_campfire";
__include "graphs/env/emissive/mult_pbr";
__include "graphs/env/emissive/nomult";
__include "graphs/env/emissive/pivot_swing";
__include "graphs/env/emissive/prop_fresnel_glow";
__include "graphs/env/emissive/prop_scroll";
__include "graphs/env/emissive/prop_steady";
__include "graphs/env/emissive/pulse_vertical";
__include "graphs/env/emissive/pulsing_mask_blend";
__include "graphs/env/emissive/screen_space";
__include "graphs/env/emissive/soft_body";
__include "graphs/env/emissive/soft_body_pulsing";
__include "graphs/env/emissive/to_emissive";
