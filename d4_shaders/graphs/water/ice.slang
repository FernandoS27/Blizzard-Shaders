// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The ice drawn with the water (V5 round 4, layer 18): `prop_def_gwatr_ice`, `scene_def_gwatr_ice`
// (and their `_regularUV` forms) and `prop_def_gwatr_ice_vertAnim_vat_rigid_body_dynamic`. Where
// the ice meets the scene behind it, the terrain's virtual texture shows through its normal; a
// noise scrolls over it, pushed along the view by a height (the shadow's shade and its curve) and
// lights its glow; a colour lies a mapped depth under the surface, read along the view's reflection
// off that depth; the water's share of it is the scene behind, bent by the normal map.

#include "prelude.slangh"
__include "graphs/env/scene/shadow";
__include "graphs/env/scene/vtex";

namespace diablo4::water
{
/// The ice's maps [inferred]: the flow's height, which pushes its noise along the view, and the
/// noise; how deep the colour lies (and how far the depth bends the view); the colour seen at that
/// depth; and the water's share, which also masks the glow and takes EnvRoughness.
public property Texture2D<float4> iceFlowHeightMap { get { return tex99; } }
public property Texture2D<float4> iceFlowNoiseMap { get { return tex100; } }
public property Texture2D<float4> iceDepthMap { get { return tex10; } }
public property Texture2D<float4> iceDepthColorMap { get { return tex13; } }
public property Texture2D<float4> iceWaterMap { get { return tex108; } }

/// How fast the ice nears the scene behind it (the virtual texture's share): its depth gap's
/// power, at twice the gap.
static const float kIceNearPower = 0.15;
/// The flag bits the ice writes under its metal away from the scene behind it [inferred].
static const float kIceSurfaceBits = 0.33;

/// The fresnel the ice's glow and its depth colour ride: the view on the normal map's normal,
/// both sides where FresnelDoubleSided (env::mapFresnel's, on another normal).
float iceFresnel(float3 tangentNormal, Interpolants i)
{
    float3 view = normalize(-i.viewPosition());
    float nDotV = dot(normalize(view), normalize(tangentToView(tangentNormal, i)));
    float doubleSided = matOff(FresnelDoubleSided) ? 0.0 : 1.0;
    return saturate(powExp2((1.0 - nDotV) - (abs(nDotV) - nDotV) * doubleSided, mat(FresnelPower)) * mat(FresnelSlope));
}

/// The flow's value, 0..1: the noise at the flow's UV pushed along the view by the height, plus
/// the noise scrolled, through the shadow's contrast curve.
float iceFlow(float2 uv, Interpolants i)
{
    float now = scene::time();
    float heightScroll = now * (mat(FlowSpeed) * -env::kShadeHeightScroll);
    float noiseScroll = (mat(FlowSpeed) * -env::kShadeScroll) * now;
    float lift = (sampleMap(iceFlowHeightMap, float2(heightScroll + uv.x, uv.y)).x - 0.5) * 0.5;
    float3 tanView = tangentView(-i.viewPosition(), i);
    float invLen = rsqrt(dot(tanView, tanView));
    float2 pushed = float2((lift * tanView.x) * invLen + uv.x, (uv.y + heightScroll) - (lift * tanView.y) * invLen);
    float flow = sampleMap(iceFlowNoiseMap, pushed).x + sampleMap(iceFlowNoiseMap, float2(noiseScroll + uv.x, uv.y)).x;
    return flow >= 0.5 ? (toSigned(flow) / (flow * env::kShadeHighSlope + env::kShadeHighBase)) * 0.5 + 0.5
                       : ((flow * 2.0) / (env::kShadeLowBase - flow * env::kShadeLowSlope)) * 0.5;
}

/// The UV the depth colour is read at: @p uv moved along the eye's ray (from the effects' eye,
/// in tangent space) reflected off the depth's normal, as far as the depth reaches, in texels of
/// the depth map.
float2 iceDepthUv(float2 uv, float depth, Interpolants i)
{
    float4x4 toWorld = scene::inverseView();
    float3 camera = float3(toWorld[0].w, toWorld[1].w, toWorld[2].w);
    float3 ray = viewToTangent(mul((float3x3)scene::view(), (camera - scene::vfxEyePosition()) + viewToWorld(i.viewPosition())), i);
    float3x3 frame = i.tangentFrame();
    float3 axis = float3(mat(EnvDepthDistortion) * frame[0].z, frame[1].z * mat(EnvDepthDistortion), frame[2].z);
    float3 mirrored = reflect(ray, float3(axis.xy * depth, depth * (axis.z - 1.0) + 1.0));
    uint width, height, levels;
    iceDepthMap.GetDimensions(0, width, height, levels);
    float reach = (mat(EnvParallaxMaxDepth) * depth) / abs(mirrored.z);
    return float2(((1.0 / width) * mirrored.x) * reach + uv.x, uv.y - ((1.0 / height) * mirrored.y) * reach);
}
} // namespace diablo4::water

/// Where an ice program's vertex half put its UVs: uv0, the maps' (albedo, normal, roughness, metal,
/// the water), the depth's, the depth colour's, the dye's mask and the occlusion's other two sets.
/// The object position rides TEXCOORD7 in every form.
public interface IWaterIceUvs
{
    static float2 uv0(Interpolants i);
    static float2 maps(Interpolants i);
    static float2 depth(Interpolants i);
    static float2 depthColor(Interpolants i);
    static float2 dyeMask(Interpolants i);
    static float2 aoThird(Interpolants i);
    static float2 aoSecond(Interpolants i);
}

/// The props' and scenes': sets on TEXCOORD9 to 11.
public struct WaterIceAt9Uvs : IWaterIceUvs
{
    public static float2 uv0(Interpolants i) { return i.texcoord8().xy; }
    public static float2 maps(Interpolants i) { return i.texcoord9().xy; }
    public static float2 depth(Interpolants i) { return i.texcoord9().zw; }
    public static float2 depthColor(Interpolants i) { return i.texcoord11().xy; }
    public static float2 dyeMask(Interpolants i) { return i.texcoord11().zw; }
    public static float2 aoThird(Interpolants i) { return i.texcoord10().zw; }
    public static float2 aoSecond(Interpolants i) { return i.texcoord10().xy; }
};

/// The rigid VAT's: sets on TEXCOORD12 to 14, past its raw sets.
public struct WaterIceAt12Uvs : IWaterIceUvs
{
    public static float2 uv0(Interpolants i) { return i.texcoord8().xy; }
    public static float2 maps(Interpolants i) { return i.texcoord12().xy; }
    public static float2 depth(Interpolants i) { return i.texcoord13().zw; }
    public static float2 depthColor(Interpolants i) { return i.texcoord14().zw; }
    public static float2 dyeMask(Interpolants i) { return i.texcoord14().xy; }
    public static float2 aoThird(Interpolants i) { return i.texcoord13().xy; }
    public static float2 aoSecond(Interpolants i) { return i.texcoord12().zw; }
};

/// Whether an ice program takes the props' hit flash.
public interface IWaterIceHit
{
    static void apply(inout Surface s, float3 viewNormal, Interpolants i);
}

/// The scenes': none.
public struct WaterIceUnhit : IWaterIceHit
{
    public static void apply(inout Surface s, float3 viewNormal, Interpolants i) {}
};

/// The props': its rim on the normal passed through the tangent frame twice.
public struct WaterIceHit : IWaterIceHit
{
    public static void apply(inout Surface s, float3 viewNormal, Interpolants i)
    {
        env::propHitFlashWith(s, tangentToView(viewNormal, i), i);
    }
};

/// Which of the depth colour map's channels an ice program reads.
public interface IWaterIceDepthColor
{
    static float3 channels(float4 texel);
}

/// Its colour.
public struct WaterIceDepthRgb : IWaterIceDepthColor
{
    public static float3 channels(float4 texel) { return texel.rgb; }
};

/// Its red alone, as grey (the forms with the switch the slots' flag 16 marks).
public struct WaterIceDepthGrey : IWaterIceDepthColor
{
    public static float3 channels(float4 texel) { return texel.rrr; }
};

/// The ice. Its flow's UV goes around the bounds' z (the shadow's top) or, where Noise4UVMethod
/// says, on uv0; flowspeed scrolls it. Near the scene behind (the depth gap's power), the normal,
/// the roughness and the flag bits take the virtual texture's (the normal only where the draw has
/// none). The water's share (its map) is the scene behind, bent by the normal map scaled by
/// EnvNormalIntensityForWaterAlbedo, toward the depth colour as the fresnel says, tinted by
/// TranslucencyColor; it also takes EnvRoughness and masks the glow (EnvEmissiveInner to Outer
/// by the fresnel and its radial mask, and the flow's pan by day and night). Coverage: the fade
/// dithered, and the soft edge (AlphaSoftDist) against the same noise.
public struct WaterIce<L : IWaterIceUvs, H : IWaterIceHit, C : IWaterIceDepthColor> : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        float3 inBounds = boundsUvw(ObjectLayout.objectPos(i).xyz);
        float2 around = float2(angleTurns(toSigned(inBounds.y), toSigned(inBounds.x)), 1.0 - inBounds.z);
        float2 flowUv = mat(Noise4UVMethod) == NoiseUv.First ? L.uv0(i) : around;
        float2 mapsUv = L.maps(i);

        float nearness = powExp2(saturate(forward::depthGap(i.viewPosition().z, i.position().xy) * 2.0), water::kIceNearPower);
        env::VirtualMips m = env::virtualMips(i);
        float3 vtexNormal = viewToTangent(mul((float3x3)scene::view(), env::cacheNormal(lerp(m.fine.normal(), m.coarse.normal(), m.blend))), i);
        float3 mapNormal = unpackNormal(sampleMap(normal, mapsUv).xy);
        float3 viewNormal = tangentToView(lerp(vtexNormal, mapNormal, nearness * (1.0 - appearance::virtualTexture().w)), i);

        float curve = water::iceFlow(flowUv, i);
        float depth = sampleMap(water::iceDepthMap, L.depth(i)).x;
        float3 depthColor = saturate(powExp2(C.channels(sampleMap(water::iceDepthColorMap, water::iceDepthUv(L.depthColor(i), depth, i))),
                                             mat(EnvParallaxedColorPower)));

        float fresnel = water::iceFresnel(mapNormal, i);
        float radial = powExp2(1.0 - saturate(dot(normalize(-i.viewPosition()), i.viewNormal())), mat(EnvRadialNormalMaskPower));
        float rim = lerp(fresnel, radial, mat(EnvRadialNormalMaskInfluence));

        float k = mat(EnvNormalIntensityForWaterAlbedo);
        float3 waterNormal = float3(k * mapNormal.x, k * mapNormal.y, k * (mapNormal.z - 1.0) + 1.0);
        float2 sceneUv = water::refractedUv(water::screenUv(i), tangentToView(waterNormal, i), i.viewPosition().z);
        float through = saturate(powExp2(fresnel, mat(EnvRefractionFresnelPower)) + mat(EnvRefractionInfluenceBias));
        float3 behind = lerp(water::refracted(sceneUv), depthColor, through);

        float share = sampleMap(water::iceWaterMap, mapsUv).x;
        float4 base = sampleMap(albedo, mapsUv);
        float glow = mat(EmissiveMultiplier) * lerp(mat(EnvEmissiveInner), mat(EnvEmissiveOuter), rim) +
                     lerp(mat(EmissiveFlowMultiplierNight), mat(EmissivePanIntensity), scene::daylight()) * (1.0 - curve);
        float rough = lerp(lerp(m.fine.roughMetal().x, m.coarse.roughMetal().x, m.blend), sampleMap(roughness, mapsUv).x, nearness);
        float bits = lerp(lerp(m.fine.flagsAo().x, m.coarse.flagsAo().x, m.blend), water::kIceSurfaceBits, nearness);
        float threshold = ditherThreshold(i.position().xy);
        float soft = forward::softFade(forward::depthGap(i.viewPosition().z, i.position().xy), mat(AlphaSoftDist));
        float kept = soft < ditherNoise(i.position().xy) ? 0.0 : 1.0;

        Surface s;
        s.albedo = lerp(env::dyedAlbedo(base.rgb, L.dyeMask(i), i), mat(TranslucencyColor).xyz * behind, share);
        s.roughness = lerp(rough, mat(EnvRoughness), saturate(share - mat(EnvRoughnessTextureBias)));
        s.metal = gbuffer::encodeMetalOver(sampleMap(metal, mapsUv).x, bits);
        s.ao = sampleMap(ao, env::occlusionUv(mapsUv, L.aoThird(i), L.aoSecond(i))).x;
        s.normal = viewNormal;
        s.emission = (saturate(scene::sunStrength() * mat(EmissiveMultiplierNight)) * glow) * share;
        s.coverage = ditherVisible(i, threshold) * kept;
        s.alpha = 1.0;
        H.apply(s, viewNormal, i);
        return s;
    }
};
