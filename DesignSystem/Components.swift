import SwiftUI

/// Shared controls. A screen draws one place. A control used in a second place lives here.
/// Components bind values and speak `AppLanguage` / `L10n`. They do not touch the store or the filesystem.

/// One field for the interface language. Other system languages open from the button beside it.
struct TranslationField: View {
    var language: AppLanguage
    var otherLanguages: [AppLanguage]
    var label: String
    var emptyHelp: String
    var othersHelp: String
    @Binding var english: String
    @Binding var turkish: String
    var showsLabel: Bool = true
    var onSubmit: () -> Void = {}

    @State private var showingOthers = false

    init(
        language: AppLanguage,
        otherLanguages: [AppLanguage],
        label: String,
        emptyHelp: String,
        othersHelp: String,
        english: Binding<String>,
        turkish: Binding<String>,
        showsLabel: Bool = true,
        onSubmit: @escaping () -> Void = {}
    ) {
        self.language = language
        self.otherLanguages = otherLanguages
        self.label = label
        self.emptyHelp = emptyHelp
        self.othersHelp = othersHelp
        self._english = english
        self._turkish = turkish
        self.showsLabel = showsLabel
        self.onSubmit = onSubmit
    }

    init(
        model: AppModel,
        label: String,
        english: Binding<String>,
        turkish: Binding<String>,
        showsLabel: Bool = true,
        onSubmit: @escaping () -> Void = {}
    ) {
        self.init(
            language: model.language,
            otherLanguages: AppLanguage.definitionLanguages(preferred: AppLanguage.preferred, interface: model.language),
            label: label,
            emptyHelp: model.t(.sameIfEmpty),
            othersHelp: model.t(.otherLanguages),
            english: english,
            turkish: turkish,
            showsLabel: showsLabel,
            onSubmit: onSubmit
        )
    }

    var body: some View {
        if showsLabel {
            LabeledContent(label) { field }
        } else {
            field
        }
    }

    private var field: some View {
        HStack(spacing: 6) {
            TextField(showsLabel ? "" : label, text: current)
                .onSubmit(onSubmit)
            if !otherLanguages.isEmpty {
                Button { showingOthers = true } label: {
                    Text(otherLanguages.map { $0.rawValue.uppercased() }.joined(separator: " "))
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.borderless)
                .controlSize(.small)
                .fixedSize()
                .help(othersHelp)
                .accessibilityLabel(othersHelp)
                .popover(isPresented: $showingOthers, arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(otherLanguages) { other in
                            Text(other.endonym)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            TextField(other.endonym, text: binding(other))
                                .onSubmit(onSubmit)
                        }
                        Text(emptyHelp)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(12)
                    .frame(width: 280)
                }
            }
        }
    }

    private var current: Binding<String> { binding(language) }

    private func binding(_ language: AppLanguage) -> Binding<String> {
        switch language {
        case .en: return $english
        case .tr: return $turkish
        }
    }
}
