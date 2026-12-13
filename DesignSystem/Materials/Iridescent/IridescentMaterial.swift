import SwiftUI

/// A procedural surface. Mask or clip it to create fills, borders and accents.
/// Keep text outside the filtered surface so its contrast remains independent.
struct IridescentMaterial: View {
    var configuration: IridescentConfiguration = .oilSlick

    var body: some View {
        Rectangle().fill(.white).iridescent(configuration)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }
}
