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
__include "graphs/screen/actor_velocity";
__include "graphs/screen/actor_warp";
__include "graphs/screen/apparition_blur";
__include "graphs/screen/bubble";
__include "graphs/screen/distortion_sphere";
__include "graphs/screen/ghost_blur";
__include "graphs/screen/height_field_water";
__include "graphs/screen/layered_wobble";
__include "graphs/screen/legacy_masked";
__include "graphs/screen/legacy_sphere";
__include "graphs/screen/liquid_reflection";
__include "graphs/screen/particle_distortion";
__include "graphs/screen/particle_motion_blur";
__include "graphs/screen/portal_blur";
__include "graphs/screen/trail";
__include "graphs/screen/unique_blur";
__include "graphs/screen/vat_motion";
__include "graphs/screen/water_golem";
__include "graphs/screen/weapon_trail_blur";
