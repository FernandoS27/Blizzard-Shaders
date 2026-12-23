// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The effect decals wound about their centre (V7), `vfx_decal_uber_*_polarUV` and
// `vfx_decal_unique_simple_uvDist2_polarUV_lit`: the uber (graphs/vfx/decal.slang) with its maps
// read at the pixel's turn and radius, and its shape masked toward the centre. A wound map takes
// its gradients from the point itself, before its UV set, so these parts read it on their own.

#include "prelude.slangh"

__include "graphs/vfx/decal";

/// A pixel's place about the decal's centre: its radius, 1 at the box's sides, and its angle in
/// turns.
public struct VfxDecalPolar
{
    public float radius;
    public float turns;

    public __init(DecalPixel p)
    {
        float x = toSigned(p.across.x);
        float y = toSigned(p.across.y);
        radius = sqrt(y * y + x * x);
        turns = angleTurns(y, x);
    }
    /// As a UV: the turn backwards, and the radius.
    public float2 uv() { return float2(1.0 - turns, radius); }
    /// @p map at UV @p at, its gradients this point's, without a seam where the turns wrap.
    public float4 read(Texture2D<float4> map, SamplerState mapSampler, float2 at)
    {
        float2 g = float2(radius, seamlessTurns(turns));
        return map.SampleGrad(mapSampler, at, ddxCoarse(g), ddyCoarse(g));
    }
};

/// Where the map on UV set @p set winds: all but the emissive mask always.
float2 vfxDecalPolarPlace(DecalPixel p, int set)
{
    if (set == D4_VFX_PAIR_emissive)
        return matOn(EmissiveUsePolarUV) ? VfxDecalPolar(p).uv() : p.across;
    return VfxDecalPolar(p).uv();
}

/// A map on no UV set reads the decal's corner, so the distortion alone.
static const int kVfxDecalNoSet = -1;

/// UV set @p set at @p place, moved by @p offset. The last bits hang on the order of the sum:
/// this is the game's for most maps, and MovedLast its other one.
float2 vfxDecalMoved(int set, float2 place, float2 offset)
{
    return (offset + decal::uvShift(set)) + decal::uvTurned(set, place);
}
float2 vfxDecalMovedLast(int set, float2 place, float2 offset)
{
    return (decal::uvTurned(set, place) + decal::uvShift(set)) + offset;
}

/// Where a wound decal's maps read. The emissive mask winds only where Emissive Use PolarUV says
/// so.
public struct VfxDecalMapsPolar : IVfxDecalMaps
{
    DecalPixel pixel;
    public __init(DecalPixel p) { pixel = p; }
    public float2 uv(int set, float strength)
    {
        if (set < 0)
            return float2(0.0, 0.0);
        return decal::uv(set, vfxDecalPolarPlace(pixel, set));
    }
};

/// ... moved by the distortion map (`105`), wound as well, by the material's strength.
public struct VfxDecalMapsPolarDistorted : IVfxDecalMaps
{
    DecalPixel pixel;
    float2 offset;
    public __init(DecalPixel p)
    {
        pixel = p;
        VfxDecalPolar polar = VfxDecalPolar(p);
        float2 map = toSigned(polar.read(vfx::distortionMap1, d4Sampler0, decal::uv(D4_VFX_PAIR_distortion, polar.uv())).xy);
        offset = float2((map.x * mat(UVDistortion1UStrength)) * mat(UVDistortionGlobalStrength),
                        (map.y * mat(UVDistortion1VStrength)) * mat(UVDistortionGlobalStrength));
    }
    public float2 uv(int set, float strength)
    {
        if (set < 0)
            return offset * strength;
        float2 place = vfxDecalPolarPlace(pixel, set);
        float2 moved = vfxDecalMoved(set, place, offset * strength);
        // The dissolve's and the emissive mask's U alone is summed the other way.
        if (set == D4_VFX_PAIR_dissolve || set == D4_VFX_PAIR_emissive)
            moved.x = vfxDecalMovedLast(set, place, offset * strength).x;
        return moved;
    }
};

/// ... by two maps (`105`, `106`) and the decal's strength. These two take their gradients after
/// their UV sets, and the turn backwards straight from the angle, which rounds its own way.
public struct VfxDecalMapsPolarDistortedTwice : IVfxDecalMaps
{
    DecalPixel pixel;
    float2 offset;
    static float2 map(Texture2D<float4> distortion, int set, float2 place)
    {
        float2 uv = decal::uv(set, place);
        float2 g = float2(uv.x, seamlessTurns(uv.y));
        return toSigned(distortion.SampleGrad(d4Sampler0, uv, ddxCoarse(g), ddyCoarse(g)).xy);
    }
    public __init(DecalPixel p)
    {
        pixel = p;
        float back = 0.5 - atan2(toSigned(p.across.y), toSigned(p.across.x)) * kInvTwoPi;
        float2 place = float2(back, VfxDecalPolar(p).radius);
        float2 second = map(vfx::distortionMap2, D4_VFX_PAIR_distortion2, place);
        float2 first = map(vfx::distortionMap1, D4_VFX_PAIR_distortion, place);
        float u = first.x * mat(UVDistortion1UStrength) + second.x * mat(UVDistortion2UStrength);
        float v = first.y * mat(UVDistortion1VStrength) + second.y * mat(UVDistortion2VStrength);
        offset = float2(u, v) * decal::strength();
    }
    public float2 uv(int set, float strength)
    {
        if (set < 0)
            return offset * strength;
        return vfxDecalMoved(set, vfxDecalPolarPlace(pixel, set), offset * strength);
    }
};

/// The wound map @p map on UV set @p set.
float4 vfxDecalPolarMap<A : IVfxDecalMaps>(DecalPixel p, A at, Texture2D<float4> map, int set, float strength)
{
    return VfxDecalPolar(p).read(map, d4Sampler0, at.uv(set, strength));
}

/// The noises, wound.
public interface IVfxDecalPolarNoise
{
    /// Noise 1 (x) and 2 (y).
    static float2 sample<A : IVfxDecalMaps>(DecalPixel p, A at);
    /// @p noise as the colour's gradient takes it, and lerped toward white, as the alpha does.
    static float even(float2 noise);
    static float whitened(float2 noise);
}

float vfxDecalPolarNoise1<A : IVfxDecalMaps>(DecalPixel p, A at)
{
    return vfxDecalPolarMap(p, at, vfx::noiseMap1, D4_VFX_PAIR_noise1, mat(UVDistortionNoise1Strength)).x;
}

float2 vfxDecalPolarNoises<A : IVfxDecalMaps>(DecalPixel p, A at)
{
    float noise2 = vfxDecalPolarMap(p, at, vfx::noiseMap2, D4_VFX_PAIR_noise2, mat(UVDistortionNoise2Strength)).x;
    return float2(vfxDecalPolarNoise1(p, at), noise2);
}

public struct VfxDecalPolarNoiseOne : IVfxDecalPolarNoise
{
    public static float2 sample<A : IVfxDecalMaps>(DecalPixel p, A at)
    {
        return float2(vfxDecalPolarNoise1(p, at), 0.0);
    }
    public static float even(float2 noise) { return saturate(noise.x * mat(AlphaNoiseMultiplier)); }
    public static float whitened(float2 noise) { return saturate(VfxDecalNoiseOne.whitened(noise)); }
};

public struct VfxDecalPolarNoiseTwo : IVfxDecalPolarNoise
{
    public static float2 sample<A : IVfxDecalMaps>(DecalPixel p, A at) { return vfxDecalPolarNoises(p, at); }
    public static float even(float2 noise) { return VfxDecalNoiseTwo.even(noise); }
    public static float whitened(float2 noise) { return VfxDecalNoiseTwo.whitened(noise); }
};

/// The two multiplied, whatever the blend mode.
public struct VfxDecalPolarNoiseProduct : IVfxDecalPolarNoise
{
    public static float2 sample<A : IVfxDecalMaps>(DecalPixel p, A at) { return vfxDecalPolarNoises(p, at); }
    public static float even(float2 noise) { return saturate((noise.y * mat(AlphaNoiseMultiplier)) * noise.x); }
    public static float whitened(float2 noise)
    {
        return saturate(towardOne(noise.x, mat(Noise1AlphaLerpToWhite)) * towardOne(noise.y, mat(Noise2AlphaLerpToWhite)));
    }
};

/// The shape (`12`), wound where Alpha 1 Use PolarUV says so, and masked toward the centre by
/// PolarUV Center Mask. The distortion moves the point it is wound at, not its UV.
float vfxDecalPolarShape<A : IVfxDecalMaps>(DecalPixel p, A at)
{
    float2 offset = at.uv(kVfxDecalNoSet, mat(UVDistortionShapeStrength));
    VfxDecalPolar moved = VfxDecalPolar(p);
    moved.radius += offset.x;
    moved.turns += offset.y;
    float plain = sampleMap(vfx::shapeMap, decal::uv(D4_VFX_PAIR_shape, p.across) + offset).x;
    float wound = moved.read(vfx::shapeMap, vfxShapeSampler, decal::uv(D4_VFX_PAIR_shape, moved.uv())).x;
    float shape = matOn(Alpha1UsePolarUV) ? wound : plain;
    float2 fromCentre = p.across - 0.5;
    float centre = saturate((sqrt(fromCentre.y * fromCentre.y + fromCentre.x * fromCentre.x) - mat(SphereMask2DRadius)) /
                            (1.0 - mat(SphereMask2DHardness)));
    return (shape * centre - shape) * mat(PolarUVCenterMask) + shape;
}

/// The decal's colour before its recolour, and its shape's alpha.
public interface IVfxDecalPolarColor
{
    /// @p keep is what the dissolve leaves.
    static float4 paint<A : IVfxDecalMaps, N : IVfxDecalPolarNoise>(DecalPixel p, A at, float keep);
}

/// Along the gradient (`11`), as VfxDecalColorGradient.
public struct VfxDecalPolarColorGradient : IVfxDecalPolarColor
{
    public static float4 paint<A : IVfxDecalMaps, N : IVfxDecalPolarNoise>(DecalPixel p, A at, float keep)
    {
        float2 noise = N.sample(p, at);
        float shape = vfxDecalPolarShape(p, at);
        float shaped = saturate((N.even(noise) * shape) * mat(AlphaShapeNoiseMultiplier));
        float u = (shaped * keep - shaped) * mat(ColorDissolveInfluence) + shaped;
        float3 color = sampleMapWith(vfx::colorMap, vfxShapeSampler, float2(u, 1.0 - decal::gradientV())).xyz;
        return float4(color, saturate((shape * mat(AlphaShapeNoiseMultiplier)) * N.whitened(noise)));
    }
};

/// ... its dissolve read again for the colour, at the other sum of its UV.
public struct VfxDecalPolarColorGradientApart : IVfxDecalPolarColor
{
    public static float4 paint<A : IVfxDecalMaps, N : IVfxDecalPolarNoise>(DecalPixel p, A at, float keep)
    {
        VfxDecalPolar polar = VfxDecalPolar(p);
        float2 offset = at.uv(kVfxDecalNoSet, mat(UVDistortionDissolveStrength));
        float2 uv = vfxDecalMovedLast(D4_VFX_PAIR_dissolve, polar.uv(), offset);
        float dissolve = polar.read(vfx::dissolveMap, d4Sampler0, uv).x;
        return VfxDecalPolarColorGradient.paint<A, N>(p, at, vfx::uberDissolve(decal::dissolveAmount(), dissolve));
    }
};

/// The map: wound where Single Texture Use PolarUV says so, else its first mip across the decal,
/// on no UV set.
public struct VfxDecalPolarColorMapped : IVfxDecalPolarColor
{
    public static float4 paint<A : IVfxDecalMaps, N : IVfxDecalPolarNoise>(DecalPixel p, A at, float keep)
    {
        bool wound = matOn(SingleTextureUsePolarUV);
        float2 uv = wound ? at.uv(D4_VFX_PAIR_color, mat(UVDistortionColorStrength)) : p.across;
        VfxDecalPolar polar = VfxDecalPolar(p);
        float2 g = float2(polar.radius, seamlessTurns(polar.turns));
        float2 across = wound ? ddxCoarse(g) : float2(0.0, 0.0);
        float2 down = wound ? ddyCoarse(g) : float2(0.0, 0.0);
        float3 color = vfx::colorMap.SampleGrad(d4Sampler0, uv, across, down).xyz;
        float whitened = N.whitened(N.sample(p, at));
        return float4(color, saturate((whitened * vfxDecalPolarShape(p, at)) * mat(AlphaShapeNoiseMultiplier)));
    }
};

/// The wound decals' colour and alpha, as VfxDecalPainted. The edge the dissolve turns the normal
/// out at is before the swipe here.
public struct VfxDecalPaintedPolar<N : IVfxDecalPolarNoise, C : IVfxDecalPolarColor, M : IVfxDecalMask> : IVfxDecalPaint
{
    public static VfxDecalPaint paint<A : IVfxDecalMaps>(DecalPixel p, A at)
    {
        VfxDecalPaint o;
        float dissolve = vfxDecalPolarMap(p, at, vfx::dissolveMap, D4_VFX_PAIR_dissolve, mat(UVDistortionDissolveStrength)).x;
        float keep = vfx::uberDissolve(decal::dissolveAmount(), dissolve);
        float4 painted = C.paint<A, N>(p, at, keep);
        o.color = vfxHostileTint(vfx::damageRemap(vfx::grade(painted.xyz * decal::color())));
        float kept = painted.w * keep;
        o.edge = kept * mat(AlphaBrightnessGlobal);
        o.alpha = M.finish(p, saturate((kept * M.swipe(p)) * mat(AlphaBrightnessGlobal)));
        return o;
    }
};

float3 vfxDecalPolarNormalMap<A : IVfxDecalMaps>(DecalPixel p, A at)
{
    return unpackNormal(vfxDecalPolarMap(p, at, vfx::normalMap, D4_VFX_PAIR_normal, mat(UVDistortionNormal1Strength)).xy);
}

/// The wound normal map (`47`), by Normal Intensity.
public struct VfxDecalReliefPolar : IVfxDecalRelief
{
    public static float3 normal<A : IVfxDecalMaps>(DecalPixel p, A at, Interpolants i, VfxDecalPaint paint)
    {
        return decal::viewNormal(i, vfx::normalIntensity(vfxDecalPolarNormalMap(p, at)));
    }
};

/// ... with its rim turned out, as VfxDecalReliefDissolved.
public struct VfxDecalReliefPolarDissolved : IVfxDecalRelief
{
    public static float3 normal<A : IVfxDecalMaps>(DecalPixel p, A at, Interpolants i, VfxDecalPaint paint)
    {
        float3 mapped = vfxDecalPolarNormalMap(p, at);
        float thickness = saturate(powExp2(saturate(paint.edge / mat(NormalBlendThickness)), mat(NormalBlendSharpness)));
        float3 turned = float3(mapped.xy, thickness * mapped.z);
        float whole = sqrt((mapped.y * mapped.y + mapped.z * mapped.z) + mapped.x * mapped.x);
        return decal::viewNormal(i, vfx::normalIntensity((rsqrt(dot(turned, turned)) * turned) * whole));
    }
};

/// The effects' own roughness (`112`), wound, by Roughness; and with Ao its occlusion (`120`).
public struct VfxDecalFinishPolar<let Ao : bool> : IVfxDecalFinish
{
    public static float2 roughnessAo(DecalPixel p)
    {
        VfxDecalMapsPolar at = VfxDecalMapsPolar(p);
        float rough = vfxDecalPolarMap(p, at, vfx::roughnessMap, D4_VFX_PAIR_roughness, 0.0).x * mat(Roughness);
        return float2(rough, Ao ? vfxDecalPolarMap(p, at, vfx::aoMap, D4_VFX_PAIR_ao, 0.0).x : 1.0);
    }
};

/// By the effects' emissive mask (`201`), wound where Emissive Use PolarUV says so.
public struct VfxDecalGlowPolar : IVfxDecalGlow
{
    public static float glow<A : IVfxDecalMaps>(DecalPixel p, A at)
    {
        float2 uv = at.uv(D4_VFX_PAIR_emissive, mat(UVDistortionEmissiveMapStrength));
        float plain = sampleMap(vfx::emissiveGlowMask, uv).x;
        float wound = VfxDecalPolar(p).read(vfx::emissiveGlowMask, d4Sampler0, uv).x;
        return (matOn(EmissiveUsePolarUV) ? wound : plain) * decal::glow();
    }
};
