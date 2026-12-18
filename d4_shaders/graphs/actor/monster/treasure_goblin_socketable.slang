// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// `treasure_goblin_socketable` (V5 round 4, layer 22), laid over the G-buffer: the item
// crystal's normal (half over the base) and highlight, a ramp read by the crystal's fresnel in
// quarters, then the monster's finish (the emissive colour, blood, the rim's override colour,
// the hit flash, wetness, frost, the highlight) and the override colour again on the final
// normal's rim. The w lanes hold the fresnel's quarter.

#include "prelude.slangh"

namespace diablo4::goblin
{
/// The socket's colour ramp, read at the fresnel's quarter [inferred: tex43].
public property Texture2D<float4> socketRampMap { get { return tex43; } }

/// The crystal map's CBMatTex row.
static const uint kSocketCrystalRow = 4u;
/// How many steps the fresnel is cut to, where the ramp reads each, and the w lanes' value: a
/// sixteenth a step over three quarters.
static const float kSocketSteps = 4.0;
static const float kSocketRampStep = 0.25;
static const float kSocketAlphaStep = 0.0625;
static const float kSocketAlphaBase = 0.75;
/// The ramp colour's saturation kept.
static const float kSocketSaturation = 0.75;
} // namespace diablo4::goblin

/// The socketable's sets: uv0 (TEXCOORD8, the crystal's and the roughness's), the vertex mask
/// (10.z, the frost's), the metal's (11), the AO's and the emissive map's (12), the normal's and
/// the emissive colour's (13).
struct GoblinSocketableUvs
{
    float2 metal, ao, emissive, normal, emissiveColor;
    float vertexMask;

    __init(Interpolants i)
    {
        metal = i.texcoord11().xy;
        split(i.texcoord12(), ao, emissive);
        split(i.texcoord13(), normal, emissiveColor);
        vertexMask = i.texcoord10().z;
    }
};

/// The crystal (its map pushed along the view by the bump height) over the base normal, its
/// fresnel lighting the item crystal's sun highlight and bonus, its quarters picking the ramp's
/// colour; the half of it over the base takes the hit flash and the first rim, the frost bends it.
public struct GoblinSocketable : IViewGraph
{
    public static Surface evaluate(Interpolants i)
    {
        GoblinSocketableUvs uv = GoblinSocketableUvs(i);
        actor::Pixel px = actor::Pixel(i);

        float3 tanView = tangentView(-px.viewPos, px.geomNormal, i.viewTangent());
        float invLenView = rsqrt(dot(tanView, tanView));
        float bump = mat(BumpHeight) - 0.5;
        float2 uvBump = float2(px.uv0.x + ((tanView.x * kCrystalParallaxDepth) * bump) * invLenView,
                               px.uv0.y - ((bump * kCrystalParallaxDepth) * tanView.y) * invLenView);
        float2 crystalXy =
            toSigned(sampleMap(actor::crystalNormalMap, matTexTransform(goblin::kSocketCrystalRow, uvBump)).xy);
        float2 baseXy = toSigned(sampleMap(normal, uv.normal).xy);
        float crystalZ = normalZ(crystalXy);
        float3 base = float3(baseXy, normalZ(baseXy));
        float crystalStrength = mat(CrystalNormalIntensity);
        float3 sum = float3(base.x + crystalXy.x * crystalStrength, base.y + crystalXy.y * crystalStrength,
                            ((crystalZ - 1.0) * crystalStrength + 1.0) + base.z);
        float3 crystal = rsqrt(dot(sum, sum)) * sum;
        float3 half = lerp(base, crystal, 0.5);
        float3 viewHalf = mul(half, px.tbn);

        // The item crystal's sun highlight and bonus fresnel.
        float fresnel = actor::fresnel(dot(px.viewVec, normalize(mul(crystal, px.tbn))), mat(FresnelDoubleSided),
                                       mat(FresnelPower), mat(FresnelSlope));
        float facing = dot(normalize(scene::sunDirection() + px.viewDir), crystal);
        float sun = saturate(scene::sunStrength() * 0.5 - 1.0);
        float sunFade = (smoothCurve(sun) - 1.0) * mat(EnvHighlightAlphaSunInfluence) + 1.0;
        float bonus = invertBy(fresnel, asSwitch(mat(FresnelInverse))) < mat(EnvBonusFresnelSize) ? 0.0 : 1.0;
        float env =
            ((mat(EnvEmissiveInner) + (mat(EnvHighlightMultiplier) * (facing < mat(EnvHighlightSize) ? 0.0 : 1.0)) *
                                          sunFade) +
             (mat(EnvEmissiveOuter) - mat(EnvEmissiveInner)) * fresnel) +
            mat(EnvBonusFresnelMult) * bonus;

        float step = floor(fresnel * goblin::kSocketSteps);
        float3 ramp = rgbToHsv(sampleMap(goblin::socketRampMap, float2(step, step) * goblin::kSocketRampStep).xyz);
        float3 color = hsvToRgb(float3(ramp.x, ramp.y * goblin::kSocketSaturation, ramp.z));

        actor::Emissive em = actor::Emissive(env, px, uv.emissive, uv.emissiveColor);
        actor::Blood blood = px.blood();
        actor::HitFlash hit = px.hit(viewHalf);
        float metalMap = sampleMap(metal, uv.metal).x;
        float metalness = metalMap - metalMap * blood.cover;
        actor::Rim rim = actor::Rim(px.glow(viewHalf));
        actor::Wetness wet = actor::Wetness(actor::WetResponse.Hero);
        float ao = sampleMap(ao, uv.ao).x;
        actor::Frost frost = actor::Frost(actor::surfaceState().y *
                                          actor::frostCover(uv.vertexMask, ao, px.objectPos, px.uv0.xy));
        float3 viewNormal = mul(frost.normal(half, px.objectPos), px.tbn);
        actor::Rim finalRim = actor::Rim(px.glow(viewNormal));
        float3 highlight = actor::highlight(px.gDotV);

        color = rim.over(blood.albedo(em.over(color)));
        color = frost.albedo(hit.over(color) * wet.darkening(metalness));

        Surface s;
        s.albedo = finalRim.over(actor::highlighted(color, highlight));
        s.roughness = frost.roughness(blood.roughness(sampleMap(roughness, px.uv0.xy).x) * wet.smoothing(metalness));
        s.metal = gbuffer::encodeMetal(frost.metal(metalness));
        s.ao = ao * mat(AOMultiplier);
        s.normal = viewNormal;
        s.emission = actor::emitted(highlight, (em.term() * blood.emissionScale() + rim.glow) + hit.emission()) +
                     finalRim.glow;
        s.coverage = fadeKept(i) ? 1.0 : 0.0;
        s.alpha = step * goblin::kSocketAlphaStep + goblin::kSocketAlphaBase;
        return s;
    }
};
