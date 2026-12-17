// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// SpeedTree's maps by what they hold. A slot whose meaning changes between
// programs has one alias per meaning.

#include "prelude.slangh"

namespace diablo4::speedtree
{
/// The pigment map projected from above: its colour, and its fade in alpha.
public property Texture2D<float4> pigmentMap { get { return tex144; } }
/// The light through a leaf.
public property Texture2D<float4> translucencyMap { get { return tex104; } }
/// The emissive trees' glow colour.
public property Texture2D<float4> glowColorMap { get { return tex11; } }
/// The layered trees' second layer: its colour, and its mask in alpha.
public property Texture2D<float4> layerMap { get { return tex11; } }
/// The second layer's normal and roughness.
public property Texture2D<float4> layerNormalMap { get { return tex47; } }
public property Texture2D<float4> layerRoughnessMap { get { return tex112; } }
/// The detail normal under a layered tree's mapped one.
public property Texture2D<float4> detailNormalMap { get { return tex48; } }
/// The rain's droplet normals, and the noise that jitters and scatters their tiles.
public property Texture2D<float4> dropNormalMap { get { return tex52; } }
public property Texture2D<float4> dropNoiseMap { get { return tex106; } }
/// The wind's noise, which every run of it samples.
public property Texture2D<float4> windNoiseMap { get { return tex97; } }
} // namespace diablo4::speedtree
