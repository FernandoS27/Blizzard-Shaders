// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The interpolant layout: what one game program passes between stages.
//
// Diablo IV's G-buffer programs declare their interpolants from one engine
// template, but which semantics a program declares, at what width and in what
// order, follows its graph: dxc packs signature elements in declaration order,
// filling a register's free components, so order and width are the register
// layout. The layout is therefore data, as in the Diablo III module. For a slot
// the mapper (tools/d4_shaders_cfg.py) defines, from the game's signature in
// d4_perms/ (`measured.transport`, in `measured.order`'s element order),
//     D4_IO_<n>=1  D4_IO_<n>_TYPE=float3  D4_IO_<n>_SEM=TEXCOORD1  [D4_IO_<n>_INTERP=nointerpolation]
//     D4_IO_AT_TEXCOORD1=io<n>
// and the declaration check compares every resulting row with the game's.
//
// Roots never name a position. A pixel program reads through the semantic
// accessors below, which widen to float4, and a vertex program writes through
// the setters, which keep the declared lanes; a semantic the slot does not
// declare reads zero and takes no write.
//
// The engine target (D4_TARGET_FLAKES) keeps this layout on D3D, which links by
// semantic and register as the game does. On Vulkan, WebGPU and Metal it
// declares one float4 per game register at `location = register`
// (`D4_IO_<n>_LOC`), each semantic a swizzle of its register: the same linkage.
// WebGPU's location is the register less one (0 is always SV_Position), to fit
// the 16 locations every device has.

#include "prelude.slangh"

#ifdef D4_IO_AT_SV_POSITION0
#define D4_HAS_SV_POSITION0 1
#endif
#ifdef D4_IO_AT_COLOR0
#define D4_HAS_COLOR0 1
#endif
#ifdef D4_IO_AT_COLOR1
#define D4_HAS_COLOR1 1
#endif
#ifdef D4_IO_AT_COLOR2
#define D4_HAS_COLOR2 1
#endif
#ifdef D4_IO_AT_FOG0
#define D4_HAS_FOG0 1
#endif
#ifdef D4_IO_AT_TEXCOORD0
#define D4_HAS_TEXCOORD0 1
#endif
#ifdef D4_IO_AT_TEXCOORD1
#define D4_HAS_TEXCOORD1 1
#endif
#ifdef D4_IO_AT_TEXCOORD2
#define D4_HAS_TEXCOORD2 1
#endif
#ifdef D4_IO_AT_TEXCOORD3
#define D4_HAS_TEXCOORD3 1
#endif
#ifdef D4_IO_AT_TEXCOORD4
#define D4_HAS_TEXCOORD4 1
#endif
#ifdef D4_IO_AT_TEXCOORD5
#define D4_HAS_TEXCOORD5 1
#endif
#ifdef D4_IO_AT_TEXCOORD6
#define D4_HAS_TEXCOORD6 1
#endif
#ifdef D4_IO_AT_TEXCOORD7
#define D4_HAS_TEXCOORD7 1
#endif
#ifdef D4_IO_AT_TEXCOORD8
#define D4_HAS_TEXCOORD8 1
#endif
#ifdef D4_IO_AT_TEXCOORD9
#define D4_HAS_TEXCOORD9 1
#endif
#ifdef D4_IO_AT_TEXCOORD10
#define D4_HAS_TEXCOORD10 1
#endif
#ifdef D4_IO_AT_TEXCOORD11
#define D4_HAS_TEXCOORD11 1
#endif
#ifdef D4_IO_AT_TEXCOORD12
#define D4_HAS_TEXCOORD12 1
#endif
#ifdef D4_IO_AT_TEXCOORD13
#define D4_HAS_TEXCOORD13 1
#endif
#ifdef D4_IO_AT_TEXCOORD14
#define D4_HAS_TEXCOORD14 1
#endif
#ifdef D4_IO_AT_TEXCOORD15
#define D4_HAS_TEXCOORD15 1
#endif
#ifdef D4_IO_AT_TEXCOORD16
#define D4_HAS_TEXCOORD16 1
#endif
#ifdef D4_IO_AT_TEXCOORD17
#define D4_HAS_TEXCOORD17 1
#endif
#ifdef D4_IO_AT_TEXCOORD18
#define D4_HAS_TEXCOORD18 1
#endif
#ifdef D4_IO_AT_TEXCOORD19
#define D4_HAS_TEXCOORD19 1
#endif
#ifdef D4_IO_AT_TEXCOORD20
#define D4_HAS_TEXCOORD20 1
#endif
#ifdef D4_IO_AT_TEXCOORD21
#define D4_HAS_TEXCOORD21 1
#endif
#ifdef D4_IO_AT_TEXCOORD22
#define D4_HAS_TEXCOORD22 1
#endif
#ifdef D4_IO_AT_TEXCOORD23
#define D4_HAS_TEXCOORD23 1
#endif
#ifndef D4_IO_AT_SV_POSITION0
#define D4_IO_AT_SV_POSITION0 Absent()
#endif
#ifndef D4_IO_AT_COLOR0
#define D4_IO_AT_COLOR0 Absent()
#endif
#ifndef D4_IO_AT_COLOR1
#define D4_IO_AT_COLOR1 Absent()
#endif
#ifndef D4_IO_AT_COLOR2
#define D4_IO_AT_COLOR2 Absent()
#endif
#ifndef D4_IO_AT_TEXCOORD0
#define D4_IO_AT_TEXCOORD0 Absent()
#endif
#ifndef D4_IO_AT_TEXCOORD1
#define D4_IO_AT_TEXCOORD1 Absent()
#endif
#ifndef D4_IO_AT_TEXCOORD2
#define D4_IO_AT_TEXCOORD2 Absent()
#endif
#ifndef D4_IO_AT_TEXCOORD3
#define D4_IO_AT_TEXCOORD3 Absent()
#endif
#ifndef D4_IO_AT_TEXCOORD4
#define D4_IO_AT_TEXCOORD4 Absent()
#endif
#ifndef D4_IO_AT_TEXCOORD5
#define D4_IO_AT_TEXCOORD5 Absent()
#endif
#ifndef D4_IO_AT_TEXCOORD6
#define D4_IO_AT_TEXCOORD6 Absent()
#endif
#ifndef D4_IO_AT_TEXCOORD7
#define D4_IO_AT_TEXCOORD7 Absent()
#endif
#ifndef D4_IO_AT_TEXCOORD8
#define D4_IO_AT_TEXCOORD8 Absent()
#endif
#ifndef D4_IO_AT_TEXCOORD9
#define D4_IO_AT_TEXCOORD9 Absent()
#endif
#ifndef D4_IO_AT_TEXCOORD10
#define D4_IO_AT_TEXCOORD10 Absent()
#endif
#ifndef D4_IO_AT_TEXCOORD11
#define D4_IO_AT_TEXCOORD11 Absent()
#endif
#ifndef D4_IO_AT_TEXCOORD12
#define D4_IO_AT_TEXCOORD12 Absent()
#endif
#ifndef D4_IO_AT_TEXCOORD13
#define D4_IO_AT_TEXCOORD13 Absent()
#endif
#ifndef D4_IO_AT_TEXCOORD14
#define D4_IO_AT_TEXCOORD14 Absent()
#endif
#ifndef D4_IO_AT_TEXCOORD15
#define D4_IO_AT_TEXCOORD15 Absent()
#endif
#ifndef D4_IO_AT_TEXCOORD16
#define D4_IO_AT_TEXCOORD16 Absent()
#endif
#ifndef D4_IO_AT_TEXCOORD17
#define D4_IO_AT_TEXCOORD17 Absent()
#endif
#ifndef D4_IO_AT_TEXCOORD18
#define D4_IO_AT_TEXCOORD18 Absent()
#endif
#ifndef D4_IO_AT_TEXCOORD19
#define D4_IO_AT_TEXCOORD19 Absent()
#endif
#ifndef D4_IO_AT_TEXCOORD20
#define D4_IO_AT_TEXCOORD20 Absent()
#endif
#ifndef D4_IO_AT_TEXCOORD21
#define D4_IO_AT_TEXCOORD21 Absent()
#endif
#ifndef D4_IO_AT_TEXCOORD22
#define D4_IO_AT_TEXCOORD22 Absent()
#endif
#ifndef D4_IO_AT_TEXCOORD23
#define D4_IO_AT_TEXCOORD23 Absent()
#endif
#ifndef D4_IO_AT_SV_ISFRONTFACE0
#define D4_IO_AT_SV_ISFRONTFACE0 Absent()
#endif
#ifndef D4_IO_AT_FOG0
#define D4_IO_AT_FOG0 Absent()
#endif

#ifndef D4_IO_0_INTERP
#define D4_IO_0_INTERP
#endif
#ifndef D4_IO_1_INTERP
#define D4_IO_1_INTERP
#endif
#ifndef D4_IO_2_INTERP
#define D4_IO_2_INTERP
#endif
#ifndef D4_IO_3_INTERP
#define D4_IO_3_INTERP
#endif
#ifndef D4_IO_4_INTERP
#define D4_IO_4_INTERP
#endif
#ifndef D4_IO_5_INTERP
#define D4_IO_5_INTERP
#endif
#ifndef D4_IO_6_INTERP
#define D4_IO_6_INTERP
#endif
#ifndef D4_IO_7_INTERP
#define D4_IO_7_INTERP
#endif
#ifndef D4_IO_8_INTERP
#define D4_IO_8_INTERP
#endif
#ifndef D4_IO_9_INTERP
#define D4_IO_9_INTERP
#endif
#ifndef D4_IO_10_INTERP
#define D4_IO_10_INTERP
#endif
#ifndef D4_IO_11_INTERP
#define D4_IO_11_INTERP
#endif
#ifndef D4_IO_12_INTERP
#define D4_IO_12_INTERP
#endif
#ifndef D4_IO_13_INTERP
#define D4_IO_13_INTERP
#endif
#ifndef D4_IO_14_INTERP
#define D4_IO_14_INTERP
#endif
#ifndef D4_IO_15_INTERP
#define D4_IO_15_INTERP
#endif
#ifndef D4_IO_16_INTERP
#define D4_IO_16_INTERP
#endif
#ifndef D4_IO_17_INTERP
#define D4_IO_17_INTERP
#endif
#ifndef D4_IO_18_INTERP
#define D4_IO_18_INTERP
#endif
#ifndef D4_IO_19_INTERP
#define D4_IO_19_INTERP
#endif
#ifndef D4_IO_20_INTERP
#define D4_IO_20_INTERP
#endif
#ifndef D4_IO_21_INTERP
#define D4_IO_21_INTERP
#endif
#ifndef D4_IO_22_INTERP
#define D4_IO_22_INTERP
#endif
#ifndef D4_IO_23_INTERP
#define D4_IO_23_INTERP
#endif
#ifndef D4_IO_24_INTERP
#define D4_IO_24_INTERP
#endif
#ifndef D4_IO_25_INTERP
#define D4_IO_25_INTERP
#endif

namespace diablo4
{
/// Placeholder for a semantic the current slot does not declare.
public struct Absent {};

public float4 widen(float v)    { return float4(v, 0, 0, 0); }
public float4 widen(float2 v)   { return float4(v, 0, 0); }
public float4 widen(float3 v)   { return float4(v, 0); }
public float4 widen(float4 v)   { return v; }
public float4 widen(Absent v) { return float4(0, 0, 0, 0); }

public float  narrow(float like, float4 v)  { return v.x; }
public float2 narrow(float2 like, float4 v) { return v.xy; }
public float3 narrow(float3 like, float4 v) { return v.xyz; }
public float4 narrow(float4 like, float4 v) { return v; }

public bool front(bool v)     { return v; }
public bool front(Absent v) { return true; }

public struct Interpolants
{
#if defined(D4_TARGET_FLAKES) && defined(D4_IO_0_LOC)
    [[vk::location(D4_IO_0_LOC)]] D4_IO_0_INTERP D4_IO_0_TYPE io0 : D4_IO_0_SEM;
#elif defined(D4_IO_0)
    D4_IO_0_INTERP D4_IO_0_TYPE io0 : D4_IO_0_SEM;
#endif
#if defined(D4_TARGET_FLAKES) && defined(D4_IO_1_LOC)
    [[vk::location(D4_IO_1_LOC)]] D4_IO_1_INTERP D4_IO_1_TYPE io1 : D4_IO_1_SEM;
#elif defined(D4_IO_1)
    D4_IO_1_INTERP D4_IO_1_TYPE io1 : D4_IO_1_SEM;
#endif
#if defined(D4_TARGET_FLAKES) && defined(D4_IO_2_LOC)
    [[vk::location(D4_IO_2_LOC)]] D4_IO_2_INTERP D4_IO_2_TYPE io2 : D4_IO_2_SEM;
#elif defined(D4_IO_2)
    D4_IO_2_INTERP D4_IO_2_TYPE io2 : D4_IO_2_SEM;
#endif
#if defined(D4_TARGET_FLAKES) && defined(D4_IO_3_LOC)
    [[vk::location(D4_IO_3_LOC)]] D4_IO_3_INTERP D4_IO_3_TYPE io3 : D4_IO_3_SEM;
#elif defined(D4_IO_3)
    D4_IO_3_INTERP D4_IO_3_TYPE io3 : D4_IO_3_SEM;
#endif
#if defined(D4_TARGET_FLAKES) && defined(D4_IO_4_LOC)
    [[vk::location(D4_IO_4_LOC)]] D4_IO_4_INTERP D4_IO_4_TYPE io4 : D4_IO_4_SEM;
#elif defined(D4_IO_4)
    D4_IO_4_INTERP D4_IO_4_TYPE io4 : D4_IO_4_SEM;
#endif
#if defined(D4_TARGET_FLAKES) && defined(D4_IO_5_LOC)
    [[vk::location(D4_IO_5_LOC)]] D4_IO_5_INTERP D4_IO_5_TYPE io5 : D4_IO_5_SEM;
#elif defined(D4_IO_5)
    D4_IO_5_INTERP D4_IO_5_TYPE io5 : D4_IO_5_SEM;
#endif
#if defined(D4_TARGET_FLAKES) && defined(D4_IO_6_LOC)
    [[vk::location(D4_IO_6_LOC)]] D4_IO_6_INTERP D4_IO_6_TYPE io6 : D4_IO_6_SEM;
#elif defined(D4_IO_6)
    D4_IO_6_INTERP D4_IO_6_TYPE io6 : D4_IO_6_SEM;
#endif
#if defined(D4_TARGET_FLAKES) && defined(D4_IO_7_LOC)
    [[vk::location(D4_IO_7_LOC)]] D4_IO_7_INTERP D4_IO_7_TYPE io7 : D4_IO_7_SEM;
#elif defined(D4_IO_7)
    D4_IO_7_INTERP D4_IO_7_TYPE io7 : D4_IO_7_SEM;
#endif
#if defined(D4_TARGET_FLAKES) && defined(D4_IO_8_LOC)
    [[vk::location(D4_IO_8_LOC)]] D4_IO_8_INTERP D4_IO_8_TYPE io8 : D4_IO_8_SEM;
#elif defined(D4_IO_8)
    D4_IO_8_INTERP D4_IO_8_TYPE io8 : D4_IO_8_SEM;
#endif
#if defined(D4_TARGET_FLAKES) && defined(D4_IO_9_LOC)
    [[vk::location(D4_IO_9_LOC)]] D4_IO_9_INTERP D4_IO_9_TYPE io9 : D4_IO_9_SEM;
#elif defined(D4_IO_9)
    D4_IO_9_INTERP D4_IO_9_TYPE io9 : D4_IO_9_SEM;
#endif
#if defined(D4_TARGET_FLAKES) && defined(D4_IO_10_LOC)
    [[vk::location(D4_IO_10_LOC)]] D4_IO_10_INTERP D4_IO_10_TYPE io10 : D4_IO_10_SEM;
#elif defined(D4_IO_10)
    D4_IO_10_INTERP D4_IO_10_TYPE io10 : D4_IO_10_SEM;
#endif
#if defined(D4_TARGET_FLAKES) && defined(D4_IO_11_LOC)
    [[vk::location(D4_IO_11_LOC)]] D4_IO_11_INTERP D4_IO_11_TYPE io11 : D4_IO_11_SEM;
#elif defined(D4_IO_11)
    D4_IO_11_INTERP D4_IO_11_TYPE io11 : D4_IO_11_SEM;
#endif
#if defined(D4_TARGET_FLAKES) && defined(D4_IO_12_LOC)
    [[vk::location(D4_IO_12_LOC)]] D4_IO_12_INTERP D4_IO_12_TYPE io12 : D4_IO_12_SEM;
#elif defined(D4_IO_12)
    D4_IO_12_INTERP D4_IO_12_TYPE io12 : D4_IO_12_SEM;
#endif
#if defined(D4_TARGET_FLAKES) && defined(D4_IO_13_LOC)
    [[vk::location(D4_IO_13_LOC)]] D4_IO_13_INTERP D4_IO_13_TYPE io13 : D4_IO_13_SEM;
#elif defined(D4_IO_13)
    D4_IO_13_INTERP D4_IO_13_TYPE io13 : D4_IO_13_SEM;
#endif
#if defined(D4_TARGET_FLAKES) && defined(D4_IO_14_LOC)
    [[vk::location(D4_IO_14_LOC)]] D4_IO_14_INTERP D4_IO_14_TYPE io14 : D4_IO_14_SEM;
#elif defined(D4_IO_14)
    D4_IO_14_INTERP D4_IO_14_TYPE io14 : D4_IO_14_SEM;
#endif
#if defined(D4_TARGET_FLAKES) && defined(D4_IO_15_LOC)
    [[vk::location(D4_IO_15_LOC)]] D4_IO_15_INTERP D4_IO_15_TYPE io15 : D4_IO_15_SEM;
#elif defined(D4_IO_15)
    D4_IO_15_INTERP D4_IO_15_TYPE io15 : D4_IO_15_SEM;
#endif
#if defined(D4_TARGET_FLAKES) && defined(D4_IO_16_LOC)
    [[vk::location(D4_IO_16_LOC)]] D4_IO_16_INTERP D4_IO_16_TYPE io16 : D4_IO_16_SEM;
#elif defined(D4_IO_16)
    D4_IO_16_INTERP D4_IO_16_TYPE io16 : D4_IO_16_SEM;
#endif
#if defined(D4_TARGET_FLAKES) && defined(D4_IO_17_LOC)
    [[vk::location(D4_IO_17_LOC)]] D4_IO_17_INTERP D4_IO_17_TYPE io17 : D4_IO_17_SEM;
#elif defined(D4_IO_17)
    D4_IO_17_INTERP D4_IO_17_TYPE io17 : D4_IO_17_SEM;
#endif
#if defined(D4_TARGET_FLAKES) && defined(D4_IO_18_LOC)
    [[vk::location(D4_IO_18_LOC)]] D4_IO_18_INTERP D4_IO_18_TYPE io18 : D4_IO_18_SEM;
#elif defined(D4_IO_18)
    D4_IO_18_INTERP D4_IO_18_TYPE io18 : D4_IO_18_SEM;
#endif
#if defined(D4_TARGET_FLAKES) && defined(D4_IO_19_LOC)
    [[vk::location(D4_IO_19_LOC)]] D4_IO_19_INTERP D4_IO_19_TYPE io19 : D4_IO_19_SEM;
#elif defined(D4_IO_19)
    D4_IO_19_INTERP D4_IO_19_TYPE io19 : D4_IO_19_SEM;
#endif
#if defined(D4_TARGET_FLAKES) && defined(D4_IO_20_LOC)
    [[vk::location(D4_IO_20_LOC)]] D4_IO_20_INTERP D4_IO_20_TYPE io20 : D4_IO_20_SEM;
#elif defined(D4_IO_20)
    D4_IO_20_INTERP D4_IO_20_TYPE io20 : D4_IO_20_SEM;
#endif
#if defined(D4_TARGET_FLAKES) && defined(D4_IO_21_LOC)
    [[vk::location(D4_IO_21_LOC)]] D4_IO_21_INTERP D4_IO_21_TYPE io21 : D4_IO_21_SEM;
#elif defined(D4_IO_21)
    D4_IO_21_INTERP D4_IO_21_TYPE io21 : D4_IO_21_SEM;
#endif
#if defined(D4_TARGET_FLAKES) && defined(D4_IO_22_LOC)
    [[vk::location(D4_IO_22_LOC)]] D4_IO_22_INTERP D4_IO_22_TYPE io22 : D4_IO_22_SEM;
#elif defined(D4_IO_22)
    D4_IO_22_INTERP D4_IO_22_TYPE io22 : D4_IO_22_SEM;
#endif
#if defined(D4_TARGET_FLAKES) && defined(D4_IO_23_LOC)
    [[vk::location(D4_IO_23_LOC)]] D4_IO_23_INTERP D4_IO_23_TYPE io23 : D4_IO_23_SEM;
#elif defined(D4_IO_23)
    D4_IO_23_INTERP D4_IO_23_TYPE io23 : D4_IO_23_SEM;
#endif
#if defined(D4_TARGET_FLAKES) && defined(D4_IO_24_LOC)
    [[vk::location(D4_IO_24_LOC)]] D4_IO_24_INTERP D4_IO_24_TYPE io24 : D4_IO_24_SEM;
#elif defined(D4_IO_24)
    D4_IO_24_INTERP D4_IO_24_TYPE io24 : D4_IO_24_SEM;
#endif
#if defined(D4_TARGET_FLAKES) && defined(D4_IO_25_LOC)
    [[vk::location(D4_IO_25_LOC)]] D4_IO_25_INTERP D4_IO_25_TYPE io25 : D4_IO_25_SEM;
#elif defined(D4_IO_25)
    D4_IO_25_INTERP D4_IO_25_TYPE io25 : D4_IO_25_SEM;
#endif

    public float4 position() { return widen(D4_IO_AT_SV_POSITION0); }
    public bool isFrontFace() { return front(D4_IO_AT_SV_ISFRONTFACE0); }
    public float4 color0() { return widen(D4_IO_AT_COLOR0); }
    public float4 color1() { return widen(D4_IO_AT_COLOR1); }
    public float4 color2() { return widen(D4_IO_AT_COLOR2); }
    /// The forward programs' FOG0 (one lane).
    public float4 fog() { return widen(D4_IO_AT_FOG0); }
    public float4 texcoord0() { return widen(D4_IO_AT_TEXCOORD0); }
    public float4 texcoord1() { return widen(D4_IO_AT_TEXCOORD1); }
    public float4 texcoord2() { return widen(D4_IO_AT_TEXCOORD2); }
    public float4 texcoord3() { return widen(D4_IO_AT_TEXCOORD3); }
    public float4 texcoord4() { return widen(D4_IO_AT_TEXCOORD4); }
    public float4 texcoord5() { return widen(D4_IO_AT_TEXCOORD5); }
    public float4 texcoord6() { return widen(D4_IO_AT_TEXCOORD6); }
    public float4 texcoord7() { return widen(D4_IO_AT_TEXCOORD7); }
    public float4 texcoord8() { return widen(D4_IO_AT_TEXCOORD8); }
    public float4 texcoord9() { return widen(D4_IO_AT_TEXCOORD9); }
    public float4 texcoord10() { return widen(D4_IO_AT_TEXCOORD10); }
    public float4 texcoord11() { return widen(D4_IO_AT_TEXCOORD11); }
    public float4 texcoord12() { return widen(D4_IO_AT_TEXCOORD12); }
    public float4 texcoord13() { return widen(D4_IO_AT_TEXCOORD13); }
    public float4 texcoord14() { return widen(D4_IO_AT_TEXCOORD14); }
    public float4 texcoord15() { return widen(D4_IO_AT_TEXCOORD15); }
    public float4 texcoord16() { return widen(D4_IO_AT_TEXCOORD16); }
    public float4 texcoord17() { return widen(D4_IO_AT_TEXCOORD17); }
    public float4 texcoord18() { return widen(D4_IO_AT_TEXCOORD18); }
    public float4 texcoord19() { return widen(D4_IO_AT_TEXCOORD19); }
    public float4 texcoord20() { return widen(D4_IO_AT_TEXCOORD20); }
    public float4 texcoord21() { return widen(D4_IO_AT_TEXCOORD21); }
    public float4 texcoord22() { return widen(D4_IO_AT_TEXCOORD22); }
    public float4 texcoord23() { return widen(D4_IO_AT_TEXCOORD23); }

    [mutating] public void setPosition(float4 v)
    {
#ifdef D4_HAS_SV_POSITION0
        D4_IO_AT_SV_POSITION0 = narrow(D4_IO_AT_SV_POSITION0, v);
#endif
    }
    [mutating] public void setColor0(float4 v)
    {
#ifdef D4_HAS_COLOR0
        D4_IO_AT_COLOR0 = narrow(D4_IO_AT_COLOR0, v);
#endif
    }
    [mutating] public void setColor1(float4 v)
    {
#ifdef D4_HAS_COLOR1
        D4_IO_AT_COLOR1 = narrow(D4_IO_AT_COLOR1, v);
#endif
    }
    [mutating] public void setColor2(float4 v)
    {
#ifdef D4_HAS_COLOR2
        D4_IO_AT_COLOR2 = narrow(D4_IO_AT_COLOR2, v);
#endif
    }
    [mutating] public void setFog(float4 v)
    {
#ifdef D4_HAS_FOG0
        D4_IO_AT_FOG0 = narrow(D4_IO_AT_FOG0, v);
#endif
    }
    [mutating] public void setTexcoord0(float4 v)
    {
#ifdef D4_HAS_TEXCOORD0
        D4_IO_AT_TEXCOORD0 = narrow(D4_IO_AT_TEXCOORD0, v);
#endif
    }
    [mutating] public void setTexcoord1(float4 v)
    {
#ifdef D4_HAS_TEXCOORD1
        D4_IO_AT_TEXCOORD1 = narrow(D4_IO_AT_TEXCOORD1, v);
#endif
    }
    [mutating] public void setTexcoord2(float4 v)
    {
#ifdef D4_HAS_TEXCOORD2
        D4_IO_AT_TEXCOORD2 = narrow(D4_IO_AT_TEXCOORD2, v);
#endif
    }
    [mutating] public void setTexcoord3(float4 v)
    {
#ifdef D4_HAS_TEXCOORD3
        D4_IO_AT_TEXCOORD3 = narrow(D4_IO_AT_TEXCOORD3, v);
#endif
    }
    [mutating] public void setTexcoord4(float4 v)
    {
#ifdef D4_HAS_TEXCOORD4
        D4_IO_AT_TEXCOORD4 = narrow(D4_IO_AT_TEXCOORD4, v);
#endif
    }
    [mutating] public void setTexcoord5(float4 v)
    {
#ifdef D4_HAS_TEXCOORD5
        D4_IO_AT_TEXCOORD5 = narrow(D4_IO_AT_TEXCOORD5, v);
#endif
    }
    [mutating] public void setTexcoord6(float4 v)
    {
#ifdef D4_HAS_TEXCOORD6
        D4_IO_AT_TEXCOORD6 = narrow(D4_IO_AT_TEXCOORD6, v);
#endif
    }
    [mutating] public void setTexcoord7(float4 v)
    {
#ifdef D4_HAS_TEXCOORD7
        D4_IO_AT_TEXCOORD7 = narrow(D4_IO_AT_TEXCOORD7, v);
#endif
    }
    [mutating] public void setTexcoord8(float4 v)
    {
#ifdef D4_HAS_TEXCOORD8
        D4_IO_AT_TEXCOORD8 = narrow(D4_IO_AT_TEXCOORD8, v);
#endif
    }
    [mutating] public void setTexcoord9(float4 v)
    {
#ifdef D4_HAS_TEXCOORD9
        D4_IO_AT_TEXCOORD9 = narrow(D4_IO_AT_TEXCOORD9, v);
#endif
    }
    [mutating] public void setTexcoord10(float4 v)
    {
#ifdef D4_HAS_TEXCOORD10
        D4_IO_AT_TEXCOORD10 = narrow(D4_IO_AT_TEXCOORD10, v);
#endif
    }
    [mutating] public void setTexcoord11(float4 v)
    {
#ifdef D4_HAS_TEXCOORD11
        D4_IO_AT_TEXCOORD11 = narrow(D4_IO_AT_TEXCOORD11, v);
#endif
    }
    [mutating] public void setTexcoord12(float4 v)
    {
#ifdef D4_HAS_TEXCOORD12
        D4_IO_AT_TEXCOORD12 = narrow(D4_IO_AT_TEXCOORD12, v);
#endif
    }
    [mutating] public void setTexcoord13(float4 v)
    {
#ifdef D4_HAS_TEXCOORD13
        D4_IO_AT_TEXCOORD13 = narrow(D4_IO_AT_TEXCOORD13, v);
#endif
    }
    [mutating] public void setTexcoord14(float4 v)
    {
#ifdef D4_HAS_TEXCOORD14
        D4_IO_AT_TEXCOORD14 = narrow(D4_IO_AT_TEXCOORD14, v);
#endif
    }
    [mutating] public void setTexcoord15(float4 v)
    {
#ifdef D4_HAS_TEXCOORD15
        D4_IO_AT_TEXCOORD15 = narrow(D4_IO_AT_TEXCOORD15, v);
#endif
    }
    [mutating] public void setTexcoord16(float4 v)
    {
#ifdef D4_HAS_TEXCOORD16
        D4_IO_AT_TEXCOORD16 = narrow(D4_IO_AT_TEXCOORD16, v);
#endif
    }
    [mutating] public void setTexcoord17(float4 v)
    {
#ifdef D4_HAS_TEXCOORD17
        D4_IO_AT_TEXCOORD17 = narrow(D4_IO_AT_TEXCOORD17, v);
#endif
    }
    [mutating] public void setTexcoord18(float4 v)
    {
#ifdef D4_HAS_TEXCOORD18
        D4_IO_AT_TEXCOORD18 = narrow(D4_IO_AT_TEXCOORD18, v);
#endif
    }
    [mutating] public void setTexcoord19(float4 v)
    {
#ifdef D4_HAS_TEXCOORD19
        D4_IO_AT_TEXCOORD19 = narrow(D4_IO_AT_TEXCOORD19, v);
#endif
    }
    [mutating] public void setTexcoord20(float4 v)
    {
#ifdef D4_HAS_TEXCOORD20
        D4_IO_AT_TEXCOORD20 = narrow(D4_IO_AT_TEXCOORD20, v);
#endif
    }
    [mutating] public void setTexcoord21(float4 v)
    {
#ifdef D4_HAS_TEXCOORD21
        D4_IO_AT_TEXCOORD21 = narrow(D4_IO_AT_TEXCOORD21, v);
#endif
    }
    [mutating] public void setTexcoord22(float4 v)
    {
#ifdef D4_HAS_TEXCOORD22
        D4_IO_AT_TEXCOORD22 = narrow(D4_IO_AT_TEXCOORD22, v);
#endif
    }
    [mutating] public void setTexcoord23(float4 v)
    {
#ifdef D4_HAS_TEXCOORD23
        D4_IO_AT_TEXCOORD23 = narrow(D4_IO_AT_TEXCOORD23, v);
#endif
    }

    /// TEXCOORD @p index, for the graphs that lay their sets out by a counter; the
    /// switch folds away once the index is a constant.
    [ForceInline] public float4 texcoord(int index)
    {
        switch (index)
        {
        case 0: return texcoord0();
        case 1: return texcoord1();
        case 2: return texcoord2();
        case 3: return texcoord3();
        case 4: return texcoord4();
        case 5: return texcoord5();
        case 6: return texcoord6();
        case 7: return texcoord7();
        case 8: return texcoord8();
        case 9: return texcoord9();
        case 10: return texcoord10();
        case 11: return texcoord11();
        case 12: return texcoord12();
        case 13: return texcoord13();
        case 14: return texcoord14();
        case 15: return texcoord15();
        case 16: return texcoord16();
        case 17: return texcoord17();
        case 18: return texcoord18();
        case 19: return texcoord19();
        case 20: return texcoord20();
        case 21: return texcoord21();
        case 22: return texcoord22();
        case 23: return texcoord23();
        default: return float4(0.0, 0.0, 0.0, 0.0);
        }
    }
    [ForceInline] [mutating] public void setTexcoord(int index, float4 value)
    {
        switch (index)
        {
        case 0: setTexcoord0(value); break;
        case 1: setTexcoord1(value); break;
        case 2: setTexcoord2(value); break;
        case 3: setTexcoord3(value); break;
        case 4: setTexcoord4(value); break;
        case 5: setTexcoord5(value); break;
        case 6: setTexcoord6(value); break;
        case 7: setTexcoord7(value); break;
        case 8: setTexcoord8(value); break;
        case 9: setTexcoord9(value); break;
        case 10: setTexcoord10(value); break;
        case 11: setTexcoord11(value); break;
        case 12: setTexcoord12(value); break;
        case 13: setTexcoord13(value); break;
        case 14: setTexcoord14(value); break;
        case 15: setTexcoord15(value); break;
        case 16: setTexcoord16(value); break;
        case 17: setTexcoord17(value); break;
        case 18: setTexcoord18(value); break;
        case 19: setTexcoord19(value); break;
        case 20: setTexcoord20(value); break;
        case 21: setTexcoord21(value); break;
        case 22: setTexcoord22(value); break;
        case 23: setTexcoord23(value); break;
        default: break;
        }
    }

    // The engine template's roles, the same in every G-buffer program.
    public float3 viewPosition() { return texcoord0().xyz; }
    public float3 viewNormal() { return texcoord1().xyz; }
    /// xyz the view-space tangent, w the bitangent's sign.
    public float4 viewTangent() { return texcoord2(); }
    /// Last frame's clip position: x, y and w.
    public float3 prevClip() { return texcoord4().xyz; }

    /// The draw's fade: COLOR1's x where the slot declares it (its graph passes the
    /// vertex colour in COLOR0), else COLOR0's, as vertex::setFade writes it.
    public float fade()
    {
#ifdef D4_HAS_COLOR1
        return color1().x;
#else
        return color0().x;
#endif
    }

    /// The tangent frame's rows: the tangent, the bitangent (cross(normal, tangent),
    /// signed by the tangent's w) and the normal. `mul(n, tangentFrame())` takes a
    /// tangent-space n into view space.
    public float3x3 tangentFrame()
    {
        float4 t = viewTangent();
        return float3x3(t.xyz, cross(viewNormal(), t.xyz) * t.w, viewNormal());
    }
};
} // namespace diablo4
