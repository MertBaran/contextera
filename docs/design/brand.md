# contextera

The application name and wordmark are always lowercase: **contextera**.
This applies to the menu, display name, application bundle filename, sidebar,
and English/Turkish product copy. Internal Swift module, Xcode target and bundle
identifier remain stable so existing data and build integrations keep working.

## Logo studies — first round

[Three monochrome directions](logo-studies/01-directions.png)

1. Context as a frame: an open enclosure holding one element.
2. Connection: two curved forms meeting at a shared joint.
3. Typographic signature: a tailored c with a lowercase wordmark.

These are draft concepts for discussion, not approved production assets.
Select and refine a monochrome shape before exploring restrained material treatments.
The current folded-plane identity mark remains provisional.

## Lower-boundary inward curl refinement

The user selected direction 03: preserve the simple c, add an inward curl from
its lower boundary to suggest a set/context, and integrate a very subtle file-system
cue without increasing complexity.

- [Terminal studies](logo-studies/02-c-terminal-studies.png): intermediate, curl too slight.
- [Context curl studies](logo-studies/03-c-context-curl.png): three stronger refinements.

Still exploratory; no final symbol is approved or applied to the app.

## Feedback and next study

The user rejected the terminal and context-curl studies in rounds 02–03 as weak
and lacking meaningful detail. Do not treat any of these variants as approved.

[Round 04](logo-studies/04-inner-context-file-fold.png) explores a thinner inner
enclosing curl and an integrated negative-space document fold. Awaiting user feedback.

## Round 05 — return to 03a

The user redirected to round 03's leftmost 03a, retaining its original inner hook.
Add a round termination at the inner tip, with a subtly asymmetric iridescent
inner circle. [Study](logo-studies/05-03a-iridescent-center.png). Awaiting feedback;
not applied as the production logo. The document-fold study is superseded.

## Round 06 — asymmetric inlay

The user requested more visible asymmetry and slightly clearer iridescent color
while preserving simplicity. [Study](logo-studies/06-asymmetric-iridescent-inlay.png)
retains the outer circle and c, with an organic off-center inset and stronger
lavender/steel-blue/sage bands. Awaiting approval.

## Round 07 — lighter terminal and curl

The user requested a slightly lighter upper c terminal and inner returning arm,
retaining the asymmetric iridescent inset.
[Study](logo-studies/07-lighter-terminal-and-curl.png). Awaiting feedback.

## Production logo — approved round 07

The user approved placement of round 07 in the application. It supersedes the
provisional folded-plane mark. The circular bezel, asymmetric inlay, lighter
upper terminal and inner curl are retained in a native vector master.

- Master geometry: `DesignSystem/Brand/ContexteraBrandGeometry.swift`.
- Adaptive SwiftUI mark: `DesignSystem/Brand/ContexteraLogo.swift`.
- Light/Dark SVG exports: `docs/design/brand-assets/`.
- macOS Dock/Finder/About icon: the complete `AppIcon.appiconset`, 16–1024 px.
- Placements: sidebar wordmark, active workspace, browser headings, creation
  sheets, welcome composition and branded empty states.

Only the irregular inset carries the fixed lavender/steel-blue/sage/straw material
colors. Its palette and vector bands are stable, without continuous animation.
The main silhouette reverses from charcoal in Light Mode to ivory in Dark Mode.
Transparent negative space is retained around the inset; never paint a white disc
behind the logo on a dark surface. Keep user file/category icons independent.

Run `./script/render_brand_assets.sh` to regenerate app icons, SVG masters and the
scale proof. `./script/build_and_run.sh` regenerates when the master is newer than
the packaged icon. All bitmap icon sizes are rendered directly from vectors.
