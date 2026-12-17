// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The env blend_dir graphs. A slot loads this folder alone, and a file here includes what it
// uses from another folder.

#include "prelude.slangh"

__include "graphs/env/blend_dir/banner";
__include "graphs/env/blend_dir/blend_dir";
__include "graphs/env/blend_dir/dissolve";
__include "graphs/env/blend_dir/plain";
__include "graphs/env/blend_dir/uvscale";
