import XCTest

/// Drives the app the way a person does: drop, step through the journey, restart, reset.
///
/// Needs the river data for the Denver area: either `./scripts/serve-data.sh` running, or the
/// files already in the app's cache from an earlier run. `./scripts/ui-test.sh` checks this.
@MainActor
final class JourneyFlowUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        // Start close over Denver: the middle of the map is then a known place in the Mississippi basin.
        app.launchArguments += ["-startDistance", "300000"]
        app.launch()
    }

    func testDropStepThroughRestartAndReset() throws {
        dropAtTheMiddle()

        // The journey loads and stands at its first stage.
        let position = element("stage-position")
        XCTAssertTrue(position.waitForExistence(timeout: 30), "no journey: is the river data being served?")
        let count = try stageCount(position.label)
        XCTAssertGreaterThan(count, 2)
        XCTAssertEqual(position.label, "Stage 1 of \(count)")
        XCTAssertEqual(element("journey-ending").label, "Ends in the Gulf of Mexico")
        XCTAssertFalse(app.buttons["stage-previous"].isEnabled)
        XCTAssertFalse(app.buttons["restart"].isEnabled)

        // Forward to the end.
        let next = app.buttons["stage-next"]
        for stage in 2...count {
            next.tap()
            expect(position, toRead: "Stage \(stage) of \(count)")
        }
        XCTAssertFalse(next.isEnabled)
        XCTAssertEqual(element("stage-title").label, "Mississippi River")

        // Back to the start.
        let previous = app.buttons["stage-previous"]
        for stage in (1..<count).reversed() {
            previous.tap()
            expect(position, toRead: "Stage \(stage) of \(count)")
        }
        XCTAssertFalse(previous.isEnabled)

        // The directions jump to a stage.
        app.buttons["directions-open"].tap()
        let line = app.buttons["direction-2"]
        XCTAssertTrue(line.waitForExistence(timeout: 5))
        line.tap()
        expect(position, toRead: "Stage 3 of \(count)")

        // Restart goes to the first stage, and Undo takes that back.
        app.buttons["restart"].tap()
        expect(position, toRead: "Stage 1 of \(count)")
        XCTAssertEqual(element("undo-message").label, "Back at the start")
        app.buttons["undo"].tap()
        expect(position, toRead: "Stage 3 of \(count)")
        XCTAssertFalse(app.buttons["undo"].exists)

        // Reset clears the journey, and Undo brings it back where it was.
        app.buttons["reset"].tap()
        XCTAssertTrue(element("hint").waitForExistence(timeout: 5))
        XCTAssertFalse(position.exists)
        XCTAssertEqual(element("undo-message").label, "Journey cleared")
        app.buttons["undo"].tap()
        expect(position, toRead: "Stage 3 of \(count)")

        // Reset for good: the offer to undo goes away by itself.
        app.buttons["reset"].tap()
        XCTAssertTrue(element("hint").waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["undo"].waitForNonExistence(timeout: 10))
        XCTAssertFalse(position.exists)
    }

    func testAStepDuringTheFallIsKept() throws {
        dropAtTheMiddle()
        let position = element("stage-position")
        XCTAssertTrue(position.waitForExistence(timeout: 30), "no journey: is the river data being served?")
        let count = try stageCount(position.label)
        // The camera is still falling; the card steps at once and stays there after the landing.
        app.buttons["stage-next"].tap()
        expect(position, toRead: "Stage 2 of \(count)")
        sleep(6)
        XCTAssertEqual(position.label, "Stage 2 of \(count)")
    }

    /// Wait for the splash to go, then tap the middle of the map.
    private func dropAtTheMiddle() {
        XCTAssertTrue(element("hint").waitForExistence(timeout: 15))
        XCTAssertTrue(element("splash").waitForNonExistence(timeout: 10))
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    private func expect(_ element: XCUIElement, toRead text: String, file: StaticString = #filePath, line: UInt = #line) {
        let matches = NSPredicate(format: "label == %@", text)
        let expectation = XCTNSPredicateExpectation(predicate: matches, object: element)
        let result = XCTWaiter().wait(for: [expectation], timeout: 5)
        XCTAssertEqual(result, .completed, "expected \"\(text)\", found \"\(element.label)\"", file: file, line: line)
    }

    /// The N of "Stage 1 of N".
    private func stageCount(_ label: String) throws -> Int {
        try XCTUnwrap(label.split(separator: " ").last.flatMap { Int($0) }, "unexpected position text: \(label)")
    }
}
