import XCTest
import EventKit
@testable import IntentionalTrainingNotes

@MainActor
final class CalendarSyncTests: XCTestCase {
    private func isolatedDefaults() -> UserDefaults {
        UserDefaults(suiteName: "calendar-tests-\(UUID().uuidString)")!
    }

    private func event() -> CalendarSyncEvent {
        let start = Date().addingTimeInterval(86400)
        return CalendarSyncEvent(sessionID: "session-a", title: "BJJ · Open mat", location: "Home gym",
                                 notes: "Training with Sam", start: start, end: start.addingTimeInterval(7200))
    }

    private func connected(defaults: UserDefaults, google: CalendarGoogleStub,
                           apple: CalendarAppleStub? = nil) async -> CalendarSync {
        let sync = CalendarSync(defaults: defaults, accountID: "account-a", apple: apple ?? CalendarAppleStub(), google: google)
        sync.choose(.google)
        sync.update([event()])
        sync.setOn(true)
        await sync.waitForPendingWork()
        return sync
    }

    func testUnchangedRefreshDoesNotRewriteAndCancelledSessionIsRemoved() async {
        let google = CalendarGoogleStub()
        let sync = await connected(defaults: isolatedDefaults(), google: google)
        XCTAssertEqual(sync.status, .synced(1))
        XCTAssertEqual(google.written.count, 1)
        sync.refreshAccess()
        await sync.waitForPendingWork()
        XCTAssertEqual(google.written.count, 1)
        sync.update([])
        await sync.waitForPendingWork()
        XCTAssertEqual(google.removed, [GoogleCalendarWriter.eventID(for: "session-a")])
        XCTAssertEqual(sync.status, .synced(0))
    }

    func testOfflineSignOutRetainsCleanupAndDoesNotEnableAnotherAccount() async {
        let defaults = isolatedDefaults()
        let google = CalendarGoogleStub()
        let sync = await connected(defaults: defaults, google: google)
        google.removalFails = true
        await sync.signOut()
        XCTAssertFalse(sync.isOn)
        XCTAssertTrue(sync.cleanupPending)
        XCTAssertTrue(google.isConnected, "Keep this account's token only for deletion retries")
        let otherGoogle = CalendarGoogleStub(connected: false)
        let other = CalendarSync(defaults: defaults, accountID: "account-b",
                                 apple: CalendarAppleStub(), google: otherGoogle)
        XCTAssertFalse(other.isOn)
        XCTAssertFalse(other.googleConnected)
        XCTAssertFalse(other.cleanupPending)
        let restarted = CalendarSync(defaults: defaults, accountID: "account-a",
                                     apple: CalendarAppleStub(), google: google)
        restarted.setOn(true)
        await restarted.waitForPendingWork()
        XCTAssertFalse(restarted.isOn, "Never resume writes while old events still need cleanup")
        XCTAssertTrue(restarted.cleanupPending)
        google.removalFails = false
        restarted.refreshAccess()
        await restarted.waitForPendingWork()
        XCTAssertFalse(restarted.cleanupPending)
        XCTAssertFalse(google.isConnected)
        XCTAssertEqual(google.removed, [GoogleCalendarWriter.eventID(for: "session-a")])
        XCTAssertTrue(otherGoogle.removed.isEmpty)
    }

    func testTurningOffRetriesCleanupAfterRelaunch() async {
        let defaults = isolatedDefaults()
        let google = CalendarGoogleStub()
        let sync = await connected(defaults: defaults, google: google)
        google.removalFails = true
        sync.setOn(false)
        await sync.waitForPendingWork()
        XCTAssertTrue(sync.cleanupPending)
        google.removalFails = false
        let restarted = CalendarSync(defaults: defaults, accountID: "account-a",
                                     apple: CalendarAppleStub(), google: google)
        restarted.refreshAccess()
        await restarted.waitForPendingWork()
        XCTAssertFalse(restarted.cleanupPending)
        XCTAssertFalse(restarted.isOn)
    }

    func testSwitchingProvidersRetriesOldCalendarRemoval() async {
        let google = CalendarGoogleStub()
        let apple = CalendarAppleStub()
        let sync = await connected(defaults: isolatedDefaults(), google: google, apple: apple)
        google.removalFails = true
        sync.choose(.apple)
        await sync.waitForPendingWork()
        XCTAssertEqual(apple.written.count, 1)
        if case .failed = sync.status {} else { XCTFail("Failed old-calendar cleanup must be visible") }
        google.removalFails = false
        sync.refreshAccess()
        await sync.waitForPendingWork()
        XCTAssertEqual(sync.status, .synced(1))
        XCTAssertEqual(google.removed.count, 1)
        XCTAssertEqual(apple.written.count, 1)
    }

    func testLogoutHookRunsBeforeIdentityClears() async {
        let model = SocialAppModel(backend: BackendClient(configuration: nil, loadCredential: { nil }))
        model.userID = "calendar-test-account"
        var cleanupOwner: String?
        model.beforeSignOut = { cleanupOwner = model.userID }
        await model.logout()
        XCTAssertEqual(cleanupOwner, "calendar-test-account")
        XCTAssertNil(model.userID)
        model.beforeSignOut = nil
    }

    func testRuntimeAccountChangeReplacesCalendarConnection() {
        let model = SocialAppModel(backend: BackendClient(configuration: nil, loadCredential: { nil }))
        let ui = AppModel(live: true)
        let runtime = LiveMatMindRuntime(model: model, ui: ui)
        model.userID = UUID().uuidString
        runtime.sync()
        let first = ui.calendarSync
        let other = UUID().uuidString
        model.userID = other
        runtime.sync()
        XCTAssertEqual(ui.calendarSync.accountID, other)
        XCTAssertFalse(ui.calendarSync === first)
        XCTAssertFalse(ui.calendarSync.isOn)
        XCTAssertFalse(ui.calendarSnapshotReady, "An unloaded snapshot may never delete existing calendar events")
    }

    func testGoogleRejectsCallbackWithWrongStateBeforeTokenExchange() async {
        let google = GoogleCalendarWriter(clientID: "123.apps.googleusercontent.com", accountID: UUID().uuidString)
        do {
            try await google.connect { url, scheme in
                let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
                XCTAssertEqual(query.first { $0.name == "scope" }?.value, "https://www.googleapis.com/auth/calendar.events")
                XCTAssertEqual(query.first { $0.name == "code_challenge_method" }?.value, "S256")
                XCTAssertNotNil(query.first { $0.name == "state" }?.value)
                XCTAssertEqual(scheme, "com.googleusercontent.apps.123")
                return URL(string: "\(scheme):/oauthredirect?code=fake&state=wrong")!
            }
            XCTFail("A callback from another authorization request must be rejected")
        } catch {
            XCTAssertFalse(google.isConnected)
        }
    }

    func testGoogleEventIDsUseAllowedCharacters() {
        let id = GoogleCalendarWriter.eventID(for: "18c373df-59ae-4560-980a-a3adbb321770")
        XCTAssertTrue(id.allSatisfy { "0123456789abcdefghijklmnopqrstuv".contains($0) })
        XCTAssertTrue((5...1024).contains(id.count))
    }
}

@MainActor
private final class CalendarAppleStub: AppleCalendarWriting {
    var accessStatus: EKAuthorizationStatus = .fullAccess
    var hasAccess: Bool { accessStatus == .fullAccess }
    var written: [CalendarSyncEvent] = []
    func requestAccess() async -> Bool { hasAccess }
    func upsert(_ draft: CalendarSyncEvent, existingID: String?) throws -> String {
        written.append(draft)
        return draft.sessionID
    }
    func remove(eventID: String) throws {}
}

@MainActor
private final class CalendarGoogleStub: GoogleCalendarWriting {
    let clientID: String? = "test.apps.googleusercontent.com"
    var isConnected: Bool
    var removalFails = false
    var written: [CalendarSyncEvent] = []
    var removed: [String] = []
    init(connected: Bool = true) { isConnected = connected }
    func connect(_ authenticate: (URL, String) async throws -> URL) async throws { isConnected = true }
    func disconnect() async { isConnected = false }
    func upsert(_ draft: CalendarSyncEvent) async throws -> String {
        written.append(draft)
        return GoogleCalendarWriter.eventID(for: draft.sessionID)
    }
    func remove(eventID: String) async throws {
        if removalFails { throw URLError(.notConnectedToInternet) }
        removed.append(eventID)
    }
}
