# Contextera — Color System & Material Library

Quiet surfaces, expressive materials. One chromatic identity, multiple material expressions.

## Two independent layers

`Tokens/Colors/CoreColors.swift` defines the Iridescent-derived semantic color
system: primary/secondary/tertiary/accent, neutral surfaces, text, borders, focus,
disabled and selected states. It does not depend on shaders or special-purpose
material colors. `Theme` now aliases these semantic tokens for application-wide adoption.
User-defined category/icon colors remain user-controlled.

The three procedural materials have separate optical models:

| Material | Role | Optical approximation | Scope |
| --- | --- | --- | --- |
| Iridescent | Identity | Spatial film thickness, three visible wavelengths, interference, metallic reflection | Signature borders, accents and controlled selected emphasis |
| Verdant Living | Reassurance | Beer–Lambert-inspired pigment absorption, wrapped diffuse scattering, abstract microcells | Local, temporary reassurance; not a global success color |
| Molten Glass | Intensity | Planck-inspired radiance, variable temperature/depth, absorption, Fresnel and specular reflection | Rare, transient formation/change accents |

Verdant and Molten are not primary/secondary/tertiary tokens. Glacial Crystal is
outside this library. Production adoption is restrained and uses the same reusable API.

## Preview

Open `Previews/MaterialPlayground/MaterialPlayground.swift` and run the
**Contextera · Colors & Materials** Canvas. The earlier Iridescent-only Canvas
remains available for focused studies.

The unified playground provides:

- All three materials in Light/Dark appearances, source palettes and semantic tokens.
- Independent parameters for each optical model, common lighting/noise/opacity/scale controls.
- Resizable fills, circles, capsules, 2 pt borders, icons, 6/10/16/24 pt indicators,
  interactive button borders and panel overlays. Selected-state identity stays Iridescent.
- An explicitly triggered, cancellable Molten → Verdant → neutral crossfade study.
  It is an illustration, not a prescribed functional mapping.
- Optional animation and a parent-level pause control. System Reduce Motion
  disables shader animation and removes crossfade motion.

## Usage

```swift
RoundedRectangle(cornerRadius: 12)
    .fill(.white)
    .iridescent(intensity: 0.7, metallic: 0.55, animated: false)

Circle().fill(.white).verdantLiving(.reassurance)

RoundedRectangle(cornerRadius: 12)
    .strokeBorder(.white, lineWidth: 2)
    .moltenGlass(.intensity)

Text("Context")
    .padding()
    .background {
        IridescentMaterial()
            .clipShape(RoundedRectangle(cornerRadius: 12))
    }
```

`VerdantLivingMaterial(configuration:)` and `MoltenGlassMaterial(configuration:)`
are equivalent independent background/overlay surfaces. Each modifier recolors
only its source alpha mask. Apply it to a shape or icon, not a container holding
readable text. Keep text on a semantic opaque surface; arbitrary shader settings
cannot guarantee text contrast. Shader opacity preserves antialiased edges and
transparent stroke centers. No external glow is drawn outside a material's mask.

New material configurations expose common controls through `.surface`, with
material-specific pigment/scattering or temperature/depth/emission controls at
the top level. Temperature is normalized artistic input, not Kelvin. The existing
Iridescent configuration retains its flat API for compatibility. Invalid numeric
inputs are bounded before entering the GPU.

## Rendering and performance

All surfaces use native `ShaderLibrary` + `colorEffect` and premultiplied output.
They require no image textures, dependencies, scene sampling or gradients.
`Shaders/Common/OpticalMath.h` shares noise, FBM, warping, normals, coordinates and
math. The models do not share a palette-mapping algorithm. Scattering, thermal
emission, internal glow and translucency are surface approximations, not physical
volumetric transport or refraction of content behind the view.

Static mode creates no timeline. Opt-in motion uses a maximum 30 Hz update rate,
pauses with Reduce Motion, the parent pause flag or inactive scenes, and retains
its phase on pause/resume. Stable grain is independent of time. Molten changes its
fluid/temperature field slowly; Iridescent changes thickness rather than cycling
hues. Profile large animated surfaces on target hardware before production adoption.
At 6 pt, material colors survive but detailed optical structure becomes a tint;
16–24 pt or a short border segment communicates more material character.

Deployment target is macOS 15.5. Each `.metal` file belongs to the application's
Sources phase and produces the default shader library. Xcode's Metal Toolchain
component must be installed. It was installed during implementation and the full
macOS Debug app build includes all three shaders.

## Validation

- Full macOS Debug build with Metal enabled. The production-adoption run uses local ad-hoc signing with the existing sandbox entitlements to preserve the application data location.
- Offscreen Metal rendering on Apple M1 Pro: deterministic static frames,
  finite/premultiplied output and nonzero optional motion for all three models.
- Visual GPU contact sheet inspected in both appearances, including narrow strokes
  and 6/10/16/24 pt masks. This does not replace an interactive Xcode Canvas pass.
- Contrast ratios for opaque semantic surfaces (sRGB relative luminance):
  primary text 13.65:1 light / 13.62:1 dark; secondary text 6.18:1 / 8.14:1;
  selected text on selected surface 10.68:1 / 10.22:1. These guarantees do not extend
  to arbitrary shader backgrounds or disabled text.

Source brief: `docs/design/material-design-brief.md`.
Original reference photographs: `docs/design/references/`.
Apple shader contract: https://developer.apple.com/documentation/swiftui/view/coloreffect(_:isenabled:)

## Production adoption

- Workspace and context/collection headings: neutral panels, serif titles and a
  approved static c/context identity mark. The sidebar stays a native source list.
- Welcome and empty states: approved logo in an uncluttered composition, separate from readable text.
- View switcher, active breadcrumb, selected file/context/collection cards, focused
  relation search and selected graph nodes/connections: bounded Iridescent accents.
- Scan/sync activity and actual context/set creation: tiny Molten activity accents.
  Existing progress text, cancel actions and errors remain visible and functional.
- Completed context/set writes, metadata saves and relationship creation: temporary
  Verdant confirmations with text and a check symbol. Emitted after a successful
  store write, never on passive refresh, failed creation or deletion.

Mutation events carry IDs. Pending dismissal and expired toast tasks cannot erase
newer confirmations. Only tiny active indicators animate; navigation, lists and
identity surfaces have no continuous render loop. All overlays are non-interactive,
and system Reduce Motion disables shader motion and confirmation crossfades.

`script/build_and_run.sh --verify` builds and launches the current local Debug app.
Codex's project Run action uses this script. `CONTEXTERA_BUILD_DIR` optionally
selects another DerivedData location; the default reuses the material build in `/tmp`.

## Neutral application surfaces and native selection

The main canvas, panels and raised surfaces use neutral graphite in Dark Mode
and off-white/silver in Light Mode. Controls, selected card fills, breadcrumbs
and graph nodes use the film's blue-gray, not the earlier lavender. Selected
cards, the view switcher and the active breadcrumb keep a bounded Iridescent edge.

Native List/Table selection uses `nativeSelectionSurface` / `nativeSelectionBorder`
in place of system-blue paint. `NativeSelectionAppearance` finds only the native
table enclosed by its SwiftUI List/Table, suppresses its built-in highlight, and
adds non-interactive backgrounds behind selected row content. It leaves native
selection bindings, delegates, keyboard navigation, expansion and accessibility
in place. Rows reconcile on the next main-queue pass and reuse their backdrops;
no polling or continuous render loop is introduced. Detachment restores the prior
highlight style and unregisters observers. Increase Contrast strengthens the edge.

Native selected-text contrast with the primary text color is 10.63:1 light /
9.77:1 dark. Arrow-key navigation and List/Table selection were checked in the app.
