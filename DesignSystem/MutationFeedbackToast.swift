import SwiftUI

/// This non-interactive confirmation never blocks the browser, selection or keyboard focus.
struct MutationFeedbackToast: View {
    @ObservedObject var feedback: MutationFeedback
    var language: AppLanguage
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if let event = feedback.event {
                HStack(spacing: 10) {
                    if event.kind == .forming {
                        MaterialActivityDot()
                    } else {
                        Image(systemName: "checkmark.seal.fill")
                            .foregroundStyle(.white)
                            .frame(width: 20, height: 20)
                            .verdantLiving(.reassurance)
                    }
                    Text(L10n.text(event.kind.key, language)).font(.callout.weight(.medium))
                        .foregroundStyle(Theme.text)
                }
                .padding(.horizontal, 16).padding(.vertical, 11)
                .background(.regularMaterial, in: Capsule())
                .overlay { Capsule().strokeBorder(Theme.hairline, lineWidth: 0.75) }
                .shadow(color: .black.opacity(0.08), radius: 12, y: 4)
                .padding(.bottom, 20)
                .transition(.opacity)
                .task(id: event.id) {
                    guard event.kind != .forming else { return }
                    do {
                        try await Task.sleep(for: .seconds(2.2))
                        feedback.dismiss(event.id)
                    } catch { }
                }
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: feedback.event?.id)
        .accessibilityElement(children: .combine)
        .allowsHitTesting(false)
    }
}
