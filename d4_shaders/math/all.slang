// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Pure functions: constants, curves, colour, normals, noise and the template's encodes.
// Nothing here reads a material value, a buffer or a texture.

#include "prelude.slangh"

__include "math/color";
__include "math/gbuffer_encode";
__include "math/nodes";
__include "math/portable";
__include "math/remap";
