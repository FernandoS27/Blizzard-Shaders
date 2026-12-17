// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The VFX graphs' maps by what they hold (graphs/vfx/). A slot whose meaning changes
// between effects has one alias per meaning.

#include "prelude.slangh"

namespace diablo4::vfx
{
/// The colour, or the colour read along a gradient.
public property Texture2D<float4> colorMap { get { return tex11; } }
/// A Houdini VAT's colours, a row a frame.
public property Texture2D<float4> vatColorMap { get { return tex11; } }
/// The shape (alpha 1).
public property Texture2D<float4> shapeMap { get { return tex12; } }
/// The hydra's emissive swipe, its glint, and its intro.
public property Texture2D<float4> swipeMap { get { return tex12; } }
public property Texture2D<float4> glintMap { get { return tex13; } }
public property Texture2D<float4> introMap { get { return tex14; } }
/// The normal, and a detail normal blended into it.
public property Texture2D<float4> normalMap { get { return tex47; } }
public property Texture2D<float4> detailNormalMap { get { return tex48; } }
/// A colour gradient of the effect's own, and the dissolve edge's.
public property Texture2D<float4> gradientMap { get { return tex89; } }
public property Texture2D<float4> edgeGradientMap { get { return tex90; } }
/// The damage remap's ramp, over saturation and value.
public property Texture2D<float4> damageRampMap { get { return tex91; } }
/// The colour gradient's mask on its V.
public property Texture2D<float4> colorMaskMap { get { return tex93; } }
/// The dissolve.
public property Texture2D<float4> dissolveMap { get { return tex94; } }
/// Noise 1 (also a noise mask) and noise 2.
public property Texture2D<float4> noiseMap1 { get { return tex97; } }
public property Texture2D<float4> noiseMap2 { get { return tex98; } }
/// The goop's surface glow.
public property Texture2D<float4> surfaceGlowMap { get { return tex99; } }
/// The UV distortion's first and second maps.
public property Texture2D<float4> distortionMap1 { get { return tex105; } }
public property Texture2D<float4> distortionMap2 { get { return tex106; } }
/// The hatred trail's tip, the goop's depth, and the mask the hydra's normals blend by.
public property Texture2D<float4> tipMap { get { return tex108; } }
public property Texture2D<float4> depthMap { get { return tex108; } }
public property Texture2D<float4> normalBlendMap { get { return tex108; } }
/// The PBR maps.
public property Texture2D<float4> roughnessMap { get { return tex112; } }
public property Texture2D<float4> metalMap { get { return tex116; } }
public property Texture2D<float4> aoMap { get { return tex120; } }
/// The sphere map the view's reflection reads.
public property Texture2D<float4> sphereMap { get { return tex4; } }
} // namespace diablo4::vfx
