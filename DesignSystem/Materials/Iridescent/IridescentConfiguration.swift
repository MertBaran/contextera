import SwiftUI

/// Artistic controls for the oil-film model, rather than measured material constants.
struct IridescentConfiguration: Equatable, Sendable {
    var intensity: Double = 0.7
    var saturation: Double = 0.70
    var domainWarpStrength: Double = 2.9
    var colorBandFrequency: Double = 4.1
    var metallic: Double = 0.55
    var grainIntensity: Double = 0.025
    var opacity: Double = 1
    /// Larger values reveal more of the film field. Coordinates preserve aspect ratio.
    var scale: Double = 1
    var seed: Double = 12
    var animationSpeed: Double = 0.15
    var lightDirection = SIMD3<Double>(-0.4, -0.5, 1)
    var animated = false

    static let oilSlick = Self()

}
