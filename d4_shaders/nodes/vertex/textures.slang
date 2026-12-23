// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The maps the vertex halves read, by what they hold. A slot whose meaning
// changes between programs has one alias per meaning.

#include "prelude.slangh"

namespace diablo4::vertex
{
/// The scrolling noise most motions read: the rig's, the props' wind and flutter.
public property Texture2D<float4> noiseMap { get { return tex97; } }
/// A second noise, the rig's and the creatures' gusts.
public property Texture2D<float4> gustMap { get { return tex98; } }
/// The wind noise's maps: the material's Noise 3, Noise 4 and Mask 1.
public property Texture2D<float4> noise3Map { get { return tex99; } }
public property Texture2D<float4> noise4Map { get { return tex100; } }
public property Texture2D<float4> maskMap { get { return tex108; } }
/// The UV distortion of the ferrofluid spikes and the rope lists.
public property Texture2D<float4> distortionMap { get { return tex105; } }
/// The swarmer seed's swelling noise.
public property Texture2D<float4> swellNoiseMap { get { return tex105; } }
/// The amalgam monster's fresnel mask.
public property Texture2D<float4> fresnelMaskMap { get { return tex201; } }
/// The tendrils' seeds.
public property Texture2D<float4> seedMap { get { return tex240; } }
/// The vertex rig's pivots, and the map whose height counts its rows.
public property Texture2D<float4> rigPivotMap { get { return tex149; } }
public property Texture2D<float4> rigRowsMap { get { return tex45; } }
/// Houdini's VAT position (and the lookup props' frames), and its rotation.
public property Texture2D<float4> vatPositionMap { get { return tex149; } }
public property Texture2D<float4> vatRotationMap { get { return tex150; } }
/// Each vertex's motion in a VAT, laid out as its positions (the later blur, fork C) [inferred:
/// how the scene behind it smears, in the screen's u and v].
public property Texture2D<float4> vatMotionMap { get { return tex43; } }
/// Where a lookup prop's vertex sits in its VAT, two bytes a lane.
public property Texture2D<float4> lookupMap { get { return tex97; } }
/// A blend shape's offsets and normals.
public property Texture2D<float4> shapeOffsetMap { get { return tex149; } }
public property Texture2D<float4> shapeNormalMap { get { return tex150; } }
/// The sub-object pieces' turn (a quaternion) and move.
public property Texture2D<float4> pieceTurnMap { get { return tex45; } }
public property Texture2D<float4> pieceMoveMap { get { return tex43; } }
/// The `_va_sub` props' turn and move.
public property Texture2D<float4> subTurnMap { get { return tex13; } }
public property Texture2D<float4> subMoveMap { get { return tex11; } }
/// The soft-body props' offsets from the rest position.
public property Texture2D<float4> softOffsetMap { get { return tex45; } }
/// The VFX simulation's position and normal, and its step to the next frame.
public property Texture2D<float4> simulationMap { get { return tex11; } }
public property Texture2D<float4> simulationStepMap { get { return tex13; } }
/// The scale-flow props' scale.
public property Texture2D<float4> scaleFlowMap { get { return tex87; } }
} // namespace diablo4::vertex
