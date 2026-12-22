// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The effects that move the scene: layer 4's distortion and layer 23's motion blur
// (roots/vfx/screen_vector_ps.slang). A slot loads this folder alone, and a file here includes
// what it uses from another folder.

#include "prelude.slangh"

__include "graphs/screen/actor_blur";
__include "graphs/screen/actor_distortion";
__include "graphs/screen/apparition_blur";
__include "graphs/screen/distortion_sphere";
__include "graphs/screen/legacy_masked";
__include "graphs/screen/legacy_sphere";
__include "graphs/screen/liquid_reflection";
__include "graphs/screen/particle_distortion";
__include "graphs/screen/particle_motion_blur";
__include "graphs/screen/trail";
