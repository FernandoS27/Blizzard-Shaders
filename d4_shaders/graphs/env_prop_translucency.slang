// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `prop_def_opaque_physicalTranslucency`: EnvPropBasic's surface on the UV
// sets one along (the albedo in TEXCOORD7.zw), with the layered blends' light
// passing through. Where UseAlbedoAsTranslucencyColor says, the game takes the
// albedo map's alpha, not its colour, for the light's colour.
// `actor_def_gbuff_glass`: EnvGlass with the props' hit flash.

implementing d4_shaders;

#define mat(name) D4_MAT_##name

public struct EnvPropPhysicalTranslucency : ID4TranslucentGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8(), uv45 = i.texcoord9();
        float4 base = d4Sample(albedo, uv01.zw);
        float2 uv = mat(StandardTextureUVType) == 0.0 ? uv01.zw : float2(0.0, 0.0);
        float3 n = d4UnpackNormal(d4Sample(normal, uv).xy);
        float3 color = d4PropAlbedo(base, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), uv45.xy);

        float threshold = d4DitherThreshold(i.position().xy);
        float emission = d4PropGlow(uv45.zw, threshold);
        emission = mat(ENVEmissiveExposureCompensation) > 0.5 ? d4Unexposed(emission) : emission;

        D4Surface s;
        s.albedo = color;
        s.roughness = d4RoughnessLerp(d4Sample(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = saturate(d4Sample(metal, uv).x * 1.20000005);
        s.ao = d4Sample(ao, d4AoUv(uv, uv23.zw, uv23.xy)).x;
        s.normal = n;
        s.emission = emission;
        s.coverage = d4DitherVisible(i, threshold);
        s.alpha = base.a;
        d4PropHitFlashOn(s, i);
        return s;
    }

    public static float4 translucency(D4Surface s, D4Interpolants i)
    {
        D4Surface alphaColored = s;
        alphaColored.albedo = d4Sample(albedo, i.texcoord7().zw).www;
        return d4Layered2Translucency(alphaColored, i.texcoord7().xy);
    }
};

public struct EnvActorGlass : ID4TranslucentGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        D4Surface s = EnvGlass.evaluate(i);
        d4PropHitFlashOn(s, i);
        return s;
    }

    public static float4 translucency(D4Surface s, D4Interpolants i) { return EnvGlass.translucency(s, i); }
};

/// `prop_def_gbuff_basic_translucent`: the world-dyed prop with a day/night glow
/// (sharpened where UseSharpen says) and the hit flash; its translucency map
/// (tex104, on the first set) tints the dyed colour, as a banner's does.
public struct EnvPropTranslucent : ID4TranslucentGraph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float4 uv01 = i.texcoord7(), uv23 = i.texcoord8(), uv45 = i.texcoord9();
        float4 base = d4Sample(albedo, uv01.zw);
        float2 uv = mat(StandardTextureUVType) == 0.0 ? uv01.zw : float2(0.0, 0.0);
        float3 dyed = d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), uv45.xy);
        float3 color = saturate((mat(EnvWorldDyeActive) > 0.5 ? dyed : base.rgb) * mat(EnvAlbedoBrightness));
        float threshold = d4DitherThreshold(i.position().xy);
        float glow = (lerp(mat(EmissiveMultiplierNight), mat(EmissiveMultiplierDay), d4Wetness().x) *
                      mat(EnvEmissiveMultiplier)) * d4SharpenedMask(d4Sample(tex86, uv45.zw).x);

        D4Surface s;
        s.albedo = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
        s.roughness = d4RoughnessLerp(d4Sample(roughness, uv).x, mat(EnvRoughnessLerp));
        s.metal = saturate(d4Sample(metal, uv).x * 1.20000005);
        s.ao = d4Sample(ao, d4AoUv(uv, uv23.zw, uv23.xy)).x;
        s.normal = d4UnpackNormal(d4Sample(normal, uv).xy);
        s.emission = glow > 0.00499999989 ? glow : (glow * 200.0 >= threshold ? 0.00499999989 : 0.0);
        s.coverage = d4DitherVisible(i, threshold);
        s.alpha = base.a;
        d4PropHitFlashOn(s, i);
        return s;
    }

    public static float4 translucency(D4Surface s, D4Interpolants i)
    {
        float4 uv01 = i.texcoord7();
        float4 base = d4Sample(albedo, uv01.zw);
        float3 color = mat(EnvWorldDyeActive) > 0.5 ?
            d4WorldDye(base.rgb, d4WorldPosition(i), d4ViewToWorld(i.viewNormal()), i.texcoord9().xy) : base.rgb;
        float4 t = d4Sample(tex104, uv01.xy);
        float luma = d4LumaRec709(t.rgb);
        float3 tint = mat(ColorFromTranslucency) > 0.5 ? t.rgb : mat(TranslucencyColor).xyz * (luma * 3.0);
        bool on = (saturate(luma * 30.0) < 0.100000001 ? 0.0 : 1.0) > 0.5;
        return d4ThinTranslucency(on, t.a * color * tint);
    }
};
