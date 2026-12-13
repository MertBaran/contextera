import SwiftUI

extension IridescentConfiguration {
    /// Short accents and selected boundaries; calmer than the full material study.
    static let identityEdge: Self = {
        var value = Self.oilSlick
        value.intensity = 0.88
        value.saturation = 0.62
        value.domainWarpStrength = 1.9
        value.colorBandFrequency = 2.7
        value.grainIntensity = 0.008
        return value
    }()
}

/// Existing placements share the approved brand master.
struct IdentityMark: View {
    var size: CGFloat = 40
    var body: some View { ContexteraLogo(size: size) }
}

struct IdentitySculpture: View {
    var body: some View {
        ContexteraLogo(size: 170)
            .frame(width: 260, height: 210)
    }
}

struct IdentityHeading: View {
    var eyebrow: String
    var title: String
    var subtitle: String? = nil

    var body: some View {
        HStack(spacing: 14) {
            IdentityMark(size: 44)
                .padding(7)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16))
                .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.hairline, lineWidth: 0.5) }
            VStack(alignment: .leading, spacing: 4) {
                Text(eyebrow.uppercased())
                    .font(.system(size: 9, weight: .semibold)).tracking(1.8)
                    .foregroundStyle(Theme.textSecondary)
                Text(title).font(Theme.idea(27, weight: .medium)).lineLimit(1)
                    .foregroundStyle(Theme.text)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle).font(.caption).foregroundStyle(Theme.textSecondary)
                        .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                }
            }
        }
        .padding(.vertical, 10)
    }
}

struct IdentityBorder<S: InsettableShape>: View {
    var shape: S
    var width: CGFloat = 1.5
    var body: some View {
        shape.strokeBorder(Theme.focusRing.opacity(0.5), lineWidth: width)
            .overlay { shape.strokeBorder(.white, lineWidth: width).iridescent(.identityEdge).opacity(0.8) }
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}

private struct MaterialCardChrome: ViewModifier {
    var selected: Bool
    var radius: CGFloat
    @State private var hovering = false
    func body(content: Content) -> some View {
        content
            .background(selected ? Theme.accentSoft : (hovering ? Theme.raised : Theme.surface),
                        in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay {
                let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
                if selected {
                    IdentityBorder(shape: shape)
                } else {
                    shape.strokeBorder(Theme.hairline, lineWidth: 0.75).allowsHitTesting(false)
                }
            }
            .shadow(color: .black.opacity(selected ? 0.055 : 0.025), radius: selected ? 8 : 3, y: 2)
            .onHover { hovering = $0 }
            .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}

extension View {
    func materialCard(selected: Bool, radius: CGFloat = Theme.radius) -> some View {
        modifier(MaterialCardChrome(selected: selected, radius: radius))
    }
}

/// Activity is marked with a tiny warm surface; existing progress text remains the source of truth.
struct MaterialActivityDot: View {
    var body: some View {
        var configuration = MoltenGlassConfiguration.intensity
        configuration.surface.animated = true
        configuration.surface.animationSpeed = 0.35
        return Circle().fill(.white).frame(width: 9, height: 9)
            .moltenGlass(configuration).accessibilityHidden(true).allowsHitTesting(false)
    }
}

struct GraphPaper: View {
    var body: some View {
        Canvas { context, size in
            for x in stride(from: 18.0, to: size.width, by: 28) {
                for y in stride(from: 18.0, to: size.height, by: 28) {
                    context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 1.3, height: 1.3)),
                                 with: .color(Theme.textSecondary.opacity(0.12)))
                }
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct MaterialEmptyState: View {
    var title: String
    var description: String? = nil
    var body: some View {
        VStack(spacing: 14) {
            IdentityMark(size: 76)
            Text(title).font(Theme.idea(23, weight: .medium)).foregroundStyle(Theme.text)
            if let description {
                Text(description).font(.callout).foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center).frame(maxWidth: 360)
            }
        }
        .padding(32).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension View {
    func identityHeader() -> some View {
        padding(.horizontal, 16).padding(.vertical, 3)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Theme.hairline, lineWidth: 0.75).allowsHitTesting(false)
            }
            .overlay(alignment: .topLeading) {
                Capsule().fill(.white).frame(width: 76, height: 2)
                    .iridescent(.identityEdge).padding(.leading, 92)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
    }
}
