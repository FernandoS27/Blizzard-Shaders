// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// Module root for the Diablo IV shader reconstruction (`d4_shaders`).
//
// Every distinct game program a shipped material draws with is one slot of a
// bundle (stage x domain, d4_perms/), and every slot is checked against its
// game program on WARP: the same declarations, and the same outputs and
// discards on random inputs (Flakes' d4_retail_shaders_test).
//
// A slot is compiled by selecting one root entry point and specializing it:
//   * `-specialize` picks what the program COMPUTES: its shader's graph and
//     the template's policies (alpha test, facing);
//   * `-D D4_*` carries what it DECLARES and where its values sit: the
//     interpolant layout (types/transport.slang), the texture registers
//     (types/textures.slang) and the material's values (types/cbuffers.slang),
//     all measured from the game's programs and shaders, not chosen.
//
// Programs are compiled with dxc -Gis: the game's compiler reassociated under
// fast math, so the source spells the game's float order and nothing may move it.
//
// File layout:
//   types/       constant buffers, interpolants, textures, the G-buffer
//   math/        colour, sampling, the template's encodes
//   interfaces/  the policies roots are generic over, and the graph interface
//   graphs/      the material graphs, one per shader family
//   roots/       one entry point per root
module d4_shaders;

__include "types/cbuffers";
__include "types/actor_state";
__include "types/transport";
__include "types/streams";
__include "types/textures";
__include "types/gbuffer";
__include "types/material_defaults";
__include "math/portable";
__include "math/color";
__include "math/sampling";
__include "math/vertex";
__include "interfaces/graph";
__include "interfaces/alpha_test";
__include "interfaces/facing";
__include "interfaces/vertex_graph";
__include "math/gbuffer_encode";
__include "graphs/vertex/scene_uvs";
__include "graphs/vertex/object_uvs";
__include "graphs/vertex/tree_uvs";
__include "graphs/vertex/actor_uvs";
__include "graphs/vertex/actor_vanim";
__include "graphs/vertex/layered_uvs";
__include "graphs/vertex/env_uvs";
__include "graphs/vertex/env_vanim";
__include "roots/environment/instanced_vs";
__include "roots/object/object_vs";
__include "roots/object/vat_vs";
__include "graphs/vertex/vat";
__include "roots/speedtree/speedtree_vs";
__include "graphs/env_world_dye";
__include "graphs/env_remesh";
__include "graphs/env_remesh_water";
__include "graphs/env_prop_basic";
__include "graphs/env_prop_dissolve";
__include "graphs/env_blend_dir";
__include "roots/environment/env_basic_ps";
__include "graphs/env_layered_nodes";
__include "graphs/env_layered_2dir";
__include "graphs/env_layered_1dir";
__include "graphs/env_layered_variants";
__include "roots/environment/env_layered_ps";
__include "graphs/env_layered_vtex";
__include "graphs/env_banner";
__include "graphs/env_prop_variants";
__include "graphs/env_igc";
__include "graphs/env_hatred";
__include "graphs/env_emissive";
__include "graphs/env_scene_variants";
__include "graphs/env_fish";
__include "graphs/env_hair";
__include "graphs/env_scene_basic";
__include "graphs/env_prop_banner";
__include "graphs/env_eye";
__include "graphs/env_blue_noise";
__include "graphs/env_noise_glow";
__include "graphs/env_prop_darken";
__include "graphs/env_pulse_vertical";
__include "graphs/env_blend_dir_dissolve";
__include "graphs/env_hatred_world";
__include "graphs/env_actor_pbr_two_sided";
__include "graphs/env_banner_hsv";
__include "graphs/env_prop_translucency";
__include "graphs/env_prop_fresnel_glow";
__include "graphs/env_igc_lerp";
__include "graphs/env_scene_directional";
__include "graphs/env_iridescence";
__include "graphs/env_va_sub";
__include "graphs/env_multipivot";
__include "graphs/env_igc_two_sided";
__include "graphs/env_emit_ambient";
__include "graphs/env_multimat";
__include "graphs/env_fuzzy";
__include "graphs/env_basic_vtex";
__include "graphs/env_blend_dir_banner";
__include "graphs/env_pivotswing";
__include "graphs/env_temp_shader";
__include "graphs/env_emissive_flicker";
__include "graphs/env_igc_blood";
__include "graphs/env_ws_vertex_noise";
__include "graphs/env_near_mask";
__include "graphs/env_igc_character_2sided";
__include "graphs/env_coin_glow";
__include "graphs/env_banner_fresnel";
__include "roots/speedtree/speedtree_ps";
__include "roots/speedtree/speedtree_prepass_ps";
__include "graphs/speedtree";
__include "graphs/belial_fade";
__include "graphs/env_layered_hatred";
__include "graphs/speedtree_static_pigment";
__include "graphs/speedtree_emissive";
__include "graphs/env_layered_extra";
__include "graphs/vertex/env_layered_extra_uvs";
__include "graphs/vertex/env_basic_extra_uvs";
__include "graphs/vertex/env_basic_vanim";
__include "graphs/actor_nodes";
__include "graphs/actor_hero";
__include "graphs/actor_item";
__include "graphs/actor_hero_cloth";
__include "graphs/actor_monster";
__include "graphs/actor_monster_opaque";
__include "graphs/actor_mount";
__include "graphs/actor_npc";
__include "graphs/actor_hero_ext";
__include "graphs/actor_hair";
__include "graphs/actor_hero_skin";
__include "graphs/actor_hero_crystal";
__include "graphs/actor_hero_hollow";
__include "graphs/actor_igc";
__include "graphs/actor_item_parallax";
__include "graphs/actor_hero_blood";
__include "graphs/actor_monster_warlock";
__include "graphs/actor_companion";
__include "graphs/actor_hero_vfx";
__include "graphs/actor_mount_crystal";
__include "graphs/actor_pet";
__include "graphs/actor_mount_ext";
__include "graphs/actor_pet_ruler";
__include "graphs/actor_boss";
__include "graphs/actor_monster_ext";
__include "graphs/actor_hair_ext";
__include "graphs/actor_hero_cloth_ext";
__include "graphs/actor_monster_iridescent";
__include "graphs/actor_hero_water";
__include "graphs/actor_item_gem";
__include "graphs/actor_world_boss";
__include "graphs/actor_hero_two_emissive";
__include "graphs/actor_monster_overlay";
__include "graphs/actor_mount_iridescent";
__include "graphs/actor_monster_two_emissive";
__include "graphs/actor_merc";
__include "graphs/actor_igc_subsurface";
__include "roots/vfx/vfx_actor_ps";
__include "graphs/vfx_actor";
__include "graphs/vfx_actor_forms";
__include "graphs/vfx_unique";
__include "graphs/vfx_goop";
__include "graphs/vertex/vfx_uvs";
__include "graphs/vertex/vfx_ferro";
__include "roots/vfx/vfx_rope_vs";
__include "graphs/vertex/noise_vanim";
__include "roots/object/object_pose_vs";
__include "graphs/vertex/actor_extra_uvs";
__include "graphs/vertex/actor_extra_vanim";
__include "roots/actor/actor_ps";
__include "types/frame_textures";
__include "math/frame_gbuffer";
__include "math/frame_brdf";
__include "roots/frame/screen_vs";
__include "roots/frame/light_ps";
__include "roots/frame/sun_ps";
__include "roots/frame/ibl_ps";
__include "roots/frame/display_map_ps";
__include "roots/frame/build_clut";
