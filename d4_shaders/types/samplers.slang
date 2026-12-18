// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The samplers a family's graphs read, under the graph file that reads them. A
// sampler's register is the slot's, from the translator (tools/d4_shaders_cfg.py);
// the default here is the register most of its programs use.

#include "prelude.slangh"

#ifdef D4_VK_BINDINGS
#define D4_SAMPLER(name) \
    [[vk::binding(D4_VK_S_##name, 2)]] SamplerState name : register(D4_S_##name);
#else
#define D4_SAMPLER(name) \
    SamplerState name : register(D4_S_##name);
#endif

// graphs/actor/hero/surface
#ifndef D4_S_uvNoiseSampler
#define D4_S_uvNoiseSampler s0
#endif
// The parallax layer's noise sampler (its register per slot, from the translator).
D4_SAMPLER(uvNoiseSampler)

// graphs/actor/item/liquid_fill
#ifndef D4_S_bubbleSampler
#define D4_S_bubbleSampler s0
#endif
#ifndef D4_S_swipeSampler
#define D4_S_swipeSampler s0
#endif
// The bubble sparkle's sampler and the dissolve swipe's (their registers per slot).
D4_SAMPLER(bubbleSampler)
D4_SAMPLER(swipeSampler)

// graphs/actor/monster/emissive_uv1
#ifndef D4_S_emissiveMaskSampler
#define D4_S_emissiveMaskSampler s0
#endif
// The emissive masks' sampler (its register per slot, from the translator).
D4_SAMPLER(emissiveMaskSampler)

// graphs/actor/monster/random
#ifndef D4_S_variationSampler
#define D4_S_variationSampler s0
#endif
// The variation mask's sampler (its register per slot).
D4_SAMPLER(variationSampler)

// graphs/actor/monster/warlock
#ifndef D4_S_matcapSampler
#define D4_S_matcapSampler s0
#endif
// The matcap's sampler (its register per slot, from the translator).
D4_SAMPLER(matcapSampler)

// graphs/actor/mount/texture_lerp
#ifndef D4_S_lerpTextureSampler
#define D4_S_lerpTextureSampler s0
#endif
// The sampler the two mirror textures are read with (its register per slot).
D4_SAMPLER(lerpTextureSampler)

// nodes/actor/nodes
#ifndef D4_S_dissolveSampler
#define D4_S_dissolveSampler s0
#endif
// The dissolve map's sampler (its register per slot, from the translator). The
// exposure's sampler is `exposureSampler`, below.
D4_SAMPLER(dissolveSampler)
#ifndef D4_S_dissolveNoiseSampler
#define D4_S_dissolveNoiseSampler s0
#endif
// A second dissolve map's (the monsters' noise).
D4_SAMPLER(dissolveNoiseSampler)

// graphs/env/character/eye
#ifndef D4_S_eyeSampler
#define D4_S_eyeSampler s0
#endif
/// The sampler the sclera and the normal maps are read with.
D4_SAMPLER(eyeSampler)

// graphs/env/banner/heraldry
#ifndef D4_S_heraldrySampler
#define D4_S_heraldrySampler s1
#endif
/// The icon layers' sampler.
D4_SAMPLER(heraldrySampler)

// graphs/env/layered/one_dir
#ifndef D4_S_rampSampler
#define D4_S_rampSampler s0
#endif
/// The sampler the char's colour ramp is read with.
D4_SAMPLER(rampSampler)

// graphs/env/layered/world_blend
#ifndef D4_S_skitterSampler
#define D4_S_skitterSampler s0
#endif
#ifndef D4_S_skitterColorSampler
#define D4_S_skitterColorSampler s0
#endif
/// The samplers the skittering's element (tex105, tex16) and its atlas (tex202, the world dye's slot) are read with.
D4_SAMPLER(skitterSampler)
D4_SAMPLER(skitterColorSampler)

// graphs/env/layered/vtex
#ifndef D4_S_pageSampler
#define D4_S_pageSampler s0
#endif
#ifndef D4_S_cacheSampler
#define D4_S_cacheSampler s0
#endif
/// The samplers the page table (tex154) and the caches are read with.
D4_SAMPLER(pageSampler)
D4_SAMPLER(cacheSampler)

// graphs/env/prop/basic
#ifndef D4_S_exposureSampler
#define D4_S_exposureSampler s0
#endif
/// The sampler the exposure (a 1x1 texture) is read with.
D4_SAMPLER(exposureSampler)

// graphs/env/prop/dissolve
#ifndef D4_S_gradientSampler
#define D4_S_gradientSampler s0
#endif
/// The sampler the edge's colour gradient (tex89) is read with.
D4_SAMPLER(gradientSampler)

// graphs/env/prop/scale
#ifndef D4_S_scaleAlphaSampler
#define D4_S_scaleAlphaSampler s0
#endif
D4_SAMPLER(scaleAlphaSampler)

// graphs/env/scene/variants
#ifndef D4_S_pomSampler
#define D4_S_pomSampler s0
#endif
/// The sampler the parallax steps read the height (the albedo's alpha) with.
D4_SAMPLER(pomSampler)

// graphs/speedtree/speedtree
#ifndef D4_S_pigmentSampler
#define D4_S_pigmentSampler s0
#endif
/// The sampler the pigment map (tex144) is read with.
D4_SAMPLER(pigmentSampler)

// graphs/vfx/actor
#ifndef D4_S_vfxNoiseSampler
#define D4_S_vfxNoiseSampler s0
#endif
#ifndef D4_S_vfxShapeSampler
#define D4_S_vfxShapeSampler s0
#endif
// The noise and colour maps' sampler, and the shape's (read with a bias).
D4_SAMPLER(vfxNoiseSampler)
D4_SAMPLER(vfxShapeSampler)

// graphs/vfx/particle_pbr
#ifndef D4_S_particleAlbedoSampler
#define D4_S_particleAlbedoSampler s1
#endif
// The colour map's sampler (read with a bias).
D4_SAMPLER(particleAlbedoSampler)

// graphs/vfx/particle_ui
#ifndef D4_S_uiColorTableSampler
#define D4_S_uiColorTableSampler s1
#endif
// The sampler the UI particles' colour table (uiColorTable) is read with.
D4_SAMPLER(uiColorTableSampler)

// graphs/vfx/trail_lit_forms
#ifndef D4_S_alphaBlendSampler
#define D4_S_alphaBlendSampler s0
#endif
// The two-alpha trail's blend mask's sampler (its register per slot).
D4_SAMPLER(alphaBlendSampler)

// graphs/vfx/actor_portal
#ifndef D4_S_portalColorSampler
#define D4_S_portalColorSampler s3
#endif
// The uber portal's colour map's sampler, apart from its other maps'.
D4_SAMPLER(portalColorSampler)
#ifndef D4_S_portalIndexSampler
#define D4_S_portalIndexSampler s4
#endif
// The hell portal topper's gradient index's sampler.
D4_SAMPLER(portalIndexSampler)

// graphs/vfx/rope_lightning_lit
#ifndef D4_S_lightningMaskSampler
#define D4_S_lightningMaskSampler s0
#endif
// The chain lightning's alpha mask's sampler (its register per slot).
D4_SAMPLER(lightningMaskSampler)
