import SwiftUI

/// Explicitly triggered study, not a functional mapping for the production app.
struct MaterialInteractionSample: View {
    var settings: MaterialPlaygroundSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: PlaygroundMaterial?
    @State private var sequence = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Transient material study").font(.headline)
            Text("Neutral → Intensity → Reassurance → Neutral")
                .font(.caption).foregroundStyle(CoreColors.textSecondary)
            HStack {
                Text(phase?.role ?? "Quiet surface").font(.callout)
                Spacer()
                Button("Replay") { sequence += 1 }
            }
            .padding(14)
            .background(CoreColors.surface, in: RoundedRectangle(cornerRadius: 12))
            .overlay {
                ZStack {
                    if let phase {
                        RoundedRectangle(cornerRadius: 12).strokeBorder(.white, lineWidth: 3)
                            .playgroundMaterial(phase, settings: settings)
                            .id(phase).transition(.opacity)
                    }
                }
                .allowsHitTesting(false)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.6), value: phase)
            }
            .accessibilityValue(phase?.role ?? "Neutral")
        }
        .task(id: sequence) {
            guard sequence > 0 else { return }
            phase = .molten
            do {
                try await Task.sleep(for: .seconds(1.4))
                phase = .verdant
                try await Task.sleep(for: .seconds(1.6))
                phase = nil
            } catch {
                // View disappearance or a replay cancels the previous sequence.
            }
        }
    }
}
