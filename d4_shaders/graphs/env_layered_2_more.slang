// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// More of the two-layer directional blend's programs (graphs/env_layered_2dir.slang).

implementing d4_shaders;

#define mat(name) D4_MAT_##name

/// `scene_def_gbuff_layered_2_directional_blend_physicalTranslucency_flutter`:
/// the wobble's sets moved up by one; the template's dither emission.
public struct Layered2FlutterProgram : IEnvLayered2Program
{
    public static float2 maskUv(D4Interpolants i) { return i.texcoord7().xy; }
    public static float2 layer1Uv(D4Interpolants i, float which) { return d4LayerUv(which, i.texcoord10().xy, i.texcoord10().zw); }
    public static float2 layer2Uv(D4Interpolants i, float which) { return d4LayerUv(which, i.texcoord11().xy, i.texcoord12().xy); }
    public static float2 dyeMaskUv(D4Interpolants i) { return i.texcoord11().zw; }
    public static float2 hsvMaskUv(D4Interpolants i) { return float2(0.0, 0.0); }
    public static float2 tile(float2 uv, float2 scale, float tiling, D4Interpolants i) { return d4LayerTile(uv, scale, tiling); }
    [ForceInline] public static bool hsvShift() { return false; }
    [ForceInline] public static bool emission() { return true; }
    [ForceInline] public static bool worldPositionLine() { return false; }
};

/// The physical translucency, its colour map in TEXCOORD9.xy.
public struct EnvLayered2Flutter : ID4TranslucentGraph
{
    public static D4Surface evaluate(D4Interpolants i) { return d4EnvLayered2<Layered2FlutterProgram>(i); }
    public static float4 translucency(D4Surface s, D4Interpolants i) { return d4Layered2Translucency(s, i.texcoord9().xy); }
};

/// `scene_def_gbuff_layered_2_directional_blend_fuzzy`: the mask's set, too,
/// picked by LayeredTileableUvSwitch.
public struct Layered2FuzzyProgram : IEnvLayered2Program
{
    public static float2 maskUv(D4Interpolants i) { return d4LayerUv(mat(LayeredTileableUvSwitch), i.texcoord7().xy, i.texcoord8().xy); }
    public static float2 layer1Uv(D4Interpolants i, float which) { return d4LayerUv(which, i.texcoord9().xy, i.texcoord9().zw); }
    public static float2 layer2Uv(D4Interpolants i, float which) { return d4LayerUv(which, i.texcoord10().xy, i.texcoord11().xy); }
    public static float2 dyeMaskUv(D4Interpolants i) { return i.texcoord10().zw; }
    public static float2 hsvMaskUv(D4Interpolants i) { return float2(0.0, 0.0); }
    public static float2 tile(float2 uv, float2 scale, float tiling, D4Interpolants i) { return d4LayerTile(uv, scale, tiling); }
    [ForceInline] public static bool hsvShift() { return false; }
    [ForceInline] public static bool emission() { return false; }
    [ForceInline] public static bool worldPositionLine() { return false; }
};

/// d4EnvLayered2Tinted's blend of the second layer, spelt as it spells it.
float d4Layered2BlendAgain<P : IEnvLayered2Program>(D4Interpolants i, float4 mask)
{
    float2 uv = P.maskUv(i);
    float strokes = d4Sample(tex159, uv * mat(LayeredPaintstrokesTiling)).x;
    float edgeCurve = saturate((mask.x - 0.5) * 2.0);
    float distortedV = mat(EnvStaticUsePaintstrokesDistortion) > 0.5
                           ? edgeCurve * edgeCurve * ((strokes * 2.0 - 1.0) * mat(LayeredPaintstrokesDistortion)) *
                                     (3.0 - edgeCurve * 2.0) + uv.y
                           : uv.y;
    float3 baseNormal = d4UnpackNormal(d4Sample(normal, float2(uv.x, distortedV)).xy);
    float2 uv2 = P.tile(P.layer2Uv(i, mat(LayeredTileableUvSwitchLayer2)), float2(mat(Layer2UScale), mat(Layer2VScale)),
                        mat(LayeredTiling2), i);
    float height2 = d4Sample(tex13, uv2).w * mat(LayeredDirectionalHeightIntensity2);
    float facing2 = saturate(saturate(exp2(log2(saturate(
        (saturate(dot(mat(LayeredDirectionalVector2).xyz, d4ViewToWorld(d4TangentToView(baseNormal, i)))) +
         mat(LayeredDirectionalBias2)) * 2.0)))));
    float mask1B = mat(EnvDirectionalBlendMask1BInfluence) *
                       ((mask.z - 1.0) + floor(mat(EnvDirectionalBlendMask1BInvert)) * (mask.z * -2.0 + 1.0)) + 1.0;
    return saturate(saturate(facing2 - saturate(mat(LayeredDirectionalHeightInvert2) * (height2 * -2.0 + 1.0) + height2)) *
                    mat(LayeredDirectionalPower2)) * mask1B;
}

/// A velvet sheen over the two layers, as EnvLayered1Fuzzy's but its tint
/// spelt from the colour's own difference; metal (the layers' with the edges')
/// keeps its colour, and the occlusion is the mask's alone.
public struct EnvLayered2Fuzzy : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        typealias P = Layered2FuzzyProgram;
        float3 c;
        D4Surface s = d4EnvLayered2Tinted<P, Layered2Standard>(i, c);
        float4 mask = d4Sample(tex108, P.maskUv(i));
        float blend = d4Layered2BlendAgain<P>(i, mask);
        float2 uv1 = P.tile(P.layer1Uv(i, mat(LayeredTileableUvSwitch)), float2(mat(Layer1UScale), mat(Layer1VScale)),
                            mat(LayeredTiling1), i);
        float metalness = saturate((mask.x < mat(LayeredEdgeMetalnessThreshold) ? 0.0 : 1.0) +
                               (1.0 - mat(EnvMetalnessMaskLayer2) * blend) *
                                   (mat(EnvUseMetalnessTexture) > 0.5 ? d4Sample(metal, uv1).x : mat(Metalness)));

        float ndv = dot(normalize(-i.viewPosition()), d4TangentToView(s.normal, i));
        float facing = lerp(ndv, 1.0, mat(EnvFuzzyShadingDirectionalInfluence));
        float rim = pow(1.0 - saturate(facing), mat(EnvFuzzyShadingPower));
        float3 coreShift = (mat(EnvFuzzyShadingCoreColor).xyz - c) * mat(EnvFuzzyShadingCoreEffect);
        float3 edgeShift = (mat(EnvFuzzyShadingEdgeColor).xyz - c) * mat(EnvFuzzyShadingEdgeEffect);
        float3 lit = c * (rim * mat(EnvFuzzyShadingEdgeEffect) + (1.0 - mat(EnvFuzzyShadingCoreEffect) * facing));
        float3 color = (((c - lit) + coreShift) + (edgeShift - coreShift) * rim) * mat(EnvColorOverrideInfluence) + lit;
        color = saturate(lerp(color, c, metalness) * mat(EnvAlbedoBrightness));
        s.albedo = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
        s.ao = mask.y;
        return s;
    }
};

/// `prop_def_gbuff_layered_2_directional_blend_vertAnim_vat_rigid_body_dynamic_dissolve`:
/// EnvLayered2Vat's sets moved to TEXCOORD9 and up (the dissolve's position
/// and sphere take 7 and 8).
public struct Layered2VatDissolveProgram : IEnvLayered2Program
{
    public static float2 maskUv(D4Interpolants i) { return i.texcoord9().xy; }
    public static float2 layer1Uv(D4Interpolants i, float which) { return d4LayerUv(which, i.texcoord13().zw, i.texcoord14().xy); }
    public static float2 layer2Uv(D4Interpolants i, float which) { return d4LayerUv(which, i.texcoord14().zw, i.texcoord15().zw); }
    public static float2 dyeMaskUv(D4Interpolants i) { return i.texcoord15().xy; }
    public static float2 hsvMaskUv(D4Interpolants i) { return float2(0.0, 0.0); }
    public static float2 tile(float2 uv, float2 scale, float tiling, D4Interpolants i) { return d4LayerTile(uv, scale, tiling); }
    [ForceInline] public static bool hsvShift() { return false; }
    [ForceInline] public static bool emission() { return true; }
    [ForceInline] public static bool worldPositionLine() { return false; }
};

/// Under the props' dissolve (its map at TEXCOORD13.xy): the edge's colour
/// laid before the brightness, its glow dithered; the occlusion capped by
/// AOBrightness, the alpha the dissolve's keep.
public struct EnvLayered2VatDissolve : ID4Graph
{
    public static D4Surface evaluate(D4Interpolants i)
    {
        float3 c;
        D4Surface s = d4EnvLayered2Tinted<Layered2VatDissolveProgram, Layered2Standard>(i, c);
        D4Dissolve d = d4Dissolve(i, i.texcoord13().xy);
        D4Surface edged = s;
        edged.albedo = c;
        edged.emission = 0.0;
        d4DissolveEdge(edged, d);
        float3 color = saturate(edged.albedo * mat(EnvAlbedoBrightness));
        s.albedo = lerp(color, saturate(d4LumaRec709(color)), mat(EnvDoHelltideMods) * d4HelltideDesaturation());
        s.emission = d4DitheredGlow(edged.emission, d4DitherThreshold(i.position().xy));
        s.ao = min(s.ao, mat(AOBrightness));
        s.alpha = d.value < d.progress ? 1.0 : 0.0;
        return s;
    }
};
