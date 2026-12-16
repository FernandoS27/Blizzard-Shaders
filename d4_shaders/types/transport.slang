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

implementing d4_shaders;

/// Placeholder for a semantic the current slot does not declare.
public struct D4Absent {};

public float4 d4_widen(float v)    { return float4(v, 0, 0, 0); }
public float4 d4_widen(float2 v)   { return float4(v, 0, 0); }
public float4 d4_widen(float3 viewDir)   { return float4(viewDir, 0); }
public float4 d4_widen(float4 v)   { return v; }
public float4 d4_widen(D4Absent v) { return float4(0, 0, 0, 0); }

public float  d4_narrow(float like, float4 v)  { return v.x; }
public float2 d4_narrow(float2 like, float4 v) { return v.xy; }
public float3 d4_narrow(float3 like, float4 v) { return v.xyz; }
public float4 d4_narrow(float4 like, float4 v) { return v; }

public bool d4_front(bool v)     { return v; }
public bool d4_front(D4Absent v) { return true; }

#ifdef D4_IO_AT_SV_POSITION0
#define D4_HAS_SV_POSITION0 1
#endif
#ifdef D4_IO_AT_COLOR0
#define D4_HAS_COLOR0 1
#endif
#ifdef D4_IO_AT_COLOR1
#define D4_HAS_COLOR1 1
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
#ifndef D4_IO_AT_SV_POSITION0
#define D4_IO_AT_SV_POSITION0 D4Absent()
#endif
#ifndef D4_IO_AT_COLOR0
#define D4_IO_AT_COLOR0 D4Absent()
#endif
#ifndef D4_IO_AT_COLOR1
#define D4_IO_AT_COLOR1 D4Absent()
#endif
#ifndef D4_IO_AT_TEXCOORD0
#define D4_IO_AT_TEXCOORD0 D4Absent()
#endif
#ifndef D4_IO_AT_TEXCOORD1
#define D4_IO_AT_TEXCOORD1 D4Absent()
#endif
#ifndef D4_IO_AT_TEXCOORD2
#define D4_IO_AT_TEXCOORD2 D4Absent()
#endif
#ifndef D4_IO_AT_TEXCOORD3
#define D4_IO_AT_TEXCOORD3 D4Absent()
#endif
#ifndef D4_IO_AT_TEXCOORD4
#define D4_IO_AT_TEXCOORD4 D4Absent()
#endif
#ifndef D4_IO_AT_TEXCOORD5
#define D4_IO_AT_TEXCOORD5 D4Absent()
#endif
#ifndef D4_IO_AT_TEXCOORD6
#define D4_IO_AT_TEXCOORD6 D4Absent()
#endif
#ifndef D4_IO_AT_TEXCOORD7
#define D4_IO_AT_TEXCOORD7 D4Absent()
#endif
#ifndef D4_IO_AT_TEXCOORD8
#define D4_IO_AT_TEXCOORD8 D4Absent()
#endif
#ifndef D4_IO_AT_TEXCOORD9
#define D4_IO_AT_TEXCOORD9 D4Absent()
#endif
#ifndef D4_IO_AT_TEXCOORD10
#define D4_IO_AT_TEXCOORD10 D4Absent()
#endif
#ifndef D4_IO_AT_TEXCOORD11
#define D4_IO_AT_TEXCOORD11 D4Absent()
#endif
#ifndef D4_IO_AT_TEXCOORD12
#define D4_IO_AT_TEXCOORD12 D4Absent()
#endif
#ifndef D4_IO_AT_TEXCOORD13
#define D4_IO_AT_TEXCOORD13 D4Absent()
#endif
#ifndef D4_IO_AT_TEXCOORD14
#define D4_IO_AT_TEXCOORD14 D4Absent()
#endif
#ifndef D4_IO_AT_TEXCOORD15
#define D4_IO_AT_TEXCOORD15 D4Absent()
#endif
#ifndef D4_IO_AT_TEXCOORD16
#define D4_IO_AT_TEXCOORD16 D4Absent()
#endif
#ifndef D4_IO_AT_TEXCOORD17
#define D4_IO_AT_TEXCOORD17 D4Absent()
#endif
#ifndef D4_IO_AT_TEXCOORD18
#define D4_IO_AT_TEXCOORD18 D4Absent()
#endif
#ifndef D4_IO_AT_TEXCOORD19
#define D4_IO_AT_TEXCOORD19 D4Absent()
#endif
#ifndef D4_IO_AT_TEXCOORD20
#define D4_IO_AT_TEXCOORD20 D4Absent()
#endif
#ifndef D4_IO_AT_TEXCOORD21
#define D4_IO_AT_TEXCOORD21 D4Absent()
#endif
#ifndef D4_IO_AT_SV_ISFRONTFACE0
#define D4_IO_AT_SV_ISFRONTFACE0 D4Absent()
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

public struct D4Interpolants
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

    public float4 position() { return d4_widen(D4_IO_AT_SV_POSITION0); }
    public bool isFrontFace() { return d4_front(D4_IO_AT_SV_ISFRONTFACE0); }
    public float4 color0() { return d4_widen(D4_IO_AT_COLOR0); }
    public float4 color1() { return d4_widen(D4_IO_AT_COLOR1); }
    public float4 texcoord0() { return d4_widen(D4_IO_AT_TEXCOORD0); }
    public float4 texcoord1() { return d4_widen(D4_IO_AT_TEXCOORD1); }
    public float4 texcoord2() { return d4_widen(D4_IO_AT_TEXCOORD2); }
    public float4 texcoord3() { return d4_widen(D4_IO_AT_TEXCOORD3); }
    public float4 texcoord4() { return d4_widen(D4_IO_AT_TEXCOORD4); }
    public float4 texcoord5() { return d4_widen(D4_IO_AT_TEXCOORD5); }
    public float4 texcoord6() { return d4_widen(D4_IO_AT_TEXCOORD6); }
    public float4 texcoord7() { return d4_widen(D4_IO_AT_TEXCOORD7); }
    public float4 texcoord8() { return d4_widen(D4_IO_AT_TEXCOORD8); }
    public float4 texcoord9() { return d4_widen(D4_IO_AT_TEXCOORD9); }
    public float4 texcoord10() { return d4_widen(D4_IO_AT_TEXCOORD10); }
    public float4 texcoord11() { return d4_widen(D4_IO_AT_TEXCOORD11); }
    public float4 texcoord12() { return d4_widen(D4_IO_AT_TEXCOORD12); }
    public float4 texcoord13() { return d4_widen(D4_IO_AT_TEXCOORD13); }
    public float4 texcoord14() { return d4_widen(D4_IO_AT_TEXCOORD14); }
    public float4 texcoord15() { return d4_widen(D4_IO_AT_TEXCOORD15); }
    public float4 texcoord16() { return d4_widen(D4_IO_AT_TEXCOORD16); }
    public float4 texcoord17() { return d4_widen(D4_IO_AT_TEXCOORD17); }
    public float4 texcoord18() { return d4_widen(D4_IO_AT_TEXCOORD18); }
    public float4 texcoord19() { return d4_widen(D4_IO_AT_TEXCOORD19); }
    public float4 texcoord20() { return d4_widen(D4_IO_AT_TEXCOORD20); }
    public float4 texcoord21() { return d4_widen(D4_IO_AT_TEXCOORD21); }

    [mutating] public void setPosition(float4 v)
    {
#ifdef D4_HAS_SV_POSITION0
        D4_IO_AT_SV_POSITION0 = d4_narrow(D4_IO_AT_SV_POSITION0, v);
#endif
    }
    [mutating] public void setColor0(float4 v)
    {
#ifdef D4_HAS_COLOR0
        D4_IO_AT_COLOR0 = d4_narrow(D4_IO_AT_COLOR0, v);
#endif
    }
    [mutating] public void setColor1(float4 v)
    {
#ifdef D4_HAS_COLOR1
        D4_IO_AT_COLOR1 = d4_narrow(D4_IO_AT_COLOR1, v);
#endif
    }
    [mutating] public void setTexcoord0(float4 v)
    {
#ifdef D4_HAS_TEXCOORD0
        D4_IO_AT_TEXCOORD0 = d4_narrow(D4_IO_AT_TEXCOORD0, v);
#endif
    }
    [mutating] public void setTexcoord1(float4 v)
    {
#ifdef D4_HAS_TEXCOORD1
        D4_IO_AT_TEXCOORD1 = d4_narrow(D4_IO_AT_TEXCOORD1, v);
#endif
    }
    [mutating] public void setTexcoord2(float4 v)
    {
#ifdef D4_HAS_TEXCOORD2
        D4_IO_AT_TEXCOORD2 = d4_narrow(D4_IO_AT_TEXCOORD2, v);
#endif
    }
    [mutating] public void setTexcoord3(float4 v)
    {
#ifdef D4_HAS_TEXCOORD3
        D4_IO_AT_TEXCOORD3 = d4_narrow(D4_IO_AT_TEXCOORD3, v);
#endif
    }
    [mutating] public void setTexcoord4(float4 v)
    {
#ifdef D4_HAS_TEXCOORD4
        D4_IO_AT_TEXCOORD4 = d4_narrow(D4_IO_AT_TEXCOORD4, v);
#endif
    }
    [mutating] public void setTexcoord5(float4 v)
    {
#ifdef D4_HAS_TEXCOORD5
        D4_IO_AT_TEXCOORD5 = d4_narrow(D4_IO_AT_TEXCOORD5, v);
#endif
    }
    [mutating] public void setTexcoord6(float4 v)
    {
#ifdef D4_HAS_TEXCOORD6
        D4_IO_AT_TEXCOORD6 = d4_narrow(D4_IO_AT_TEXCOORD6, v);
#endif
    }
    [mutating] public void setTexcoord7(float4 v)
    {
#ifdef D4_HAS_TEXCOORD7
        D4_IO_AT_TEXCOORD7 = d4_narrow(D4_IO_AT_TEXCOORD7, v);
#endif
    }
    [mutating] public void setTexcoord8(float4 v)
    {
#ifdef D4_HAS_TEXCOORD8
        D4_IO_AT_TEXCOORD8 = d4_narrow(D4_IO_AT_TEXCOORD8, v);
#endif
    }
    [mutating] public void setTexcoord9(float4 v)
    {
#ifdef D4_HAS_TEXCOORD9
        D4_IO_AT_TEXCOORD9 = d4_narrow(D4_IO_AT_TEXCOORD9, v);
#endif
    }
    [mutating] public void setTexcoord10(float4 v)
    {
#ifdef D4_HAS_TEXCOORD10
        D4_IO_AT_TEXCOORD10 = d4_narrow(D4_IO_AT_TEXCOORD10, v);
#endif
    }
    [mutating] public void setTexcoord11(float4 v)
    {
#ifdef D4_HAS_TEXCOORD11
        D4_IO_AT_TEXCOORD11 = d4_narrow(D4_IO_AT_TEXCOORD11, v);
#endif
    }
    [mutating] public void setTexcoord12(float4 v)
    {
#ifdef D4_HAS_TEXCOORD12
        D4_IO_AT_TEXCOORD12 = d4_narrow(D4_IO_AT_TEXCOORD12, v);
#endif
    }
    [mutating] public void setTexcoord13(float4 v)
    {
#ifdef D4_HAS_TEXCOORD13
        D4_IO_AT_TEXCOORD13 = d4_narrow(D4_IO_AT_TEXCOORD13, v);
#endif
    }
    [mutating] public void setTexcoord14(float4 v)
    {
#ifdef D4_HAS_TEXCOORD14
        D4_IO_AT_TEXCOORD14 = d4_narrow(D4_IO_AT_TEXCOORD14, v);
#endif
    }
    [mutating] public void setTexcoord15(float4 v)
    {
#ifdef D4_HAS_TEXCOORD15
        D4_IO_AT_TEXCOORD15 = d4_narrow(D4_IO_AT_TEXCOORD15, v);
#endif
    }
    [mutating] public void setTexcoord16(float4 v)
    {
#ifdef D4_HAS_TEXCOORD16
        D4_IO_AT_TEXCOORD16 = d4_narrow(D4_IO_AT_TEXCOORD16, v);
#endif
    }
    [mutating] public void setTexcoord17(float4 v)
    {
#ifdef D4_HAS_TEXCOORD17
        D4_IO_AT_TEXCOORD17 = d4_narrow(D4_IO_AT_TEXCOORD17, v);
#endif
    }
    [mutating] public void setTexcoord18(float4 v)
    {
#ifdef D4_HAS_TEXCOORD18
        D4_IO_AT_TEXCOORD18 = d4_narrow(D4_IO_AT_TEXCOORD18, v);
#endif
    }
    [mutating] public void setTexcoord19(float4 v)
    {
#ifdef D4_HAS_TEXCOORD19
        D4_IO_AT_TEXCOORD19 = d4_narrow(D4_IO_AT_TEXCOORD19, v);
#endif
    }
    [mutating] public void setTexcoord20(float4 v)
    {
#ifdef D4_HAS_TEXCOORD20
        D4_IO_AT_TEXCOORD20 = d4_narrow(D4_IO_AT_TEXCOORD20, v);
#endif
    }
    [mutating] public void setTexcoord21(float4 v)
    {
#ifdef D4_HAS_TEXCOORD21
        D4_IO_AT_TEXCOORD21 = d4_narrow(D4_IO_AT_TEXCOORD21, v);
#endif
    }

    // The engine template's roles, the same in every G-buffer program.
    public float3 viewPosition() { return texcoord0().xyz; }
    public float3 viewNormal() { return texcoord1().xyz; }
    /// xyz the view-space tangent, w the bitangent's sign.
    public float4 viewTangent() { return texcoord2(); }
    /// Last frame's clip position: x, y and w.
    public float3 prevClip() { return texcoord4().xyz; }

    /// The draw's fade: COLOR1's x where the slot declares it (its graph passes the
    /// vertex colour in COLOR0), else COLOR0's, as d4SetFade writes it.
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
