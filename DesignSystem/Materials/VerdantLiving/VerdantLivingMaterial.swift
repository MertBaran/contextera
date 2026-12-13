import SwiftUI

/// Reassurance: a local, temporary expression. Not a global success color.
struct VerdantLivingMaterial: View {
    var configuration: VerdantLivingConfiguration = .reassurance
    var body: some View {
        Rectangle().fill(.white).verdantLiving(configuration)
            .accessibilityHidden(true).allowsHitTesting(false)
    }
}
