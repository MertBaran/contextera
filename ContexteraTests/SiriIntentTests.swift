import AppIntents
import XCTest
@testable import Contextera

final class SiriIntentTests: XCTestCase {
    @MainActor
    private func library() async throws -> AppModel {
        let model = AppModel(store: try AssetStore(url: nil))
        IntentRuntime.shared.attach(model)
        await model.start()
        return model
    }

    @MainActor
    func testContextQueryFindsATitle() async throws {
        let model = try await library()
        let created = await model.createContext(kindID: "kind.concept", title: "Dasein")
        let id = try XCTUnwrap(created?.id)

        let matches = try await ContextQuery().entities(matching: "Dasein")
        XCTAssertEqual(matches.map(\.id), [id])

        let longer = await model.createContext(kindID: "kind.concept", title: "Dasein notes")
        let exact = try await ContextQuery().entities(matching: "dasein")
        XCTAssertEqual(exact.map(\.id), [id])
        XCTAssertNotEqual(longer?.id, id)

        let byID = try await ContextQuery().entities(for: [id])
        XCTAssertEqual(byID.first?.title, "Dasein")
    }

    @MainActor
    @available(macOS 27.0, *)
    func testCreateAndOpenContextIntent() async throws {
        let model = try await library()
        var create = CreateContextIntent()
        create.titleText = "Notes on being"
        let result = try await create.perform()
        let entity = try XCTUnwrap(result.value)
        XCTAssertEqual(entity.title, "Notes on being")
        XCTAssertEqual(model.sidebarSelection, .context(entity.id))

        model.sidebarSelection = nil
        var open = OpenContextIntent()
        open.target = entity
        _ = try await open.perform()
        XCTAssertEqual(model.sidebarSelection, .context(entity.id))
    }

    @MainActor
    func testEmptyContextNameIsRejected() async throws {
        _ = try await library()
        var create = CreateContextIntent()
        create.titleText = "   "
        do {
            _ = try await create.perform()
            XCTFail("An empty title should not create a context")
        } catch let failure as IntentFailure {
            XCTAssertEqual(failure, .emptyName)
        }
    }

    @MainActor
    func testSwitchViewIntent() async throws {
        let model = try await library()
        var intent = SwitchViewIntent()
        intent.view = .graph
        _ = try await intent.perform()
        XCTAssertEqual(model.currentView, .graph)
    }

    @available(macOS 27.0, *)
    func testShortcutsStayWithinTheSystemLimit() {
        XCTAssertLessThanOrEqual(ContexteraShortcuts.appShortcuts.count, 10)
        XCTAssertFalse(ContexteraShortcuts.appShortcuts.isEmpty)
    }

    @MainActor
    func testSecondStartWaitsUntilTheLibraryIsLoaded() async throws {
        let model = AppModel(store: try AssetStore(url: nil))
        async let first: Void = model.start()
        async let second: Void = model.start()
        _ = await (first, second)
        XCTAssertFalse(model.contextState.kinds.isEmpty)
    }
}
