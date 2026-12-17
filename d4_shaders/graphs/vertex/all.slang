// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The vertex graphs: UV routings and vertex animations. They share code across
// their subfolders, so a vertex slot loads all of them.

#include "prelude.slangh"

__include "graphs/vertex/actor/creature_motion";
__include "graphs/vertex/actor/effect_uvs";
__include "graphs/vertex/actor/motion";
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
__include "graphs/vertex/env/uvs";
__include "graphs/vertex/speedtree/uvs";
__include "graphs/vertex/vat";
__include "graphs/vertex/vfx/ferro";
__include "graphs/vertex/vfx/list_uvs";
__include "graphs/vertex/vfx/particle";
__include "graphs/vertex/vfx/routed_uvs";
__include "graphs/vertex/vfx/tendrils";
__include "graphs/vertex/vfx/uvs";
__include "graphs/vertex/wind_noise";
