// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// What two or more graphs share, by domain: common/ (every domain), actor/, env/,
// vertex/, frame/.

#include "prelude.slangh"

__include "nodes/actor/blood_flow";
__include "nodes/actor/color_noise";
__include "nodes/actor/effects";
__include "nodes/actor/fill";
__include "nodes/actor/flow_gem";
__include "nodes/actor/hair";
__include "nodes/actor/hero_policies";
__include "nodes/actor/hollow";
__include "nodes/actor/layout";
__include "nodes/actor/monster_front";
__include "nodes/actor/mount_opacity";
__include "nodes/actor/nodes";
__include "nodes/actor/parallax";
__include "nodes/actor/pixel";
__include "nodes/actor/textures";
__include "nodes/actor/vfx_layer";
__include "nodes/common/bounds";
__include "nodes/common/exposure";
__include "nodes/common/force_sim";
__include "nodes/common/liquid";
__include "nodes/common/sampling";
__include "nodes/env/banner";
__include "nodes/env/dissolve";
__include "nodes/env/emission";
__include "nodes/env/fresnel";
__include "nodes/env/glass";
__include "nodes/env/hit_flash";
__include "nodes/env/igc";
__include "nodes/env/layered";
__include "nodes/env/near_mask";
__include "nodes/env/pulse";
__include "nodes/env/soft_basic";
__include "nodes/env/surface";
__include "nodes/env/textures";
__include "nodes/env/translucency";
__include "nodes/env/uvs";
__include "nodes/env/virtual_texture";
__include "nodes/env/water";
__include "nodes/env/world_dye";
__include "nodes/frame/brdf";
__include "nodes/frame/gbuffer";
__include "nodes/sky/all";
__include "nodes/speedtree/foliage";
__include "nodes/speedtree/textures";
__include "nodes/vertex/motion";
__include "nodes/vertex/particle";
__include "nodes/vertex/textures";
__include "nodes/vertex/uv_sets";
__include "nodes/vertex/vat";
__include "nodes/vertex/vertex";
__include "nodes/vertex/vfx";
__include "nodes/vertex/wind";
__include "nodes/vfx/actor";
__include "nodes/vfx/actor_blend";
__include "nodes/vfx/actor_lighting";
__include "nodes/vfx/actor_lighting_clear";
__include "nodes/vfx/actor_lighting_dielectric";
__include "nodes/vfx/forward";
__include "nodes/vfx/forward_dimmers";
__include "nodes/vfx/forward_lighting";
__include "nodes/vfx/forward_lighting_soft";
__include "nodes/vfx/forward_unshadowed";
__include "nodes/vfx/particle_front";
__include "nodes/vfx/pixel_lighting";
__include "nodes/vfx/pixel_lighting_black";
__include "nodes/vfx/pixel_lighting_black_dimmed";
__include "nodes/vfx/pixel_lighting_clear";
__include "nodes/vfx/pixel_lighting_cookies";
__include "nodes/vfx/pixel_lighting_dielectric";
__include "nodes/vfx/pixel_lighting_dielectric_dimmed";
__include "nodes/vfx/pixel_lighting_rough";
__include "nodes/vfx/pixel_lighting_rough_clear";
__include "nodes/vfx/pixel_lighting_rough_dimmed";
__include "nodes/vfx/simple_lighting";
__include "nodes/vfx/simple_translucent";
__include "nodes/vfx/simple_unshadowed";
__include "nodes/vfx/textures";
__include "nodes/vfx/uber";
__include "nodes/vfx/unique";
