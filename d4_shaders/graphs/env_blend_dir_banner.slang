// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The vertex-animated directional blends (`*_blenddir_vertanim_banner_*`,
// `*_blenddir_vertAnim_buoyancy`): EnvBlendDir's layer over the world-dyed
// colour, no HSV shift, its sets moved up by the animation's.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// Where a blend's maps sit: the base's set, the AO overrides' (OverrideAOUVSet 1
/// and 2), the layer's and the dye's mask.
public interface IBlendDirSets
{
    static float2 base(D4Interpolants i);
    static float2 ao1(D4Interpolants i);
    static float2 ao2(D4Interpolants i);
    static float2 layer(D4Interpolants i);
    static float2 dyeMask(D4Interpolants i);
}

/// The banner's.
public struct BlendDirSetsBanner : IBlendDirSets
{
    static float2 base(D4Interpolants i) { return i.texcoord8().xy; }
    static float2 ao1(D4Interpolants i) { return i.texcoord9().zw; }
    static float2 ao2(D4Interpolants i) { return i.texcoord9().xy; }
    static float2 layer(D4Interpolants i) { return i.texcoord10().xy; }
    static float2 dyeMask(D4Interpolants i) { return i.texcoord10().zw; }
}

/// The buoyant scenes'.
public struct BlendDirSetsBuoyancy : IBlendDirSets
{
    static float2 base(D4Interpolants i) { return i.texcoord8().xy; }
    static float2 ao1(D4Interpolants i) { return i.texcoord9().xy; }
    static float2 ao2(D4Interpolants i) { return i.texcoord8().zw; }
    static float2 layer(D4Interpolants i) { return i.texcoord9().zw; }
    static float2 dyeMask(D4Interpolants i) { return i.texcoord10().xy; }
}

public struct EnvBlendDirNoHsv<S : IBlendDirSets> : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float2 uv = S.base(i);
        float4 base = d4Sample(albedo, uv);
        float3 n = d4UnpackNormal(d4Sample(normal, uv).xy);
        D4BlendLayer layer = d4BlendLayer(S.layer(i));
        float blend = d4BlendDirWeight(n, layer.albedo.w, i);

        float3 dyed = d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), S.dyeMask(i));
        float3 color = mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb;
        color = saturate(lerp(color, layer.albedo.rgb, blend) * mat(EnvAlbedoBrightness));

        float threshold = d4DitherThreshold(i.position().xy);
        D4Surface s;
        s.albedo = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
        s.roughness = d4RoughnessLerp(lerp(d4Sample(roughness, uv).x, layer.roughness, blend), mat(EnvRoughnessLerp));
        s.metal = saturate(lerp(d4Sample(metal, uv).x, layer.metal, blend) * 1.20000005);
        s.ao = lerp(d4Sample(ao, d4AoUv(uv, S.ao1(i), S.ao2(i))).x, layer.ao, blend);
        s.normal = lerp(n, layer.normal, blend);
        s.emission = threshold <= 0.0 ? 0.00499999989 : 0.0;
        s.coverage = d4DitherVisible(i, threshold);
        s.alpha = base.a;
        return s;
    }
};

/// The props' blue-noise blends (`prop_def_gbuff_blenddir_bluenoise_alphatest*`).
public struct BlendDirSetsProp : IBlendDirSets
{
    static float2 base(D4Interpolants i) { return i.texcoord7().xy; }
    static float2 ao1(D4Interpolants i) { return i.texcoord8().xy; }
    static float2 ao2(D4Interpolants i) { return i.texcoord7().zw; }
    static float2 layer(D4Interpolants i) { return i.texcoord8().zw; }
    static float2 dyeMask(D4Interpolants i) { return i.texcoord9().xy; }
}

/// The same, its alpha worn away by the blue noise before the pass's test.
public struct EnvBlendDirBlueNoise<S : IBlendDirSets> : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Surface s = EnvBlendDirNoHsv<S>.evaluate(i);
        s.alpha = saturate(d4DitherNoise(i.position().xy) * -0.899999976 * mat(BluenoiseAlphaMult) + s.alpha);
        return s;
    }
};
