# Diablo IV Shaders

> Part of **[Blizzard Shaders](README.md)** — see the top-level README for the umbrella project and the
> sibling Warcraft III: Reforged, StarCraft II and Diablo III efforts.

An open-source recreation of **Diablo IV**'s G-buffer and frame programs, rewritten as one
[Slang](https://shader-slang.com/) module under [d4_shaders/](d4_shaders/) and checked against the
**shipped DXIL** of build 3.3.0.74415, run on WARP beside each rewrite. The game's programs are read from
the install's CASC at check time; no game bytes are stored here.

The install holds 3,637 shaders and 26,895 distinct SM 6.0 programs (their first passes, and the 53
depth pre-passes). Its G-buffer families, SpeedTree 8's leaf pre-pass and its frame (the deferred
lights, image-based lighting, the split sum, the scene's distortion and motion blur, the colour table
and the tone map) come to **1,229 distinct programs** in **7 bundles**. Each distinct program is one
slot. The module ports **all 1,229 slots**:
- all 505 material graph families, so every in-scope material;
- the vertex programs they draw with, the animated ones included;
- the depth pre-passes of SpeedTree 8's leaves and of the apparitions, which are drawn after them;
- the whole frame.

The effects add **1,399 more** in **6 bundles**: the particles, trails, ropes and model surfaces drawn
after the lights (1,192, two of them the water's ripples), the particles drawn into the G-buffer (52), and
the decals laid over it (155). The module ports those too, so **2,628 slots** in **13 bundles**.

171 of the slots are **later passes**: the game draws every pass of a shader that no ShaderFX asks for,
so a ghost lays its depth in pass 0 and its colour in pass 1, and a later one smears it as it moves. A
slot of one names its pass, and
`d4_shaders_cfg.py` keys its translator `<shader>/pass<n>`.

Each ported slot

* **declares** what its game program declares: the input and output signatures with their used masks,
  and the texture, sampler and constant-buffer registers; and
* **behaves** like its game program on WARP, over four seeds of typed random inputs, drawn both as a
  point per pixel and as quads with gradients: **2,628 slots bit-exact**, **0 order-only**, **0 failing**.
  Every second quad is a back face, every second seed has a real viewport and view, and five more runs
  set the material's switches to 0, 1, 2, 3 and 4.

A slot a backend cannot run is left to WhiteoutFlakes' own approximation of the game's shading, route A.

## How this differs from Diablo III

| | Diablo III | **Diablo IV** |
| --- | --- | --- |
| Reference | retail DXBC in a Python interpreter | **retail DXIL on WARP** (D3D12's software rasterizer) |
| Where the programs come from | an extracted tree | **the install's CASC**, at check time |
| A root | one uber-shader with measured axes | **one engine template**. Each shader is its own node graph over it, so a root holds a graph per family |
| Profile | SM4 | **SM 6.0**, compiled with dxc `-Gis` |
| Coverage | every program | **every G-buffer family, SpeedTree 8's pre-pass and the frame** |

Two Diablo IV facts shape the module:

* **A shader is a graph, not a permutation.** Every G-buffer pixel program's entry is the same engine
  template, `ps_graph_gbuffer`. Each shader is a node graph authored over it, and the pass's scalars and
  vectors are the graph's named parameters. Within a family the programs differ by switches (alpha test,
  two-sided, UV scale), measured from what each program reads. Between families each graph is its own
  code, in [d4_shaders/graphs/](d4_shaders/graphs/), one folder per family.
* **Exact means the game's float order.** The game's dxc (1.8.2403) reassociated under fast math, and a
  newer dxc reassociates differently. Compiled with `-Gis`, nothing moves: the source spells the game's
  order (its FMad chains as `mul`, a normalise folded into an encode as `(x * 8) * rsqrt`), and every
  slot is bit-exact. Constants that are not the nearest float are spelled by bit pattern.

## What's in the repo

| Path | Contents |
| --- | --- |
| [d4_shaders/](d4_shaders/) | The Slang module, its names in `diablo4` and its parts (`diablo4::actor`, `diablo4::gbuffer`, …; the header of `d4_shaders.slang` lists them). Every file starts with `prelude.slangh`, and each folder's `all.slang` includes its files: `types/` (constant buffers with rows named by role, the positional interpolant layout, every texture and sampler, the G-buffer, each material switch's options as an enum), `math/` (pure functions: colour, curves, normals, noise, the template's encodes), `interfaces/` (the graph, the alpha test, the facing policy), `nodes/` (what two or more graphs share, by domain: `common/`, `actor/`, `env/`, `vertex/`, `vfx/`, `speedtree/`, `frame/`), `graphs/` (a folder per domain and in it one per group of families, `graphs/actor/hero/`, `graphs/env/layered/`, …, and under `graphs/vertex/` the UV routings and vertex animations) and `roots/{environment,object,actor,speedtree,vfx,frame}/`. A pixel graph reads its interpolants through a layout, a struct named `…Uvs` or `…Layout` that says which TEXCOORD carries which UV set. A graph file includes what it uses from another, so a slot loads only the graph files its `-specialize` names (`D4_SLOT_GRAPHS`) |
| [d4_shaders.json](d4_shaders.json) | Bundles and roots, with the shaders each root reproduces |
| [d4_perms/](d4_perms/) | The frozen slot set: one slot list per bundle with each slot's game program id (FNV-1a 64 of its DXIL), its retail keys, declarations and measured element order; `_params.json` each shader's parameter names. Names and numbers only |
| [tools/d4_perm_manifest.py](tools/d4_perm_manifest.py) | Seeds the slot set from the census and checks it (`--check`) |
| [tools/d4_shaders_cfg.py](tools/d4_shaders_cfg.py) | The slot → compile-spec mapper: translators by shader name, switches read from what each program reads |
| [tools/d4_lint.py](tools/d4_lint.py) | Counts the numbers the module should name: texture slots, interpolants outside a layout and buffer rows read by number, unnamed floats and bit patterns, switches compared with a bare number. Reads text only (`--strict` fails while any is left) |
| [compile_all_d4.py](compile_all_d4.py) | Compiles the slots: slangc → HLSL → dxc `-Gis` for the retail build, or the engine target. It first writes `d4_shaders/types/material_defaults.slang`, a 0 for every material value the module reads. A slot defines only its own shader's values, which keeps each command line short |
| [tools/d4_flakes.py](tools/d4_flakes.py), [build_d4_bls.py](build_d4_bls.py) | The WhiteoutFlakes engine target and its bundles |

The census and the behaviour check live in WhiteoutFlakes: `tools/d4_shader_atlas/` reads every shader's
programs from CASC, and `d4_retail_shaders_test` runs each slot against its game program. The design and
the measured record are WhiteoutFlakes' `D4_EXACT_SHADERS_PLAN.md`.

## Bundles

| Bundle | Roots | In scope | Ported | Exact | Order-only |
| --- | --- | ---: | ---: | ---: | ---: |
| `ps_gbuffer` | `env_basic`, `env_layered`, `speedtree`, `actor_opaque`, `vfx_actor_gbuffer` | 725 | 725 | 725 | 0 |
| `vs_gbuffer` | `instanced_vs` (scene pieces, from the instance stream), `object_vs` (props and actors, skinned, with vertex animation), `object_pose_vs` (unskinned sub-objects), `vat_vs` (vertex animation textures), `vfx_rope_vs`, `speedtree_vs` | 479 | 479 | 479 | 0 |
| `ps_frame` | the point, spot, capsule and character lights, the sun with its shadow cascade, the probe's cube and SH ambient, the split sum, the scene's distortion and its copy, the motion's dilation and blur, the tone map | 13 | 13 | 13 | 0 |
| `vs_frame` | the full-screen triangle | 6 | 6 | 6 | 0 |
| `cs_frame` | the colour table's build | 1 | 1 | 1 | 0 |
| `vs_prepass` | `speedtree_vs` (SpeedTree 8's pre-pass: no UV transform), and the apparitions' | 2 | 2 | 2 | 0 |
| `ps_prepass` | `speedtree_prepass` (the leaves' alpha test, and the apparitions' swipe; it writes depth alone) | 3 | 3 | 3 | 0 |
| `ps_forward` | `particle_ps`: the particle (uber, polar, unique, flipbook, UI and the old particles), trail, lit and world trail graphs, and the model surfaces' (the blend, transparent, unique, flipbook, translucent and fresnel actors, weapon trails, mesh ropes); `forward_glow_ps` (a glow target beside the colour); `forward_velocity_ps` (a velocity target beside it); `gbuffer_blend_ps`, `water_blend_ps` and `actor_blend_ps` (layers 22 and 18, blended into the G-buffer's four targets); `sky_ps` and `sky_glow_ps` (layer 2, the sky); `screen_vector_ps` (layers 4 and 23: how far a pixel moves the finished scene, or smears it); `velocity_ps` (layer 17: a velocity into the G-buffer's first target); `ripple_ps` (layer 5: a ring on the water, into the field the water's normal is made of) | 693 | 693 | 693 | 0 |
| `vs_forward` | `particle_vs` (the billboard record, plain and polar), `particle_unfogged_vs` (the same with no fog), `trail_vs` (the trail's and rope's, unlit and lit), `actor_blend_vs` (a model's VFX surface), `actor_blend_moved_vs` (its animated and posed forms), `actor_unique_vs` (vertex animation textures), `actor_forward_vs` (instanced, with a normal frame), `nothing_vs` (a position alone); the G-buffer's `object_vs` roots for a few surfaces; `soft_instanced_up_vs` (the soft scene's instances), `sky_vs` (the sky, just in front of the far plane), `height_field_vs` (a water surface raised by its height map); the G-buffer's `vat_vs` for the later passes of the vertex animation textures | 499 | 499 | 499 | 0 |
| `ps_gbuffer_particle` | `particle_gbuffer_ps`: the effects' template over the uber, `particle_pbr` and goop graphs | 40 | 40 | 40 | 0 |
| `vs_gbuffer_particle` | `particle_gbuffer_vs` (the billboard record) | 12 | 12 | 12 | 0 |
| `ps_decal` | `decal_ps`: the lit decals, into the G-buffer's four targets, and the unlit ones, over the lit scene; `decal_surface_ps`: a mesh's decal surface | 140 | 140 | 140 | 0 |
| `vs_decal` | `decal_vs`: the decal's box and a mesh's decal surface; `trail_vs` (a decal trail's strip) | 15 | 15 | 15 | 0 |
| **Total** | | **2,628** | **2,628** | **2,628** | **0** |

The first passes' 723 pixel slots are all 505 graph families (the other two are the apparitions' body
and the extruded glow's, each its shader's later pass):
- 285 environment families: 221 plain and 64 layered;
- 22 SpeedTree families;
- 165 actor families: hero, item, monster, NPC, mount and in-game cinematics;
- 33 `vfx_actor_gbuffer` families.

`speed_tree_8_alpha_pbr` and `speed_tree_8_alpha_BelialFade` draw their leaves in two passes: pass 1
writes depth behind an alpha test, and pass 0 then tests depth EQUAL. `monster_opaque_apparitions` lays
its depth in pass 1 as well, for its pass 2. The `prepass` bundles hold those passes' programs, each
slot naming its pass.

All 479 vertex programs are ported, the animated ones included: banners, buoyancy, wind noise, the
flutter rigs, the hatred dissolve, the VFX tendrils, and the rigid- and soft-body vertex animation
textures.

The `forward` bundles hold what draws after the lights: the particle, trail and rope programs, and
the programs of the model surfaces on the forward layers, the sky's (layer 2) among them. They also
hold the model surfaces of layers 22 and 18, the soft surfaces and the water, which blend into the
G-buffer after its opaque layers. Every program they hold is ported, the glass, the eyes and the
lights the game's compiler folds on a constant input among them. The programs of layers 4 and 23 write
how far a pixel moves the finished scene, or smears it; four of the frame's then apply it. The ripples of
layer 5 draw into a height field of their own, from above; the water reads it as its normal. 22 lit vertex slots read the shadow maps through comparison
samplers on colour textures, and build for D3D12 alone (below).

The `gbuffer_particle` bundles draw the particles of the G-buffer's layer, lit by the frame's lights.
Their pixel programs share an engine template of their own, `ps_graph_effect_gbuffer`: the G-buffer's
tail with no motion, the graph handing over its normal already in view space. Their vertex programs
read the record the CPU builds, laid out as the forward particle's. The G-buffer's rope and trail
programs read the trail's record (their vertex root is `trail`) and stay in `vs_gbuffer`.

The `decal` bundles lay a mark on what the G-buffer holds: a rune, a scorch, a crack, a glow on the
ground. A particle's decal is a box, a trail's a strip: the pixel program reads the scene's depth,
finds where that point lies in the box, and discards what lies outside. A mesh's decal is its own
surface. The lit ones blend a colour, a normal, a roughness and an occlusion into the G-buffer before
the lights, and the unlit ones a colour over the lit scene.
Random inputs seldom land inside a box, so `d4_retail_shaders_test` runs each pixel slot over six more
seeds whose depth does. The bundles hold the decals the effects play and two shaders of the meshes'
decals; the world's baked decals (`matDecal_*`), those that cut grass (layer 21) and 39 rare effect
shaders are not in scope.

## Requirements

* **Python 3.8+** (standard library only), **`slangc`** and **`dxc`** (both from the Vulkan SDK).
* For **checking only**: a Diablo IV install, which WhiteoutFlakes' test reads through CASC, and a
  WhiteoutFlakes build with `d4_retail_shaders_test`. Building the bundles needs neither: the slot set is
  committed in `d4_perms/`.

## Building and checking

```sh
python compile_all_d4.py --bundle vs_gbuffer --bundle ps_gbuffer --bundle vs_frame \
                         --bundle ps_frame --bundle cs_frame \
                         --bundle vs_prepass --bundle ps_prepass \
                         --bundle vs_forward --bundle ps_forward \
                         --bundle vs_gbuffer_particle --bundle ps_gbuffer_particle \
                         --bundle vs_decal --bundle ps_decal                 # -> d4_slang_out/d3d12/<bundle>/
python tools/d4_perm_manifest.py --check                            # the slot set against the census
```

In WhiteoutFlakes, with the retail build's folder:

```sh
WDX_D4_SLOT_DIR=<Wc3Shaders>/d4_slang_out/d3d12 build/tests/d4_retail_shaders_test "[.d4-slot]"
```

It checks every compiled slot's declarations against its game program, then runs both on WARP.
`WDX_D4_SLOT_ONLY=<n,...>` keeps some slots.

Exact there means exact where the inputs reach. A line ends with the share of pixels the slot kept, and
with `constant:` and the outputs no run moved: a value clamped or discarded on every run hides a fault.
A shared graph is the usual cause. It may read a material value the slot's own shader lacks, which reads
0; the game's program then computes something else.

## The WhiteoutFlakes engine target

`D4_TARGET_FLAKES` builds the same programs for the WhiteoutFlakes renderer. The target keeps what each
slot computes and swaps what it declares ([tools/d4_flakes.py](tools/d4_flakes.py)):

* **Constants, packed by how often they change:**
  * b0, the frame's (CBStatic);
  * b1, the draw's (CBCommon, CBAppearance, CBActor, CBOther, CBMatTex, the SpeedTree wind rows, then
    the instance's rows);
  * b2, the pose's (CBBones and CBTemporalBones).

  So every backend holds them; the arrays keep their names.
* **Vertex input** is the engine's mesh record and bone stream. Each game stream is rebuilt from them
  exactly, and the instance rows are read from b1. A `vat_rigid` program's TEXCOORD2 and 3 are the
  mesh's uv2 and uv3, read from a stream of their own (`D4_FL_MESH_UVS`). SpeedTree's TEXCOORD2–6
  (the packed directions and wind weights) are the game's own vertex, decoded once into a stream of
  their own (`D4_FL_TREE`), and the wind's rows ride in b1 beside the instance's.
* **Interpolants** keep the retail layout on D3D. On Vulkan and Metal each retail register is one
  float4 at `location = register`. On WebGPU it is `location = register - 1`, since register 0 is
  always SV_Position. The slot table marks a slot that needs more than WebGPU's guaranteed 16
  locations; the engine asks the adapter for up to 32, and a device that grants fewer draws a marked
  slot on route A.
* **Textures and samplers** sit at their retail registers, in the engine's per-backend sets, on both
  stages.
  * On Vulkan, the pixel stage's t16–t27 are set 1 bindings 36–47, and t28–t47 bindings 51–70, past
    the vertex stage's storage buffers.
  * On Metal, they are fragment indices 16–47.
  * On WebGPU, each role carries its binding explicitly: the pixel stage's tN is binding 12 + N, to
    t47.
* **The frame:**
  * The colour table is built by a pixel program, one draw per slice of a render-target volume, where
    retail runs a compute program.
  * The probe is an array of one cube.
  * WebGPU and Metal read the shadow map as a depth texture.

```sh
python compile_all_d4.py --bundle ps_gbuffer --target flakes        # flakes-d3d12, -vulkan, -webgpu, -metal
python build_d4_bls.py   --bundle vs_gbuffer --bundle ps_gbuffer --verify   # -> bls_out_d4_flakes/ + d4_flakes_slots.json
```

`build_d4_bls.py` refuses an output older than the module's source. WhiteoutFlakes'
`scripts/gen-d4-retail-slots.py` stages the bundles into `prebuilt/shaders/<api>/<stage>/d4/` and writes
the slot table the renderer finds a material's programs in.

| Bundle | D3D12 | Vulkan | WebGPU | Metal |
| --- | ---: | ---: | ---: | ---: |
| `vs_gbuffer` (479 ported) | 479 | 479 | 479 | 479 |
| `ps_gbuffer` (725 ported) | 725 | 725 | 725 | 725 |
| the frame's three (20 ported) | 20 | 20 | 20 | 20 |
| the pre-pass's two (5 ported) | 5 | 5 | 5 | 5 |
| `vs_forward` (499 ported) | 499 | 477 | 476 | 477 |
| `ps_forward` (693 ported) | 693 | 693 | 693 | 693 |
| `vs_gbuffer_particle` (12 ported) | 12 | 12 | 12 | 12 |
| `ps_gbuffer_particle` (40 ported) | 40 | 40 | 40 | 40 |
| `vs_decal` (15 ported) | 15 | 15 | 15 | 15 |
| `ps_decal` (140 ported) | 140 | 140 | 140 | 140 |
| **Total** | **2,628** | **2,606** | **2,605** | **2,606** |

The engine target leaves out 22 ports, all D3D12-only: the lit particles' vertex slots in
`vs_forward` (0, 9, 30, 44, 84, 99, 166, 179, 199, 215, 221, 260, 273, 279, 290, 311, 323, 365,
366, 380, 420 and 443). Their lighting reads textures past the other backends' vertex layouts (t16
and up; on WebGPU t12 and up, which also leaves out the old unfogged lit particle's slot 255), and
compares on colour views, where WGSL and MSL need depth views. There the uber's lit particles draw
on route A, and the other families' lit ones draw nothing.

On WebGPU, 39 pixel and 16 vertex slots are marked as needing more than 16 locations; they need at
most 20.

Metal compiles its slots to `.metal` on any host, and macOS links them
(`tools/metal_compile_libs.py --slang-out d4_slang_out --subdir flakes-metal --pattern 'slot_*.metal'`).
There `build_d4_bls.py --target flakes-metal` packs the `.metallib`s into v1.8 MTLB bundles
(`shaders/<pixel|vertex>/metal/`) and records them in `d4_flakes_slots.metal.json`. Elsewhere
`build_d4_bls.py` takes Metal's slots from that record while each slot's program and compile spec still
match, and warns when the module's source has changed since. The manual workflow
[build-d4-metal-bls.yml](.github/workflows/build-d4-metal-bls.yml) runs both stages, Linux then macOS, and
uploads the bundles and their record for `bls_out_d4_flakes/`.
