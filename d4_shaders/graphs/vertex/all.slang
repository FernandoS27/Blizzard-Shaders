// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The vertex graphs: UV routings and vertex animations. They share code across
// their subfolders, so a vertex slot loads all of them.

#include "prelude.slangh"

__include "graphs/vertex/actor/creature_motion";
__include "graphs/vertex/actor/effect_uvs";
__include "graphs/vertex/actor/lava_rock_layered";
__include "graphs/vertex/actor/motion";
__include "graphs/vertex/actor/normal_offset";
__include "graphs/vertex/actor/uvs";
__include "graphs/vertex/env/effect_uvs";
__include "graphs/vertex/env/layered_box_uvs";
__include "graphs/vertex/env/layered_effect_uvs";
__include "graphs/vertex/env/layered_gradient_uvs";
__include "graphs/vertex/env/layered_uvs";
__include "graphs/vertex/env/motion";
__include "graphs/vertex/env/object_uvs";
__include "graphs/vertex/env/prop_motion";
__include "graphs/vertex/env/scene_uvs";
__include "graphs/vertex/env/soft_pulse";
__include "graphs/vertex/env/soft_uvs";
__include "graphs/vertex/env/uvs";
__include "graphs/vertex/sky";
__include "graphs/vertex/speedtree/uvs";
__include "graphs/vertex/vat";
__include "graphs/vertex/vfx/actor_blend_moved";
__include "graphs/vertex/vfx/actor_color_pass";
__include "graphs/vertex/vfx/actor_effects";
__include "graphs/vertex/vfx/actor_forward";
__include "graphs/vertex/vfx/actor_inferno";
__include "graphs/vertex/vfx/actor_pairs_long";
__include "graphs/vertex/vfx/actor_screen";
__include "graphs/vertex/vfx/actor_unique";
__include "graphs/vertex/vfx/blood_cover";
__include "graphs/vertex/vfx/decal_frame";
__include "graphs/vertex/vfx/decal_goop";
__include "graphs/vertex/vfx/decal_scene";
__include "graphs/vertex/vfx/ferro";
__include "graphs/vertex/vfx/liquid_push";
__include "graphs/vertex/vfx/list_uvs";
__include "graphs/vertex/vfx/overlay_passes";
__include "graphs/vertex/vfx/particle";
__include "graphs/vertex/vfx/particle_gbuffer";
__include "graphs/vertex/vfx/particle_legacy";
__include "graphs/vertex/vfx/particle_polar";
__include "graphs/vertex/vfx/particle_unique";
__include "graphs/vertex/vfx/particle_unlit_variants";
__include "graphs/vertex/vfx/particle_variants";
__include "graphs/vertex/vfx/routed_uvs";
__include "graphs/vertex/vfx/screen_effects";
__include "graphs/vertex/vfx/surface_forward";
__include "graphs/vertex/vfx/tendrils";
__include "graphs/vertex/vfx/trail_lit";
__include "graphs/vertex/vfx/trail_world";
__include "graphs/vertex/vfx/uvs";
__include "graphs/vertex/vfx/vat_screen";
__include "graphs/vertex/water";
__include "graphs/vertex/water_golem";
__include "graphs/vertex/water_height_field";
__include "graphs/vertex/water_noise";
__include "graphs/vertex/wind_noise";
