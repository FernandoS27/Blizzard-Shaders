// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// More of the two-layer directional blend's programs (graphs/env/layered/two_dir.slang).

#include "prelude.slangh"
__include "graphs/env/layered/world_blend";

/// `scene_def_gbuff_layered_2_directional_blend_physicalTranslucency_flutter`:
/// the wobble's sets moved up by one; the template's dither emission.
public struct Layered2FlutterProgram : IEnvLayered2Program
{
    public static Layered2Layout uvs(Interpolants i) { return Layered2Layout.flutter(i); }
};

/// The physical translucency, its colour map in TEXCOORD9.xy.
public struct EnvLayered2Flutter : ITranslucentGraph
{
    public static Surface evaluate(Interpolants i) { return env::layered2<Layered2FlutterProgram>(i); }
    public static float4 translucency(Surface s, Interpolants i) { return env::layered2Translucency(s, Layered2FlutterProgram.uvs(i).translucency); }
};

/// `scene_def_gbuff_layered_2_directional_blend_fuzzy`: the mask's set, too,
/// picked by LayeredTileableUvSwitch.
public struct Layered2FuzzyProgram : IEnvLayered2Program
{
    public static Layered2Layout uvs(Interpolants i) { return Layered2Layout.fuzzy(i); }
    public override static float2 maskUv(Layered2Layout sets)
    {
        return env::layerUv(mat(LayeredTileableUvSwitch), sets.mask, sets.maskSecond);
    }
    [ForceInline] public override static bool emission() { return false; }
};

namespace diablo4::env
{
/// layered2Tinted's blend of the second layer, spelt as it spells it.
float layered2BlendAgain<P : IEnvLayered2Program>(Interpolants i, float4 mask)
{
    Layered2Layout sets = P.uvs(i);
    float2 uv = P.maskUv(sets);
    float3 baseNormal = unpackNormal(sampleMap(normal, paintstrokeUv(uv, mask.x)).xy);
    float2 uv2 = P.tile(sets.layer2(mat(LayeredTileableUvSwitchLayer2)), float2(mat(Layer2UScale), mat(Layer2VScale)),
                        mat(LayeredTiling2), i);
    float height2 = sampleMap(env::layer2AlbedoMap, uv2).w * mat(LayeredDirectionalHeightIntensity2);
    float facing2 = layer2Facing(viewToWorld(tangentToView(baseNormal, i)));
    float mask1B = directionalMask1B(mask.z);
    return layer2Blend(facing2, height2) * mask1B;
}
} // namespace diablo4::env

/// A velvet sheen over the two layers, as EnvLayered1Fuzzy's but its tint
/// spelt from the colour's own difference; metal (the layers' with the edges')
/// keeps its colour, and the occlusion is the mask's alone.
public struct EnvLayered2Fuzzy : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        typealias P = Layered2FuzzyProgram;
        float3 c;
        Surface s = env::layered2Tinted<P, Layered2Standard>(i, c);
        Layered2Layout sets = P.uvs(i);
        float4 mask = sampleMap(env::layeredMaskMap, P.maskUv(sets));
        float blend = env::layered2BlendAgain<P>(i, mask);
        float2 uv1 = P.tile(sets.layer1(mat(LayeredTileableUvSwitch)), float2(mat(Layer1UScale), mat(Layer1VScale)),
                            mat(LayeredTiling1), i);
        float metalness = saturate((mask.x < mat(LayeredEdgeMetalnessThreshold) ? 0.0 : 1.0) +
                               (1.0 - mat(EnvMetalnessMaskLayer2) * blend) *
                                   (matOn(EnvUseMetalnessTexture) ? sampleMap(metal, uv1).x : mat(Metalness)));

        float ndv = dot(normalize(-i.viewPosition()), tangentToView(s.normal, i));
        float facing = lerp(ndv, 1.0, mat(EnvFuzzyShadingDirectionalInfluence));
        float rim = pow(1.0 - saturate(facing), mat(EnvFuzzyShadingPower));
        float3 coreShift = (mat(EnvFuzzyShadingCoreColor).xyz - c) * mat(EnvFuzzyShadingCoreEffect);
        float3 edgeShift = (mat(EnvFuzzyShadingEdgeColor).xyz - c) * mat(EnvFuzzyShadingEdgeEffect);
        float3 lit = c * (rim * mat(EnvFuzzyShadingEdgeEffect) + (1.0 - mat(EnvFuzzyShadingCoreEffect) * facing));
        float3 color = (((c - lit) + coreShift) + (edgeShift - coreShift) * rim) * mat(EnvColorOverrideInfluence) + lit;
        color = saturate(lerp(color, c, metalness) * mat(EnvAlbedoBrightness));
        s.albedo = helltideDesaturate(color);
        s.ao = mask.y;
        return s;
    }
};

/// `prop_def_gbuff_layered_2_directional_blend_vertAnim_vat_rigid_body_dynamic_dissolve`:
/// EnvLayered2Vat's sets moved to TEXCOORD9 and up (the dissolve's position
/// and sphere take 7 and 8).
public struct Layered2VatDissolveProgram : IEnvLayered2Program
{
    public static Layered2Layout uvs(Interpolants i) { return Layered2Layout.vatDissolve(i); }
};

/// Under the props' dissolve (its map at TEXCOORD13.xy): the edge's colour
/// laid before the brightness, its glow dithered; the occlusion capped by
/// AOBrightness, the alpha the dissolve's keep.
public struct EnvLayered2VatDissolve : IGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float3 c;
        Surface s = env::layered2Tinted<Layered2VatDissolveProgram, Layered2Standard>(i, c);
        env::Dissolve d = env::dissolve(i, Layered2Layout.vatDissolveUv(i));
        Surface edged = s;
        edged.albedo = c;
        edged.emission = 0.0;
        env::dissolveEdge(edged, d);
        float3 color = saturate(edged.albedo * mat(EnvAlbedoBrightness));
        s.albedo = helltideDesaturate(color);
        s.emission = ditheredGlow(edged.emission, ditherThreshold(i.position().xy));
        s.ao = min(s.ao, mat(AOBrightness));
        s.alpha = d.value < d.progress ? 1.0 : 0.0;
        return s;
    }
};
