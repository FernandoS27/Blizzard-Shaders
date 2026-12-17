// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The vfx graphs. A slot loads this folder alone, and a file here includes what it
// uses from another folder.

#include "prelude.slangh"

__include "graphs/vfx/actor";
__include "graphs/vfx/actor_blend";
__include "graphs/vfx/actor_forms";
__include "graphs/vfx/actor_gradient";
__include "graphs/vfx/goop";
__include "graphs/vfx/hollow_tendrils";
__include "graphs/vfx/houdini_vat";
__include "graphs/vfx/layered_dissolve";
__include "graphs/vfx/particle";
__include "graphs/vfx/rogue_arrow";
__include "graphs/vfx/simple";
__include "graphs/vfx/sphere_map";
__include "graphs/vfx/trail";
__include "graphs/vfx/unique";
