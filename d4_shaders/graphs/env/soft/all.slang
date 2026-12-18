// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The environment's soft surfaces (layer 22). A slot loads this folder alone, and a file here
// includes what it uses from another folder.

#include "prelude.slangh"

__include "graphs/env/soft/blend_height";
__include "graphs/env/soft/emissive";
__include "graphs/env/soft/glass";
__include "graphs/env/soft/glass_wiggly";
__include "graphs/env/soft/hatred";
__include "graphs/env/soft/ice";
__include "graphs/env/soft/layered";
__include "graphs/env/soft/parallax";
__include "graphs/env/soft/triplanar";
