// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The environment's basic and blend-direction soft surfaces (layer 22). A slot loads this
// folder alone, and a file here includes what it uses from another folder.

#include "prelude.slangh"

__include "graphs/env/soft_basic/banner";
__include "graphs/env/soft_basic/blend_dir";
__include "graphs/env/soft_basic/blue_noise";
__include "graphs/env/soft_basic/decal_facing";
__include "graphs/env/soft_basic/dissolve";
__include "graphs/env/soft_basic/emissive";
__include "graphs/env/soft_basic/fuzzy";
__include "graphs/env/soft_basic/prop";
__include "graphs/env/soft_basic/pulse";
__include "graphs/env/soft_basic/scene";
__include "graphs/env/soft_basic/skittering";
__include "graphs/env/soft_basic/steady";
__include "graphs/env/soft_basic/vtex";
