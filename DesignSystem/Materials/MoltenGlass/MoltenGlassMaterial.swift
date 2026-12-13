import SwiftUI

/// Intensity: reserved for rare moments of formation or change.
struct MoltenGlassMaterial: View {
    var configuration: MoltenGlassConfiguration = .intensity
    var body: some View {
        Rectangle().fill(.white).moltenGlass(configuration)
            .accessibilityHidden(true).allowsHitTesting(false)
    }
}
