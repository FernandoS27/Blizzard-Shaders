// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The hollow's goop as a decal (V7, `vfx_hollow_goop_liquid_proc_decal`): the goop particles'
// liquid blob (graphs/vfx/goop_particle.slang) across the decal's box, its dissolve in the aux
// alpha's place. Its root is roots/vfx/decal_ps.slang, its box's vertex half
// graphs/vertex/vfx/decal_goop.slang.

#include "prelude.slangh"

__include "graphs/vfx/decal_unique";
__include "graphs/vfx/goop_particle";

/// What the goop's box hands its pixels besides its frame.
public struct VfxDecalGoopLayout
{
    /// The deform's offset by where the box stands.
    [ForceInline] public static float worldPhase(Interpolants i) { return i.texcoord2().x; }

    /// The frame decal::viewNormal turns by, whose length the goop's facing keeps.
    public static float3x3 frame(Interpolants i)
    {
        float3 outward = VfxDecalLayout.outward(i);
        float4 tangent = VfxDecalLayout.tangent(i);
        return float3x3(tangent.xyz, cross(outward, tangent.xyz) * tangent.w, outward);
    }
};

/// Where a liquid blob lies and how much of it is left.
public struct GoopLiquidInput
{
    /// The point of its quad (0..1, v down), and where the distortion map reads there.
    public float2 corner, uv;
    public float seed, worldPhase, auxAlpha;
    /// Its frame in view space (rows: tangent, bitangent, normal), and the point.
    public float3x3 frame;
    public float3 viewPosition;
};

/// A liquid blob, before its tint and its glow's strength.
public struct GoopLiquid
{
    public float3 color;
    /// View space, as long as its frame leaves it.
    public float3 normal;
    /// How much its body shines, and by how much of the aux alpha.
    public float body, intensity;
    public float alpha;

    public __init(GoopLiquidInput p)
    {
        float x0 = p.corner.x - 0.5;
        GoopBlob blob = goopBlob<GoopLiquidRipple>(x0 * 2.0, (0.5 - p.corner.y) * 2.0, saturate((1.0 - p.corner.y) * 2.0),
                                                   p.seed, p.worldPhase, p.auxAlpha);

        // The distortion map moves the detail.
        float scroll = scene::time() * mat(ShapeDeformBaseSpeed);
        float2 distort = sampleMap(vfx::distortionMap1, float2(p.uv.x - scroll * kLiquidDistortionRate.x,
                                                               scroll * kLiquidDistortionRate.y + p.uv.y)).xy;
        float2 moved = (mat(ShapeDistortionAmount) * kLiquidDistortionScale) * toSigned(distort);
        float2 at = (float2(x0, p.corner.y - 0.5) * kLiquidDetailScale) / goopSquash(blob);
        float drift = (mat(ShapeDeformBaseSpeed) * kLiquidDistortionRate.x) * scene::time();
        float2 detailUv = float2((at.x + drift) + moved.x, moved.y + at.y);
        float up = saturate(powExp2(1.0 - blob.rimEdge, vfx::kTubeDetailUpPower) + mat(DetailNormalUPContribution));
        normal = mul(goopTurn(blob.axis, goopDetail(sampleMap(vfx::normalMap, detailUv).xy, up)), p.frame);

        // The shine: the depth map past a floor the spread raises, by the aux alpha or by
        // Hollow Goop Color Intensity 2 where the aux alpha only dissolves.
        bool onlyDissolve = matOn(AlphaParticle2ControlsOnlyDissolve);
        intensity = onlyDissolve ? mat(HollowGoopColorIntensity2) : p.auxAlpha;
        float depth = sampleMap(vfx::depthMap, detailUv).x;
        float spread2 = blob.spread * 2.0;
        float shineByAlpha = saturate(floor(depth * (spread2 * (1.0 - p.auxAlpha) + kLiquidShineFloor)));
        float shineByIntensity = saturate(floor(depth * ((1.0 - mat(HollowGoopColorIntensity2)) * spread2 + kLiquidShineFloor)));
        float shine = saturate((depth * kLiquidShineScale) * (onlyDissolve ? shineByIntensity : shineByAlpha));
        float2 deepUv = (moved * kLiquidDeepDistortion + at * kLiquidDeepScale) - scroll * kLiquidDeepRate;
        float deep = sampleMap(vfx::depthMap, deepUv).x;
        body = ((blob.rim * blob.rim) * shine) * saturate(deep * kLiquidDeepBody + kLiquidDeepFloor);

        // The colour: the body's, and the gradient along the view's facing where it grazes.
        float facing = dot(normal, normalize(-p.viewPosition));
        float grazing = 1.0 - abs(facing);
        float fresnel = (powExp2(grazing, mat(FresnelPower)) * mat(FresnelStrength)) * saturate(shine + grazing * 2.0);
        float glow = sampleMap(vfx::surfaceGlowMap, distort * kLiquidGlowScale + kLiquidGlowOffset).x;
        float2 gradientUv = float2((facing + glow) - scene::time() * kLiquidGradientRate, kLiquidGradientRow);
        color = lerp(mat(Color).xyz, mat(Color2).xyz, saturate(powExp2(intensity, kLiquidIntensityPower)) * body);
        color = lerp(color, sampleMap(vfx::gradientMap, gradientUv).xyz, fresnel);

        alpha = drawn(blob, shineByAlpha, p.auxAlpha);
    }

    /// The shape's dissolve, hard or soft, then the aux alpha's fade-in from the middle out.
    static float drawn(GoopBlob blob, float shine, float auxAlpha)
    {
        float level = saturate(1.0 - (blob.spread * 0.5) * shine) +
                      ((1.0 - mat(DetailSurfaceOverShape)) * auxAlpha - mat(DetailSurfaceOverShape));
        float halfAlpha = auxAlpha * 0.5;
        float soft = smoothCurve(saturate((level - (halfAlpha + 1.0)) /
                                          ((kLiquidSoftFloor - halfAlpha) + (mat(HollowGoopEdgeAlphaFalloff) + kLiquidSoftBase) * auxAlpha)));
        bool softEdges = matOn(HollowGoopDissolveSoftEdges);
        float shaped = saturate(softEdges ? soft : floor(level)) * blob.inside;
        float fadeIn = min(max(powExp2(auxAlpha, kLiquidFadePower), 0.0), 1.0);
        float low = 1.0 - fadeIn * kLiquidFadeLow;
        float t = saturate((blob.rim - low) / ((kLiquidFadeHigh - fadeIn * kLiquidFadeHigh) - low));
        return softEdges ? smoothScaled(t, shaped) : shaped;
    }
};

/// The decal's RT2.y: no metal over every low bit, 31/255.
static const float kGoopDecalSurfaceBits = 0.12156863;

/// The liquid's decal.
public struct VfxDecalGoop : IVfxDecalGraph
{
    public static DecalSurface evaluate(DecalPixel p, Interpolants i)
    {
        GoopLiquidInput at;
        at.corner = p.across;
        at.uv = p.uv(D4_VFX_PAIR_distortion);
        at.seed = decal::seed();
        at.worldPhase = VfxDecalGoopLayout.worldPhase(i);
        at.auxAlpha = decal::dissolveAmount();
        at.frame = VfxDecalGoopLayout.frame(i);
        at.viewPosition = p.viewPosition;
        GoopLiquid goop = GoopLiquid(at);
        float glow = (goop.body * decal::glow()) * goop.intensity;

        DecalSurface s;
        s.albedo = vfxDecalUniqueColor(goop.color);
        s.roughness = kGoopBlobRoughness;
        s.metal = kGoopDecalSurfaceBits;
        s.ao = 1.0;
        s.normal = normalize(goop.normal);
        // Mask Emissive By Alpha takes the glow as if the alpha were none.
        s.emission = mat(RemotePlayerAlphaFadeValue) * ((glow - mat(MaskEmissiveByAlpha) * glow) / viewExposure());
        s.alpha = goop.alpha;
        return s;
    }
};
