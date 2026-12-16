// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The G-buffer a material's pass writes, and the surface a graph hands the
// template that writes it.

implementing d4_shaders;
using namespace diablo4;

public struct D4GBuffer
{
    /// xy this pixel's screen velocity, log-encoded; z the two exponents.
    public float4 rt0 : SV_Target0;
    /// xy the view-space normal (spheremap); z the encoded emission.
    public float4 rt1 : SV_Target1;
    /// x roughness, y metalness in 3 bits, z ambient occlusion.
    public float4 rt2 : SV_Target2;
    /// rgb albedo.
    public float4 rt3 : SV_Target3;
};

namespace diablo4
{
/// What a graph computes for a pixel.
public struct Surface
{
    public float3 albedo;
    public float roughness;
    public float metal;
    public float ao;
    /// Tangent space, unnormalised.
    public float3 normal;
    /// RT1.z's emission, before its log encode.
    public float emission;
    /// Kept where above 0.5.
    public float coverage;
    /// What the pass's alpha test compares.
    public float alpha;
};
} // namespace diablo4
