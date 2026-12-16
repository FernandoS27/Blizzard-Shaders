// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The pass's alpha test, which a shader compiles in or not (`_alphatest`).

implementing d4_shaders;
using namespace diablo4;

public interface IAlphaTest
{
    static void apply(float alpha);
}

public struct AlphaTestOff : IAlphaTest
{
    public static void apply(float alpha) {}
};

/// Kept where alpha > the pass's reference.
public struct AlphaTestGreater : IAlphaTest
{
    public static void apply(float alpha) { portableClip(alpha > draw::alphaReference() ? 1.0 : -1.0); }
};

/// Kept where alpha <= the pass's reference (the IGC erode's worn alpha).
public struct AlphaTestLessEqual : IAlphaTest
{
    public static void apply(float alpha) { portableClip(alpha <= draw::alphaReference() ? 1.0 : -1.0); }
};

/// Kept where alpha >= the pass's reference (the mounts' dithered blur).
public struct AlphaTestGreaterEqual : IAlphaTest
{
    public static void apply(float alpha) { portableClip(alpha >= draw::alphaReference() ? 1.0 : -1.0); }
};
