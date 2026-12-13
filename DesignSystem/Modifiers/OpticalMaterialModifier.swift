import SwiftUI

/// Static mode never creates a timeline. All materials share this scheduling policy.
struct OpticalMaterialModifier<Configuration: OpticalMaterialConfiguration>: ViewModifier {
    var configuration: Configuration
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.materialMotionPaused) private var motionPaused
    @State private var elapsed = 0.0
    @State private var runningSince: Date?

    private var runs: Bool {
        configuration.animated && configuration.animationSpeed.isFinite &&
        configuration.animationSpeed > 0 && !reduceMotion && !motionPaused && scenePhase == .active
    }

    func body(content: Content) -> some View {
        Group {
            if runs {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
                    render(content, time: elapsed + max(0, context.date.timeIntervalSince(runningSince ?? context.date)))
                }
            } else {
                render(content, time: elapsed)
            }
        }
        .onChange(of: runs, initial: true) { _, active in
            if active {
                runningSince = Date()
            } else if let start = runningSince {
                elapsed += Date().timeIntervalSince(start)
                runningSince = nil
            }
        }
        .onDisappear {
            if let start = runningSince { elapsed += Date().timeIntervalSince(start) }
            runningSince = nil
        }
        .onAppear { if runs && runningSince == nil { runningSince = Date() } }
    }

    private func render(_ content: Content, time: Double) -> some View {
        let dark = colorScheme == .dark
        let configuration = configuration
        return content.visualEffect { effect, geometry in
            effect.colorEffect(configuration.shader(size: geometry.size, time: time, dark: dark))
        }
    }
}

extension View {
    func verdantLiving(_ configuration: VerdantLivingConfiguration = .reassurance) -> some View {
        modifier(OpticalMaterialModifier(configuration: configuration))
    }

    func moltenGlass(_ configuration: MoltenGlassConfiguration = .intensity) -> some View {
        modifier(OpticalMaterialModifier(configuration: configuration))
    }
}

private struct MaterialMotionPausedKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Parent-level suspension, independent of the system's read-only Reduce Motion preference.
    var materialMotionPaused: Bool {
        get { self[MaterialMotionPausedKey.self] }
        set { self[MaterialMotionPausedKey.self] = newValue }
    }
}
