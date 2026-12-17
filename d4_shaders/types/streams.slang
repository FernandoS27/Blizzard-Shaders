// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The vertex-input layout: the streams one game vertex program declares.
//
// As with the interpolants (types/transport.slang), which streams a program
// declares, at what width and in what order, is data: the input signature is
// the draw's contract with its vertex buffers, so every declared stream stays
// declared even when the program never reads it. For a slot the mapper
// (tools/d4_shaders_cfg.py) defines, from `measured.streams` in
// `measured.order.in`'s element order,
//     D4_IN_<n>=1  D4_IN_<n>_TYPE=float4  D4_IN_<n>_SEM=TEXCOORD5  [D4_IN_<n>_ROWS=[3]]
//     D4_IN_AT_TEXCOORD5=in<n>[0]  D4_IN_AT_TEXCOORD6=in<n>[1] ...
// An element of several rows is one array (the instance's matrices). Roots
// read through the accessors below; a stream the slot does not declare reads
// zero, a float stream as float4 and an integer one as uint4.
//
// The engine target (D4_TARGET_FLAKES, tools/d4_flakes.py) declares Flakes'
// record instead, route A's 60 bytes and the bone stream, in the engine's
// element order (the location order). The mapper names each stream the slot
// declares with its type (`D4_FL_TEXCOORD0=float2`), and `D4_IN_AT_<SEM>`
// becomes the value route B's input layout gives that stream: a missing lane
// as the input assembler fills it, TEXCOORD2 on the instance's rows (one
// instance a draw, `gInstance[n]`). A record the CPU builds as the game does
// (a particle's, a trail's) keeps the game's elements, element n at location n
// (D4_FL_GAME_STREAMS; the mapper gives each `D4_IN_<n>_LOC`).

#include "prelude.slangh"

namespace diablo4
{
public uint4 widenUint(uint v)     { return uint4(v, 0, 0, 0); }
public uint4 widenUint(uint2 v)    { return uint4(v, 0, 0); }
public uint4 widenUint(uint3 v)    { return uint4(v, 0); }
public uint4 widenUint(uint4 v)    { return v; }
public uint4 widenUint(Absent v) { return uint4(0, 0, 0, 0); }
} // namespace diablo4

#if defined(D4_TARGET_FLAKES) && !defined(D4_FL_GAME_STREAMS)

namespace diablo4
{
/// One engine value in the slot's declared type.
public float engineTyped(float4 v, float like)   { return v.x; }
public float2 engineTyped(float4 v, float2 like) { return v.xy; }
public float3 engineTyped(float4 v, float3 like) { return v.xyz; }
public float4 engineTyped(float4 v, float4 like) { return v; }
public uint4 engineTyped(uint4 v, uint4 like)    { return v; }
public uint engineTyped(uint4 v, uint like)      { return v.x; }
} // namespace diablo4

// SpeedTree's POSITION and TEXCOORD0-3 are the game's packed streams, as its
// input layout reads them, five locations of their own from D4_FL_TREE.
#ifdef D4_FL_TREE
#define D4_IN_AT_POSITION0 engineTyped(flTreePosition, (D4_FL_POSITION0)0)
#define D4_IN_AT_TEXCOORD0 engineTyped(flTree0, (D4_FL_TEXCOORD0)0)
#define D4_IN_AT_TEXCOORD1 engineTyped(flTree1, (D4_FL_TEXCOORD1)0)
#ifdef D4_FL_TEXCOORD2
#define D4_IN_AT_TEXCOORD2 engineTyped(flTree2, (D4_FL_TEXCOORD2)0)
#endif
#ifdef D4_FL_TEXCOORD3
#define D4_IN_AT_TEXCOORD3 engineTyped(flTree3, (D4_FL_TEXCOORD3)0)
#endif
#elif defined(D4_FL_POSITION0)
#define D4_IN_AT_POSITION0 engineTyped(float4(flPosition, 1.0), (D4_FL_POSITION0)0)
#endif
#ifdef D4_FL_NORMAL0
#define D4_IN_AT_NORMAL0 engineTyped(float4(flNormal, 1.0), (D4_FL_NORMAL0)0)
#endif
#ifdef D4_FL_TANGENT0
#define D4_IN_AT_TANGENT0 engineTyped(flTangent, (D4_FL_TANGENT0)0)
#endif
#ifdef D4_FL_COLOR0
#define D4_IN_AT_COLOR0 engineTyped(flColor, (D4_FL_COLOR0)0)
#endif
#ifdef D4_FL_COLOR1
#define D4_IN_AT_COLOR1 engineTyped(flColor, (D4_FL_COLOR1)0)
#endif
#ifdef D4_FL_BLENDINDICES0
#define D4_IN_AT_BLENDINDICES0 engineTyped(flBoneIndices, (D4_FL_BLENDINDICES0)0)
#endif
#ifdef D4_FL_BLENDWEIGHT0
#define D4_IN_AT_BLENDWEIGHT0 engineTyped(flBoneWeights, (D4_FL_BLENDWEIGHT0)0)
#endif
#if defined(D4_FL_TEXCOORD0) && !defined(D4_FL_TREE)
#define D4_IN_AT_TEXCOORD0 engineTyped(float4(flUv0, 0.0, 1.0), (D4_FL_TEXCOORD0)0)
#endif
#if defined(D4_FL_TEXCOORD1) && !defined(D4_FL_TREE)
#define D4_IN_AT_TEXCOORD1 engineTyped(float4(flUv1, 0.0, 1.0), (D4_FL_TEXCOORD1)0)
#endif
// vat_rigid's TEXCOORD2 and 3 are the mesh's own (uv2, uv3), one stream of
// their own at location D4_FL_MESH_UVS; elsewhere they are instance rows.
#if defined(D4_FL_TREE)
#elif defined(D4_FL_TEXCOORD2) && defined(D4_FL_MESH_UVS)
#define D4_IN_AT_TEXCOORD2 engineTyped(float4(flMeshUvs.xy, 0.0, 1.0), (D4_FL_TEXCOORD2)0)
#elif defined(D4_FL_TEXCOORD2)
#define D4_IN_AT_TEXCOORD2 engineTyped(gInstance[2], (D4_FL_TEXCOORD2)0)
#endif
#if defined(D4_FL_TREE)
#elif defined(D4_FL_TEXCOORD3) && defined(D4_FL_MESH_UVS)
#define D4_IN_AT_TEXCOORD3 engineTyped(float4(flMeshUvs.zw, 0.0, 1.0), (D4_FL_TEXCOORD3)0)
#elif defined(D4_FL_TEXCOORD3)
#define D4_IN_AT_TEXCOORD3 engineTyped(gInstance[3], (D4_FL_TEXCOORD3)0)
#endif
#ifdef D4_FL_TEXCOORD4
#define D4_IN_AT_TEXCOORD4 engineTyped(gInstance[4], (D4_FL_TEXCOORD4)0)
#endif
#ifdef D4_FL_TEXCOORD5
#define D4_IN_AT_TEXCOORD5 engineTyped(gInstance[5], (D4_FL_TEXCOORD5)0)
#endif
#ifdef D4_FL_TEXCOORD6
#define D4_IN_AT_TEXCOORD6 engineTyped(gInstance[6], (D4_FL_TEXCOORD6)0)
#endif
#ifdef D4_FL_TEXCOORD7
#define D4_IN_AT_TEXCOORD7 engineTyped(gInstance[7], (D4_FL_TEXCOORD7)0)
#endif
#ifdef D4_FL_TEXCOORD8
#define D4_IN_AT_TEXCOORD8 engineTyped(gInstance[8], (D4_FL_TEXCOORD8)0)
#endif
#ifdef D4_FL_TEXCOORD9
#define D4_IN_AT_TEXCOORD9 engineTyped(gInstance[9], (D4_FL_TEXCOORD9)0)
#endif
#ifdef D4_FL_TEXCOORD10
#define D4_IN_AT_TEXCOORD10 engineTyped(gInstance[10], (D4_FL_TEXCOORD10)0)
#endif
#ifdef D4_FL_TEXCOORD11
#define D4_IN_AT_TEXCOORD11 engineTyped(gInstance[11], (D4_FL_TEXCOORD11)0)
#endif
#ifdef D4_FL_TEXCOORD12
#define D4_IN_AT_TEXCOORD12 engineTyped(gInstance[12], (D4_FL_TEXCOORD12)0)
#endif
#ifdef D4_FL_TEXCOORD13
#define D4_IN_AT_TEXCOORD13 engineTyped(gInstance[13], (D4_FL_TEXCOORD13)0)
#endif
#ifdef D4_FL_TEXCOORD14
#define D4_IN_AT_TEXCOORD14 engineTyped(gInstance[14], (D4_FL_TEXCOORD14)0)
#endif
#ifdef D4_FL_TEXCOORD15
#define D4_IN_AT_TEXCOORD15 engineTyped(gInstance[15], (D4_FL_TEXCOORD15)0)
#endif
#ifdef D4_FL_TEXCOORD16
#define D4_IN_AT_TEXCOORD16 engineTyped(gInstance[16], (D4_FL_TEXCOORD16)0)
#endif
#ifdef D4_FL_TEXCOORD17
#define D4_IN_AT_TEXCOORD17 engineTyped(gInstance[17], (D4_FL_TEXCOORD17)0)
#endif
#ifdef D4_FL_SV_VERTEXID0
#define D4_IN_AT_SV_VERTEXID0 engineTyped(uint4(flVertexId, 0, 0, 0), (D4_FL_SV_VERTEXID0)0)
#endif

#endif

#ifndef D4_IN_AT_POSITION0
#define D4_IN_AT_POSITION0 Absent()
#endif
#ifndef D4_IN_AT_NORMAL0
#define D4_IN_AT_NORMAL0 Absent()
#endif
#ifndef D4_IN_AT_TANGENT0
#define D4_IN_AT_TANGENT0 Absent()
#endif
#ifndef D4_IN_AT_COLOR0
#define D4_IN_AT_COLOR0 Absent()
#endif
#ifndef D4_IN_AT_COLOR1
#define D4_IN_AT_COLOR1 Absent()
#endif
#ifndef D4_IN_AT_BLENDINDICES0
#define D4_IN_AT_BLENDINDICES0 Absent()
#endif
#ifndef D4_IN_AT_BLENDWEIGHT0
#define D4_IN_AT_BLENDWEIGHT0 Absent()
#endif
#ifndef D4_IN_AT_TEXCOORD0
#define D4_IN_AT_TEXCOORD0 Absent()
#endif
#ifndef D4_IN_AT_TEXCOORD1
#define D4_IN_AT_TEXCOORD1 Absent()
#endif
#ifndef D4_IN_AT_TEXCOORD2
#define D4_IN_AT_TEXCOORD2 Absent()
#endif
#ifndef D4_IN_AT_TEXCOORD3
#define D4_IN_AT_TEXCOORD3 Absent()
#endif
#ifndef D4_IN_AT_TEXCOORD4
#define D4_IN_AT_TEXCOORD4 Absent()
#endif
#ifndef D4_IN_AT_TEXCOORD5
#define D4_IN_AT_TEXCOORD5 Absent()
#endif
#ifndef D4_IN_AT_TEXCOORD6
#define D4_IN_AT_TEXCOORD6 Absent()
#endif
#ifndef D4_IN_AT_TEXCOORD7
#define D4_IN_AT_TEXCOORD7 Absent()
#endif
#ifndef D4_IN_AT_TEXCOORD8
#define D4_IN_AT_TEXCOORD8 Absent()
#endif
#ifndef D4_IN_AT_TEXCOORD9
#define D4_IN_AT_TEXCOORD9 Absent()
#endif
#ifndef D4_IN_AT_TEXCOORD10
#define D4_IN_AT_TEXCOORD10 Absent()
#endif
#ifndef D4_IN_AT_TEXCOORD11
#define D4_IN_AT_TEXCOORD11 Absent()
#endif
#ifndef D4_IN_AT_TEXCOORD12
#define D4_IN_AT_TEXCOORD12 Absent()
#endif
#ifndef D4_IN_AT_TEXCOORD13
#define D4_IN_AT_TEXCOORD13 Absent()
#endif
#ifndef D4_IN_AT_TEXCOORD14
#define D4_IN_AT_TEXCOORD14 Absent()
#endif
#ifndef D4_IN_AT_TEXCOORD15
#define D4_IN_AT_TEXCOORD15 Absent()
#endif
#ifndef D4_IN_AT_TEXCOORD16
#define D4_IN_AT_TEXCOORD16 Absent()
#endif
#ifndef D4_IN_AT_TEXCOORD17
#define D4_IN_AT_TEXCOORD17 Absent()
#endif
#ifndef D4_IN_AT_SV_VERTEXID0
#define D4_IN_AT_SV_VERTEXID0 Absent()
#endif

#ifndef D4_IN_0_LOC
#define D4_IN_0_LOC
#endif
#ifndef D4_IN_1_LOC
#define D4_IN_1_LOC
#endif
#ifndef D4_IN_2_LOC
#define D4_IN_2_LOC
#endif
#ifndef D4_IN_3_LOC
#define D4_IN_3_LOC
#endif
#ifndef D4_IN_4_LOC
#define D4_IN_4_LOC
#endif
#ifndef D4_IN_5_LOC
#define D4_IN_5_LOC
#endif
#ifndef D4_IN_6_LOC
#define D4_IN_6_LOC
#endif
#ifndef D4_IN_7_LOC
#define D4_IN_7_LOC
#endif
#ifndef D4_IN_8_LOC
#define D4_IN_8_LOC
#endif
#ifndef D4_IN_9_LOC
#define D4_IN_9_LOC
#endif
#ifndef D4_IN_10_LOC
#define D4_IN_10_LOC
#endif
#ifndef D4_IN_11_LOC
#define D4_IN_11_LOC
#endif
#ifndef D4_IN_12_LOC
#define D4_IN_12_LOC
#endif
#ifndef D4_IN_13_LOC
#define D4_IN_13_LOC
#endif
#ifndef D4_IN_14_LOC
#define D4_IN_14_LOC
#endif
#ifndef D4_IN_15_LOC
#define D4_IN_15_LOC
#endif
#ifndef D4_IN_16_LOC
#define D4_IN_16_LOC
#endif

#ifndef D4_IN_0_ROWS
#define D4_IN_0_ROWS
#endif
#ifndef D4_IN_1_ROWS
#define D4_IN_1_ROWS
#endif
#ifndef D4_IN_2_ROWS
#define D4_IN_2_ROWS
#endif
#ifndef D4_IN_3_ROWS
#define D4_IN_3_ROWS
#endif
#ifndef D4_IN_4_ROWS
#define D4_IN_4_ROWS
#endif
#ifndef D4_IN_5_ROWS
#define D4_IN_5_ROWS
#endif
#ifndef D4_IN_6_ROWS
#define D4_IN_6_ROWS
#endif
#ifndef D4_IN_7_ROWS
#define D4_IN_7_ROWS
#endif
#ifndef D4_IN_8_ROWS
#define D4_IN_8_ROWS
#endif
#ifndef D4_IN_9_ROWS
#define D4_IN_9_ROWS
#endif
#ifndef D4_IN_10_ROWS
#define D4_IN_10_ROWS
#endif
#ifndef D4_IN_11_ROWS
#define D4_IN_11_ROWS
#endif
#ifndef D4_IN_12_ROWS
#define D4_IN_12_ROWS
#endif
#ifndef D4_IN_13_ROWS
#define D4_IN_13_ROWS
#endif
#ifndef D4_IN_14_ROWS
#define D4_IN_14_ROWS
#endif
#ifndef D4_IN_15_ROWS
#define D4_IN_15_ROWS
#endif
#ifndef D4_IN_16_ROWS
#define D4_IN_16_ROWS
#endif

namespace diablo4
{
public struct VertexIn
{
#if defined(D4_TARGET_FLAKES) && !defined(D4_FL_GAME_STREAMS)
    // The frame's screen programs read the vertex id alone and draw with no record.
#ifdef D4_FL_POSITION0
    [[vk::location(0)]] float3 flPosition : POSITION;
    [[vk::location(1)]] float3 flNormal : NORMAL;
    [[vk::location(2)]] float2 flUv0 : TEXCOORD0;
    [[vk::location(3)]] float4 flTangent : TANGENT;
    [[vk::location(4)]] float2 flUv1 : TEXCOORD1;
    [[vk::location(5)]] float4 flColor : COLOR;
#endif
#ifdef D4_FL_BLENDINDICES0
    [[vk::location(6)]] uint4 flBoneIndices : BLENDINDICES;
    [[vk::location(7)]] float4 flBoneWeights : BLENDWEIGHT;
#endif
#ifdef D4_FL_MESH_UVS
    [[vk::location(D4_FL_MESH_UVS)]] float4 flMeshUvs : TEXCOORD2;
#endif
#if D4_FL_TREE == 6
    [[vk::location(6)]] float4 flTreePosition : TEXCOORD2;
    [[vk::location(7)]] float4 flTree0 : TEXCOORD3;
    [[vk::location(8)]] uint4 flTree1 : TEXCOORD4;
    [[vk::location(9)]] float4 flTree2 : TEXCOORD5;
    [[vk::location(10)]] float4 flTree3 : TEXCOORD6;
#elif defined(D4_FL_TREE)
    [[vk::location(8)]] float4 flTreePosition : TEXCOORD2;
    [[vk::location(9)]] float4 flTree0 : TEXCOORD3;
    [[vk::location(10)]] uint4 flTree1 : TEXCOORD4;
    [[vk::location(11)]] float4 flTree2 : TEXCOORD5;
    [[vk::location(12)]] float4 flTree3 : TEXCOORD6;
#endif
#ifdef D4_FL_SV_VERTEXID0
    uint flVertexId : SV_VertexID;
#endif
#else
#ifdef D4_IN_0
    D4_IN_0_LOC D4_IN_0_TYPE in0 D4_IN_0_ROWS : D4_IN_0_SEM;
#endif
#ifdef D4_IN_1
    D4_IN_1_LOC D4_IN_1_TYPE in1 D4_IN_1_ROWS : D4_IN_1_SEM;
#endif
#ifdef D4_IN_2
    D4_IN_2_LOC D4_IN_2_TYPE in2 D4_IN_2_ROWS : D4_IN_2_SEM;
#endif
#ifdef D4_IN_3
    D4_IN_3_LOC D4_IN_3_TYPE in3 D4_IN_3_ROWS : D4_IN_3_SEM;
#endif
#ifdef D4_IN_4
    D4_IN_4_LOC D4_IN_4_TYPE in4 D4_IN_4_ROWS : D4_IN_4_SEM;
#endif
#ifdef D4_IN_5
    D4_IN_5_LOC D4_IN_5_TYPE in5 D4_IN_5_ROWS : D4_IN_5_SEM;
#endif
#ifdef D4_IN_6
    D4_IN_6_LOC D4_IN_6_TYPE in6 D4_IN_6_ROWS : D4_IN_6_SEM;
#endif
#ifdef D4_IN_7
    D4_IN_7_LOC D4_IN_7_TYPE in7 D4_IN_7_ROWS : D4_IN_7_SEM;
#endif
#ifdef D4_IN_8
    D4_IN_8_LOC D4_IN_8_TYPE in8 D4_IN_8_ROWS : D4_IN_8_SEM;
#endif
#ifdef D4_IN_9
    D4_IN_9_LOC D4_IN_9_TYPE in9 D4_IN_9_ROWS : D4_IN_9_SEM;
#endif
#ifdef D4_IN_10
    D4_IN_10_LOC D4_IN_10_TYPE in10 D4_IN_10_ROWS : D4_IN_10_SEM;
#endif
#ifdef D4_IN_11
    D4_IN_11_LOC D4_IN_11_TYPE in11 D4_IN_11_ROWS : D4_IN_11_SEM;
#endif
#ifdef D4_IN_12
    D4_IN_12_LOC D4_IN_12_TYPE in12 D4_IN_12_ROWS : D4_IN_12_SEM;
#endif
#ifdef D4_IN_13
    D4_IN_13_LOC D4_IN_13_TYPE in13 D4_IN_13_ROWS : D4_IN_13_SEM;
#endif
#ifdef D4_IN_14
    D4_IN_14_LOC D4_IN_14_TYPE in14 D4_IN_14_ROWS : D4_IN_14_SEM;
#endif
#ifdef D4_IN_15
    D4_IN_15_LOC D4_IN_15_TYPE in15 D4_IN_15_ROWS : D4_IN_15_SEM;
#endif
#ifdef D4_IN_16
    D4_IN_16_LOC D4_IN_16_TYPE in16 D4_IN_16_ROWS : D4_IN_16_SEM;
#endif
#endif

    public float4 position() { return widen(D4_IN_AT_POSITION0); }
    public float4 normal() { return widen(D4_IN_AT_NORMAL0); }
    public float4 tangent() { return widen(D4_IN_AT_TANGENT0); }
    public float4 color0() { return widen(D4_IN_AT_COLOR0); }
    public float4 color1() { return widen(D4_IN_AT_COLOR1); }
    public uint4 blendIndices() { return widenUint(D4_IN_AT_BLENDINDICES0); }
    public float4 blendWeight() { return widen(D4_IN_AT_BLENDWEIGHT0); }
    public float4 texcoord0() { return widen(D4_IN_AT_TEXCOORD0); }
    public float4 texcoord1() { return widen(D4_IN_AT_TEXCOORD1); }
    public float4 texcoord2() { return widen(D4_IN_AT_TEXCOORD2); }
    public float4 texcoord3() { return widen(D4_IN_AT_TEXCOORD3); }
    public float4 texcoord4() { return widen(D4_IN_AT_TEXCOORD4); }
    public float4 texcoord5() { return widen(D4_IN_AT_TEXCOORD5); }
    public float4 texcoord6() { return widen(D4_IN_AT_TEXCOORD6); }
    public float4 texcoord7() { return widen(D4_IN_AT_TEXCOORD7); }
    public float4 texcoord8() { return widen(D4_IN_AT_TEXCOORD8); }
    public float4 texcoord9() { return widen(D4_IN_AT_TEXCOORD9); }
    public float4 texcoord10() { return widen(D4_IN_AT_TEXCOORD10); }
    public float4 texcoord11() { return widen(D4_IN_AT_TEXCOORD11); }
    public float4 texcoord12() { return widen(D4_IN_AT_TEXCOORD12); }
    public float4 texcoord13() { return widen(D4_IN_AT_TEXCOORD13); }
    public float4 texcoord14() { return widen(D4_IN_AT_TEXCOORD14); }
    public float4 texcoord15() { return widen(D4_IN_AT_TEXCOORD15); }
    public float4 texcoord16() { return widen(D4_IN_AT_TEXCOORD16); }
    public float4 texcoord17() { return widen(D4_IN_AT_TEXCOORD17); }
    public uint4 vertexId() { return widenUint(D4_IN_AT_SV_VERTEXID0); }
};
} // namespace diablo4
