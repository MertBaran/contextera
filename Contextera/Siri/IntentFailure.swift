import AppIntents
import Foundation

/// Failures a Siri action can explain. New cases stay here so every intent speaks the same way.
enum IntentFailure: Error, Equatable, CustomLocalizedStringResourceConvertible {
    case notReady
    case missing
    case emptyName
    case noKind
    case noRole

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .notReady:
            "contextera is not ready yet."
        case .missing:
            "That item is no longer in contextera."
        case .emptyName:
            "A name is required."
        case .noKind:
            "No context kind is available."
        case .noRole:
            "No role is available."
        }
    }
}
