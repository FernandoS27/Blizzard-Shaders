// SPDX-License-Identifier: BSD-3-Clause
// Copyright (c) 2026, Fernando Sahmkow
// See LICENSE in the repository root for full terms.
//
// The options of the material switches. A switch is a float the material sets to
// one of a few values; these enums name the values the graphs branch on, so a graph
// writes mat(ZSwitchUVsetsEmissive) == UvSet.Second. A value no graph tells apart
// from the switch's default is not named.

#include "prelude.slangh"

namespace diablo4
{
/// A switch against one of its options: its float against the option's value.
[ForceInline] public bool operator==<E : __EnumType>(float materialSwitch, E option) { return materialSwitch == float(int(option)); }
[ForceInline] public bool operator!=<E : __EnumType>(float materialSwitch, E option) { return materialSwitch != float(int(option)); }
[ForceInline] public bool operator> <E : __EnumType>(float materialSwitch, E option) { return materialSwitch > float(int(option)); }

/// Which of a map's UV sets it reads: the ZSwitchUVsets* switches, StandardTextureUVType
/// and a layer's set.
public enum UvSet
{
    First = 0,
    Second = 1,
    Third = 2,
}

/// Where a character layer's UV comes from: ChrGlobalUVType, ChrNoiseUVType and
/// DissolveUVMethod.
public enum LayerUv
{
    First = 0,
    BoundsCylinder = 1,
    Second = 2,
}

/// A map's UV on the mesh or around the bounds' cylinder: EmissiveColorTextureUV and
/// CustomGradientIridescentUVType.
public enum MapUv
{
    Mesh = 0,
    BoundsCylinder = 1,
}

/// FlowGemUVMethod: the gem's maps around the bounds' cylinder or on their UV sets.
public enum GemUv
{
    BoundsCylinder = 0,
    UvSets = 1,
}

/// OverrideAOUVSet: the AO map on the base colour's UV, or on the third or second set.
public enum AoUvSet
{
    Base = 0,
    Third = 1,
    Second = 2,
}

/// EmissiveColorSource: the material's colour or its colour map's.
public enum ColorSource
{
    Constant = 0,
    Texture = 1,
}

/// ZSwitchActorColorMethod and ChrColorMethod: the colour from its map or from the
/// gradient.
public enum ColorMethod
{
    Map = 0,
    Gradient = 2,
}

/// IridescentColorType: the iridescence's colour by a hue shift or from its ramp.
public enum IridescentColor
{
    Hue = 0,
    Ramp = 1,
}

/// VertexColorChannel: the vertex colour's channel a mask reads.
public enum ColorChannel
{
    Red = 0,
    Green = 1,
    Blue = 2,
}

/// ColorBlendMode: how a gradient (the backdrop) blends with the albedo.
public enum ColorBlend
{
    HardLight = 0,
    SoftLight = 1,
    Overlay = 2,
}

/// EmissiveBlendMode: how two emissive masks join.
public enum MaskBlend
{
    Add = 0,
    Multiply = 1,
}

/// FresnelEmissiveBlendMode: how the fresnel joins the emissive mask.
public enum FresnelBlend
{
    Multiply = 0,
    Add = 1,
}

/// The ZSwitch*Fresnel*Method switches: no fresnel, or the fresnel (blended, for the
/// emissive one).
public enum FresnelMethod
{
    None = 0,
    Fresnel = 2,
}

/// FresnelContributionMethods: how the fresnel weighs the emissive mask.
public enum FresnelContribution
{
    None = 0,
    Inverse = 1,
    Fresnel = 2,
}

/// DissolveAnimationMethod: a dissolve run by the appearance's age (times Speed), or
/// set by the material's own value.
public enum DissolveDriver
{
    Age = 0,
    Value = 1,
}

/// DissolveEdgeColorMode: the dissolve edge's colour, the material's or its gradient's.
public enum EdgeColor
{
    Constant = 0,
    Gradient = 1,
}

/// DirectionalDissolveSpace: a directional dissolve across the appearance's bounds or
/// across its sphere (TEXCOORD8).
public enum DissolveSpace
{
    Bounds = 0,
    Sphere = 1,
}

/// DissolveDirectionalMethods: the dissolve's direction, along its axis or down the UV.
public enum DissolveDirection
{
    None = 0,
    Axis = 1,
    UvDown = 2,
}

/// DistanceType: the distance fade's distance, in the world or on the screen.
public enum FadeDistance
{
    World = 0,
    Screen = 1,
}

/// ZSwitchActorOffsetSpace: a vertex offset already in the object's space (else turned
/// into it).
public enum OffsetSpace
{
    Object = 1,
}

/// OverrideDruidForm: the druid's form shown by its shapeshift's dissolve, or always.
public enum DruidForm
{
    Shapeshift = 0,
    Shown = 1,
}
/// VertAnimNoiseDirection: what a vertex noise pushes along.
public enum NoiseDirection
{
    Position = 0,
    Normal = 1,
    VertexColor = 2,
    Material = 3, ///< VertAnimNoiseDirectionX..Z
}

/// VertexMoveDirection: what a vertex move pushes along.
public enum MoveDirection
{
    Normal = 0,
    Tangent = 1,
    VertexColor = 2,
}

/// PivotSwingMethod: a pivot's swing angle by its own swing, its curve (with noise) or
/// its phase.
public enum PivotSwing
{
    Swing = 0,
    Curve = 1,
    Phase = 2,
}

/// VertexAnimationPushNoiseOrPushNormal: a vertex push along its noise or along the
/// model-space normal.
public enum PushDirection
{
    Noise = 0,
    Normal = 1,
}

/// NoiseUberBlendMode: how two noises' alphas join (else multiplied).
public enum NoiseBlend
{
    Add = 0,
    Subtract = 2,
    Overlay = 4,
}

/// CylindricalUVProjectionDirection: the bounds' axis a cylinder's UV wraps around (the
/// position is turned so that axis lands on z).
public enum CylinderAxis
{
    Z = 0,
    Y = 1,
    X = 2,
}

/// GradientMaskingDirection and RulerTransitionDissolveAxis: the bounds' axis a gradient
/// or a transition runs along.
public enum BoundsAxis
{
    X = 0,
    Y = 1,
    Z = 2,
}

/// RulerVeilUVSet: the veil's UV, on either set or around the bounds' cylinder.
public enum VeilUv
{
    First = 0,
    Second = 1,
    BoundsCylinder = 2,
}

/// VertAnimNoiseSource: a vertex noise's UV, around the bounds' cylinder or on a set.
public enum NoiseUv
{
    BoundsCylinder = 0,
    First = 1,
    Second = 2,
}

/// ColorEmissiveNoiseType: the mount's noise around the bounds' cylinder (else on the
/// first set).
public enum EmissiveNoiseUv
{
    BoundsCylinder = 2,
}

/// LegendaryFishType: the fish's colour off one of its three ramps, or its own.
public enum LegendaryFish
{
    FirstRamp = 0,
    SecondRamp = 1,
    ThirdRamp = 2,
    OwnColor = 3,
}

/// LayeredMetalFinish: which of the three layers' masks the debug view shows.
public enum MetalLayer
{
    First = 0,
    Second = 1,
    Third = 2,
}

/// HairRoughnessSource: the material's roughness or its map's.
public enum RoughnessSource
{
    Constant = 0,
    Texture = 1,
}

/// HairColorSource: the material's colour, the dye's, or the dye's times the material's.
public enum HairColor
{
    Material = 0,
    Dye = 1,
    DyeTimesMaterial = 2,
}

/// UISmoothNoiseType: the noise the UI particle's banding is broken with, the frame's blue
/// noise (else the pixel's interleaved gradient noise).
public enum UiSmoothNoise
{
    BlueNoise = 1,
}

/// A world-space trail map's UV type (Noise1UVTypeRopeOrTrail and the like, and Color UV
/// Type's first two): the world's UV through the map's transform, the trail's UV set, or its
/// per-meter set; any other value reads the world's.
public enum TrailUvType
{
    World = 0,
    Trail = 1,
    PerMeter = 2,
}

/// WorldSpaceUVMode: the world's UV as it is, or turned with the object about z.
public enum WorldUvMode
{
    Plain = 0,
    Turned = 1,
}

/// ZSwitchParticleFlowLoop: the lit `_flowMap` particle's second read a whole flow step back,
/// or looped with the clock as the first is.
public enum FlowLoop
{
    Stepped = 0,
    Looped = 1,
}

/// NoiseBlendMode: how the uber portal's two noise alphas join (else multiplied).
public enum PortalNoiseBlend
{
    Multiply = 0,
    Add = 1,
    Subtract = 2,
    SubtractFrom = 3, ///< the second less the first
    Screen = 4,
}

/// RingColorBlendMode: how the uber portal lays its rings' gradient over its colour (else added).
public enum PortalRingBlend
{
    Add = 0,
    Lerp = 1,
    Multiply = 2, ///< the colour by the gradient, lerped from white
    Subtract = 3,
}

/// GroundedNormalUVMode, GroundedAOUVMode: a grounded weapon trail's map on its own set as it is,
/// or sunk by the colour map's height; any other value reads the colour map's set, sunk.
public enum GroundedUvMode
{
    Own = 0,
    ColorSunk = 1,
    OwnSunk = 2,
}
} // namespace diablo4
