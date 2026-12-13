import Combine
import Foundation

/// A presentation event is emitted only after the corresponding store write succeeds.
/// Reads, passive refreshes and deletion never manufacture positive feedback.
final class MutationFeedback: ObservableObject {
    enum Kind: Equatable {
        case forming, contextCreated, collectionCreated, saved, connected
        var key: L10n.Key {
            switch self {
            case .forming: .forming
            case .contextCreated: .contextCreated
            case .collectionCreated: .collectionCreated
            case .saved: .changesSaved
            case .connected: .connectionsSaved
            }
        }
    }
    struct Event: Identifiable, Equatable {
        let id = UUID()
        let kind: Kind
    }
    @Published private(set) var event: Event?

    @MainActor @discardableResult
    func begin() -> UUID {
        let next = Event(kind: .forming)
        event = next
        return next.id
    }

    @MainActor func confirm(_ kind: Kind) { event = Event(kind: kind) }
    @MainActor func dismiss(_ id: UUID) {
        guard event?.id == id else { return }
        event = nil
    }
}
