import SwiftUI

/// The approved mark. Its only color is the asymmetric material inlay.
/// Static native vectors stay crisp at toolbar sizes and never create a render timeline.
struct ContexteraLogo: View {
    var size: CGFloat = 40

    var body: some View {
        let rect = CGRect(x: 0, y: 0, width: size, height: size)
        ZStack {
            Path(ContexteraBrandGeometry.fitted(ContexteraBrandGeometry.silhouette, in: rect))
                .fill(Color(light: ContexteraBrandGeometry.ink, dark: ContexteraBrandGeometry.reversedInk),
                      style: FillStyle(eoFill: true))
            Path(ContexteraBrandGeometry.fitted(ContexteraBrandGeometry.inlay, in: rect))
                .fill(color(ContexteraBrandGeometry.inlayBase))
                .overlay {
                    ZStack {
                        ForEach(Array(ContexteraBrandGeometry.inlayBands.enumerated()), id: \.offset) { _, band in
                            Path(ContexteraBrandGeometry.fitted(band.path, in: rect)).fill(color(band.color))
                        }
                    }
                    .clipShape(Path(ContexteraBrandGeometry.fitted(ContexteraBrandGeometry.inlay, in: rect)))
                }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true).allowsHitTesting(false)
    }

    private func color(_ hex: UInt32) -> Color {
        Color(.sRGB, red: Double((hex >> 16) & 255)/255,
              green: Double((hex >> 8) & 255)/255, blue: Double(hex & 255)/255, opacity: 1)
    }
}

#Preview("contextera · identity scales") {
    HStack(spacing: 28) {
        ForEach([20.0, 28, 44, 76, 170], id: \.self) { ContexteraLogo(size: $0) }
    }
    .padding(32)
    .background(Theme.canvas)
}
