import XCTest
@testable import Contextera

final class MaterialFeedbackTests: XCTestCase {
    @MainActor
    func testCommittedCreationSurvivesPendingDismissal() async throws {
        let model = AppModel(store: try AssetStore(url: nil))
        let created = await model.createContext(kindID: "kind.concept", title: "A material study")
        XCTAssertNotNil(created)
        XCTAssertEqual(model.mutationFeedback.event?.kind, .contextCreated)
        XCTAssertEqual(model.selectedContext?.id, created?.id)
    }

    @MainActor
    func testFailedCreationNeverShowsPositiveConfirmation() async throws {
        let model = AppModel(store: try AssetStore(url: nil))
        let created = await model.createContext(kindID: "missing-kind", title: "Must fail")
        XCTAssertNil(created)
        XCTAssertNotNil(model.actionError)
        XCTAssertNil(model.mutationFeedback.event)
    }

    @MainActor
    func testPassiveRefreshDoesNotEmitConfirmation() async throws {
        let model = AppModel(store: try AssetStore(url: nil))
        await model.contextState.reload()
        await model.collectionState.reload()
        XCTAssertNil(model.mutationFeedback.event)
    }

    @MainActor
    func testExpiredToastCannotDismissNewerConfirmation() {
        let feedback = MutationFeedback()
        feedback.confirm(.saved)
        let expired = feedback.event!.id
        feedback.confirm(.connected)
        feedback.dismiss(expired)
        XCTAssertEqual(feedback.event?.kind, .connected)
    }

    @MainActor
    func testCollectionCommitAndMetadataSaveHaveDistinctFeedback() async throws {
        let model = AppModel(store: try AssetStore(url: nil))
        let collection = await model.createCollection(name: "Study", description: "")
        XCTAssertNotNil(collection)
        XCTAssertEqual(model.mutationFeedback.event?.kind, .collectionCreated)
        let created = await model.createContext(kindID: "kind.concept", title: "Study")
        let context = try XCTUnwrap(created)
        await model.setMetadata(.context, context.id, key: "note", value: "Preserved")
        XCTAssertEqual(model.mutationFeedback.event?.kind, .saved)
        await model.setContextIcon(context.id, symbol: "book", image: nil)
        XCTAssertEqual(model.mutationFeedback.event?.kind, .saved)
    }
}
