// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The env layered graphs. A slot loads this folder alone, and a file here includes what it
// uses from another folder.

#include "prelude.slangh"

__include "graphs/env/layered/box_mask";
__include "graphs/env/layered/detail";
__include "graphs/env/layered/flow";
__include "graphs/env/layered/flutter";
__include "graphs/env/layered/hatred";
__include "graphs/env/layered/one_dir";
__include "graphs/env/layered/three";
__include "graphs/env/layered/two_dir";
__include "graphs/env/layered/variants";
__include "graphs/env/layered/vtex";
__include "graphs/env/layered/vtex_prop";
__include "graphs/env/layered/world_blend";
