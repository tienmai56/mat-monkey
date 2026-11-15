import XCTest

/// Drives the sample-data app through Mat Monkey's main journeys for the App Store
/// app preview. `scripts/record-app-preview.sh` records the simulator screen while
/// this runs and keeps the part between the `start` and `end` marks.
///
/// Story (about 30 seconds once encoded):
/// 1. Activity: friends' training memories.
/// 2. Plan a training: pick a day and time, invite Sarah and Alex, send.
/// 3. Both accept live on the session page.
/// 4. Training › Past: complete and share last session's open mat with a photo.
/// 5. Celebration: friendship streaks tick up.
///
/// Every step is best effort: if an element is missing the tour carries on, so a
/// layout change gives a shorter recording instead of none. Screenshots of each
/// step are attached to the test result for review.
final class AppPreviewTour: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments = ["--app-preview"]
    }

    func testRecordAppPreview() {
        app.launch()
        _ = app.buttons["Plan a training"].waitForExistence(timeout: 20)
        pause(1.5)
        mark("start")

        // 1. Activity: what the crew trained.
        snapshot("1-activity")
        pause(1.6)
        app.swipeUp(velocity: .slow)
        pause(1.0)
        app.swipeUp(velocity: .slow)
        pause(1.2)

        // 2. Plan a training.
        tap(app.buttons["Plan a training"])
        pause(1.0)
        if let day = Calendar.current.date(byAdding: .day, value: 2, to: Date()) {
            tap(app.buttons[Self.dayLabel(day)])
        }
        pause(0.5)
        tap(app.buttons["7:30 PM"])
        pause(0.6)
        snapshot("2-plan")
        app.swipeUp(velocity: .slow)
        pause(0.5)
        tap(button(startingWith: "Sarah"))
        pause(0.5)
        tap(button(startingWith: "Alex"))
        pause(0.9)
        snapshot("3-invite")
        tap(button(startingWith: "Send invites"))

        // 3. Session page: both accept within ~4 seconds.
        pause(5.0)
        snapshot("4-joined")

        // 4. Complete and share last session.
        tap(app.buttons["Back"])
        pause(0.4)
        tap(app.buttons["Training"])
        pause(0.6)
        tap(app.buttons["Past"])
        pause(0.8)
        tap(button(startingWith: "Complete and share"))
        pause(1.2)
        tap(app.buttons["Take photo"])
        pause(0.9)
        tap(app.buttons["Recent photo 1"])
        pause(1.4)
        snapshot("5-compose")
        tap(app.buttons["Complete & Share"])

        // 5. Celebrate: streaks tick up.
        pause(4.5)
        snapshot("6-celebrate")
        mark("end")
        pause(0.5)
    }

    // MARK: Helpers

    /// Recording marks, read from the test log by `scripts/record-app-preview.sh`.
    /// The simulator shares the host clock, so these line up with the recording.
    private func mark(_ name: String) {
        print(String(format: "APP_PREVIEW_MARK %@ %.3f", name, Date().timeIntervalSince1970))
    }

    private func pause(_ seconds: TimeInterval) {
        Thread.sleep(forTimeInterval: seconds)
    }

    private func button(startingWith prefix: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }

    private func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let element = element.firstMatch
        guard element.waitForExistence(timeout: 5) else {
            XCTFail("Missing \(element)", file: file, line: line)
            return
        }
        element.tap()
    }

    private func snapshot(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Matches `SessionDaySelection.accessibilityLabel(for:)`.
    private static func dayLabel(_ day: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEEE, MMMM d"
        return formatter.string(from: day)
    }
}
