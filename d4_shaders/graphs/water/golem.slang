// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `procgen_water_golem` (V5 round 4, layer 22): a body of water laid over the G-buffer. Two
// normal maps moved by the distortions (less with distance) blend toward the vertex normal,
// the scene's normals behind and the view; the scene behind, bent by them, is dimmed by a
// ramp's colour as deep as the vertex animation's wave; foam rides the bounds' cylinder. The
// monster's hit flash, wetness, frost, death darkening, highlight and rim colour finish it.
// It glows not; its normal stays in the tangent frame; a dithered soft edge is its w lanes.

#include "prelude.slangh"
__include "graphs/water/ice_parallax";
__include "graphs/water/igc_distorted";

namespace diablo4::golem
{
/// The water's colour ramp, by its facing and its thinness [inferred: tex11, the emissive
/// colour's slot, here through the refraction copy's sampler].
public property Texture2D<float4> depthRampMap { get { return tex11; } }
/// The foam wrapped around the bounds [inferred: tex202].
public property Texture2D<float4> foamMap { get { return tex202; } }

/// The second normal map's detail over the first: its texel to -4..4, its z by four.
static const float kDetailGain = 4.0;
/// How far the scene's normals lean to the blended normal.
static const float kSceneNormalShare = 0.4;
/// The ramp's u: the facing (to the first power) by 0.9 over 0.1.
static const float kFacingRange = 0.9;
static const float kFacingFloor = 0.1;
/// The vertex normal takes over from five units away, all of it forty units further.
static const float kNearStart = -5.0;
static const float kNearScale = 0.025;
/// The facing power the view's lean takes.
static const float kGlareFresnelPower = 0.5;
/// The wave's crest power, and how thick the water is by it (ten units, twice at the crest).
static const float kCrestPower = 5.0;
static const float kThickness = 10.0;
/// The still noise's tiling over the view-turned position, and the deep colour's power on it.
static const float kStillTiling = 0.3;
static const float kDeepPower = 3.0;
static const float3 kDeepColor = float3(0.058187, 0.271577, 0.180144);
/// How much brighter the water is up the bounds.
static const float kRaisedValue = 1.5;
/// The foam's parallax depth (less as the water faces the eye), its sheen's range by the
/// crest, its powers and its gain.
static const float kFoamDepth = 0.04;
static const float kFoamDepthFall = 0.089999996;
static const float kFoamLow = 0.2;
static const float kFoamHigh = 0.6;
static const float kFoamEdgePower = 1.5;
static const float kFoamPower = 0.3;
static const float kFoamSheenPower = 1.2;
static const float kFoamGain = 3.0;
/// The body's share over the scene behind, from 0.6 to all of it at the crest.
static const float kShadeFloor = 0.6;
/// The foam's roughness at least.
static const float kFoamRoughness = 0.25;
/// What the alpha rises to up the bounds, where the material blends by them.
static const float kBoxFade = 1.5;
/// RT2.y's surface bits, no metal [inferred: 31/255].
static const float kSurfaceBits = 0.12156863;
} // namespace diablo4::golem

/// The golem's sets (graphs/vertex/water_golem.slang): its surface uv (TEXCOORD12.xy), the
/// emissive map's (13.zw), the emissive colour's (15.zw); the vertex values (16: x the foam's
/// edge, y the lean to the vertex normal, z how thin the water is) [inferred], the frost's vertex
/// mask (11.z), the vertex fresnel the edge's alpha takes (17.x).
struct GolemSurfaceLayout
{
    float2 surface, emissiveMask, emissiveColor;
    float4 held;
    float frostMask, edge;

    __init(Interpolants i)
    {
        surface = i.texcoord12().xy;
        emissiveMask = i.texcoord13().zw;
        emissiveColor = i.texcoord15().zw;
        held = i.texcoord16();
        frostMask = i.texcoord11().z;
        edge = i.texcoord17().x;
    }
};

/// The water golem.
public struct WaterGolem : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        GolemSurfaceLayout uv = GolemSurfaceLayout(i);
        actor::Pixel px = actor::Pixel(i);
        float4 objectPos = px.objectPos;
        float3 geom = px.geomNormal;
        float viewZ = px.viewPos.z;
        float4 held = uv.held;

        // The distortions on the material's choice of UV, less with the depth.
        float uvType = mat(ChrGlobalUVType);
        float2 uvGlobal = uvType == LayerUv.First ? px.uv0.xy : uvType == LayerUv.Second ? px.uv0.zw :
                          uvType == LayerUv.BoundsCylinder ? actor::boundsCylinderUv(objectPos) : px.uv0.xy;
        float2 bend2 = toSigned(sampleMapWith(actor::distortion2Map, uvNoiseSampler, matTexTransform(24, uvGlobal)).xy);
        float2 bend1 = toSigned(sampleMapWith(actor::distortionMap, uvNoiseSampler, matTexTransform(16, uvGlobal)).xy);
        float depth = -viewZ;
        float strength = mat(UVDistortionGlobalStrength);
        float2 shift2 = float2(((mat(UVDistortion2UStrength) * bend2.x) * strength) / depth,
                               ((mat(UVDistortion2VStrength) * bend2.y) * strength) / depth);
        float2 shift1 = float2(((mat(UVDistortion1UStrength) * bend1.x) * strength) / depth,
                               ((mat(UVDistortion1VStrength) * bend1.y) * strength) / depth);

        // The normals: the second map toward the vertex normal, overwritten by it; the first
        // overwritten by the second's detail; the two laid together.
        float2 uvSurface = uv.surface;
        float2 lowerRaw = sampleMap(vfx::detailNormalMap, shift2 + uvSurface).xy;
        float3 lower = unpackNormal(lowerRaw);
        float3 upper = unpackNormal(sampleMap(vfx::normalMap, shift1 + uvSurface).xy);
        float3 blendA = normalize(water::overwritten(lerp(mul(lower, px.tbn), geom, held.y), geom));
        float3 detail = float3(lowerRaw * (golem::kDetailGain * 2.0) - golem::kDetailGain, lower.z * golem::kDetailGain);
        float3 blendB = normalize(water::overwritten(upper, detail));
        float3 laid = normalize(normalize(water::laidNormals(upper, lower)));

        // The scene behind at the uv the laid normal bends, and its normals there.
        float2 bent = water::refractedUv(water::screenUv(i), mul(laid, px.tbn), viewZ);
        float3 behind = water::refracted(bent);
        float3 sceneNormal = normalize(pass131.Sample(passSampler3, bent).xyz);

        // The surface normal: the scene's toward the second blend, toward the view where the
        // first blend's fresnel and the player's distance on screen say, then toward the first
        // map (the vertex normal far off) as the water faces the eye and is thin.
        float3 upperView = lerp(mul(upper, px.tbn), geom, held.y);
        float thin = 1.0 - held.z;
        float facing = exp2(log2(1.0 - dot(px.viewVec, normalize(upperView))));
        float rampU = facing * golem::kFacingRange + golem::kFacingFloor;
        float near = saturate((golem::kNearStart - viewZ) * golem::kNearScale);
        float2 toPlayer = scene::playerScreenPosition() - water::screenUv(i);
        float glare = clamp((powExp2(1.0 - dot(px.viewVec, normalize(blendA)), golem::kGlareFresnelPower) * held.z) *
                                sqrt(toPlayer.x * toPlayer.x + toPlayer.y * toPlayer.y),
                            0.0, 1.0);
        float3 toScene = lerp(sceneNormal, lerp(mul(blendB, px.tbn), geom, held.y), golem::kSceneNormalShare);
        float3 golemNormal = lerp(lerp(toScene, px.viewDir, glare), lerp(upperView, geom, near), rampU * thin);
        actor::HitFlash hit = px.hit(mul(golemNormal, px.tbn));

        // The vertex animation's wave, on its noise's UV.
        float source = mat(VertAnimNoiseSource);
        float2 cyl = actor::boundsCylinderUv(objectPos);
        float2 waveUv = mad(px.uv0.zw, float(source == NoiseUv.Second),
                            mad(cyl, float(source == NoiseUv.BoundsCylinder), float(source == NoiseUv.First) * px.uv0.xy));
        float wave = saturate((sampleMapWith(vertex::noise4Map, uvNoiseSampler, matTexTransform(8, waveUv)).x *
                               mat(VertAnimNoiseContrastFactor)) *
                              sampleMapWith(vertex::noise3Map, uvNoiseSampler, matTexTransform(4, waveUv)).x);
        float crest = clamp(powExp2(wave, golem::kCrestPower), 0.0, 1.0);
        float still = vertex::noise4Map.SampleGrad(d4Sampler0, mul((float3x3)scene::view(), objectPos.xyz).xy *
                                                                   golem::kStillTiling,
                                                   float2(0.0, 0.0), float2(0.0, 0.0)).x;

        // The water's colour: the ramp toward the deep colour, brighter up the bounds; the scene
        // behind through it, as thick as the wave allows.
        float3 tint = sampleMapWith(golem::depthRampMap, passSampler3,
                                    float2(rampU, powExp2(thin, golem::kGlareFresnelPower))).xyz;
        float3 hue = lerp(tint, golem::kDeepColor, powExp2(still, golem::kDeepPower));
        float3 hsv = rgbToHsv(hue);
        float3 body = lerp(hue, hsvToRgb(float3(hsv.x, hsv.y, hsv.z * golem::kRaisedValue)),
                           actor::boundsAt(objectPos, 2));
        float thickness = min(held.z, clamp(wave, 0.0, 1.0) * golem::kThickness + golem::kThickness);
        float3 through = water::absorbedThrough(tint, thickness) * behind;

        // The foam: two maps around the bounds' cylinder pushed along the view, off the bounds'
        // sides (the blood's edge), its edge where the vertex value passes the first map.
        float3 tanView = tangentView(-px.viewPos, i);
        float invLenView = rsqrt(dot(tanView, tanView));
        float foamDepth = golem::kFoamDepth - facing * golem::kFoamDepthFall;
        float2 foamUv = float2((foamDepth * tanView.x) * invLenView + cyl.x, cyl.y - (foamDepth * tanView.y) * invLenView) *
                        2.0;
        float2 grad = float2(seamlessTurns(cyl.x), cyl.y);
        float foamA = golem::foamMap.SampleGrad(d4Sampler0, matTexTransformShifted(20, foamUv, shift1), ddxCoarse(grad),
                                                ddyCoarse(grad)).x;
        float foamB = actor::emissiveTextureMap.SampleGrad(d4Sampler0, matTexTransformShifted(12, foamUv, foamUv),
                                                           ddxCoarse(grad), ddyCoarse(grad)).x;
        float bu = actor::boundsAt(objectPos, 0), bv = actor::boundsAt(objectPos, 1);
        float sides = 1.0 - smoothCurve(saturate((sin(bu * actor::kBloodEdgePi) * sin(bv * actor::kBloodEdgePi) -
                                                  actor::kBloodEdgeStart) * actor::kBloodEdgeScale));
        // The maps' power 1 is the graph's, kept as its exp2(log2()).
        float sheen = powExp2(lerp(golem::kFoamLow, golem::kFoamHigh, crest) * still, golem::kFoamSheenPower) *
                      (powExp2(foamB, 1.0) + powExp2(foamA, 1.0));
        float foam = ((saturate(powExp2(held.x, golem::kFoamEdgePower) - powExp2(foamA, golem::kFoamPower)) + sheen) *
                      golem::kFoamGain) * sides;
        float3 surface = (through + foam) + (body - through) * lerp(golem::kShadeFloor, 1.0, crest);

        // The emissive colour by the fresnel-weighted map, less where the vertex leans.
        float emMap = sampleMap(actor::emissiveTextureMap, uv.emissiveMask).x;
        float emWeight = invertBy(actor::fresnel(px.gDotV, mat(FresnelDoubleSided), mat(FresnelPowerEmissive),
                                                 mat(FresnelSlopeEmissive)), mat(FresnelInverseEmissive)) *
                         (emMap - emMap * held.y);
        float3 color = hit.over(lerp(surface, actor::emissiveColor(objectPos, uv.emissiveColor, D4_MATTEX_EMISSIVE),
                                     emWeight));
        if (matOn(UseVertexColor))
            color = color * (mat(VertexColorInfluence) * (i.color0().xyz - 1.0) + 1.0);
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        actor::Frost frost = actor::Frost(actor::surfaceState().y *
                                          actor::frostCover(uv.frostMask, 0.0, objectPos, px.uv0.xy));
        float3 frostNormal = frost.normal(golemNormal, objectPos);
        float death = actor::deathDarken(mat(DeathDarkenDuration), actor::bloodiness());
        color = actor::darkenAndHighlight(frost.albedo(color * wet.darkening(0.0)), death, actor::highlight(px.gDotV));
        float height = actor::boundsHeight(objectPos);
        float rim = actor::rimShape(normalize(mul(frostNormal, px.tbn)), height);

        // The soft edge, rising up the bounds where the material asks, toward the edge's alpha.
        float soft = forward::softFade(forward::depthGap(viewZ, i.position().xy), mat(AlphaSoftDist));
        float fade = ((golem::kBoxFade - soft) * actor::boundsAt(objectPos, 2)) * mat(WaterGolenEnableBBoxBasedAlphaBlend) +
                     soft;
        fade = lerp(fade, mat(WaterGolemEdgeAlpha) * fade, uv.edge);

        Surface s;
        s.albedo = lerp(color, actor::overrideColor().xyz, actor::rimOverrideWeight(rim, height));
        s.roughness = frost.roughness(max(foamB + foamA, golem::kFoamRoughness) * wet.smoothing(0.0));
        s.metal = golem::kSurfaceBits;
        s.ao = 1.0;
        s.normal = frostNormal;
        s.emission = 0.0;
        s.coverage = 1.0;
        s.alpha = saturate(fade) * i.color1().x >= ditherThreshold(i.position().xy) ? 1.0 : 0.0;
        return s;
    }
};
