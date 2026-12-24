// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// One entry point per root.

#include "prelude.slangh"

__include "roots/actor/actor_ps";
__include "roots/blend/actor_blend_ps";
__include "roots/blend/gbuffer_blend_ps";
__include "roots/blend/soft_instanced_vs";
__include "roots/blend/water_blend_ps";
__include "roots/environment/env_basic_ps";
__include "roots/environment/env_layered_ps";
__include "roots/environment/height_field_vs";
__include "roots/environment/instanced_vs";
__include "roots/frame/build_clut";
__include "roots/frame/display_map_ps";
__include "roots/frame/distortion_ps";
__include "roots/frame/ibl_ps";
__include "roots/frame/light_ps";
__include "roots/frame/motion_blur_ps";
__include "roots/frame/screen_vs";
__include "roots/frame/sun_ps";
__include "roots/object/object_pose_vs";
__include "roots/object/object_vs";
__include "roots/object/vat_vs";
__include "roots/sky/all";
__include "roots/speedtree/speedtree_prepass_ps";
__include "roots/speedtree/speedtree_ps";
__include "roots/speedtree/speedtree_vs";
__include "roots/vfx/actor_blend_moved_vs";
__include "roots/vfx/actor_blend_vs";
__include "roots/vfx/actor_forward_vs";
__include "roots/vfx/actor_unique_vs";
__include "roots/vfx/decal_ps";
__include "roots/vfx/decal_surface_ps";
__include "roots/vfx/decal_vs";
__include "roots/vfx/forward_glow_ps";
__include "roots/vfx/forward_velocity_ps";
__include "roots/vfx/nothing_vs";
__include "roots/vfx/particle_gbuffer_ps";
__include "roots/vfx/particle_gbuffer_vs";
__include "roots/vfx/particle_ps";
__include "roots/vfx/particle_unfogged_vs";
__include "roots/vfx/particle_vs";
__include "roots/vfx/ripple_ps";
__include "roots/vfx/screen_vector_ps";
__include "roots/vfx/trail_vs";
__include "roots/vfx/velocity_ps";
__include "roots/vfx/vfx_actor_ps";
__include "roots/vfx/vfx_rope_vs";
