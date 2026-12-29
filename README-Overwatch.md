# Overwatch Shaders

> Part of **[Blizzard Shaders](README.md)** — see the top-level README for the umbrella project and the
> sibling Warcraft III: Reforged, StarCraft II, Diablo III and Diablo IV efforts.

**Overwatch**'s surfaces and the frame they are lit in, written in [Slang](https://shader-slang.com/)
under [ow_shaders/](ow_shaders/) for [WhiteoutFlakes](https://github.com/FernandoS27/WhiteoutFlakes).

## How this differs from the other games

Overwatch compiles one pixel program per material graph and per way of drawing it, and the module does not
rebuild those programs: it is our own reading of them. A shader here

* **calculates what the game's program does** for a point of a surface: its colour, normal, gloss, glow and
  opacity, and what light it is under; but
* **declares its own** inputs, constant buffers and maps, which are WhiteoutFlakes'. So it cannot take the
  game's place in the game, and there is no slot-by-slot comparison of declarations as Diablo IV has.

Two kinds of shader do that:

| | Where | What it draws |
| --- | --- | --- |
| **The families** | `ow_material.slang` and what it imports | what most materials are: a plain surface, hero gear, small patterns, blended layers, glass, water, a sky |
| **The graphs** | `ow_graphs/`, 1,012 of them in 74 files | the 1,052 pixel programs whose graph an artist made for one thing: a screen, a hologram, a lamp, an effect on a hero |

The graphs were compared with the game's programs in a checker outside this repository, which runs both on
the same random maps, constants and places: all but a few agree within one percent. No bytes of the game
are stored here.

## Layout

| Path | Purpose |
| --- | --- |
| `ow_shaders/ow_inputs.slang` | A draw's and a material's constants, its maps, and what a vertex hands on |
| `ow_shaders/ow_material.slang` | The vertex half, and what a material of the families says of a point |
| `ow_shaders/ow_gear.slang`, `ow_patterns.slang`, `ow_team.slang`, `ow_sky.slang`, `ow_own_light.slang` | Parts of it |
| `ow_shaders/ow_light.slang` | The light: a sun, the surroundings, skin, hair |
| `ow_shaders/ow_shade.slang` | Any surface, lit where it is drawn or stored for later |
| `ow_shaders/ow_standard.slang`, `ow_gbuffer.slang` | The families' entries |
| `ow_shaders/ow_lights.slang`, `ow_game_resolve.slang`, `ow_tonemap.slang` | The frame's |
| `ow_shaders/ow_graphs/` | The graphs, by what they draw; `ow_graph.slang` is what they share |
| `ow_shaders/debug_view.slang` | A copy of WhiteoutFlakes' file, which its `scripts/gen-ow-slots.py --check` holds to it |
| [ow_shaders.json](ow_shaders.json) | The bundles that are no graph's, and their entries |
| [tools/ow_shaders_cfg.py](tools/ow_shaders_cfg.py) | Every bundle's slots, read from the sources |

Names with `io::`, `models::ow::`, `core::` or `bls::` in a comment, and the documents under `specs/`, are
WhiteoutFlakes'.

## A graph

```hlsl
// @program 0123456789abcdef 0123456789abcdf0
struct OwSomething : IOwGraph
{
    ...
}
```

The lines right above it say what the game has for it: `@program`, the pixel programs that calculate the
same; `@over`, that it is lit but goes over what is behind it; `@maps`, which of the program's maps it
reads, where the program names more than a graph has places for (13).

A file is a bundle, and each graph has four slots in it, in this order. One a graph has no use for is null:

| Slot | What it does |
| --- | --- |
| `Fill` | writes a solid, lit surface into the G-buffer |
| `Draw` | lights it where it is drawn |
| `Debug` | shows one of WhiteoutFlakes' debug views |
| `Caster` | writes a shadow caster's depth, for a graph that cuts holes |

To add one, write it into a file of `ow_graphs/` (or a new file, which is a new bundle) and build. There is
no list to keep.

## Build

```sh
python compile_all_ow.py                             # flakes-d3d11, -vulkan, -webgpu, -metal
python compile_all_ow.py --bundle ps_windows         # one file's graphs
python build_ow_bls.py --verify                      # -> bls_out_ow_flakes/ + ow_flakes_slots.json
```

`compile_all_ow.py` needs the Vulkan SDK's `slangc` (2026.1), and compiles again only the slots whose
sources have changed. Direct3D 11's bytecode comes from fxc, so it builds on Windows alone; Direct3D 12
takes the same bundles. `build_ow_bls.py` refuses a slot older than its sources.

| | Bundles | Slots |
| --- | ---: | ---: |
| The graphs | 74 | 2,745 of 4,048, the rest null |
| `families` (vertex and pixel) | 2 | 8 |
| `frame` (vertex and pixel) | 2 | 7 |

Then, in WhiteoutFlakes, `python scripts/gen-ow-slots.py` stages the bundles into
`prebuilt/shaders/<api>/<stage>/ow/` and writes the tables the renderer finds a material's shader in.

### Metal

Metal compiles its slots to `.metal` on any host, and macOS links them
(`tools/metal_compile_libs.py --slang-out ow_slang_out --subdir flakes-metal --pattern 'slot_*.metal'`).
There `build_ow_bls.py --target flakes-metal` packs the `.metallib`s into v1.8 MTLB bundles
(`shaders/<pixel|vertex>/metal/`) and records them in `ow_flakes_slots.metal.json`. Elsewhere
`build_ow_bls.py` takes Metal's bundles from that record while each one's sources still match. The manual
workflow [build-ow-metal-bls.yml](.github/workflows/build-ow-metal-bls.yml) runs both stages, Linux then
macOS, and uploads the bundles and their record for `bls_out_ow_flakes/`.
