import XCTest

final class ContexteraUITests: XCTestCase {
    private var app: XCUIApplication?

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDownWithError() throws {
        app?.terminate()
        app = nil
    }

    @MainActor
    func testEmptyLibraryShowsWelcome() throws {
        let app = launch()
        XCTAssertTrue(labeled(app, "Give your files a context", "Dosyalarına bir bağlam ver").waitForExistence(timeout: 8))
        XCTAssertTrue(labeled(app, "FILES. IDEAS.", "DOSYALAR. FİKİRLER.").exists)
        XCTAssertTrue(labeled(app, "No workspaces yet", "Henüz çalışma alanı yok").exists)
    }

    @MainActor
    func testDefinitionsListsBuiltInKinds() throws {
        let app = launch()
        let definitions = app.buttons["definitions"]
        XCTAssertTrue(definitions.waitForExistence(timeout: 8))
        definitions.click()
        XCTAssertTrue(labeled(app, "Problem", "Sorun").waitForExistence(timeout: 8))
        XCTAssertTrue(labeled(app, "Concept", "Kavram").exists)
    }

    @MainActor
    func testBackAndForwardStartDisabled() throws {
        let app = launch()
        let back = app.buttons["chevron.backward"]
        XCTAssertTrue(back.waitForExistence(timeout: 8))
        XCTAssertFalse(back.isEnabled)
        XCTAssertFalse(app.buttons["chevron.forward"].isEnabled)
    }

    @MainActor
    func testDefinitionsListsBuiltInRoles() throws {
        let app = launch()
        let definitions = app.buttons["definitions"]
        XCTAssertTrue(definitions.waitForExistence(timeout: 8))
        definitions.click()
        XCTAssertTrue(labeled(app, "Problem", "Sorun").waitForExistence(timeout: 8))
        labeled(app, "Roles", "Roller").click()
        XCTAssertTrue(labeled(app, "Source", "Kaynak").waitForExistence(timeout: 8))
        XCTAssertTrue(labeled(app, "Evidence", "Kanıt").exists)
    }

    @MainActor
    func testLaunchPerformance() throws {
        measure(metrics: [XCTApplicationLaunchMetric()]) {
            let app = XCUIApplication()
            app.launchArguments = ["--uitest"]
            app.launch()
            app.terminate()
        }
    }

    @MainActor
    @discardableResult
    private func launch() -> XCUIApplication {
        let app = launchContexteraForUITest()
        self.app = app
        return app
    }
}

@MainActor
func launchContexteraForUITest() -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments = ["--uitest"]
    app.launch()
    return app
}

private func labeled(_ app: XCUIApplication, _ english: String, _ turkish: String) -> XCUIElement {
    let predicate = NSPredicate(
        format: "value BEGINSWITH %@ OR value BEGINSWITH %@ OR label BEGINSWITH %@ OR label BEGINSWITH %@ OR title BEGINSWITH %@ OR title BEGINSWITH %@",
        english, turkish, english, turkish, english, turkish
    )
    return app.descendants(matching: .any).matching(predicate).firstMatch
}
