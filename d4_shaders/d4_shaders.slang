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
// Names live in `diablo4` and its parts: scene, frame, draw, appearance (the
// constant buffers' rows), actor, env, vertex, vat, speedtree, vfx, belial,
// particle, forward, vertexlight, pixellight (the graphs' shared nodes), gbuffer,
// brdf, ibl, sunlight, lights, grading, display (the frame passes).
// Helpers every part shares sit in `diablo4` itself. The graphs and roots stay
// global (a slot names them in -specialize), and so do resources and constant
// buffers (the game's declarations). Every file starts with
// `using namespace diablo4;` and opens each part once: where a file opens a part
// twice, slangc no longer finds that part's names from other files there.
//
// A material switch's options are enums (types/material_switches.slang); the
// effects the world lays over an actor are types (nodes/actor/effects.slang).
//
// A pixel graph reads its interpolants through a layout: a struct named `...Uvs`
// or `...Layout` that says which TEXCOORD carries which UV set, so graphs that
// differ only in where their UVs ride share one generic. Outside layouts, vertex
// graphs and roots, tools/d4_lint.py counts an interpolant read by number as one
// to name.
//
// File layout (each folder's all.slang includes it):
//   prelude.slangh  the first line of every file
//   types/       constant buffers, interpolants, textures and samplers, the G-buffer, switch options
//   math/        pure functions: colour, curves, normals, noise, the template's encodes
//   interfaces/  the policies roots are generic over, and the graph interfaces
//   nodes/       what two or more graphs share, by domain
//   roots/       one entry point per root
//   graphs/      the material graphs, one folder per family
//
// A slot loads the families its -specialize names (D4_SLOT_GRAPHS, from
// tools/d4_shaders_cfg.py); a graph file includes what it uses from another family.
module d4_shaders;

__include "types/all";
__include "math/all";
__include "interfaces/all";
__include "nodes/all";
__include "roots/all";

#ifdef D4_SLOT_GRAPHS
D4_SLOT_GRAPHS
#else
__include "graphs/all";
#endif
