import XCTest
import AVFoundation
import UIKit
import SwiftUI
import AuthenticationServices
@testable import IntentionalTrainingNotes

final class IntentionalTrainingNotesTests: XCTestCase {
    func testMemoryManifestSurvivesGalleryReplacementAndUploadCheckpoint() async throws {
        let queue = MemoryPublishQueue()
        let owner = UUID().uuidString
        let source = FileManager.default.temporaryDirectory.appendingPathComponent(owner + ".jpg")
        defer { try? FileManager.default.removeItem(at: source) }
        try Data([1, 2, 3]).write(to: source)
        do {
            let original = try await queue.stage(owner: owner, session: "session", media: [source.path],
                                                 knownIDs: [nil], caption: "First", attendees: [])
            let replacement = try await queue.stage(owner: owner, session: "session", media: [source.path],
                                                    knownIDs: [nil], caption: "Edited", attendees: [])
            let oldPaths = await queue.paths(original)
            let newPaths = await queue.paths(replacement)
            XCTAssertFalse(FileManager.default.fileExists(atPath: try XCTUnwrap(oldPaths.first)))
            XCTAssertTrue(FileManager.default.fileExists(atPath: try XCTUnwrap(newPaths.first)))
            await queue.complete(original)
            try await queue.record(replacement, index: 0, mediaID: "uploaded")
            let pending = await MemoryPublishQueue().pending(owner: owner)
            XCTAssertEqual(pending.map(\.id), [replacement.id])
            XCTAssertEqual(pending.first?.knownIDs, ["uploaded"])
        } catch {
            await queue.clear(owner: owner)
            throw error
        }
        await queue.clear(owner: owner)
    }

    func testCompletedSessionMediaVisibilityUsesSavedContributionsIncludingLoadingAndLegacyMedia() {
        var session = Session(id: "media-visibility", title: "Training", day: "Tue", date: 1,
                              month: "Dec", time: "12:15 PM", gym: "Academy", organizer: "me", people: [])
        XCTAssertFalse(SessionDetailSectionVisibility.showsMedia(for: session, isCompleted: true))
        XCTAssertTrue(SessionDetailSectionVisibility.showsMedia(for: session, isCompleted: false))

        session.photos = ["legacy-photo"]
        XCTAssertTrue(SessionDetailSectionVisibility.showsMedia(for: session, isCompleted: true))

        // The server's empty contribution list takes precedence over an older cached photo.
        session.photoContributions = []
        XCTAssertFalse(SessionDetailSectionVisibility.showsMedia(for: session, isCompleted: true))

        for author in ["me", "guest"] {
            for source in [nil, "saved-photo.jpg", "saved-video.mp4"] as [String?] {
                session.photoContributions = [SessionPhoto(id: "saved-media", author: author, source: source)]
                XCTAssertTrue(SessionDetailSectionVisibility.showsMedia(for: session, isCompleted: true),
                              "Saved media stays visible for either author, including during download")
            }
        }

        session.photoContributions = []
        XCTAssertFalse(SessionDetailSectionVisibility.showsMedia(for: session, isCompleted: true),
                       "Removing the last contribution hides the completed session's section")
    }

    func testCompletedSessionFocusSectionOnlyAppearsForSavedContent() {
        let cases = [
            ("empty completed organizer", false, true, true, false),
            ("empty completed guest", false, false, true, false),
            ("empty upcoming organizer", false, true, false, true),
            ("empty upcoming guest", false, false, false, false),
            ("populated completed organizer", true, true, true, true),
            ("populated completed guest", true, false, true, true),
            ("populated upcoming organizer", true, true, false, true),
            ("populated upcoming guest", true, false, false, true),
        ]

        for (name, hasFocus, isOrganizer, isCompleted, expected) in cases {
            XCTAssertEqual(
                SessionDetailSectionVisibility.showsFocus(
                    hasFocus: hasFocus,
                    isOrganizer: isOrganizer,
                    isCompleted: isCompleted
                ),
                expected,
                name
            )
        }
    }

    @MainActor
    func testWidgetSetupGuidePortsTheThreeStepVisualDesignToIOS() {
        XCTAssertEqual(WidgetPromptSheet.setupTitle, "Track your training")
        XCTAssertEqual(WidgetPromptSheet.setupSteps, [
            .init(title: "Press and hold", detail: "An empty area on your Home Screen.", icon: "hand"),
            .init(title: "Open the widget gallery", detail: "Tap Edit, then Add Widget.", icon: "layout-dashboard"),
            .init(title: "Add Your rhythm", detail: "Pick Mat Monkey, choose a size, and place it.", icon: "plus"),
        ])
    }

    @MainActor
    func testFirstTimeProfileUsesServerPhoneLengthRules() {
        XCTAssertTrue(FirstTimeProfileSetup.isValidPhone(countryCode: "+1", number: "555 000 1234"))
        XCTAssertTrue(FirstTimeProfileSetup.isValidPhone(countryCode: "+84", number: "912345678"))
        XCTAssertFalse(FirstTimeProfileSetup.isValidPhone(countryCode: "+1", number: "12345"))
        XCTAssertFalse(FirstTimeProfileSetup.isValidPhone(countryCode: "+44", number: "12345678901234"))
        XCTAssertFalse(FirstTimeProfileSetup.isValidPhone(countryCode: "+1", number: ""))
    }

    @MainActor
    func testParticipantCanPostPhotoWithCommentAndReplyWithoutHostPublication() async throws {
        let ui = AppModel(live: false)
        ui.run(.participantPhotos)
        let id = "participant-photos"
        let saved = await ui.postParticipantPhoto(id, photo: "group-class", comment: " Great rounds! ", replacing: nil)
        XCTAssertTrue(saved)
        let first = try XCTUnwrap(ui.findSession(id)?.sessionPhotos.first { $0.author == "me" })
        XCTAssertEqual(first.comments.map(\.text), ["Great rounds!"])
        XCTAssertEqual(first.comments.first?.who, "me")
        let action = UUID()
        let replied = await ui.addPhotoComment(first.id, text: " Thanks for training ", actionID: action)
        XCTAssertTrue(replied)
        let retried = await ui.addPhotoComment(first.id, text: " Thanks for training ", actionID: action)
        XCTAssertTrue(retried)
        let updated = try XCTUnwrap(ui.findSession(id)?.sessionPhotos.first { $0.id == first.id })
        XCTAssertEqual(updated.comments.map(\.text), ["Great rounds!", "Thanks for training"])
        let blank = await ui.addPhotoComment(first.id, text: "   ", actionID: UUID())
        XCTAssertFalse(blank)
        let oversized = await ui.addPhotoComment(first.id, text: String(repeating: "a", count: 2001), actionID: UUID())
        XCTAssertFalse(oversized)
        let reply = try XCTUnwrap(updated.comments.last)
        let deleted = await ui.deletePhotoComment(first.id, comment: reply)
        XCTAssertTrue(deleted)
        XCTAssertEqual(ui.findSession(id)?.sessionPhotos.first { $0.id == first.id }?.comments.count, 1)
        let original = try XCTUnwrap(ui.findSession(id)?.sessionPhotos.first { $0.id == first.id })
        let refused = await ui.postParticipantPhoto(id, photo: "coach-help", comment: String(repeating: "a", count: 2001),
                                                    replacing: first.id)
        XCTAssertFalse(refused)
        XCTAssertEqual(ui.findSession(id)?.sessionPhotos.first { $0.id == first.id }, original)
    }

    @MainActor
    func testSharedPostAudienceIsHostControlledAndSurvivesPublishing() async throws {
        let ui = AppModel(live: false)
        let session = try XCTUnwrap(ui.toComplete)
        XCTAssertEqual(session.postAudience, .friends)
        let changed = await ui.setPostAudience(session.id, audience: .everyone, expected: .friends)
        XCTAssertTrue(changed)
        let stale = await ui.setPostAudience(session.id, audience: .friends, expected: .friends)
        XCTAssertFalse(stale)
        XCTAssertEqual(ui.findSession(session.id)?.postAudience, .everyone)
        let result = try XCTUnwrap(ui.publish(session.id, photo: nil, caption: "Good rounds", people: session.going))
        XCTAssertEqual(result.post.sessionID, session.id)
        XCTAssertEqual(result.post.audience, .everyone)
        let narrowed = await ui.setPostAudience(session.id, audience: .friends, expected: .everyone)
        XCTAssertTrue(narrowed)
        XCTAssertEqual(ui.post(result.post.id)?.audience, .friends)
        ui.run(.participantPhotos)
        let guestChange = await ui.setPostAudience("participant-photos", audience: .everyone, expected: .friends)
        XCTAssertFalse(guestChange)
    }

    @MainActor
    func testLivePhotoCommentsHydrateForPostReadersWithoutPrivateSessionAccess() throws {
        let model = SocialAppModel()
        model.userID = "reader"
        model.snapshot = try JSONDecoder().decode(SocialSnapshot.self, from: Data(#"""
        {"participant_photos_available":true,"session_photo_comments_available":true,
         "profiles":[{"id":"guest","name":"Guest"},{"id":"host","name":"Host"}],"friendships":[],
         "sessions":[],"participants":[],"tags":[],"likes":[],"comments":[],"credits":[],"notifications":[],
         "posts":[{"id":"post","session_id":"private-session","author":"host","audience":"everyone"}],
         "media":[{"id":"guest-image","owner":"guest","session_id":"private-session","state":"ready","session_photo":true}],
         "photo_comments":[{"id":"comment","media_id":"guest-image","author":"guest","body":"Great rounds","created_at":"2026-11-08T19:00:00Z"}]}
        """#.utf8))
        let ui = AppModel(live: true)
        let runtime = LiveMatMindRuntime(model: model, ui: ui)
        runtime.sync()
        XCTAssertTrue(ui.photoCommentsAvailable)
        XCTAssertNil(ui.findSession("private-session"), "Post access must not grant private session metadata")
        let post = try XCTUnwrap(ui.post("post"))
        XCTAssertEqual(post.audience, .everyone)
        let photo = try XCTUnwrap(post.photoContributions.first)
        XCTAssertNil(photo.source, "The photo and discussion remain visible while image bytes load")
        XCTAssertEqual(photo.author, "guest")
        XCTAssertEqual(photo.comments.first?.text, "Great rounds")
        XCTAssertEqual(photo.comments.first?.cloudID, "comment")
        model.snapshot.media = []
        model.snapshot.photo_comments = []
        runtime.sync()
        XCTAssertTrue(try XCTUnwrap(ui.post("post")).photoContributions.isEmpty)
        model.userID = nil
        runtime.sync()
        XCTAssertFalse(ui.photoCommentsAvailable)
        XCTAssertTrue(ui.posts.isEmpty)
    }

    @MainActor
    func testPhotoCommentCapabilityIsAbsentInLegacyCaches() async throws {
        let legacy = try JSONDecoder().decode(SocialSnapshot.self, from: Data(#"{"profiles":[],"friendships":[],"sessions":[],"participants":[],"posts":[],"tags":[],"likes":[],"comments":[],"credits":[],"media":[],"notifications":[]}"#.utf8))
        XCTAssertNil(legacy.session_photo_comments_available)
        XCTAssertNil(legacy.photo_comments)
        let ui = AppModel(live: true)
        let runtime = TrainingRuntimeStub()
        var sent = false
        runtime.command = { _, _ in sent = true; return true }
        ui.runtime = runtime
        let reply = await ui.addPhotoComment("photo", text: "New feature", actionID: UUID())
        let audience = await ui.setPostAudience("session", audience: .everyone, expected: .friends)
        XCTAssertFalse(reply)
        XCTAssertFalse(audience)
        XCTAssertFalse(sent, "Old backends must not receive unsupported photo discussion commands")
    }

    @MainActor
    func testMixedSessionGalleryLimitOrderAndCaptionOnlyPublishing() async throws {
        let ui = AppModel(live: false)
        ui.toComplete?.startsAt = Date().addingTimeInterval(-3600)
        let session = try XCTUnwrap(ui.toComplete)
        let sources = ["/tmp/one.jpg", "/tmp/two.mp4", "/tmp/three.mov", "/tmp/four.jpg", "/tmp/five.m4v"]
        let saved = await ui.saveSessionMedia(session.id, media: sources)
        XCTAssertTrue(saved)
        XCTAssertEqual(ui.findSession(session.id)?.usesMediaGallery, true)
        XCTAssertEqual(ui.findSession(session.id)?.photos, sources)
        XCTAssertFalse(ui.isCompleted(try XCTUnwrap(ui.findSession(session.id))))
        XCTAssertFalse(SessionMedia.valid(sources + ["/tmp/six.jpg"]))
        let refused = await ui.saveSessionMedia(session.id, media: sources + ["/tmp/six.jpg"])
        XCTAssertFalse(refused)
        XCTAssertEqual(ui.findSession(session.id)?.photos, sources)
        XCTAssertNil(ui.publish(session.id, media: sources + ["/tmp/six.jpg"], caption: "", people: session.going))
        let result = try XCTUnwrap(ui.publish(session.id, media: sources, caption: "", people: session.going))
        XCTAssertEqual(result.post.gallery, sources)
        XCTAssertEqual(ui.post(result.post.id)?.gallery, sources)
        XCTAssertEqual(ui.findSession(session.id)?.photos, sources)
        let cleared = await ui.saveSessionMedia(session.id, media: [])
        XCTAssertTrue(cleared)
        XCTAssertEqual(ui.post(result.post.id)?.gallery, sources, "Changing the session never changes a published gallery")
        let captionOnly = AppModel(live: false)
        let other = try XCTUnwrap(captionOnly.toComplete)
        XCTAssertNotNil(captionOnly.publish(other.id, media: [], caption: "Great rounds", people: other.going))
        XCTAssertFalse(SessionMedia.valid(["same.jpg", "same.jpg"]))
        XCTAssertTrue(SessionMedia.isVideo("/tmp/two.MOV"))
        XCTAssertEqual(SessionMedia.contentType("/tmp/two.MOV"), "video/quicktime")
    }

    @MainActor
    func testLiveGalleryHydratesOrderedVideoFilesAndFallsBackForNullLegacySelection() async throws {
        let model = SocialAppModel()
        model.userID = "host"
        model.snapshot = try JSONDecoder().decode(SocialSnapshot.self, from: Data(#"""
        {"session_media_available":true,"participant_photos_available":true,
         "profiles":[],"friendships":[],"participants":[],"tags":[],"likes":[],"comments":[],"credits":[],"notifications":[],
         "sessions":[{"id":"session","organizer":"host","status":"completed","starts_at":"2026-11-04T20:00:00Z","media_ids":["video","image"]}],
         "posts":[{"id":"post","session_id":"session","author":"host","media_id":"video","media_ids":["video","image"]}],
         "media":[{"id":"image","owner":"host","session_id":"session","state":"ready","session_photo":false,"object_key":"host/image.jpg"},
                  {"id":"video","owner":"host","session_id":"session","state":"ready","session_photo":true,"object_key":"host/video.mp4"}]}
        """#.utf8))
        let ui = AppModel(live: true)
        let runtime = LiveMatMindRuntime(model: model, ui: ui) { key, _ in Data(key.utf8) }
        runtime.sync()
        XCTAssertEqual(ui.findSession("session")?.mediaLoading, true)
        await runtime.loadPhotos()
        XCTAssertEqual(ui.findSession("session")?.mediaLoading, false)
        XCTAssertTrue(ui.sessionMediaAvailable)
        let gallery = try XCTUnwrap(ui.post("post")).gallery
        XCTAssertEqual(gallery.count, 2)
        XCTAssertTrue(SessionMedia.isVideo(gallery[0]))
        XCTAssertFalse(SessionMedia.isVideo(gallery[1]))
        XCTAssertEqual(ui.findSession("session")?.photos, gallery)
        XCTAssertEqual(ui.findSession("session")?.sessionPhotos.map(\.source), gallery.map(Optional.some))
        model.snapshot.sessions[0].values["media_ids"] = .null
        runtime.sync()
        XCTAssertEqual(ui.findSession("session")?.photos.count, 1, "NULL keeps the old single-photo slot")
        XCTAssertEqual(ui.findSession("session")?.usesMediaGallery, false)
        model.userID = nil
        runtime.sync()
        XCTAssertFalse(ui.sessionMediaAvailable)
        XCTAssertTrue(ui.posts.isEmpty)
    }

    @MainActor
    func testParticipantPhotoDraftKeepsItsExpectedVersionUntilReopened() async throws {
        let ui = AppModel(live: false)
        ui.run(.participantPhotos)
        let add = ParticipantPhotoDraft(sessionID: "participant-photos", replacingPhotoID: nil)
        let posted = await ui.postParticipantPhoto(add.sessionID, photo: "group-class", replacing: add.replacingPhotoID)
        XCTAssertTrue(posted)
        let first = try XCTUnwrap(ui.findSession(add.sessionID)?.sessionPhotos.first { $0.author == "me" })

        // The same value drives sheet presentation, labels, and the expected ID on save.
        let replacement = ParticipantPhotoDraft(sessionID: add.sessionID, replacingPhotoID: first.id)
        let composer = ParticipantPhotoComposer(draft: replacement)
        XCTAssertEqual(composer.draft.replacingPhotoID, first.id)
        let saved = await ui.postParticipantPhoto(composer.draft.sessionID, photo: "coach-help",
                                                 replacing: composer.draft.replacingPhotoID)
        XCTAssertTrue(saved, "Opening Replace must carry the existing slot ID, including on its first presentation")
        let second = try XCTUnwrap(ui.findSession(add.sessionID)?.sessionPhotos.first { $0.author == "me" })

        // Refreshing the session must not silently retarget an already-open draft.
        let stale = await ui.postParticipantPhoto(replacement.sessionID, photo: "group-class", replacing: replacement.replacingPhotoID)
        XCTAssertFalse(stale)
        XCTAssertEqual(ui.findSession(add.sessionID)?.sessionPhotos.first { $0.author == "me" }, second)
        let reopened = ParticipantPhotoDraft(sessionID: add.sessionID, replacingPhotoID: second.id)
        XCTAssertNotEqual(reopened.id, replacement.id, "Reopening starts a fresh sheet and photo picker")
        let replacedAgain = await ui.postParticipantPhoto(reopened.sessionID, photo: "group-class", replacing: reopened.replacingPhotoID)
        XCTAssertTrue(replacedAgain)
        let photos = try XCTUnwrap(ui.findSession(add.sessionID)).sessionPhotos
        XCTAssertEqual(photos.filter { $0.author == "me" }.count, 1)
        XCTAssertEqual(photos.first { $0.author == "sarah" }?.source, "roll-gi")
    }

    @MainActor
    func testParticipantPhotoCommentSurvivesReplacementAndValidation() async throws {
        let ui = AppModel(live: false)
        ui.run(.participantPhotos)
        let saved = await ui.postParticipantPhoto("participant-photos", photo: "group-class", comment: " Great rounds! ", replacing: nil)
        XCTAssertTrue(saved)
        let first = try XCTUnwrap(ui.findSession("participant-photos")?.sessionPhotos.first { $0.author == "me" })
        XCTAssertEqual(first.comment, "Great rounds!")
        let refused = await ui.postParticipantPhoto("participant-photos", photo: "coach-help", comment: String(repeating: "a", count: 2001), replacing: first.id)
        XCTAssertFalse(refused)
        XCTAssertEqual(ui.findSession("participant-photos")?.sessionPhotos.first { $0.author == "me" }, first)
        let replaced = await ui.postParticipantPhoto("participant-photos", photo: "coach-help", comment: "New memory", replacing: first.id)
        XCTAssertTrue(replaced)
        XCTAssertEqual(ui.findSession("participant-photos")?.sessionPhotos.first { $0.author == "me" }?.comment, "New memory")
    }

    @MainActor
    func testParticipantPhotoSlotPreservesTheHostPhotoAttendanceAndMemory() async throws {
        let ui = AppModel(live: false)
        ui.run(.participantPhotos)
        let id = "participant-photos"
        let original = try XCTUnwrap(ui.findSession(id))
        let posts = ui.posts
        XCTAssertTrue(ui.canPostParticipantPhoto(original))
        let saved = await ui.postParticipantPhoto(id, photo: "group-class", replacing: nil)
        XCTAssertTrue(saved)
        let first = try XCTUnwrap(ui.findSession(id)?.sessionPhotos.first { $0.author == "me" })
        XCTAssertEqual(ui.findSession(id)?.sessionPhotos.count, 2)
        let stalePost = await ui.postParticipantPhoto(id, photo: "coach-help", replacing: nil)
        XCTAssertFalse(stalePost, "A stale device cannot overwrite a photo it has not seen")
        let changed = await ui.postParticipantPhoto(id, photo: "coach-help", replacing: first.id)
        XCTAssertTrue(changed)
        let second = try XCTUnwrap(ui.findSession(id)?.sessionPhotos.first { $0.author == "me" })
        XCTAssertNotEqual(first.id, second.id)
        XCTAssertEqual(second.source, "coach-help")
        let other = await ui.removeParticipantPhoto(id, photoID: "roll-gi")
        XCTAssertFalse(other, "Guests cannot remove the host photo")
        let staleRemove = await ui.removeParticipantPhoto(id, photoID: first.id)
        XCTAssertFalse(staleRemove)
        let removed = await ui.removeParticipantPhoto(id, photoID: second.id)
        XCTAssertTrue(removed)
        let final = try XCTUnwrap(ui.findSession(id))
        XCTAssertEqual(final.sessionPhotos.map(\.source), ["roll-gi"])
        XCTAssertEqual(final.people, original.people)
        XCTAssertEqual(final.focusItems, original.focusItems)
        XCTAssertEqual(final.photos, original.photos)
        XCTAssertEqual(ui.posts, posts, "A participant photo never creates or edits the host memory")
    }

    @MainActor
    func testParticipantPhotosRequireElapsedTrainingAndConfirmedAttendance() throws {
        let ui = AppModel(live: false)
        ui.run(.participantPhotos)
        var session = try XCTUnwrap(ui.findSession("participant-photos"))
        let now = Date()
        session.startsAt = now.addingTimeInterval(3600)
        XCTAssertFalse(ui.canPostParticipantPhoto(session, now: now))
        session.startsAt = now.addingTimeInterval(-3600)
        for status in [RSVP.invited, .declined] {
            session.set("me", status)
            XCTAssertFalse(ui.canPostParticipantPhoto(session, now: now))
        }
        session.set("me", .going)
        session.people[1].attended = false
        XCTAssertFalse(ui.canPostParticipantPhoto(session, now: now))
        session.people[1].attended = true
        let live = AppModel(live: true)
        XCTAssertFalse(live.canPostParticipantPhoto(session, now: now), "Old servers must not expose unsupported commands")
        live.participantPhotosAvailable = true
        XCTAssertTrue(live.canPostParticipantPhoto(session, now: now))
    }

    @MainActor
    func testOpenMatsWaitlistSavesPerAccountAndKeepsStateOnFailure() async {
        let account = "open-mats-\(UUID().uuidString)"
        let key = "matmonkeys.openMatsWaitlist.\(account)"
        defer { UserDefaults.standard.removeObject(forKey: key) }
        let ui = AppModel(live: true), runtime = TrainingRuntimeStub()
        var calls: [(String, Bool?)] = []
        var succeeds = true
        runtime.command = { operation, payload in
            calls.append((operation, payload["joined"] as? Bool))
            return succeeds
        }
        ui.runtime = runtime
        ui.loadMonkeyPrompt(account: account)
        XCTAssertFalse(ui.openMatsWaitlisted, "A new account isn't on the list")

        await ui.setOpenMatsWaitlist(true)
        XCTAssertTrue(ui.openMatsWaitlisted)
        XCTAssertEqual(calls.map(\.0), ["set_open_mat_waitlist"])
        XCTAssertEqual(calls.last?.1, true)
        XCTAssertTrue(UserDefaults.standard.bool(forKey: key), "The answer is remembered for this account")
        XCTAssertTrue(ui.openMatsConfirmationVisible, "The visit where you join shows the confirmation")
        ui.settleOpenMatsConfirmation()
        XCTAssertFalse(ui.openMatsConfirmationVisible, "Leaving the app shrinks the card to its map")
        XCTAssertTrue(ui.openMatsWaitlisted, "Still on the list")

        await ui.setOpenMatsWaitlist(true)
        XCTAssertEqual(calls.count, 1, "Joining again sends nothing")

        succeeds = false
        await ui.setOpenMatsWaitlist(false)
        XCTAssertTrue(ui.openMatsWaitlisted, "A failed undo keeps the member on the list")
        XCTAssertTrue(UserDefaults.standard.bool(forKey: key))

        succeeds = true
        await ui.setOpenMatsWaitlist(false)
        XCTAssertFalse(ui.openMatsWaitlisted)
        XCTAssertEqual(calls.last?.1, false)
        XCTAssertFalse(UserDefaults.standard.bool(forKey: key))

        await ui.setOpenMatsWaitlist(true)
        ui.clearLiveData()
        XCTAssertFalse(ui.openMatsWaitlisted, "Signing out forgets the card state")
        ui.runtime = runtime
        ui.loadMonkeyPrompt(account: account)
        XCTAssertTrue(ui.openMatsWaitlisted, "Signing back in restores it")
        XCTAssertFalse(ui.openMatsConfirmationVisible, "A later visit shows just the map")
    }

    @MainActor
    func testParticipantPhotoFailureAndAttendanceCorrectionKeepSlotsConsistent() async throws {
        let ui = AppModel(live: false)
        ui.run(.participantPhotos)
        let session = try XCTUnwrap(ui.findSession("participant-photos"))
        ui.runtime = TrainingRuntimeStub()
        let failed = await ui.postParticipantPhoto(session.id, photo: "group-class", replacing: nil)
        XCTAssertFalse(failed)
        XCTAssertEqual(ui.findSession(session.id), session, "Failed uploads must leave the session intact")
        ui.runtime = nil
        let saved = await ui.postParticipantPhoto(session.id, photo: "group-class", replacing: nil)
        XCTAssertTrue(saved)
        let corrected = await ui.removeOwnTrainingAttendance(try XCTUnwrap(ui.findSession(session.id)))
        XCTAssertTrue(corrected)
        XCTAssertFalse(try XCTUnwrap(ui.findSession(session.id)).sessionPhotos.contains { $0.author == "me" })
    }

    @MainActor
    func testLiveParticipantPhotosCarryAuthorsBeforeDownloadAndKeepHostComposerSeparate() async throws {
        let model = SocialAppModel()
        model.userID = "guest"
        model.snapshot = try JSONDecoder().decode(SocialSnapshot.self, from: Data(#"""
        {"participant_photos_available":true,"profiles":[],"friendships":[],
         "sessions":[{"id":"session","organizer":"host","status":"completed","starts_at":"2026-11-04T20:00:00Z"}],
         "participants":[{"session_id":"session","user_id":"host","rsvp":"going","attended":true},
                         {"session_id":"session","user_id":"guest","rsvp":"going","attended":true}],
         "posts":[{"id":"memory","session_id":"session","author":"host"}],"tags":[],"likes":[],"comments":[],"credits":[],"notifications":[],
         "media":[{"id":"host-image","owner":"host","session_id":"session","state":"ready","session_photo":true,"object_key":"host/image.jpg"},
                  {"id":"guest-image","owner":"guest","session_id":"session","state":"ready","session_photo":true,"comment":"Great rounds!","object_key":"guest/image.jpg"},
                  {"id":"replaced","owner":"guest","session_id":"session","state":"ready","session_photo":false,"object_key":"guest/old.jpg"}]}
        """#.utf8))
        let ui = AppModel(live: true)
        let runtime = LiveMatMindRuntime(model: model, ui: ui) { key, _ in Data(key.utf8) }
        runtime.sync()
        let loading = try XCTUnwrap(ui.findSession("session"))
        XCTAssertEqual(loading.sessionPhotos.map(\.author), ["host", "me"])
        XCTAssertEqual(loading.sessionPhotos.first { $0.author == "me" }?.comment, "Great rounds!")
        XCTAssertEqual(ui.post("memory")?.photoContributions.map(\.comment), ["Great rounds!"])
        XCTAssertEqual(ui.post("memory")?.photoContributions.map(\.id), ["guest-image"])
        XCTAssertTrue(loading.sessionPhotos.allSatisfy { $0.source == nil }, "Loading never hides an existing slot or its author")
        await runtime.loadPhotos()
        let loaded = try XCTUnwrap(ui.findSession("session"))
        XCTAssertEqual(loaded.sessionPhotos.count, 2, "Detached images cannot reappear after refresh")
        XCTAssertEqual(loaded.sessionPhotos.first { $0.author == "me" }?.comment, "Great rounds!")
        XCTAssertTrue(loaded.sessionPhotos.allSatisfy { $0.source != nil })
        XCTAssertEqual(loaded.photos.count, 1, "The host's composer must not preselect a guest photo")
        XCTAssertEqual(try String(contentsOfFile: XCTUnwrap(loaded.photos.first), encoding: .utf8), "host/image.jpg")
        model.userID = nil
        runtime.sync()
        XCTAssertNil(ui.findSession("session"))
        XCTAssertFalse(ui.participantPhotosAvailable)
    }

    @MainActor
    func testHostPreviewSelectsOneSessionPhotoWithoutPublishing() async throws {
        let ui = AppModel(live: false)
        let session = try XCTUnwrap(ui.toComplete)
        let first = await ui.saveSessionPhoto(session.id, photo: "roll-gi")
        let second = await ui.saveSessionPhoto(session.id, photo: "group-class")
        XCTAssertTrue(first && second)
        XCTAssertEqual(ui.findSession(session.id)?.sessionPhotos.map(\.source), ["group-class"])
        XCTAssertFalse(ui.isCompleted(try XCTUnwrap(ui.findSession(session.id))))
    }

    func testNotificationDestinationsUseTheirOwnEntityIDs() {
        let cases: [(AppNotification.Kind, Route)] = [
            (.invite, .session(id: "target")), (.joined, .session(id: "target")),
            (.declined, .session(id: "target", focus: .attendee("actor"))), (.sessionPhoto, .session(id: "target")),
            (.comment, .post(id: "target")), (.published, .post(id: "target")),
            (.like, .post(id: "target")), (.mention, .post(id: "target")),
            (.friend, .friend(id: "actor")), (.goalShare, .sharedGoal(id: "target")),
            (.goalUpdate, .sharedGoal(id: "target"))
        ]
        for (kind, expected) in cases {
            let note = AppNotification(id: "notification", kind: kind, who: "actor", session: "target", time: "now")
            XCTAssertEqual(note.destination, expected, "Incorrect destination for \(kind)")
            XCTAssertEqual(AppNotification.destination(kind: kind, entityID: kind == .friend ? "actor" : "target", actorID: "actor"), expected,
                           "Push and in-app destinations must agree")
        }
        let first = AppNotification(id: "first", kind: .like, who: "actor", session: "first-post", time: "now")
        let second = AppNotification(id: "second", kind: .like, who: "actor", session: "second-post", time: "now")
        XCTAssertEqual(first.destination, .post(id: "first-post"))
        XCTAssertEqual(second.destination, .post(id: "second-post"))
    }

    func testNotificationsWithoutTargetsNeverFallBackToAnotherActivity() {
        XCTAssertEqual(AppNotification.destination(kind: .declined, entityID: "session"), .session(id: "session", focus: .guestList))
        for kind: AppNotification.Kind in [.invite, .joined, .declined, .sessionPhoto, .comment, .published, .like, .mention, .friend, .goalShare, .goalUpdate] {
            for entityID: String? in [nil, "", "  "] {
                XCTAssertNil(AppNotification.destination(kind: kind, entityID: entityID))
            }
        }
        XCTAssertNil(AppNotification(id: "missing", kind: .like, who: "actor", time: "now").destination)
        XCTAssertEqual(AppNotification(id: "friend", kind: .friend, who: "actor", time: "now").destination, .friend(id: "actor"))
    }

    @MainActor
    func testPreviewNotificationsReferToTheActivityTheyDescribe() {
        let ui = AppModel(live: false)
        for note in ui.notifications {
            XCTAssertNotNil(note.destination)
            switch note.destination {
            case .post(let id, _, _):
                let post = ui.post(id)
                XCTAssertNotNil(post)
                if let photo = note.photo { XCTAssertEqual(photo, post?.photo) }
            case .session(let id, _): XCTAssertNotNil(ui.findSession(id))
            case .sharedGoal(let id): XCTAssertNotNil(ui.sharedGoal(id))
            default: break
            }
        }
    }

    @MainActor
    func testActivityPlansExcludePastAndStartedPlansWithoutChangingMemories() {
        let ui = AppModel(live: true)
        ui.quickTrainingLogBackendAvailable = true
        let now = ISO8601DateFormatter().date(from: "2026-11-07T12:00:00Z")!
        func plan(_ id: String, privacy: Privacy = .link, rsvp: RSVP = .going, offset: TimeInterval = 60) -> Session {
            Session(id: id, title: id, day: "Fri", date: 15, month: "Jan", time: "6:00 PM", gym: "Gym",
                    organizer: "me", privacy: privacy, people: [Attendee(id: "me", status: rsvp)],
                    startsAt: now.addingTimeInterval(offset))
        }
        ui.upcoming = [plan("private", privacy: .friends), plan("later", offset: 120), plan("started", offset: 0),
                       plan("yesterday", offset: -86400), plan("declined", rsvp: .declined), plan("earlier")]
        for enabled in [false, true] {
            ui.quickTrainingLogBackendAvailable = enabled
            XCTAssertEqual(ui.activityPlans(at: now).map(\.id), ["earlier", "private", "later"])
            XCTAssertTrue(ui.activityPlans(at: now.addingTimeInterval(120)).isEmpty,
                          "Plans leave Coming up at their scheduled start, regardless of quick logs")
            XCTAssertEqual(Set(ui.trainingSessions(past: true, relativeTo: now).map(\.id)),
                           Set(["yesterday", "started"]), "Past plans remain accessible in Training")
        }
        XCTAssertTrue(ui.posts.isEmpty, "An upcoming entry never creates a completed memory")
        ui.upcoming.removeAll { $0.id == "earlier" }
        XCTAssertEqual(ui.activityPlans(at: now).map(\.id), ["private", "later"], "Cancelling removes the plan from Activity")
    }

    @MainActor
    func testComingUpIncludesEveryCommittedFuturePlanOnceWithOrWithoutQuickLogs() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        for supportsQuickLogs in [false, true] {
            let ui = AppModel(live: true)
            ui.quickTrainingLogBackendAvailable = supportsQuickLogs
            func plan(_ id: String, privacy: Privacy = .friends, organizer: String = "me",
                      rsvp: RSVP? = .going, offset: TimeInterval = 60) -> Session {
                Session(id: id, title: id, day: "Fri", date: 15, month: "Jan", time: "6:00 PM", gym: "Gym",
                        organizer: organizer, privacy: privacy, people: rsvp.map { [Attendee(id: "me", status: $0)] } ?? [],
                        startsAt: now.addingTimeInterval(offset))
            }
            let solo = plan("solo", offset: 30)
            let joined = plan("joined", organizer: "friend", offset: 120)
            let completed = plan("completed", offset: 150)
            ui.upcoming = [joined, plan("link", privacy: .link), solo,
                           plan("invited", organizer: "friend", rsvp: .invited),
                           plan("declined", rsvp: .declined), plan("stranger", organizer: "friend", rsvp: nil),
                           completed]
            ui.discoverableSessions = [solo, joined]
            ui.completedSessions = [completed]
            // The nearest-session pointer must not create a second card or hide another plan.
            ui.toComplete = solo
            XCTAssertEqual(ui.activityPlans(at: now).map(\.id), ["solo", "link", "joined"],
                           "All future plans belong in Coming up regardless of privacy or quick-log support")
            XCTAssertTrue(ui.posts.isEmpty, "Listing a future plan must not publish a social post")
        }
    }

    @MainActor
    func testFriendsOpenSessionShowsInOpenFromCrewUntilJoinedAndLeavesAfterCompletion() throws {
        let model = SocialAppModel()
        model.userID = "owner"
        model.snapshot.activity_sessions = try JSONDecoder().decode([SocialRow].self, from: Data(#"""
        [{"id":"open","organizer":"friend","title":"Open rolls","starts_at":"2099-01-01T18:00:00Z","venue":"Gym","status":"planned","join_mode":"link"}]
        """#.utf8))
        model.snapshot.participants = try JSONDecoder().decode([SocialRow].self, from: Data(#"""
        [{"session_id":"open","user_id":"friend","rsvp":"going"}]
        """#.utf8))
        let ui = AppModel(live: true)
        let runtime = LiveMatMindRuntime(model: model, ui: ui)
        runtime.sync()
        XCTAssertTrue(ui.activityPlans().isEmpty, "An unanswered open session is not one of your plans")
        XCTAssertTrue(ui.plannedSessions.isEmpty)
        XCTAssertEqual(ui.openCrewSessions().map(\.id), ["open"], "Friends' open sessions show under Open from your crew")
        XCTAssertEqual(ui.findSession("open")?.going, ["friend"], "The ticket opens read-only details before joining")
        model.snapshot.participants += try JSONDecoder().decode([SocialRow].self, from: Data(#"""
        [{"session_id":"open","user_id":"owner","rsvp":"going"}]
        """#.utf8))
        model.snapshot.sessions = model.snapshot.activity_sessions ?? []
        model.snapshot.activity_sessions = []
        runtime.sync()
        XCTAssertEqual(ui.plannedSessions.map(\.id), ["open"])
        XCTAssertEqual(ui.activityPlans().map(\.id), ["open"], "Joining keeps just one Activity entry")
        XCTAssertTrue(ui.discoverableSessions.isEmpty)
        XCTAssertTrue(ui.openCrewSessions().isEmpty, "Joined sessions move out of Open from your crew")
        model.snapshot.sessions[0].values["status"] = .string("completed")
        runtime.sync()
        XCTAssertTrue(ui.activityPlans().isEmpty)
        XCTAssertTrue(ui.plannedSessions.isEmpty)
        XCTAssertTrue(ui.openCrewSessions().isEmpty, "Completed sessions leave the crew section")
        model.userID = nil
        runtime.sync()
        XCTAssertTrue(ui.discoverableSessions.isEmpty)
    }

    @MainActor
    func testOpenFromCrewExcludesJoinedInvitedDeclinedPastAndFriendsOnlySessions() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let ui = AppModel(live: true)
        func openSession(_ id: String, privacy: Privacy = .link, rsvp: RSVP? = nil, offset: TimeInterval = 3600) -> Session {
            Session(id: id, title: id, day: "Fri", date: 15, month: "Jan", time: "6:00 PM", gym: "Gym", organizer: "friend",
                    privacy: privacy, people: [Attendee(id: "friend", status: .going)] + (rsvp.map { [Attendee(id: "me", status: $0)] } ?? []),
                    startsAt: now.addingTimeInterval(offset))
        }
        let joined = openSession("joined", rsvp: .going)
        ui.upcoming = [joined]
        ui.discoverableSessions = [openSession("later", offset: 7200), openSession("soon"), openSession("past", offset: -60),
                                   openSession("friends", privacy: .friends), openSession("declined", rsvp: .declined),
                                   openSession("invited", rsvp: .invited), joined]
        XCTAssertEqual(ui.openCrewSessions(at: now).map(\.id), ["soon", "later"])
        XCTAssertEqual(ui.activityPlans(at: now).map(\.id), ["joined"], "Already joined sessions appear once in Coming up")
    }

    @MainActor
    func testJoiningPreviewOpenSessionMovesTicketToComingUp() {
        let ui = AppModel(live: false)
        ui.upcoming = []; ui.completedSessions = []; ui.toComplete = nil; ui.drafts = []
        ui.discoverableSessions = [Session(id: "open", title: "Friday night rounds", day: "Fri", date: 15, month: "Jan", time: "6:00 PM",
                                           gym: "Gym", organizer: "lena", privacy: .link, people: [Attendee(id: "lena", status: .going)],
                                           startsAt: Date().addingTimeInterval(3600))]
        XCTAssertEqual(ui.openCrewSessions().map(\.id), ["open"])
        ui.rsvp("open", .going)
        XCTAssertTrue(ui.openCrewSessions().isEmpty, "Joined sessions move out of Open from your crew")
        XCTAssertEqual(ui.activityPlans().map(\.id), ["open"])
        XCTAssertEqual(ui.findSession("open")?.status(of: "me"), .going)
        ui.rsvp("open", .declined)
        XCTAssertTrue(ui.openCrewSessions().isEmpty, "Declining removes the joined ticket")
        XCTAssertTrue(ui.activityPlans().isEmpty, "Leaving also removes the session from Coming up")
    }

    @MainActor
    func testCreatingPersonalPreviewPlansAddsActivityImmediately() {
        let ui = AppModel(live: false)
        ui.upcoming = []
        ui.toComplete = nil
        let memories = ui.posts
        var draft = SessionDraft(title: "Open rolls", day: "Fri", date: 15, month: "Jan", time: "6:00 PM", gym: "Gym",
                                 note: "", invited: [], privacy: .link, past: false,
                                 startsAt: Date().addingTimeInterval(3600))
        ui.createSession(draft)
        XCTAssertEqual(ui.activityPlans().map(\.title), ["Open rolls"])
        draft.title = "Private rolls"
        draft.privacy = .friends
        ui.createSession(draft)
        XCTAssertEqual(Set(ui.activityPlans().map(\.title)), Set(["Open rolls", "Private rolls"]))
        XCTAssertEqual(ui.posts, memories)
    }

    @MainActor
    func testPreviewInvitationDetailsCanOpenWithoutAnswering() throws {
        let ui = AppModel(live: false)
        let invitation = try XCTUnwrap(ui.pendingTrainingInvitations.first)
        let details = try XCTUnwrap(invitation.details)
        XCTAssertEqual(details.status(of: "me"), .invited)
        ui.go(.session(id: invitation.id))
        XCTAssertEqual(ui.pendingTrainingInvitations.first, invitation)
        XCTAssertEqual(ui.findSession(invitation.id)?.status(of: "me"), .invited)
        XCTAssertFalse(ui.activityPlans().contains { $0.id == invitation.id })
        ui.rsvp(invitation.id, .going)
        XCTAssertFalse(ui.pendingTrainingInvitations.contains { $0.id == invitation.id })
        XCTAssertEqual(ui.findSession(invitation.id)?.status(of: "me"), .going)
        ui.rsvp(invitation.id, .declined)
        XCTAssertFalse(ui.plannedSessions.contains { $0.id == invitation.id })
    }

    @MainActor
    func testDecliningWithANoteKeepsItForTheOrganizer() throws {
        let ui = AppModel(live: false)
        func mine() -> Attendee? { ui.findSession("s2")?.people.first { $0.id == "me" } }
        ui.rsvp("s2", .declined, note: "  Nursing an injury.  ")
        XCTAssertEqual(mine()?.status, .declined)
        XCTAssertEqual(mine()?.declineNote, "Nursing an injury.", "The note is trimmed")
        XCTAssertEqual(ui.toast?.message, "Declined. Jamie got your note.")

        ui.rsvp("s2", .going)
        XCTAssertNil(mine()?.declineNote, "Accepting retires the note")

        ui.rsvp("s2", .declined, note: "   ")
        XCTAssertNil(mine()?.declineNote, "A blank note isn't kept")
        XCTAssertEqual(ui.toast?.message, "Declined. No hard feelings.")

        ui.rsvp("s2", .declined, note: String(repeating: "x", count: AppModel.declineNoteLimit + 20))
        XCTAssertEqual(mine()?.declineNote?.count, AppModel.declineNoteLimit, "Notes stop at the server's limit")
    }

    @MainActor
    func testLiveSyncShowsDeclineNotesToTheOrganizer() throws {
        let json = #"""
        {"profiles":[{"id":"me-id","name":"Jamie Cole","belt":"brown","stripes":1,"gym":"North Shore Grappling","username":"jamie"},
                     {"id":"lena-id","name":"Lena Park","belt":"white","stripes":1,"gym":"Tidewater BJJ","username":"lena"},
                     {"id":"marco-id","name":"Marco Silva","belt":"black","stripes":2,"gym":"Harbor Jiu-Jitsu","username":"marco"}],
         "friendships":[],
         "sessions":[{"id":"s-cloud","organizer":"me-id","title":"Leg-lock study group","starts_at":"2099-01-06T19:30:00Z","timezone":"UTC",
                      "venue":"North Shore Grappling","status":"planned","join_mode":"friends","note":"","version":1}],
         "participants":[{"session_id":"s-cloud","user_id":"me-id","rsvp":"going","attended":false},
                         {"session_id":"s-cloud","user_id":"lena-id","rsvp":"declined","attended":false},
                         {"session_id":"s-cloud","user_id":"marco-id","rsvp":"going","attended":false}],
         "posts":[],"tags":[],"likes":[],"comments":[],"credits":[],"media":[],
         "notifications":[{"id":"decline-note","recipient":"me-id","actor":"lena-id","kind":"declined","entity_id":"s-cloud",
                           "message":"can't make Leg-lock study group","quote":"Nursing an injury.","created_at":"2026-11-04T10:00:00Z"}],
         "decline_notes":[{"session_id":"s-cloud","user_id":"lena-id","note":"Nursing an injury."},
                          {"session_id":"s-cloud","user_id":"marco-id","note":"Stale note from an earlier decline"}]}
        """#
        let model = SocialAppModel(backend: BackendClient(configuration: nil, loadCredential: { nil }, saveCredential: { _ in }))
        model.userID = "me-id"
        model.snapshot = try JSONDecoder().decode(SocialSnapshot.self, from: Data(json.utf8))
        let ui = AppModel(live: true)
        let runtime = LiveMatMindRuntime(model: model, ui: ui)
        runtime.sync()

        let session = try XCTUnwrap(ui.findSession("s-cloud"))
        XCTAssertEqual(session.people.first { $0.id == "lena-id" }?.declineNote, "Nursing an injury.")
        XCTAssertNil(session.people.first { $0.id == "marco-id" }?.declineNote, "Only a declined guest shows a note")
        let note = try XCTUnwrap(ui.notifications.first)
        XCTAssertEqual(note.kind, .declined)
        XCTAssertEqual(note.text, "can't make Leg-lock study group")
        XCTAssertEqual(note.quote, "Nursing an injury.")
        XCTAssertEqual(note.destination, .session(id: "s-cloud", focus: .attendee("lena-id")))
    }

    @MainActor
    func testInvitesTabListsPendingJoinedAndDeclinedInvitations() {
        let ui = AppModel(live: false)
        let now = Date()
        let start = now.addingTimeInterval(86_400)
        func session(_ id: String, host: String, me: RSVP) -> Session {
            Session(id: id, title: id.capitalized, day: "Mon", date: 1, month: "Jan", time: "6:00 PM", gym: "Harbor Jiu-Jitsu",
                    organizer: host, people: [Attendee(id: host, status: .going), Attendee(id: "me", status: me)], startsAt: start)
        }
        ui.upcoming = [session("pending", host: "jamie", me: .invited), session("joined", host: "sarah", me: .going),
                       session("declined", host: "marco", me: .declined), session("hosted", host: "me", me: .going)]
        ui.completedSessions = []
        XCTAssertEqual(ui.pendingTrainingInvitations,
                       [TrainingInvitation(id: "pending", organizer: "jamie", title: "Pending", gym: "Harbor Jiu-Jitsu", details: ui.upcoming[0])])
        XCTAssertEqual(ui.joinedInvitations(at: now).map(\.id), ["joined"], "Your own plans aren't invitations")
        XCTAssertEqual(ui.declinedInvitations(at: now).map(\.id), ["declined"])
        XCTAssertTrue(ui.joinedInvitations(at: start.addingTimeInterval(60)).isEmpty, "Started sessions leave the Invites tab")
        ui.rsvp("pending", .going)
        XCTAssertTrue(ui.pendingTrainingInvitations.isEmpty)
        XCTAssertEqual(ui.joinedInvitations(at: now).map(\.id), ["joined", "pending"])
    }

    @MainActor
    func testRecurringInvitationAppearsOnceBeforeAndAfterAccepting() {
        let ui = AppModel(live: false)
        ui.upcoming = [] // This fixture supplies its own invitations; exclude seeded plans.
        let now = Date()
        let occurrences = (0 ..< 5).map { offset in
            Session(id: "repeat-\(offset)", title: "Weekly rolls", day: "Sat", date: offset + 1,
                    month: "Jan", time: "10:00 AM", gym: "Harbor Jiu-Jitsu", organizer: "jamie",
                    people: [Attendee(id: "jamie", status: .going), Attendee(id: "me", status: .invited)],
                    startsAt: now.addingTimeInterval(Double(offset + 1) * 86_400), seriesID: "weekly-series")
        }
        let oneOff = Session(id: "one-off", title: "Open mat", day: "Sun", date: 7, month: "Jan",
                             time: "12:00 PM", gym: "Harbor Jiu-Jitsu", organizer: "sarah",
                             people: [Attendee(id: "sarah", status: .going), Attendee(id: "me", status: .invited)],
                             startsAt: now.addingTimeInterval(43_200))
        ui.trainingInvitations = occurrences.reversed().map {
            TrainingInvitation(id: $0.id, organizer: $0.organizer, title: $0.title, gym: $0.gym,
                               seriesID: $0.seriesID, details: $0)
        } + [TrainingInvitation(id: oneOff.id, organizer: oneOff.organizer, title: oneOff.title,
                                gym: oneOff.gym, details: oneOff)]
        XCTAssertEqual(ui.pendingTrainingInvitations.map(\.id), ["repeat-0", "one-off"],
                       "A recurring series has one actionable invitation card")

        ui.upcoming = occurrences.map { session in
            var accepted = session
            accepted.set("me", .going)
            return accepted
        }
        XCTAssertEqual(ui.pendingTrainingInvitations.map(\.id), ["one-off"],
                       "Series acceptance removes its stale occurrences while keeping unrelated invitations")
        XCTAssertEqual(ui.joinedInvitations(at: now).map(\.id), ["repeat-0"],
                       "Accepting the series keeps one invitation entry while all dates are joined")
    }

    @MainActor
    func testInvitationPreviewsAreAuthoritativeWhenAvailable() throws {
        let model = SocialAppModel()
        model.userID = "owner"
        model.snapshot = try JSONDecoder().decode(SocialSnapshot.self, from: Data(#"""
        {"profiles":[],"friendships":[],"sessions":[],"participants":[],"posts":[],"tags":[],"likes":[],"comments":[],"credits":[],"media":[],"notifications":[],
         "training_invitations":[{"id":"invitation","organizer":"host","organizer_name":"Sarah"},{"id":"older","organizer":"host","organizer_name":"Sarah"}],
         "invitation_previews":[{"id":"invitation","title":"Lunch rolls","venue":"Tidewater BJJ"}]}
        """#.utf8))
        let ui = AppModel(live: true)
        LiveMatMindRuntime(model: model, ui: ui).sync()
        XCTAssertEqual(ui.pendingTrainingInvitations, [
            TrainingInvitation(id: "invitation", organizer: "host", title: "Lunch rolls", gym: "Tidewater BJJ"),
        ], "A stale summary without an authorized preview cannot retain RSVP actions")
        XCTAssertNil(ui.findSession("invitation"), "An invitation is separate from accepted plans")
        XCTAssertTrue(ui.activityPlans().isEmpty)
    }

    @MainActor
    func testDeletedInvitationSummaryBecomesUnavailable() throws {
        let model = SocialAppModel()
        model.userID = "owner"
        model.snapshot = try JSONDecoder().decode(SocialSnapshot.self, from: Data(#"""
        {"profiles":[],"friendships":[],
         "sessions":[{"id":"deleted","organizer":"host","title":"Stale rolls","venue":"Old gym","starts_at":"2099-01-01T18:00:00Z","status":"planned","join_mode":"friends"}],
         "participants":[{"session_id":"deleted","user_id":"owner","rsvp":"invited"}],
         "posts":[],"tags":[],"likes":[],"comments":[],"credits":[],"media":[],"notifications":[],
         "training_invitations":[{"id":"deleted","organizer":"host","organizer_name":"Sarah"}],
         "invitation_previews":[]}
        """#.utf8))
        let ui = AppModel(live: true)
        LiveMatMindRuntime(model: model, ui: ui).sync()

        XCTAssertTrue(ui.pendingTrainingInvitations.isEmpty,
                      "A deleted invitation cannot survive through the legacy summary projection")
        XCTAssertNil(ui.findSession("deleted"))
    }

    @MainActor
    func testLiveInvitationDetailsStayPendingAndSeparateFromPlans() throws {
        let model = SocialAppModel()
        model.userID = "owner"
        model.snapshot = try JSONDecoder().decode(SocialSnapshot.self, from: Data(#"""
        {"profiles":[],"friendships":[],"sessions":[],"participants":[],"posts":[],"tags":[],"likes":[],"comments":[],"credits":[],"media":[],"notifications":[],
         "training_invitations":[{"id":"invitation","organizer":"host","organizer_name":"Sarah"}],
         "invitation_previews":[{"id":"invitation","title":"Lunch rolls","venue":"Tidewater BJJ",
           "starts_at":"2099-01-01T18:00:00Z","timezone":"America/Los_Angeles","join_mode":"friends",
           "participants":[{"user_id":"host","name":"Sarah","rsvp":"going"},
             {"user_id":"owner","name":"Dani","rsvp":"invited"},
             {"user_id":"guest","name":"Alex","rsvp":"going"}]}]}
        """#.utf8))
        let focus = [TrainingFocus(title: "Knee cut", children: [TrainingFocus(title: "Control the hip")])]
        model.snapshot.invitation_previews?[0].values["note"] = .string(SessionNoteCodec.encode(note: "Bring your gi", focus: focus))
        let ui = AppModel(live: true)
        let runtime = LiveMatMindRuntime(model: model, ui: ui)
        runtime.sync()
        let invitation = try XCTUnwrap(ui.pendingTrainingInvitations.first)
        let details = try XCTUnwrap(invitation.details)
        XCTAssertEqual(details.title, "Lunch rolls")
        XCTAssertEqual(details.gym, "Tidewater BJJ")
        XCTAssertEqual(details.startsAt, model.snapshot.invitation_previews?[0].date("starts_at"))
        XCTAssertEqual(details.note, "Bring your gi")
        XCTAssertEqual(details.focusItems, focus)
        XCTAssertNil(details.seriesID, "Older previews and one-off invitations have no repeat indicator")
        XCTAssertEqual(details.people.map(\.id), ["host", "me", "guest"])
        XCTAssertEqual(details.status(of: "me"), .invited)
        XCTAssertEqual(ui.person("guest").name, "Alex")
        XCTAssertTrue(details.sessionPhotos.isEmpty)
        ui.go(.session(id: invitation.id))
        XCTAssertEqual(ui.pendingTrainingInvitations.first, invitation, "Viewing never answers the invitation")
        XCTAssertNil(ui.findSession(invitation.id))
        XCTAssertTrue(ui.activityPlans().isEmpty)
        XCTAssertTrue(ui.plannedSessions.isEmpty)
        XCTAssertEqual(ui.rhythmSessionDates, [])
        model.snapshot.invitation_previews?[0].values["series_id"] = .string("weekly-series")
        runtime.sync()
        XCTAssertEqual(ui.pendingTrainingInvitations.first?.details?.seriesID, "weekly-series",
                       "Pending invitees can see that a training repeats before accepting")
        model.snapshot.training_invitations = []
        model.snapshot.invitation_previews = []
        runtime.sync()
        XCTAssertTrue(ui.pendingTrainingInvitations.isEmpty, "Revoked or declined invitations lose their details on refresh")
    }

    @MainActor
    func testLiveRecurringSnapshotProjectsOnePendingInvitation() throws {
        let model = SocialAppModel()
        model.userID = "owner"
        model.snapshot = try JSONDecoder().decode(SocialSnapshot.self, from: Data(#"""
        {"profiles":[],"friendships":[],"posts":[],"tags":[],"likes":[],"comments":[],"credits":[],"media":[],"notifications":[],
         "training_invitations":[{"id":"first","organizer":"host","organizer_name":"Sarah"},{"id":"second","organizer":"host","organizer_name":"Sarah"}],
         "invitation_previews":[{"id":"first","title":"Weekly rolls","venue":"Tidewater BJJ","starts_at":"2099-01-01T18:00:00Z",
           "timezone":"UTC","join_mode":"friends","series_id":"weekly-series","participants":[]}],
         "sessions":[
           {"id":"first","organizer":"host","title":"Weekly rolls","venue":"Tidewater BJJ","starts_at":"2099-01-01T18:00:00Z","status":"planned","join_mode":"friends","series_id":"weekly-series"},
           {"id":"second","organizer":"host","title":"Weekly rolls","venue":"Tidewater BJJ","starts_at":"2099-01-08T18:00:00Z","status":"planned","join_mode":"friends","series_id":"weekly-series"}],
         "participants":[{"session_id":"first","user_id":"owner","rsvp":"invited"},{"session_id":"second","user_id":"owner","rsvp":"invited"}]}
        """#.utf8))
        let ui = AppModel(live: true)
        LiveMatMindRuntime(model: model, ui: ui).sync()
        XCTAssertEqual(ui.pendingTrainingInvitations.map(\.id), ["first"])
        XCTAssertEqual(ui.pendingTrainingInvitations.first?.seriesID, "weekly-series")
        XCTAssertEqual(ui.pendingTrainingInvitations.first?.details?.title, "Weekly rolls")
    }

    @MainActor
    func testNotificationsRouteCanOpenOnInvites() {
        let ui = AppModel(live: false)
        ui.go(.notifications(invites: true))
        XCTAssertEqual(ui.path.last, .notifications(invites: true))
        XCTAssertNotEqual(Route.notifications(), .notifications(invites: true))
    }

    @MainActor
    func testScanningAndFollowingBothGrantInvitePermission() {
        let ui = AppModel(live: false)
        XCTAssertFalse(ui.canInvite("lena"))
        ui.addFriend("lena")
        XCTAssertTrue(ui.isFollowing("lena"))
        XCTAssertTrue(ui.canInvite("lena"))
        ui.setFollowing("lena", false)
        XCTAssertFalse(ui.canInvite("lena"), "Unfollowing removes the mutual connection")
        ui.setFollowing("rafa", true)
        XCTAssertTrue(ui.invitees.contains { $0.id == "rafa" })
        XCTAssertTrue(ui.canInvite("rafa"))
        XCTAssertNotNil(ui.friendship("rafa"), "Following creates a training partnership")
        ui.setFollowing("rafa", false)
        XCTAssertNil(ui.friendship("rafa"))
        XCTAssertFalse(ui.isFollowing("rafa"))
    }

    @MainActor
    func testFollowAndScanCreateTheSameActivityAndSharingConnection() throws {
        let followed = AppModel(live: false)
        let scanned = AppModel(live: false)
        var memory = try XCTUnwrap(followed.posts.first)
        memory.organizer = "rafa"
        memory.participants = ["rafa"]
        followed.posts = [memory]
        scanned.posts = [memory]
        XCTAssertTrue(followed.feedPosts.isEmpty)
        followed.setFollowing("rafa", true)
        scanned.addFriend("rafa")
        XCTAssertEqual(followed.feedPosts, scanned.feedPosts)
        XCTAssertEqual(followed.feedPosts, [memory])
        XCTAssertEqual(followed.friendship("rafa"), scanned.friendship("rafa"))
        XCTAssertTrue(followed.friends.contains { $0.id == "rafa" }, "Note sharing offers training partners")
        followed.setFollowing("rafa", false)
        XCTAssertTrue(followed.feedPosts.isEmpty)
        XCTAssertNil(followed.friendship("rafa"))
        followed.setFollowing("stranger", true)
        XCTAssertFalse(followed.isFollowing("stranger"))
    }

    @MainActor
    func testLivePendingInvitationContainsOnlyHostAndIdentity() throws {
        let model = SocialAppModel()
        model.userID = "owner"
        model.snapshot = try JSONDecoder().decode(SocialSnapshot.self, from: Data(#"""
        {"profiles":[],"friendships":[],"sessions":[],"participants":[],"posts":[],"tags":[],"likes":[],"comments":[],"credits":[],"media":[],"notifications":[],
         "training_invitations":[{"id":"invitation","organizer":"host","organizer_name":"Sarah"}]}
        """#.utf8))
        let ui = AppModel(live: true)
        LiveMatMindRuntime(model: model, ui: ui).sync()
        XCTAssertEqual(ui.pendingTrainingInvitations, [TrainingInvitation(id: "invitation", organizer: "host")])
        XCTAssertEqual(ui.person("host").name, "Sarah")
        XCTAssertNil(ui.findSession("invitation"))
        XCTAssertTrue(ui.activityPlans().isEmpty)
        // A cache written by the previous client may still have full invited rows.
        model.snapshot.training_invitations = nil
        model.snapshot.sessions = try JSONDecoder().decode([SocialRow].self, from: Data(#"""
        [{"id":"invitation","organizer":"host","title":"Private title","venue":"Private venue","note":"Private note","starts_at":"2099-01-01T18:00:00Z","status":"planned","join_mode":"link"}]
        """#.utf8))
        model.snapshot.participants = try JSONDecoder().decode([SocialRow].self, from: Data(#"""
        [{"session_id":"invitation","user_id":"owner","rsvp":"invited"}]
        """#.utf8))
        LiveMatMindRuntime(model: model, ui: ui).sync()
        XCTAssertEqual(ui.pendingTrainingInvitations.map(\.id), ["invitation"])
        XCTAssertTrue(ui.upcoming.isEmpty)
        XCTAssertNil(ui.findSession("invitation"))
    }

    func testMentionTypingAndInsertionAfterEmoji() {
        XCTAssertEqual(UsernameMention.query(in: "Great rolls 😀 @Hi"), "hi")
        XCTAssertEqual(UsernameMention.inserting("hippo", in: "Great rolls 😀 @Hi"), "Great rolls 😀 @hippo ")
        XCTAssertEqual(UsernameMention.query(in: "(@"), "")
        XCTAssertNil(UsernameMention.query(in: "email@hippo"))
        XCTAssertNil(UsernameMention.query(in: "@@hippo"))
        XCTAssertNil(UsernameMention.query(in: "@hippo "))
        XCTAssertNil(UsernameMention.query(in: "@" + String(repeating: "a", count: 41)))
    }

    func testMentionGrammarMatchesOnlyWholeUsernames() {
        let text = "😀 (@HiPpO), @training_partner! a@hippo.com @ab @" + String(repeating: "a", count: 41)
        let handles = UsernameMention.ranges(in: text).compactMap { Range($0, in: text).map { String(text[$0]) } }
        XCTAssertEqual(handles, ["@HiPpO", "@training_partner"])
        XCTAssertEqual(AppNotification.Kind(rawValue: "mention"), .mention)
    }

    func testSharingNeedsAPhotoOrANote() {
        XCTAssertFalse(ShareRule.canPublish(hasPhoto: false, caption: ""))
        XCTAssertFalse(ShareRule.canPublish(hasPhoto: false, caption: "  \n\t "))
        XCTAssertFalse(ShareRule.canPublish(hasPhoto: false, caption: "@sarah @lena "))
        XCTAssertTrue(ShareRule.canPublish(hasPhoto: true, caption: ""))
        XCTAssertTrue(ShareRule.canPublish(hasPhoto: false, caption: "Standups with @sarah"))
        XCTAssertTrue(ShareRule.canPublish(hasPhoto: false, caption: "😀"))
        XCTAssertTrue(ShareRule.canPublish(hasPhoto: true, caption: "Leg drags all day"))
    }

    func testLegacyLocalSessionRemainsAvailableWithoutCloudSignIn() {
        let oldFlag = UserDefaults.standard.object(forKey: AppSessionStore.onboardingCompletedKey)
        defer { UserDefaults.standard.set(oldFlag, forKey: AppSessionStore.onboardingCompletedKey) }
        UserDefaults.standard.set(true, forKey: AppSessionStore.onboardingCompletedKey)
        let accountStore = TestAccountStore()
        let session = AppSessionStore(accountStore: accountStore, authService: TestAuthService()) { _ in
            TestNotebookPersistence()
        }

        XCTAssertEqual(session.route, .ready)

        let account = UserAccount(provider: .google, providerSubjectId: "subject-1")
        session.completeSignIn(account: account)

        XCTAssertEqual(session.route, .ready)

        session.saveProfile(firstName: " Alex ", lastName: " Rivera ")

        XCTAssertEqual(session.route, .ready)
        XCTAssertEqual(session.notebookStore?.profile?.firstName, "Alex")
        XCTAssertNil(session.notebookStore?.profile?.belt)
    }

    func testAvatarJPEGIsSquareAndCapped() throws {
        let wide = UIGraphicsImageRenderer(size: CGSize(width: 1600, height: 900)).image { context in
            UIColor.red.setFill(); context.fill(CGRect(x: 0, y: 0, width: 1600, height: 900))
        }
        let data = try XCTUnwrap(AppModel.avatarJPEG(wide))
        let out = try XCTUnwrap(UIImage(data: data))
        XCTAssertEqual(out.size.width * out.scale, 640)
        XCTAssertEqual(out.size.height * out.scale, 640)
    }

    func testProfileValidationRulesMirrorRequiredFieldsWithoutBelt() {
        let profile = UserProfile(
            accountId: "a_1",
            firstName: "Alex",
            lastName: "Rivera",
            createdAt: day("2026-05-08"),
            updatedAt: day("2026-05-08")
        )

        XCTAssertFalse(profile.firstName.isEmpty)
        XCTAssertFalse(profile.lastName.isEmpty)
        XCTAssertNil(profile.belt)
    }

    func testAccountScopedJSONRoundTrip() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let persistence = JSONNotebookPersistence(rootDirectory: root)
        let accountId = "google_subject_1"
        let goal = TrainingGoal(id: "g_1", accountId: accountId, name: "Guard Retention", createdAt: day("2026-05-08"), updatedAt: day("2026-05-08"))
        let task = TrainingTask(id: "t_1", goalId: goal.id, name: "Framing", createdAt: day("2026-05-08"), updatedAt: day("2026-05-08"))
        let session = PlannedSession(id: "p_1", goalId: goal.id, date: day("2026-05-09"), taskIds: [task.id], status: .done, createdAt: day("2026-05-08"), updatedAt: day("2026-05-09"))
        let reflection = Reflection(id: "r_1", sessionId: session.id, date: session.date, workedText: "Frames landed", stuckText: "Late hips", mood: .good, createdAt: day("2026-05-09"), updatedAt: day("2026-05-09"))
        let notebook = TrainingNotebook(accountId: accountId, goals: [goal], tasks: [task], sessions: [session], reflections: [reflection])

        try persistence.save(notebook)

        XCTAssertEqual(try persistence.load(accountId: accountId), notebook)
        XCTAssertTrue(FileManager.default.fileExists(atPath: persistence.fileURL(accountId: accountId).path))
    }

    func testMissingNotebookFileLoadsEmptyNotebookForFirstLaunch() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let persistence = JSONNotebookPersistence(rootDirectory: root)

        let notebook = try persistence.load(accountId: "new-user")

        XCTAssertEqual(notebook.accountId, "new-user")
        XCTAssertNil(notebook.profile)
        XCTAssertTrue(notebook.goals.isEmpty)
        XCTAssertTrue(notebook.tasks.isEmpty)
        XCTAssertTrue(notebook.sessions.isEmpty)
        XCTAssertTrue(notebook.reflections.isEmpty)
    }

    func testCorruptedJSONPreservesSourceAndDisablesWrites() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let persistence = JSONNotebookPersistence(rootDirectory: root)
        let url = persistence.fileURL(accountId: "recover")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not-json".utf8).write(to: url)

        let store = NotebookStore(accountId: "recover", persistence: persistence)

        XCTAssertEqual(store.notebook.accountId, "recover")
        XCTAssertTrue(store.activeGoals.isEmpty)
        XCTAssertTrue(store.notebook.sessions.isEmpty)
        XCTAssertNotNil(store.errorMessage)
        _ = store.addGoal(name: "Must not overwrite")
        XCTAssertEqual(try Data(contentsOf: url), Data("not-json".utf8))
    }

    func testGoogleSignInIsHiddenWhenProductionConfigurationIsMissing() {
        XCTAssertFalse(GoogleSignInCoordinator.isConfigured)
    }

    func testMigrationFromLegacyNotebookShape() throws {
        let legacy = """
        {
          "focuses": [
            {
              "id": "f_1",
              "name": "Leg Locks",
              "isArchived": false,
              "createdAt": "2026-05-08",
              "updatedAt": "2026-05-08"
            }
          ],
          "tasks": [
            {
              "id": "t_1",
              "focusId": "f_1",
              "name": "Entries",
              "createdAt": "2026-05-08",
              "updatedAt": "2026-05-08"
            }
          ],
          "entries": [
            {
              "id": "e_1",
              "focusId": "f_1",
              "date": "2026-05-09",
              "taskIds": ["t_1"],
              "stuckText": "Lost the knee line",
              "mood": "neutral",
              "createdAt": "2026-05-09",
              "updatedAt": "2026-05-09"
            }
          ]
        }
        """.data(using: .utf8)!

        let migrated = try NotebookMigration.decode(data: legacy, accountId: "apple_123")

        XCTAssertEqual(migrated.schemaVersion, 2)
        XCTAssertEqual(migrated.goals.first?.name, "Leg Locks")
        XCTAssertEqual(migrated.tasks.first?.goalId, "f_1")
        XCTAssertEqual(migrated.sessions.first?.status, .done)
        XCTAssertEqual(migrated.reflections.first?.stuckText, "Lost the knee line")
    }

    func testCreateGoalTaskSessionAndReflection() {
        let store = NotebookStore(accountId: "a_1", persistence: TestNotebookPersistence())
        let goal = store.addGoal(name: " Leg Locks ")!
        let task = store.addTask(goalId: goal.id, name: " Entries ")!
        let proposals = store.proposeSessions(date: day("2026-05-09"), selectedGoalIds: [goal.id], selectedTaskIds: [task.id])
        let session = store.planSessions(proposals, overrideConflicts: false).first!
        let reflection = store.saveReflection(sessionId: session.id, mood: .good, workedText: " Clean entry ", stuckText: " Knee line ", tryNextText: "")!

        XCTAssertEqual(goal.name, "Leg Locks")
        XCTAssertEqual(task.name, "Entries")
        XCTAssertEqual(store.notebook.sessions.first?.status, .done)
        XCTAssertEqual(reflection.workedText, "Clean entry")
    }

    func testDuplicateOverrideTransfersReflectionToReplacementSession() {
        let store = NotebookStore(accountId: "a_1", persistence: TestNotebookPersistence())
        let goal = store.addGoal(name: "Guard")!
        let task = store.addTask(goalId: goal.id, name: "Frames")!
        let proposal = store.proposeSessions(date: day("2026-05-09"), selectedGoalIds: [goal.id], selectedTaskIds: [task.id])
        let first = store.planSessions(proposal, overrideConflicts: false).first!
        _ = store.saveReflection(sessionId: first.id, mood: .neutral, workedText: "Ok", stuckText: "Late", tryNextText: "")

        XCTAssertEqual(store.duplicateConflicts(for: proposal).count, 1)

        let replacement = store.planSessions(proposal, overrideConflicts: true).first!

        XCTAssertEqual(store.notebook.sessions.count, 1)
        XCTAssertEqual(store.notebook.reflections.first?.sessionId, replacement.id)
        XCTAssertNotEqual(first.id, replacement.id)
    }

    func testCheckToReflectCancelLeavesSessionPlanned() {
        let store = NotebookStore(accountId: "a_1", persistence: TestNotebookPersistence())
        let goal = store.addGoal(name: "Takedowns")!
        let task = store.addTask(goalId: goal.id, name: "Single leg")!
        let session = store.planSessions(
            store.proposeSessions(date: day("2026-05-09"), selectedGoalIds: [goal.id], selectedTaskIds: [task.id]),
            overrideConflicts: false
        ).first!

        XCTAssertEqual(store.notebook.sessions.first { $0.id == session.id }?.status, .planned)
        XCTAssertNil(store.reflection(forSessionId: session.id))
    }

    func testLegacyDeletingReflectionReturnsSessionToPlanned() {
        let store = NotebookStore(accountId: "a_1", persistence: TestNotebookPersistence())
        let goal = store.addGoal(name: "Passing")!
        let session = store.planSessions(
            store.proposeSessions(date: day("2026-05-09"), selectedGoalIds: [goal.id], selectedTaskIds: []),
            overrideConflicts: false
        ).first!
        let reflection = store.saveReflection(sessionId: session.id, mood: .great, workedText: "Good pressure", stuckText: "", tryNextText: "")!

        store.deleteReflection(id: reflection.id)

        XCTAssertEqual(store.notebook.sessions.first?.status, .planned)
        XCTAssertTrue(store.notebook.reflections.isEmpty)
    }

    func testTaskCascadeDeleteRemovesAffectedSessionsAndReflections() {
        let store = NotebookStore(accountId: "a_1", persistence: TestNotebookPersistence())
        let goal = store.addGoal(name: "Guard")!
        let keepTask = store.addTask(goalId: goal.id, name: "Hip escape")!
        let deleteTask = store.addTask(goalId: goal.id, name: "Frames")!
        let removeSession = store.planSessions(
            store.proposeSessions(date: day("2026-05-09"), selectedGoalIds: [goal.id], selectedTaskIds: [deleteTask.id]),
            overrideConflicts: false
        ).first!
        let keepSession = store.planSessions(
            store.proposeSessions(date: day("2026-05-10"), selectedGoalIds: [goal.id], selectedTaskIds: [keepTask.id]),
            overrideConflicts: false
        ).first!
        _ = store.saveReflection(sessionId: removeSession.id, mood: .frustrated, workedText: "", stuckText: "Late frames", tryNextText: "")

        XCTAssertEqual(store.cascadeSummary(forTask: deleteTask.id), TaskCascadeSummary(sessionCount: 1, reflectionCount: 1))

        store.deleteTaskCascade(taskId: deleteTask.id)

        XCTAssertEqual(store.notebook.sessions.map(\.id), [keepSession.id])
        XCTAssertTrue(store.notebook.reflections.isEmpty)
        XCTAssertEqual(store.notebook.tasks.map(\.id), [keepTask.id])
    }

    func testReverseChronologicalTaskTimelineAndWeeklyDoneDayCounts() {
        let store = NotebookStore(accountId: "a_1", persistence: TestNotebookPersistence(), calendar: Calendar(identifier: .gregorian))
        let goal = store.addGoal(name: "Mount")!
        let task = store.addTask(goalId: goal.id, name: "Retention")!
        let monday = day("2026-05-04")
        let tuesday = day("2026-05-05")

        let first = store.planSessions(store.proposeSessions(date: monday, selectedGoalIds: [goal.id], selectedTaskIds: [task.id]), overrideConflicts: false).first!
        _ = store.planSessions(store.proposeSessions(date: monday, selectedGoalIds: [goal.id], selectedTaskIds: [task.id]), overrideConflicts: false)
        let third = store.planSessions(store.proposeSessions(date: tuesday, selectedGoalIds: [goal.id], selectedTaskIds: [task.id]), overrideConflicts: false).first!
        _ = store.saveReflection(sessionId: first.id, mood: .good, workedText: "A", stuckText: "", tryNextText: "")
        _ = store.saveReflection(sessionId: third.id, mood: .good, workedText: "B", stuckText: "", tryNextText: "")

        XCTAssertEqual(store.sessions(forTask: task.id, goalId: goal.id).first?.date, tuesday)
        XCTAssertEqual(store.taskWeekDoneDayCount(taskId: task.id, goalId: goal.id, anchor: monday), 2)
    }

    private func day(_ value: String) -> Date {
        DateFormatter.trainingDay.date(from: value)!
    }
}

private final class TestNotebookPersistence: NotebookPersistence {
    var notebook: TrainingNotebook

    init(notebook: TrainingNotebook = TrainingNotebook(accountId: "a_1")) {
        self.notebook = notebook
    }

    func load(accountId: String) throws -> TrainingNotebook {
        notebook.accountId = accountId
        return notebook
    }

    func save(_ notebook: TrainingNotebook) throws {
        self.notebook = notebook
    }
}

private final class TestAccountStore: AccountStore {
    var account: UserAccount?

    func loadAccount() -> UserAccount? {
        account
    }

    func saveAccount(_ account: UserAccount) throws {
        self.account = account
    }

    func clearAccount() throws {
        account = nil
    }
}

private final class TestAuthService: AuthServicing {
    func signInWithApple(completion: @escaping (Result<UserAccount, AuthError>) -> Void) {
        completion(.success(UserAccount(provider: .apple, providerSubjectId: "apple-test")))
    }

    func signInWithGoogle(completion: @escaping (Result<UserAccount, AuthError>) -> Void) {
        completion(.success(UserAccount(provider: .google, providerSubjectId: "google-test")))
    }

    static func handleOpenURL(_ url: URL) -> Bool {
        false
    }
}

@MainActor
final class MatMindLiveUITests: XCTestCase {
    func testMatMonkeysBrandingIsBundledInTheInstalledApp() {
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String, "Mat Monkey")
        XCTAssertNotNil(UIImage(named: "SilverbackMark"))
        XCTAssertNotNil(UIImage(named: "SilverbackMono"))
    }

#if DEBUG
    func testUIReviewUsesAnIsolatedModelWithoutLiveServices() {
        let live = AppModel(live: true)
        let preview = AppModel.uiReviewPreview()

        XCTAssertTrue(preview.isSignedIn)
        XCTAssertFalse(preview.isLive)
        XCTAssertNil(preview.runtime)
        XCTAssertFalse(preview.posts.isEmpty)
        preview.addFriend("preview-only-friend")

        XCTAssertFalse(live.isSignedIn)
        XCTAssertTrue(live.friends.isEmpty)
        XCTAssertTrue(live.posts.isEmpty)
    }
#endif

    func testInstalledUIStartsWithoutSamplePeopleSessionsOrPosts() {
        let ui = AppModel()
        XCTAssertTrue(ui.isLive, "A model must require an explicit opt-in to load preview data")
        XCTAssertFalse(ui.isSignedIn)
        XCTAssertTrue(ui.people.isEmpty)
        XCTAssertTrue(ui.friends.isEmpty)
        XCTAssertTrue(ui.posts.isEmpty)
        XCTAssertTrue(ui.upcoming.isEmpty)
        XCTAssertNil(ui.toComplete)
        XCTAssertTrue(ui.cameraRoll.isEmpty)
        XCTAssertTrue(ui.gyms.isEmpty)
        XCTAssertTrue(ui.notifications.isEmpty)
        XCTAssertTrue(ui.me.name.isEmpty)
        XCTAssertNil(ui.me.photo)
        ui.run(.active)
        ui.reset()
        XCTAssertTrue(ui.people.isEmpty, "Prototype tools must never inject seed data into the installed app")
    }

    func testPlanningFromAGoalAttachesItToTheNewSession() {
        let ui = AppModel(live: false)
        ui.setTab(.goals)
        ui.go(.goal(id: "g2"))
        ui.planSession(forGoal: "g2")
        XCTAssertEqual(ui.path.last, .create())
        let draft = SessionDraft(title: "Back takes", day: "Wed", date: 11, month: "Nov", time: "6:00 PM", gym: "Tidewater BJJ",
                                 note: "", invited: [], privacy: .friends, past: false)
        ui.createSession(draft)
        let created = ui.upcoming.last
        XCTAssertEqual(created?.title, "Back takes")
        XCTAssertEqual(created.flatMap { ui.goal(forSession: $0.id)?.id }, "g2")
        XCTAssertNil(ui.pendingPlanGoal)

        // Backing out of the plan form forgets the goal.
        ui.planSession(forGoal: "g3")
        ui.back()
        XCTAssertNil(ui.pendingPlanGoal)
    }

    func testCommentsCanBeDeletedByTheirAuthorOrThePostOrganizer() {
        let ui = AppModel(live: false)
        // p1 is Sarah's post: you can delete your own comment there, not Alex's.
        ui.comment("p1", "Wrong post, sorry")
        let mine = ui.post("p1")!.comments.last!
        let alexs = ui.post("p1")!.comments.first!
        XCTAssertTrue(ui.canDelete(mine, on: "p1"))
        XCTAssertFalse(ui.canDelete(alexs, on: "p1"))
        ui.deleteComment(mine, on: "p1")
        XCTAssertFalse(ui.post("p1")!.comments.contains { $0.id == mine.id })
        XCTAssertEqual(ui.post("p1")!.comments.count, 2)

        // p3 is your post: you can clear anyone's comment on it.
        let lenas = ui.post("p3")!.comments.first!
        XCTAssertTrue(ui.canDelete(lenas, on: "p3"))
        ui.deleteComment(lenas, on: "p3")
        XCTAssertTrue(ui.post("p3")!.comments.isEmpty)
    }

    func testTrainingScheduleAndGoalNextSessionUseStartTimeRatherThanSnapshotOrder() {
        let ui = AppModel(live: true)
        func session(_ id: String, _ start: String, status: RSVP = .going) -> Session {
            // Labels deliberately match: ordering must use the full date, including time and year.
            Session(id: id, title: id, day: "Thu", date: 31, month: "Dec", time: "6:00 PM", gym: "Home gym",
                    organizer: "me", people: [Attendee(id: "me", status: status)],
                    startsAt: ISO8601DateFormatter().date(from: start)!)
        }
        ui.upcoming = [
            session("next-year", "2031-01-01T18:00:00Z"),
            session("evening", "2030-12-31T18:00:00Z"),
            session("morning-b", "2030-12-31T10:00:00Z", status: .invited),
            session("morning-a", "2030-12-31T10:00:00Z"),
            session("declined", "2030-12-30T10:00:00Z", status: .declined),
            session("awaiting-photo", "2020-12-29T10:00:00Z"),
        ]
        ui.toComplete = ui.upcoming.last
        ui.sessionGoals = ["next-year": "goal", "evening": "goal", "morning-a": "goal"]

        XCTAssertEqual(ui.plannedSessions.map(\.id), ["morning-a", "morning-b", "evening", "next-year"])
        XCTAssertEqual(ui.plannedSessions.filter { $0.status(of: "me") == .going }.map(\.id), ["morning-a", "evening", "next-year"])
        XCTAssertEqual(ui.nextSession(forGoal: "goal")?.id, "morning-a")
        ui.upcoming.reverse()
        XCTAssertEqual(ui.plannedSessions.map(\.id), ["morning-a", "morning-b", "evening", "next-year"], "A refresh with a different row order must not reorder equal-time sessions")
    }

    func testEveryPastSessionYouLoggedCanBeShared() {
        let ui = AppModel(live: true)
        func session(_ id: String, _ start: Date, organizer: String = "me") -> Session {
            Session(id: id, title: id, day: "Mon", date: 1, month: "Jan", time: "6:00 PM", gym: "Home gym",
                    organizer: organizer, people: [Attendee(id: "me", status: .going)], startsAt: start)
        }
        let now = Date()
        ui.upcoming = [
            session("tomorrow", now.addingTimeInterval(86_400)),
            session("this-morning", now.addingTimeInterval(-3_600 * 6)),
            session("logged-three-days-ago", now.addingTimeInterval(-86_400 * 3)),
            session("friend-hosted", now.addingTimeInterval(-86_400), organizer: "friend"),
        ]
        ui.toComplete = ui.upcoming[1]

        // An older logged session is shareable too, not only the most recent one.
        XCTAssertEqual(ui.readyToShare.map(\.id), ["this-morning", "logged-three-days-ago"])
        XCTAssertTrue(ui.isReadyToShare("logged-three-days-ago"))
        XCTAssertFalse(ui.isReadyToShare("tomorrow"))
        // Sessions waiting to be shared have already happened, so they aren't "coming up".
        XCTAssertFalse(ui.plannedSessions.contains { $0.id == "logged-three-days-ago" })
        XCTAssertTrue(ui.plannedSessions.contains { $0.id == "tomorrow" })
    }

    func testActivityPromptFollowsTheNearestCommittedSessionAsTimePasses() {
        let ui = AppModel(live: true)
        let now = Date(timeIntervalSince1970: 1_900_000_000)
        func session(_ id: String, offset: TimeInterval, organizer: String = "me", status: RSVP = .going) -> Session {
            Session(id: id, title: id, day: "Tue", date: 3, month: "Nov", time: "10:00 AM", gym: "Home gym",
                    organizer: organizer, people: [Attendee(id: "me", status: status)], startsAt: now.addingTimeInterval(offset))
        }
        let recent = session("recent", offset: -3600)
        let next = session("next", offset: 7200)
        ui.upcoming = [
            session("old", offset: -86400), next, recent,
            session("invited", offset: 1, organizer: "friend", status: .invited),
            session("declined", offset: -1, organizer: "friend", status: .declined),
        ]
        // A stale completion pointer must not decide which session Activity shows.
        ui.toComplete = ui.upcoming.first
        XCTAssertEqual(ui.activityPrompt(at: now)?.id, "recent")
        ui.upcoming.reverse()
        XCTAssertEqual(ui.activityPrompt(at: now)?.id, "recent")
        XCTAssertEqual(ui.activityPrompt(at: now.addingTimeInterval(7200))?.id, "next")

        ui.upcoming = [session("near-future", offset: 60), recent]
        XCTAssertEqual(ui.activityPrompt(at: now)?.id, "near-future", "An upcoming session can be closer than a past one")
        ui.toComplete = nil
        ui.upcoming = [next]
        XCTAssertEqual(ui.activityPrompt(at: now)?.id, "next", "The prompt must exist before any session is ready to share")
        ui.upcoming = [session("joined", offset: 60, organizer: "friend"), next]
        XCTAssertEqual(ui.activityPrompt(at: now)?.id, "joined")

        ui.upcoming = []
        XCTAssertNil(ui.activityPrompt(at: now))
        ui.toComplete = recent
        XCTAssertEqual(ui.activityPrompt(at: now)?.id, "recent", "Preview completion sessions can live outside the schedule")
    }

    func testActivityPromptBreaksEqualDistanceAndEqualTimeTiesConsistently() {
        let ui = AppModel(live: true)
        let now = Date(timeIntervalSince1970: 1_900_000_000)
        func session(_ id: String, offset: TimeInterval) -> Session {
            Session(id: id, title: id, day: "Tue", date: 3, month: "Nov", time: "10:00 AM", gym: "Home gym",
                    organizer: "me", people: [Attendee(id: "me", status: .going)], startsAt: now.addingTimeInterval(offset))
        }
        ui.upcoming = [session("future", offset: 60), session("past-b", offset: -60), session("past-a", offset: -60)]
        XCTAssertEqual(ui.activityPrompt(at: now)?.id, "past-a")
        ui.upcoming.reverse()
        XCTAssertEqual(ui.activityPrompt(at: now)?.id, "past-a")
    }

    func testLiveCompletionUsesMostRecentUnsharedHostedSession() throws {
        let data = Data(#"""
        {
          "profiles":[],"friendships":[],
          "sessions":[
            {"id":"old","organizer":"owner","starts_at":"2030-11-01T10:00:00Z","status":"planned"},
            {"id":"completed","organizer":"owner","starts_at":"2030-11-03T11:59:00Z","status":"completed"},
            {"id":"cancelled","organizer":"owner","starts_at":"2030-11-03T11:58:00Z","status":"cancelled"},
            {"id":"friend","organizer":"friend","starts_at":"2030-11-03T11:57:00Z","status":"planned"},
            {"id":"next","organizer":"owner","starts_at":"2030-11-04T10:00:00Z","status":"planned"},
            {"id":"recent","organizer":"owner","starts_at":"2030-11-03T10:00:00Z","status":"planned"}
          ],
          "participants":[],
          "posts":[{"id":"unrelated","author":"owner","occurred_at":"2030-11-03T11:59:00Z","caption":"Another training"}],
          "tags":[],"likes":[],"comments":[],"credits":[],"media":[],"notifications":[]
        }
        """#.utf8)
        let model = SocialAppModel()
        model.userID = "owner"
        model.snapshot = try JSONDecoder().decode(SocialSnapshot.self, from: data)
        let ui = AppModel(live: true)
        let runtime = LiveMatMindRuntime(model: model, ui: ui)
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2030-11-03T12:00:00Z"))
        runtime.sync(now: now)
        XCTAssertEqual(ui.toComplete?.id, "recent")
        XCTAssertEqual(ui.activityPrompt(at: now)?.id, "recent", "A later post for another training must not hide this unshared session")
        model.snapshot.sessions.reverse()
        runtime.sync(now: now)
        XCTAssertEqual(ui.toComplete?.id, "recent")
        XCTAssertEqual(ui.activityPrompt(at: now)?.id, "recent")

        // Publishing or cancelling the closest session advances the prompt.
        let recentIndex = try XCTUnwrap(model.snapshot.sessions.firstIndex { $0.id == "recent" })
        model.snapshot.sessions[recentIndex].values["status"] = .string("completed")
        runtime.sync(now: now)
        XCTAssertTrue(ui.completedSessions.contains { $0.id == "recent" })
        XCTAssertEqual(ui.activityPrompt(at: now)?.id, "next")
        let nextIndex = try XCTUnwrap(model.snapshot.sessions.firstIndex { $0.id == "next" })
        model.snapshot.sessions[nextIndex].values["status"] = .string("cancelled")
        runtime.sync(now: now)
        XCTAssertEqual(ui.activityPrompt(at: now)?.id, "old")
    }

    func testEditingASessionsDateMovesItToItsChronologicalPosition() async throws {
        let ui = AppModel(live: false)
        let ticketIDs = ["s2", "s3", "s1"]
        ui.upcoming = ui.upcoming.filter { ticketIDs.contains($0.id) }
        // Preview tickets have labels only until they are edited.
        XCTAssertEqual(ui.plannedSessions.map(\.id), ticketIDs)
        // Give the label-only samples future starts so this checks ordering, not tab migration.
        let base = Date().addingTimeInterval(86400)
        for (index, id) in ticketIDs.enumerated() {
            let i = try XCTUnwrap(ui.upcoming.firstIndex { $0.id == id })
            ui.upcoming[i].startsAt = base.addingTimeInterval(Double(index) * 3600)
        }
        let first = try XCTUnwrap(ui.plannedSessions.first)
        let earlier = ui.startDate(of: first).addingTimeInterval(-3600)
        let edited = await ui.editSession("s1", title: "Earlier rolls", startsAt: earlier, gym: "Home gym", note: "")
        XCTAssertTrue(edited)
        XCTAssertEqual(ui.plannedSessions.map(\.id), ["s1", "s2", "s3"])
    }

    func testCompletedSessionDeletionRequiresHostAndSuccessfulServerSave() async throws {
        let ui = AppModel(live: false)
        let host = try XCTUnwrap(ui.findSession("s1"))
        let guest = try XCTUnwrap(ui.findSession("s2"))
        ui.completedSessions = [host, guest]
        ui.sharedSessionIDs.insert(host.id)
        let runtime = TrainingRuntimeStub()
        ui.runtime = runtime
        // Preview does not call the server; switch to a live model to test failures.
        let live = AppModel(live: true)
        live.runtime = runtime
        live.completedSessions = [host, guest]
        let refused = await live.deleteCompletedSession(guest.id)
        XCTAssertFalse(refused)
        let failed = await live.deleteCompletedSession(host.id)
        XCTAssertFalse(failed)
        XCTAssertNotNil(live.findSession(host.id))
        runtime.command = { operation, payload in
            XCTAssertEqual(operation, "delete_completed_session")
            XCTAssertEqual(payload["session_id"] as? String, host.id)
            return true
        }
        let deleted = await live.deleteCompletedSession(host.id)
        XCTAssertTrue(deleted)
        XCTAssertNil(live.findSession(host.id))
        XCTAssertNotNil(live.findSession(guest.id))
        let previewDeleted = await ui.deleteCompletedSession(host.id)
        XCTAssertTrue(previewDeleted)
        XCTAssertNil(ui.findSession(host.id))
        XCTAssertFalse(ui.sharedSessionIDs.contains(host.id))
    }

    func testDeletingPastPlanRemovesOnlyThatDateAndRequiresHost() throws {
        let ui = AppModel(live: false)
        var past = try XCTUnwrap(ui.findSession("s1"))
        past.startsAt = Date().addingTimeInterval(-86400)
        past.seriesID = "weekly-training"
        let next = Session(id: "next-repeat", title: past.title, day: past.day,
                           date: past.date, month: past.month, time: past.time, gym: past.gym,
                           organizer: "me", people: past.people,
                           startsAt: Date().addingTimeInterval(86400), seriesID: past.seriesID)
        let guest = try XCTUnwrap(ui.findSession("s2"))
        ui.upcoming = [past, next, guest]
        ui.drafts = [past]
        ui.toComplete = past
        XCTAssertTrue(ui.trainingSessions(past: true).contains { $0.id == past.id })

        var result: Bool?
        ui.deleteSession(guest.id) { result = $0 }
        XCTAssertEqual(result, false)
        XCTAssertNotNil(ui.findSession(guest.id))
        ui.deleteSession(past.id) { result = $0 }
        XCTAssertEqual(result, true)
        XCTAssertNil(ui.findSession(past.id))
        XCTAssertFalse(ui.trainingSessions(past: true).contains { $0.id == past.id })
        XCTAssertNil(ui.toComplete)
        XCTAssertNotNil(ui.findSession(next.id), "Deleting one date must preserve its repeat schedule")
        XCTAssertNil(ui.goal(forSession: past.id))

        ui.completedSessions = [next]
        ui.deleteSession(next.id) { result = $0 }
        XCTAssertEqual(result, false, "Completed training must use its separate deletion flow")
        XCTAssertNotNil(ui.findSession(next.id))
    }

    func testPastPlanDeletionReportsServerFailureAndAllowsRetry() async throws {
        let ui = AppModel(live: true)
        let samples = AppModel(live: false)
        var past = try XCTUnwrap(samples.findSession("s1"))
        past.startsAt = Date().addingTimeInterval(-86400)
        ui.upcoming = [past]
        let runtime = TrainingRuntimeStub()
        ui.runtime = runtime
        let failed = expectation(description: "Failed deletion reported")
        runtime.command = { operation, payload in
            XCTAssertEqual(operation, "cancel_session")
            XCTAssertEqual(payload["session_id"] as? String, past.id)
            return false
        }
        ui.deleteSession(past.id) { deleted in
            XCTAssertFalse(deleted)
            failed.fulfill()
        }
        await fulfillment(of: [failed], timeout: 2)
        XCTAssertNotNil(ui.findSession(past.id), "A failed request keeps the plan available to retry")

        let succeeded = expectation(description: "Successful deletion reported")
        runtime.command = { _, _ in true }
        ui.deleteSession(past.id) { deleted in
            XCTAssertTrue(deleted)
            succeeded.fulfill()
        }
        await fulfillment(of: [succeeded], timeout: 2)
    }

    func testDidntTrainClearsTheSharePrompt() {
        let ui = AppModel(live: false)
        XCTAssertEqual(ui.readyToShare.map(\.id), ["c1"])
        ui.deleteSession("c1")
        XCTAssertTrue(ui.readyToShare.isEmpty, "Deleting a session you didn't train removes its \"How was …?\" card")
        XCTAssertNil(ui.findSession("c1"))
    }

    func testTrainingTabsUseExactStartWithoutRequiringAPhotoOrPost() {
        let ui = AppModel(live: true)
        let now = ISO8601DateFormatter().date(from: "2026-11-03T12:00:00Z")!
        func session(_ id: String, offset: TimeInterval, status: RSVP = .going) -> Session {
            Session(id: id, title: id, day: "Tue", date: 3, month: "Nov", time: "12:00 PM", gym: "Home gym",
                    organizer: "me", people: [Attendee(id: "me", status: status)], startsAt: now.addingTimeInterval(offset))
        }
        ui.upcoming = [session("old", offset: -86400), session("later", offset: 86400),
                       session("at-start", offset: 0), session("recent-b", offset: -60),
                       session("recent-a", offset: -60), session("invite", offset: 60, status: .invited),
                       session("declined", offset: -120, status: .declined)]
        ui.toComplete = ui.upcoming.first
        ui.completedSessions = [session("shared", offset: -3600)]
        XCTAssertTrue(ui.posts.isEmpty)
        XCTAssertEqual(ui.trainingSessions(past: false, relativeTo: now).map(\.id), ["invite", "later"])
        XCTAssertEqual(ui.trainingSessions(past: true, relativeTo: now).map(\.id),
                       ["at-start", "recent-a", "recent-b", "shared", "old"])
        XCTAssertEqual(ui.trainingSessions(past: true, relativeTo: now.addingTimeInterval(60)).first?.id, "invite")
        ui.clearLiveData()
        XCTAssertTrue(ui.trainingSessions(past: true, relativeTo: now).isEmpty)
    }

    func testEditingMovesTrainingBetweenTabsEvenWithAStaleCompletionPrompt() async throws {
        let ui = AppModel(live: false)
        let now = Date()
        let id = try XCTUnwrap(ui.upcoming.first { $0.organizer == "me" }?.id)
        let past = now.addingTimeInterval(-3600)
        let savedPast = await ui.editSession(id, title: "Past rolls", startsAt: past, gym: "Home gym", note: "")
        XCTAssertTrue(savedPast)
        ui.toComplete = ui.findSession(id)
        XCTAssertTrue(ui.trainingSessions(past: true, relativeTo: now).contains { $0.id == id })
        XCTAssertFalse(ui.trainingSessions(past: false, relativeTo: now).contains { $0.id == id })
        let savedFuture = await ui.editSession(id, title: "Future rolls", startsAt: now.addingTimeInterval(3600), gym: "Home gym", note: "")
        XCTAssertTrue(savedFuture)
        XCTAssertFalse(ui.trainingSessions(past: true, relativeTo: now).contains { $0.id == id })
        XCTAssertTrue(ui.trainingSessions(past: false, relativeTo: now).contains { $0.id == id })
    }

    @MainActor
    func testSessionPhotoIsRetainedBeforeAndAfterPublishing() async throws {
        let ui = AppModel(live: false)
        let session = try XCTUnwrap(ui.toComplete)
        let saved = await ui.saveSessionPhoto(session.id, photo: "training-photo")
        XCTAssertTrue(saved)
        XCTAssertEqual(ui.findSession(session.id)?.photos, ["training-photo"])
        XCTAssertFalse(ui.isCompleted(session), "Saving a photo does not publish or complete the session")
        let savedAgain = await ui.saveSessionPhoto(session.id, photo: "training-photo")
        XCTAssertTrue(savedAgain)
        XCTAssertEqual(ui.findSession(session.id)?.photos.count, 1)
        let result = try XCTUnwrap(ui.publish(session.id, photo: "training-photo", caption: "", people: ["me"]))
        XCTAssertEqual(result.post.photo, "training-photo")
        XCTAssertEqual(ui.findSession(session.id)?.photos, ["training-photo"])
        let guestSession = try XCTUnwrap(ui.upcoming.first { $0.organizer != "me" })
        let guestSave = await ui.saveSessionPhoto(guestSession.id, photo: "unauthorized-photo")
        XCTAssertFalse(guestSave)
        XCTAssertTrue(ui.findSession(guestSession.id)?.photos.isEmpty ?? false)
    }

    @MainActor
    func testSavedSessionPhotosLoadWithoutAnActivityPostAndSurviveRefresh() async throws {
        let model = SocialAppModel()
        model.userID = "owner"
        model.snapshot = try JSONDecoder().decode(SocialSnapshot.self, from: Data(#"""
        {"profiles":[],"friendships":[],
         "sessions":[{"id":"session","organizer":"owner","status":"planned"},
                     {"id":"other","organizer":"owner","status":"completed"}],
         "participants":[],"posts":[],"tags":[],"likes":[],"comments":[],"credits":[],"notifications":[],
         "media":[{"id":"older","session_id":"session","object_key":"owner/older.jpg","state":"ready","created_at":"2026-11-05T10:00:00Z"},
                  {"id":"newer","session_id":"session","object_key":"owner/newer.jpg","state":"ready","created_at":"2026-11-05T11:00:00Z"},
                  {"id":"other-photo","session_id":"other","object_key":"owner/other.jpg","state":"ready"}]}
        """#.utf8))
        let ui = AppModel(live: true)
        var requested: [String] = []
        let runtime = LiveMatMindRuntime(model: model, ui: ui) { key, bucket in
            requested.append(bucket + ":" + key)
            return Data(key.utf8)
        }
        await runtime.loadPhotos()
        let sources = try XCTUnwrap(ui.findSession("session")?.photos)
        XCTAssertEqual(try sources.map { try String(contentsOfFile: $0, encoding: .utf8) }, ["owner/newer.jpg", "owner/older.jpg"])
        XCTAssertEqual(ui.findSession("other")?.photos.count, 1)
        XCTAssertTrue(ui.posts.isEmpty)
        XCTAssertFalse(ui.isCompleted(try XCTUnwrap(ui.findSession("session"))))
        model.snapshot.media.reverse()
        await runtime.loadPhotos()
        XCTAssertEqual(ui.findSession("session")?.photos, sources)
        XCTAssertEqual(requested.count, 3, "A refresh reuses the existing downloaded photos")
        model.userID = nil
        runtime.sync()
        XCTAssertTrue(sources.allSatisfy { !FileManager.default.fileExists(atPath: $0) })
        XCTAssertNil(ui.findSession("session"))
    }

    func testSavedPastSessionRemainsInTrainingAfterPublishingWithoutAPhoto() throws {
        let ui = AppModel(live: false)
        let draft = SessionDraft(title: "Yesterday's rounds", day: "Mon", date: 2, month: "Nov", time: "6:00 PM",
                                 gym: "Home gym", note: "", invited: [], privacy: .friends, past: true,
                                 startsAt: Date().addingTimeInterval(-86400))
        ui.createSession(draft)
        let session = try XCTUnwrap(ui.completedSessions.last)
        XCTAssertTrue(ui.trainingSessions(past: true).contains { $0.id == session.id })
        XCTAssertNotNil(ui.findSession(session.id))
        let result = ui.publish(session.id, photo: nil, caption: "Great rounds", people: ["me"])
        XCTAssertNotNil(result)
        XCTAssertEqual(ui.trainingSessions(past: true).filter { $0.id == session.id }.count, 1)
        XCTAssertTrue(ui.isCompleted(session))
        XCTAssertNotNil(ui.findSession(session.id))
    }

    func testSuggestedSessionNameFollowsTheStartTime() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        // Tue, Nov 3 2026.
        let morning = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 11, day: 3, hour: 7)))
        let evening = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 11, day: 3, hour: 18, minute: 30)))
        let saturday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 11, day: 7, hour: 7)))
        XCTAssertEqual(SessionDraft.suggestedTitle(for: morning), "Morning rolls")
        XCTAssertEqual(SessionDraft.suggestedTitle(for: evening), "Evening rolls")
        XCTAssertEqual(SessionDraft.suggestedTitle(for: saturday), "Saturday open mat")
        XCTAssertTrue(SessionDraft.isSuggestedTitle("Morning rolls"))
        XCTAssertFalse(SessionDraft.isSuggestedTitle("Comp prep"), "A name the host chose must not be replaced")
    }

    func testGoalPhotosAreSavedPrivatelyAndRemovable() throws {
        let ui = AppModel(live: false)
        let big = UIGraphicsImageRenderer(size: CGSize(width: 3000, height: 1500)).image { context in
            UIColor.orange.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 3000, height: 1500))
        }
        let data = try XCTUnwrap(big.pngData())
        XCTAssertTrue(ui.addPhoto(data, toGoal: "g4"))
        let photo = try XCTUnwrap(ui.goal("g4")?.photos.last)
        let file = MatGoal.photoRoot.appendingPathComponent(photo)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        XCTAssertEqual(MatGoal.photoSource(photo), file.path)
        let saved = try XCTUnwrap(UIImage(contentsOfFile: file.path))
        XCTAssertLessThanOrEqual(max(saved.size.width, saved.size.height), 2048, "Large photos are scaled down")
        XCTAssertFalse(ui.addPhoto(Data("not an image".utf8), toGoal: "g4"))

        ui.removePhoto(photo, fromGoal: "g4")
        XCTAssertFalse(ui.goal("g4")?.photos.contains(photo) ?? true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path), "Removing a photo deletes its file")
    }

    func testReferenceLinksAreNormalizedAndValidated() {
        let ui = AppModel(live: false)
        XCTAssertTrue(ui.addLink("  youtube.com/watch?v=abc ", toGoal: "g4"))
        XCTAssertEqual(ui.goal("g4")?.links, ["https://youtube.com/watch?v=abc"])
        XCTAssertTrue(ui.addLink("https://youtube.com/watch?v=abc", toGoal: "g4"))
        XCTAssertEqual(ui.goal("g4")?.links.count, 1, "The same link is kept once")
        XCTAssertFalse(ui.addLink("not a link", toGoal: "g4"))
        XCTAssertFalse(ui.addLink("ftp://files.example.com", toGoal: "g4"))
    }

    func testGoalsSavedBeforePartsStillDecode() throws {
        let json = #"{"id":"old","title":"Single leg","position":"","notes":"Head inside","links":[],"photos":[]}"#
        let goal = try JSONDecoder().decode(MatGoal.self, from: Data(json.utf8))
        XCTAssertEqual(goal.title, "Single leg")
        XCTAssertEqual(goal.notes, "Head inside")
        XCTAssertTrue(goal.parts.isEmpty)

        var withParts = goal
        withParts.parts = [GoalPart(id: "p1", title: "Grip", notes: "Behind the knee", link: "https://youtu.be/abc", photos: ["x.jpg"])]
        let roundTrip = try JSONDecoder().decode(MatGoal.self, from: JSONEncoder().encode(withParts))
        XCTAssertEqual(roundTrip, withParts)
    }

    func testGoalPartSummaryAndLinkTitles() {
        XCTAssertEqual(GoalPart.summary(notes: "- Cup the knee\n\n- Pull it tight", hasLink: true, photoCount: 2), "2 notes · 1 link · 2 photos")
        XCTAssertEqual(GoalPart.summary(notes: "", hasLink: false, photoCount: 1), "1 photo")
        XCTAssertEqual(GoalPart.summary(notes: "  ", hasLink: false, photoCount: 0), "Nothing added yet")

        XCTAssertEqual(GoalPart.linkTitle("https://youtu.be/abc"), "YouTube video")
        XCTAssertEqual(GoalPart.linkTitle("https://www.bjjfanatics.com/x"), "bjjfanatics.com")
    }

    func testLegacyPartKeepsItsReferencesTogetherAsOneStableNote() throws {
        let json = #"{"id":"entry","title":"Entry","notes":"- Collar tie\n- Level change","link":"https://youtu.be/example?t=42","photos":["old.jpg"]}"#
        let part = try JSONDecoder().decode(GoalPart.self, from: Data(json.utf8))
        XCTAssertEqual(part.resolvedNotes.count, 1, "Don't guess which sentence the old pile of references explained")
        XCTAssertEqual(part.resolvedNotes.first?.text, "- Collar tie\n- Level change")
        XCTAssertEqual(part.resolvedNotes.first?.links, ["https://youtu.be/example?t=42"], "Keep the original URL without interpreting timestamps")
        XCTAssertEqual(part.resolvedNotes.first?.photos, ["old.jpg"])
        XCTAssertEqual(part.resolvedNotes.first?.id, GoalPartDraft(part).noteItems.first?.id)
        XCTAssertEqual(part, try JSONDecoder().decode(GoalPart.self, from: JSONEncoder().encode(part)))
    }

    @MainActor
    func testGoalNotesKeepReferencesSeparateAndCleanUpOnlyRemovedMedia() throws {
        let ui = AppModel(live: false)
        let image = UIGraphicsImageRenderer(size: CGSize(width: 20, height: 20)).image { context in
            UIColor.orange.setFill(); context.fill(CGRect(x: 0, y: 0, width: 20, height: 20))
        }
        let data = try XCTUnwrap(image.pngData())
        let source = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mp4")
        try Data("file-lifecycle-fixture".utf8).write(to: source)
        let videoFile = GoalVideoFile(url: source)
        let goal = MatGoal(id: "note-test-\(UUID().uuidString)", title: "Single leg")
        defer { ui.deleteGoal(goal.id) }
        var part = GoalPartDraft(id: "setup")
        part.title = "Setup & level change"
        part.noteItems[0].text = "  Collar tie, then snap down.  "
        part.noteItems[0].links = ["youtu.be/entry", "https://example.com/setup"]
        part.noteItems[0].photos = [GoalPhotoDraft(data: data, preview: image)]
        var second = GoalNoteDraft()
        second.text = "Turn the corner."
        second.links = ["https://example.com/finish"]
        second.videos = [GoalVideoDraft(file: videoFile)]
        part.noteItems += [second, GoalNoteDraft()]
        XCTAssertTrue(ui.saveGoal(goal, parts: [part]))
        let saved = try XCTUnwrap(ui.goal(goal.id))
        let notes = saved.parts[0].noteItems
        XCTAssertEqual(notes.count, 2)
        XCTAssertEqual(notes[0].text, "Collar tie, then snap down.")
        XCTAssertEqual(notes[0].links, ["https://youtu.be/entry", "https://example.com/setup"])
        XCTAssertTrue(notes[0].videos.isEmpty)
        XCTAssertEqual(notes[1].links, ["https://example.com/finish"])
        XCTAssertTrue(notes[1].photos.isEmpty)
        XCTAssertEqual(saved, try JSONDecoder().decode(MatGoal.self, from: JSONEncoder().encode(saved)))
        XCTAssertEqual(saved.parts[0].contentsSummary, "2 notes · 3 links · 1 photo · 1 video")
        let files = saved.allMedia.map { MatGoal.photoRoot.appendingPathComponent($0) }
        XCTAssertTrue(files.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
        var edit = GoalPartDraft(saved.parts[0])
        edit.noteItems.removeFirst()
        XCTAssertTrue(ui.saveGoal(saved, parts: [edit]))
        XCTAssertEqual(ui.goal(goal.id)?.parts[0].noteItems.first?.id, second.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: files[0].path), "Only the removed note's photo is deleted")
        XCTAssertTrue(FileManager.default.fileExists(atPath: files[1].path), "The other note's video survives")
        ui.deleteGoal(goal.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: files[1].path))
    }

    @MainActor
    func testFailedNoteMediaSaveLeavesTheExistingGoalAndFilesIntact() throws {
        let ui = AppModel(live: false)
        let image = UIGraphicsImageRenderer(size: CGSize(width: 20, height: 20)).image { _ in }
        let data = try XCTUnwrap(image.pngData())
        let goal = MatGoal(id: "failed-note-\(UUID().uuidString)", title: "Single leg")
        defer { ui.deleteGoal(goal.id) }
        var part = GoalPartDraft()
        part.noteItems[0].photos = [GoalPhotoDraft(data: data, preview: image)]
        XCTAssertTrue(ui.saveGoal(goal, parts: [part]))
        let saved = try XCTUnwrap(ui.goal(goal.id))
        let folder = MatGoal.photoRoot.appendingPathComponent(goal.id)
        let before = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
        var edit = GoalPartDraft(saved.parts[0])
        edit.noteItems[0].photos += [GoalPhotoDraft(data: data, preview: image), GoalPhotoDraft(data: Data("invalid".utf8), preview: image)]
        XCTAssertFalse(ui.saveGoal(saved, parts: [edit]))
        XCTAssertEqual(ui.goal(goal.id), saved)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted(), before, "Roll back newly written files")
        edit = GoalPartDraft(saved.parts[0])
        edit.noteItems[0].isLoadingMedia = true
        XCTAssertFalse(ui.saveGoal(saved, parts: [edit]), "Don't save while the picker is still importing media")
        XCTAssertEqual(ui.goal(goal.id), saved)
    }

    func testGoalPartsSavePhotosAndDropEmptyParts() throws {
        let ui = AppModel(live: false)
        let image = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 40)).image { context in
            UIColor.orange.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 40))
        }
        let data = try XCTUnwrap(image.pngData())

        var goal = MatGoal.new()
        goal.title = "Single leg from standing"
        var grip = GoalPartDraft(id: "grip")
        grip.title = "  Grip on the near leg "
        grip.noteItems[0].links = ["youtu.be/abc"]
        grip.noteItems[0].photos = [GoalPhotoDraft(data: data, preview: image), GoalPhotoDraft(data: data, preview: image)]
        var notesOnly = GoalPartDraft(id: "head")
        notesOnly.noteItems[0].text = "Head inside"
        let blank = GoalPartDraft(id: "blank")
        XCTAssertTrue(ui.saveGoal(goal, parts: [grip, notesOnly, blank]))

        let saved = try XCTUnwrap(ui.goal(goal.id))
        XCTAssertEqual(saved.parts.map(\.id), ["grip", "head"], "Parts with nothing in them are dropped")
        XCTAssertEqual(saved.parts[0].title, "Grip on the near leg")
        XCTAssertEqual(saved.parts[0].noteItems[0].links, ["https://youtu.be/abc"])
        XCTAssertEqual(saved.parts[0].noteItems[0].photos.count, 2)
        let files = saved.parts[0].noteItems[0].photos.map { MatGoal.photoRoot.appendingPathComponent($0) }
        XCTAssertTrue(files.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })

        // Remove one photo and the whole second part.
        var edited = GoalPartDraft(saved.parts[0])
        edited.noteItems[0].photos.removeLast()
        XCTAssertTrue(ui.saveGoal(saved, parts: [edited]))
        XCTAssertEqual(ui.goal(goal.id)?.parts.count, 1)
        XCTAssertEqual(ui.goal(goal.id)?.parts.first?.noteItems.first?.photos.count, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: files[0].path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: files[1].path), "A removed photo loses its file")

        XCTAssertFalse(ui.saveGoal(MatGoal(id: "blank-goal", title: " "), parts: [grip]), "A goal still needs a name")
        ui.deleteGoal(goal.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: files[0].path), "Deleting a goal deletes its part photos")
    }

    @MainActor
    func testFocusCanBeAddedEditedAndClearedAfterCompletion() throws {
        let ui = AppModel(live: false)
        var session = try XCTUnwrap(ui.findSession("s1"))
        session.focusItems = []
        ui.upcoming.removeAll { $0.id == session.id }
        ui.completedSessions = [session]
        let focus = [TrainingFocus(title: "  Mount attacks ", children: [TrainingFocus(title: " Armbar ")])]

        XCTAssertTrue(ui.updateSessionFocus(session.id, focus))
        let saved = try XCTUnwrap(ui.findSession(session.id))
        XCTAssertTrue(ui.isCompleted(saved))
        XCTAssertEqual(saved.focusItems.first?.title, "Mount attacks")
        XCTAssertEqual(saved.focusItems.first?.children.first?.title, "Armbar")
        XCTAssertEqual(saved.people, session.people)
        XCTAssertEqual(saved.note, session.note)
        XCTAssertEqual(saved.startsAt, session.startsAt)
        XCTAssertFalse(ui.updateSessionFocus(session.id, [TrainingFocus()]))
        XCTAssertEqual(ui.findSession(session.id), saved)

        XCTAssertTrue(ui.updateSessionFocus(session.id, [TrainingFocus(title: "Escapes")]))
        XCTAssertEqual(ui.findSession(session.id)?.focusItems.first?.title, "Escapes")
        XCTAssertTrue(ui.updateSessionFocus(session.id, []))
        XCTAssertEqual(ui.findSession(session.id)?.focusItems, [])
        XCTAssertTrue(ui.isCompleted(try XCTUnwrap(ui.findSession(session.id))))

        session.organizer = "sarah"
        ui.completedSessions = [session]
        XCTAssertFalse(ui.updateSessionFocus(session.id, focus), "Guests cannot edit another organizer's focus")
        XCTAssertEqual(ui.findSession(session.id), session)
    }

    func testSessionEditSavesFocusAndGuestChangesWithoutResettingRSVPs() async throws {
        let ui = AppModel(live: false)
        let original = try XCTUnwrap(ui.findSession("s1"))
        let start = Date().addingTimeInterval(86400)
        let focus = [TrainingFocus(title: "  Mount attacks ", children: [TrainingFocus(title: " Armbar ")])]
        let guests: Set<String> = ["sarah", "kenji", "lena", "priya"]

        let edited = await ui.editSession("s1", title: original.title, startsAt: start, gym: original.gym,
                                          note: "Bring a gi", focusItems: focus, guestIDs: guests)
        XCTAssertTrue(edited)
        let saved = try XCTUnwrap(ui.findSession("s1"))
        XCTAssertEqual(saved.focusItems.first?.title, "Mount attacks")
        XCTAssertEqual(saved.focusItems.first?.children.first?.title, "Armbar")
        XCTAssertEqual(saved.note, "Bring a gi")
        XCTAssertNil(saved.status(of: "alex"))
        XCTAssertEqual(saved.status(of: "priya"), .invited)
        XCTAssertEqual(saved.status(of: "me"), .going, "The organizer stays even though guests excludes them")
        for id in ["sarah", "kenji", "lena"] {
            XCTAssertEqual(saved.status(of: id), original.status(of: id), "Retained guests keep their RSVP")
        }

        let invalid = await ui.editSession("s1", title: "Unsaved name", startsAt: start, gym: original.gym,
                                           note: "Unsaved note", focusItems: [TrainingFocus()], guestIDs: [])
        XCTAssertFalse(invalid)
        XCTAssertEqual(ui.findSession("s1"), saved, "Invalid focus prevents every change")
        let stranger = await ui.editSession("s1", title: "Unsaved name", startsAt: start, gym: original.gym,
                                            note: "", focusItems: [], guestIDs: ["stranger"])
        XCTAssertFalse(stranger)
        XCTAssertEqual(ui.findSession("s1"), saved)

        let cleared = await ui.editSession("s1", title: saved.title, startsAt: start, gym: saved.gym,
                                           note: "", focusItems: [], guestIDs: [])
        XCTAssertTrue(cleared)
        XCTAssertEqual(ui.findSession("s1")?.focusItems, [])
        XCTAssertEqual(ui.findSession("s1")?.people.map(\.id), ["me"])
    }

    func testHostCanEditAndDeleteOnlyTheirOwnSessions() async {
        let ui = AppModel(live: false)
        let start = ISO8601DateFormatter().date(from: "2026-11-08T18:30:00Z")!

        let edited = await ui.editSession("s1", title: "  Sunday open mat ", startsAt: start, gym: "Harbor Jiu-Jitsu", note: "")
        XCTAssertTrue(edited)
        let session = ui.findSession("s1")
        XCTAssertEqual(session?.title, "Sunday open mat")
        XCTAssertEqual(session?.gym, "Harbor Jiu-Jitsu")
        XCTAssertEqual(session?.startsAt, start)
        XCTAssertNil(session?.note)
        XCTAssertEqual(ui.startDate(of: session!), start)

        let blank = await ui.editSession("s1", title: "  ", startsAt: start, gym: "Harbor Jiu-Jitsu", note: "")
        XCTAssertFalse(blank, "A session needs a name")
        let notMine = await ui.editSession("s2", title: "Mine now", startsAt: start, gym: "Anywhere", note: "")
        XCTAssertFalse(notMine, "Only the host can edit")

        XCTAssertNotNil(ui.goal(forSession: "s1"))
        ui.deleteSession("s1")
        XCTAssertNil(ui.findSession("s1"))
        XCTAssertNil(ui.goal(forSession: "s1"), "A deleted session drops its goal")
        ui.deleteSession("s2")
        XCTAssertNotNil(ui.findSession("s2"), "Only the host can delete")
    }

    func testGoalsAttachToSessionsAndPersistPerAccountInTheInstalledApp() {
        let ui = AppModel(live: true)
        XCTAssertTrue(ui.goals.isEmpty, "The installed app never shows sample goals")
        let account = "goal-test-\(UUID().uuidString)"
        defer { UserDefaults.standard.removeObject(forKey: "matmonkeys.goals.\(account)") }
        ui.loadGoals(account: account)

        var goal = MatGoal.new()
        goal.title = "  Single leg from standing  "
        goal.notes = "Head inside\n- Run the pipe"
        XCTAssertTrue(ui.saveGoal(goal))
        XCTAssertEqual(ui.goals.first?.title, "Single leg from standing")
        XCTAssertEqual(ui.goals.first?.notesPreview, "Head inside Run the pipe")
        XCTAssertFalse(ui.saveGoal(MatGoal(id: "blank", title: "   ")), "A goal needs a name")
        ui.setGoal(goal.id, forSession: "session-1")
        XCTAssertEqual(ui.goal(forSession: "session-1")?.id, goal.id)

        let reopened = AppModel(live: true)
        reopened.loadGoals(account: account)
        XCTAssertEqual(reopened.goals.map(\.id), [goal.id])
        XCTAssertEqual(reopened.sessionGoals["session-1"], goal.id)

        let otherAccount = AppModel(live: true)
        otherAccount.loadGoals(account: account + "-other")
        XCTAssertTrue(otherAccount.goals.isEmpty, "Goals are kept per account")

        reopened.deleteGoal(goal.id)
        XCTAssertTrue(reopened.goals.isEmpty)
        XCTAssertNil(reopened.goal(forSession: "session-1"))
    }

    @MainActor
    func testLivePhotoRenderingRejectsBundledSampleImages() async throws {
        let loader = MMImageLoader()
#if DEBUG
        let sample = await loader.image(source: "floor-drill", allowsSamplePhotos: true)
        XCTAssertNotNil(sample)
#endif
        for name in ["floor-drill", "roll-gi", "portrait-gi", "team-lineup"] {
            let image = await loader.image(source: name, allowsSamplePhotos: false)
            XCTAssertNil(image)
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
        defer { try? FileManager.default.removeItem(at: url) }
        let data = try XCTUnwrap(UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2)).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
        }.jpegData(compressionQuality: 0.8))
        try data.write(to: url)
        let local = await loader.image(source: url.path)
        let missing = await loader.image(source: url.path + ".missing")
        XCTAssertNotNil(local)
        XCTAssertNil(missing)
    }

    @MainActor
    func testImageLoaderDownsamplesSharesRequestsAndClearsDecodedCache() async throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let data = try XCTUnwrap(UIGraphicsImageRenderer(size: CGSize(width: 1600, height: 800), format: format).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1600, height: 800))
        }.jpegData(compressionQuality: 0.8))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
        defer { try? FileManager.default.removeItem(at: url) }
        try data.write(to: url)
        let loader = MMImageLoader()
        async let first = loader.image(source: url.path, maxPixelSize: 256)
        async let second = loader.image(source: url.path, maxPixelSize: 256)
        let pair = await (first, second)
        let thumbnail = try XCTUnwrap(pair.0)
        XCTAssertTrue(thumbnail === pair.1, "Simultaneous consumers share the prepared image")
        XCTAssertEqual(thumbnail.cgImage?.width, 256)
        XCTAssertEqual(thumbnail.cgImage?.height, 128)
        let larger = await loader.image(source: url.path, maxPixelSize: 800)
        XCTAssertEqual(larger?.cgImage?.width, 800, "Avatar thumbnails don't limit feed image resolution")
        await loader.revoke(sources: [url.path])
        let revoked = await loader.image(source: url.path, maxPixelSize: 256)
        XCTAssertNil(revoked, "Revoking access discards every cached size even while the file still exists")
        try FileManager.default.removeItem(at: url)
        await loader.removeAll()
        let cleared = await loader.image(source: url.path, maxPixelSize: 256)
        XCTAssertNil(cleared, "Clearing account media also discards prepared images")
        try data.write(to: url)
        let retried = await loader.image(source: url.path, maxPixelSize: 256)
        XCTAssertNotNil(retried, "Failed loads must remain retryable")
    }

    func testLiveSnapshotMapsCurrentUserAndPreservesTagVisibility() throws {
        let data = Data(#"""
        {
          "profiles":[{"id":"owner","name":"Alex","belt":"blue","stripes":2,"gym":"Home gym"},{"id":"friend","name":"Lena","belt":"white","stripes":0,"gym":"Home gym"}],
          "sessions":[{"id":"session","organizer":"owner","title":"Open mat","starts_at":"2026-10-01T10:00:00Z","venue":"Home gym","status":"planned","join_mode":"friends","note":"Work on passing"}],
          "participants":[{"session_id":"session","user_id":"owner","rsvp":"going"},{"session_id":"session","user_id":"friend","rsvp":"invited"}],
          "posts":[{"id":"post","author":"owner","title":"Rounds","venue":"Home gym","occurred_at":"2026-09-28T10:00:00Z","caption":"Good rounds"}],
          "tags":[{"post_id":"post","user_id":"owner","visible":true},{"post_id":"post","user_id":"friend","visible":false}],
          "friendships":[],"likes":[],"comments":[],"credits":[],"media":[],"notifications":[]
        }
        """#.utf8)
        let model = SocialAppModel()
        model.userID = "owner"
        model.snapshot = try JSONDecoder().decode(SocialSnapshot.self, from: data)
        let ui = AppModel(live: true)
        let runtime = LiveMatMindRuntime(model: model, ui: ui)
        runtime.sync()
        XCTAssertTrue(ui.isSignedIn)
        XCTAssertEqual(ui.me.id, "me")
        XCTAssertEqual(ui.me.name, "Alex")
        XCTAssertEqual(ui.people["friend"]?.name, "Lena")
        XCTAssertEqual(ui.upcoming.first?.organizer, "me")
        XCTAssertEqual(ui.upcoming.first?.status(of: "me"), .going)
        XCTAssertEqual(ui.upcoming.first?.status(of: "friend"), .invited)
        XCTAssertEqual(ui.posts.first?.participants, ["me"])
        XCTAssertEqual(ui.toComplete?.id, "session")
        model.userID = nil
        runtime.sync()
        XCTAssertFalse(ui.isSignedIn)
        XCTAssertTrue(ui.posts.isEmpty)
        XCTAssertTrue(ui.people.isEmpty)
        model.userID = "new-owner"
        model.snapshot = SocialSnapshot()
        runtime.sync()
        XCTAssertTrue(ui.isSignedIn)
        XCTAssertTrue(ui.me.name.isEmpty)
        XCTAssertTrue(ui.posts.isEmpty)
        XCTAssertTrue(ui.upcoming.isEmpty)
        XCTAssertTrue(ui.friends.isEmpty)
        XCTAssertNil(ui.toComplete)
        XCTAssertTrue(ui.cameraRoll.isEmpty)
    }

    func testInlineNamesLinkEachMemberEvenWhenTheirNamesMatch() throws {
        let ui = AppModel(live: false)
        var first = ui.person("sarah")
        var second = ui.person("alex")
        first.name = "Alex Lee"
        second.name = "Alex Lee"
        let people = [first, second, ui.person("kenji")]
        let runs = PersonText.names(people, size: 14)
        XCTAssertEqual(runs.map(\.text).joined(), "Alex, Alex +1")
        let ids = runs.compactMap(\.link).compactMap { PersonProfileLink.personID(from: $0) }
        XCTAssertEqual(ids, ["sarah", "alex"])
        XCTAssertNil(runs.last?.link, "The remaining-person count is not somebody's name")
        for id in ids {
            ui.openPerson(id)
            XCTAssertEqual(ui.path.last, .person(id: id))
        }
        XCTAssertEqual(PersonText.names([], size: 14).count, 0)
        XCTAssertEqual(PersonText.names([ui.me, first], size: 14).map(\.text).joined(), "You & Alex")
    }

    func testProfileLinksPreserveIDsAndRejectUnrelatedURLs() throws {
        for id in ["me", "sarah", "00000000-0000-0000-0000-000000000301", "member / +?&#é"] {
            let url = try XCTUnwrap(PersonProfileLink.url(for: id))
            XCTAssertEqual(PersonProfileLink.personID(from: url), id)
        }
        XCTAssertNil(PersonProfileLink.url(for: ""))
        for value in ["https://example.com/?id=sarah", "matmonkeys-person://other?id=sarah",
                      "matmonkeys-person://profile?id=", "matmonkeys-person://profile?id=sarah&id=alex"] {
            XCTAssertNil(PersonProfileLink.personID(from: try XCTUnwrap(URL(string: value))))
        }
        let ui = AppModel(live: false)
        ui.go(.post(id: "p1"))
        ui.openPerson(try XCTUnwrap(PersonProfileLink.personID(from: try XCTUnwrap(PersonProfileLink.url(for: "me")))))
        XCTAssertEqual(ui.tab, .profile)
        XCTAssertTrue(ui.path.isEmpty)
    }

    func testPeopleSearchStaysInYourCircleAndFollowingToggles() {
        let ui = AppModel(live: false)
        // Suggested: people who share a partner, most shared partners first; never your partners.
        XCTAssertEqual(ui.suggestedPeople.first?.id, "rafa")
        XCTAssertEqual(ui.mutualPartners("rafa").count, 4)
        XCTAssertFalse(ui.suggestedPeople.contains { ui.friendship($0.id) != nil })
        let counts = ui.suggestedPeople.map { ui.mutualPartners($0.id).count }
        XCTAssertEqual(counts, counts.sorted(by: >))
        // Search: word starts and usernames, partners first, nobody outside the circle.
        XCTAssertEqual(ui.searchPeople("ma").map(\.id), ["marco", "maya", "mariana"])
        XCTAssertEqual(ui.searchPeople("@rafam").map(\.id), ["rafa"])
        XCTAssertEqual(ui.searchPeople("Mendes").map(\.id), ["rafa"])
        XCTAssertTrue(ui.searchPeople("lena").isEmpty, "Lena isn't a partner and shares none with you")
        XCTAssertTrue(ui.searchPeople("  ").isEmpty)
        // Following needs no approval and can be undone.
        XCTAssertFalse(ui.isFollowing("rafa"))
        ui.setFollowing("rafa", true)
        XCTAssertTrue(ui.isFollowing("rafa"))
        ui.setFollowing("rafa", false)
        XCTAssertFalse(ui.isFollowing("rafa"))
        // Everyone, training partners included, opens the same profile page.
        ui.openPerson("sarah")
        XCTAssertEqual(ui.path.last, .person(id: "sarah"))
        ui.openPerson("rafa")
        XCTAssertEqual(ui.path.last, .person(id: "rafa"))
    }

    func testPartnerListsPutYourPartnersFirst() async {
        let ui = AppModel(live: false)
        await ui.loadPartners(of: "rafa")
        let list = ui.partnerLists["rafa"] ?? []
        XCTAssertEqual(list.count, 9)
        XCTAssertEqual(Array(list.prefix(4)), ["alex", "kenji", "priya", "sarah"])
        XCTAssertEqual(ui.person("owen").name, "Owen Brooks")
        XCTAssertTrue(ui.canFollow("owen"), "anyone on a partner list you can see can be followed")
        XCTAssertTrue(ui.canFollow("sarah"))
        XCTAssertFalse(ui.canFollow("lena"), "not your partner, not in your circle, on no list you've opened")
        XCTAssertFalse(ui.canFollow("me"))
        XCTAssertTrue(ui.searchPeople("owen").isEmpty, "a partner list doesn't widen search")
    }

    func testUsernameLookupFindsPeopleOutsideCircleAndFollowsLikeScanning() async throws {
        let ui = AppModel(live: false)
        XCTAssertTrue(ui.searchPeople("lena").isEmpty)
        XCTAssertFalse(ui.canFollow("lena"))
        let matches = try await ui.searchUsernames("  @LENA  ")
        XCTAssertEqual(matches.map(\.id), ["lena"])
        XCTAssertTrue(ui.canFollow("lena"))
        XCTAssertTrue(ui.searchPeople("lena").isEmpty, "Looking up a username doesn't add it to circle name search")
        ui.setFollowing("lena", true)
        XCTAssertTrue(ui.isFollowing("lena"))
        XCTAssertTrue(ui.canInvite("lena"))
        XCTAssertNotNil(ui.friendship("lena"), "Username follow uses the same connection path as scanning")
        ui.setFollowing("lena", false)
        XCTAssertFalse(ui.canInvite("lena"))
        ui.clearLiveData()
        XCTAssertTrue(ui.usernamePeople.isEmpty)
        XCTAssertFalse(ui.canFollow("lena"))
    }

    func testUsernameQueriesRequireLiteralValidPrefixes() async throws {
        XCTAssertEqual(AppModel.usernameQuery("  @RaFaM  "), "rafam")
        for query in ["", " ", "@", "@@lena", "le", "len%", "len a", "lén", String(repeating: "a", count: 41)] {
            XCTAssertFalse(AppModel.canSearchUsername(query), query)
        }
        XCTAssertTrue(AppModel.canSearchUsername("@len_a1"))
        let ui = AppModel(live: false)
        let found = try await ui.searchUsernames("le")
        XCTAssertTrue(found.isEmpty)
        XCTAssertTrue(ui.usernamePeople.isEmpty)
        let task = Task { try await ui.searchUsernames("lena") }
        task.cancel()
        do { _ = try await task.value; XCTFail("Cancelled lookups must not cache stale results") }
        catch is CancellationError { }
        XCTAssertTrue(ui.usernamePeople.isEmpty)
    }

    func testLiveSnapshotMapsCircleAndFollows() throws {
        let data = Data(#"""
        {
          "profiles":[{"id":"owner","name":"Dani"},{"id":"sarah","name":"Sarah Lee"},{"id":"rafa","name":"Rafa Mendes"}],
          "friendships":[{"id":"f1","a":"owner","b":"sarah","active":true,"timezone":"UTC"}],
          "circle":[{"id":"rafa","mutual":["sarah"]}],
          "follows":[{"follower":"owner","followee":"rafa"}],
          "sessions":[],"participants":[],"posts":[],"tags":[],"likes":[],"comments":[],"credits":[],"media":[],"notifications":[]
        }
        """#.utf8)
        let model = SocialAppModel()
        model.userID = "owner"
        model.snapshot = try JSONDecoder().decode(SocialSnapshot.self, from: data)
        let ui = AppModel(live: true)
        LiveMatMindRuntime(model: model, ui: ui).sync()
        XCTAssertEqual(ui.circle, [CirclePerson(id: "rafa", mutual: ["sarah"])])
        XCTAssertEqual(ui.suggestedPeople.map(\.id), ["rafa"])
        XCTAssertTrue(ui.isFollowing("rafa"))
        XCTAssertTrue(ui.isFollowing("sarah"), "QR partners follow each other even with older caches")
        XCTAssertTrue(ui.canInvite("sarah"))
        // Caches saved before following existed still decode.
        let old = try JSONDecoder().decode(SocialSnapshot.self, from: Data(#"{"profiles":[],"friendships":[],"sessions":[],"participants":[],"posts":[],"tags":[],"likes":[],"comments":[],"credits":[],"media":[],"notifications":[]}"#.utf8))
        XCTAssertNil(old.circle)
        XCTAssertNil(old.follows)
    }

    func testFocusOutlineRoundTripsWithoutLosingPlainNotes() {
        let focus = [TrainingFocus(title: "Guard passing", children: [TrainingFocus(title: "Control the hips")])]
        let encoded = SessionNoteCodec.encode(note: "Bring a gi", focus: focus)
        let decoded = SessionNoteCodec.decode(encoded)
        XCTAssertEqual(decoded.note, "Bring a gi")
        XCTAssertEqual(decoded.focus, focus)
        XCTAssertEqual(SessionNoteCodec.decode("Existing plain note").note, "Existing plain note")
        XCTAssertTrue(SessionNoteCodec.decode("Existing plain note").focus.isEmpty)
        XCTAssertEqual(SessionNoteCodec.decode("matmind-focus-v1:broken").note, "matmind-focus-v1:broken")
    }

    func testFocusCompletionRoundTripsWithDescriptionDetailsAndGoalReference() {
        let detail = TrainingFocus(title: "Frame early")
        let focus = [TrainingFocus(title: " Guard retention ", children: [detail], goalID: "goal", isCompleted: true),
                     TrainingFocus(title: "Side-control escape")]
        let restored = SessionNoteCodec.decode(SessionNoteCodec.encode(note: "No-gi class", focus: focus))

        XCTAssertEqual(restored.note, "No-gi class")
        XCTAssertEqual(restored.focus.first?.title, "Guard retention")
        XCTAssertEqual(restored.focus.first?.id, focus.first?.id)
        XCTAssertEqual(restored.focus.first?.children, [detail])
        XCTAssertEqual(restored.focus.first?.goalID, "goal")
        XCTAssertEqual(restored.focus.map(\.isCompleted), [true, false])
        var unchecked = restored.focus
        TrainingFocusTree.update(focus[0].id, in: &unchecked) { $0.isCompleted = false }
        XCTAssertEqual(SessionNoteCodec.decode(SessionNoteCodec.encode(note: restored.note, focus: unchecked)).focus.map(\.isCompleted), [false, false])
    }

    func testOlderSessionFocusLoadsUnchecked() throws {
        let legacyJSON = #"{"note":"Bring a gi","focus":[{"id":"00000000-0000-0000-0000-000000000001","title":"Guard retention","children":[{"id":"00000000-0000-0000-0000-000000000002","title":"Frame early","children":[]}]}]}"#
        let decoded = SessionNoteCodec.decode("matmind-focus-v1:" + Data(legacyJSON.utf8).base64EncodedString())
        XCTAssertEqual(decoded.note, "Bring a gi")
        let root = try XCTUnwrap(decoded.focus.first)
        XCTAssertFalse(root.isCompleted)
        XCTAssertFalse(try XCTUnwrap(root.children.first).isCompleted)
        XCTAssertEqual(SessionNoteCodec.decode(SessionNoteCodec.encode(note: decoded.note, focus: decoded.focus)).focus, decoded.focus)
    }

    func testInlineFocusDescriptionPreservesExistingDetailsAndCompletion() {
        let nested = TrainingFocus(title: "Keep the frame")
        let first = TrainingFocus(title: "Frame early", children: [nested])
        let second = TrainingFocus(title: "Recover position")
        var focus = TrainingFocus(title: "Guard retention", children: [first, second], goalID: "goal", isCompleted: true)
        focus.detailDescription = "Recover the knee shield"
        XCTAssertEqual(focus.children[0].id, first.id)
        XCTAssertEqual(focus.children[0].children, [nested])
        XCTAssertEqual(focus.children[1], second)
        XCTAssertEqual(focus.goalID, "goal")
        XCTAssertTrue(focus.isCompleted)
        focus.detailDescription = ""
        XCTAssertEqual(focus.children.count, 2, "Clearing text never discards existing nested details")
        XCTAssertEqual(focus.children[0].children, [nested])
        XCTAssertFalse(TrainingFocusTree.isValid([focus]))
    }

    func testInlineOptionalDescriptionCanBeAddedAndCleared() {
        var focus = TrainingFocus(title: "Guard retention")
        focus.detailDescription = " "
        XCTAssertTrue(focus.children.isEmpty)
        focus.detailDescription = "Frame early"
        XCTAssertEqual(focus.children.count, 1)
        let detailID = focus.children[0].id
        focus.detailDescription = "Recover position"
        XCTAssertEqual(focus.children[0].id, detailID)
        focus.detailDescription = ""
        XCTAssertTrue(focus.children.isEmpty)
        XCTAssertTrue(TrainingFocusTree.isValid([focus]))
    }

    @MainActor
    func testCheckingCompletedSessionFocusPreservesSessionAndGoal() throws {
        let ui = AppModel(live: false)
        var session = try XCTUnwrap(ui.findSession("s1"))
        let goal = MatGoal(id: "checklist-goal", title: "Guard retention", parts: [GoalPart(notes: "Private goal note")])
        ui.goals = [goal]
        session.focusItems = [TrainingFocus(title: goal.title, children: [TrainingFocus(title: "Frame early")], goalID: goal.id)]
        ui.upcoming.removeAll { $0.id == session.id }
        ui.completedSessions = [session]
        var items = session.focusItems
        items[0].isCompleted = true

        XCTAssertTrue(ui.updateSessionFocus(session.id, items))
        var expected = session
        expected.focusItems = items
        XCTAssertEqual(ui.findSession(session.id), expected)
        XCTAssertEqual(ui.goals, [goal], "Checking session work never completes or changes a goal")

        items[0].isCompleted = false
        XCTAssertTrue(ui.updateSessionFocus(session.id, items))
        XCTAssertEqual(ui.findSession(session.id), session)
    }

    @MainActor
    func testPhotosLoadInBoundedParallelBatchAndAppearBeforeSlowMedia() async throws {
        let model = SocialAppModel()
        model.userID = "owner"
        model.snapshot.profiles = [SocialRow(values: ["id": .string("owner"), "avatar_key": .string("owner/avatar.jpg")])]
        model.snapshot.media = (1...5).map {
            SocialRow(values: ["id": .string("photo-\($0)"), "object_key": .string("owner/\($0).jpg")])
        }
        let firstBatch = expectation(description: "Four requests start without waiting for each other")
        firstBatch.expectedFulfillmentCount = 4
        let nextPhoto = expectation(description: "A completed image frees a download slot")
        var waiters: [String: CheckedContinuation<Void, Never>] = [:]
        var requested: [String] = []
        var active = 0
        var peak = 0
        var blocked = true
        let ui = AppModel(live: true)
        let runtime = LiveMatMindRuntime(model: model, ui: ui) { key, _ in
            requested.append(key)
            active += 1
            peak = max(peak, active)
            defer { active -= 1 }
            if requested.count <= 4 { firstBatch.fulfill() }
            if requested.count == 5 { nextPhoto.fulfill() }
            if blocked { await withCheckedContinuation { waiters[key] = $0 } }
            return Data(key.utf8)
        }
        let first = Task { await runtime.loadPhotos() }
        await fulfillment(of: [firstBatch], timeout: 2)
        let overlapping = Task { await runtime.loadPhotos() }
        XCTAssertEqual(requested.count, 4)
        XCTAssertNil(ui.me.photo)
        waiters.removeValue(forKey: "owner/avatar.jpg")?.resume()
        await fulfillment(of: [nextPhoto], timeout: 2)
        let path = try XCTUnwrap(ui.me.photo, "An avatar appears while feed downloads are still suspended")
        XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: path)), Data("owner/avatar.jpg".utf8))
        blocked = false
        let remaining = Array(waiters.values)
        waiters.removeAll()
        remaining.forEach { $0.resume() }
        await first.value
        await overlapping.value
        XCTAssertEqual(peak, 4)
        XCTAssertEqual(requested.count, 6, "Overlapping refreshes share downloads")
        XCTAssertEqual(Set(requested).count, 6)
        model.userID = nil
        runtime.sync()
    }

    @MainActor
    func testPhotoCompletionsPreserveCommentsAndLocalEditsAndGalleryOrder() async throws {
        let model = SocialAppModel()
        model.userID = "owner"
        model.snapshot = try JSONDecoder().decode(SocialSnapshot.self, from: Data(#"""
        {"profiles":[],"friendships":[],
         "sessions":[{"id":"session","organizer":"owner","status":"planned","starts_at":"2030-11-01T10:00:00Z","media_ids":["second","first"]}],
         "participants":[],"posts":[{"id":"post","author":"owner","session_id":"session","media_id":"second","media_ids":["second","first"]}],
         "tags":[],"likes":[],"comments":[{"id":"comment","post_id":"post","author":"owner","body":"Good rounds"}],
         "credits":[],"notifications":[],
         "media":[{"id":"first","session_id":"session","object_key":"owner/first.jpg","state":"ready"},
                  {"id":"second","session_id":"session","object_key":"owner/second.jpg","state":"ready"}]}
        """#.utf8))
        let started = expectation(description: "Both gallery downloads are suspended")
        started.expectedFulfillmentCount = 2
        var waiters: [CheckedContinuation<Void, Never>] = []
        let ui = AppModel(live: true)
        let runtime = LiveMatMindRuntime(model: model, ui: ui) { key, _ in
            await withCheckedContinuation { continuation in
                waiters.append(continuation)
                started.fulfill()
            }
            return Data(key.utf8)
        }
        let loading = Task { await runtime.loadPhotos() }
        await fulfillment(of: [started], timeout: 2)
        let commentID = try XCTUnwrap(ui.posts.first?.comments.first?.id)
        XCTAssertEqual(ui.posts.first?.expectedMediaCount, 2)
        XCTAssertTrue(ui.posts.first?.gallery.isEmpty == true)
        ui.posts[0].likes = ["local-like"]
        ui.upcoming[0].title = "Local edit while photos arrive"
        waiters.forEach { $0.resume() }
        await loading.value
        XCTAssertEqual(ui.posts[0].comments.first?.id, commentID)
        XCTAssertEqual(ui.posts[0].likes, ["local-like"])
        XCTAssertEqual(ui.upcoming[0].title, "Local edit while photos arrive")
        let gallery = try ui.posts[0].gallery.map { try String(contentsOfFile: $0, encoding: .utf8) }
        XCTAssertEqual(gallery, ["owner/second.jpg", "owner/first.jpg"])
        XCTAssertEqual(ui.upcoming[0].photos, ui.posts[0].gallery)
        XCTAssertFalse(ui.upcoming[0].mediaLoading)
        model.userID = nil
        runtime.sync()
    }

    @MainActor
    func testFailedPhotoRetriesWithoutDownloadingSuccessfulPhotosAgain() async throws {
        let model = SocialAppModel()
        model.userID = "owner"
        model.snapshot.profiles = [
            SocialRow(values: ["id": .string("owner"), "avatar_key": .string("owner/avatar.jpg")]),
            SocialRow(values: ["id": .string("friend"), "avatar_key": .string("friend/avatar.jpg")])
        ]
        var attempts: [String: Int] = [:]
        let ui = AppModel(live: true)
        let runtime = LiveMatMindRuntime(model: model, ui: ui) { key, _ in
            attempts[key, default: 0] += 1
            if key == "friend/avatar.jpg", attempts[key] == 1 { throw CloudError(message: "Temporary failure") }
            return Data(key.utf8)
        }
        await runtime.loadPhotos()
        XCTAssertNotNil(ui.me.photo)
        XCTAssertNil(ui.people["friend"]?.photo)
        await runtime.loadPhotos()
        XCTAssertNotNil(ui.people["friend"]?.photo)
        XCTAssertEqual(attempts["owner/avatar.jpg"], 1)
        XCTAssertEqual(attempts["friend/avatar.jpg"], 2)
        model.userID = nil
        runtime.sync()
    }

    @MainActor
    func testInFlightPhotoIsDiscardedWhenProfileAccessIsRevoked() async throws {
        let model = SocialAppModel()
        model.userID = "owner"
        model.snapshot.profiles = [SocialRow(values: ["id": .string("friend"), "avatar_key": .string("friend/avatar.jpg")])]
        let started = expectation(description: "Avatar download is in flight")
        var resume: CheckedContinuation<Void, Never>?
        let ui = AppModel(live: true)
        let runtime = LiveMatMindRuntime(model: model, ui: ui) { key, _ in
            started.fulfill()
            await withCheckedContinuation { resume = $0 }
            return Data(key.utf8)
        }
        let loading = Task { await runtime.loadPhotos() }
        await fulfillment(of: [started], timeout: 2)
        model.snapshot.profiles = []
        runtime.sync()
        resume?.resume()
        await loading.value
        XCTAssertNil(ui.people["friend"])
        // Restoring access must download again; a stale completion wasn't cached.
        model.snapshot.profiles = [SocialRow(values: ["id": .string("friend"), "avatar_key": .string("friend/avatar.jpg")])]
        runtime.sync()
        XCTAssertNil(ui.people["friend"]?.photo)
        model.userID = nil
        runtime.sync()
    }

    func testLiveProfilePhotosLoadPrivatelyAndClearOnSignOut() async throws {
        let model = SocialAppModel()
        model.userID = "owner"
        model.snapshot.profiles = try JSONDecoder().decode([SocialRow].self, from: Data(#"[{"id":"owner","name":"Alex","avatar_key":"owner/one.jpg"},{"id":"friend","name":"Lena","avatar_key":"friend/two.jpg"}]"#.utf8))
        let data = try XCTUnwrap(UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2)).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
        }.jpegData(compressionQuality: 0.8))
        var requested: [String] = []
        let ui = AppModel(live: true)
        let runtime = LiveMatMindRuntime(model: model, ui: ui) { key, bucket in
            requested.append(bucket + ":" + key)
            return data
        }

        await runtime.loadPhotos()
        XCTAssertEqual(Set(requested), ["avatars:owner/one.jpg", "avatars:friend/two.jpg"])
        let ownPhoto = try XCTUnwrap(ui.me.photo)
        let friendPhoto = try XCTUnwrap(ui.people["friend"]?.photo)
        XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: ownPhoto)), data)
        XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: friendPhoto)), data)
        XCTAssertNotNil(UIImage(contentsOfFile: ownPhoto))
        XCTAssertNotNil(UIImage(contentsOfFile: friendPhoto))
        await runtime.loadPhotos()
        XCTAssertEqual(requested.count, 2)

        model.userID = nil
        runtime.sync()
        XCTAssertNil(ui.me.photo)
        XCTAssertTrue(ui.people.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: ownPhoto))
        XCTAssertFalse(FileManager.default.fileExists(atPath: friendPhoto))
    }

    func testProfilePhotoUpdatesAndRevokedAccessRemoveCachedImages() async throws {
        let model = SocialAppModel()
        model.userID = "owner"
        let ui = AppModel(live: true)
        let runtime = LiveMatMindRuntime(model: model, ui: ui) { key, _ in
            if key == "unreadable/photo.jpg" { throw CloudError(message: "Unavailable") }
            return Data(key.utf8)
        }
        model.snapshot.profiles = try JSONDecoder().decode([SocialRow].self, from: Data(#"[{"id":"owner","avatar_key":"owner/first.jpg"},{"id":"friend","avatar_key":"unreadable/photo.jpg"}]"#.utf8))
        await runtime.loadPhotos()
        let first = try XCTUnwrap(ui.me.photo)
        XCTAssertNil(ui.people["friend"]?.photo)

        model.snapshot.profiles = try JSONDecoder().decode([SocialRow].self, from: Data(#"[{"id":"owner","avatar_key":"owner/second.jpg"}]"#.utf8))
        await runtime.loadPhotos()
        let second = try XCTUnwrap(ui.me.photo)
        XCTAssertNotEqual(first, second)
        XCTAssertFalse(FileManager.default.fileExists(atPath: first))
        XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: second)), Data("owner/second.jpg".utf8))

        model.snapshot.profiles = []
        await runtime.loadPhotos()
        XCTAssertNil(ui.me.photo)
        XCTAssertFalse(FileManager.default.fileExists(atPath: second))
    }

    func testGoalReferenceRecognizesPartsWithoutLegacyDetails() {
        var goal = MatGoal(id: "goal", title: "Passing open guard")
        XCTAssertFalse(goal.hasReferenceContent)
        goal.parts = [GoalPart(title: "Keep them on their back", notes: "Control the hips")]
        XCTAssertTrue(goal.hasReferenceContent)
        XCTAssertTrue(goal.notes.isEmpty)
        goal.parts = [GoalPart()]
        XCTAssertFalse(goal.hasReferenceContent)
        goal.parts = [GoalPart(link: "https://youtu.be/example")]
        XCTAssertTrue(goal.hasReferenceContent)
        goal.parts = [GoalPart(photos: ["reference.jpg"])]
        XCTAssertTrue(goal.hasReferenceContent)
    }

    func testGoalFocusReferenceSurvivesSessionSaveAndRenames() throws {
        let focus = TrainingFocus(title: "Passing open guard", goalID: "goal")
        let encoded = SessionNoteCodec.encode(note: "Bring a gi", focus: [focus])
        let decoded = SessionNoteCodec.decode(encoded)
        XCTAssertEqual(decoded.note, "Bring a gi")
        var restored = try XCTUnwrap(decoded.focus.first)
        XCTAssertEqual(restored.goalID, "goal")
        restored.title = "Today's passing focus"
        let goal = MatGoal(id: "goal", title: "Renamed goal", parts: [GoalPart(notes: "New saved note")])
        XCTAssertEqual(restored.linkedGoal(in: [goal]), goal)
        XCTAssertEqual(restored.linkedGoal(in: [goal])?.parts.first?.notes, "New saved note")
        XCTAssertNil(restored.linkedGoal(in: [MatGoal(id: "other", title: restored.title)]),
                     "A deleted goal must not be replaced by a different goal with the same name")
        let raw = try XCTUnwrap(Data(base64Encoded: String(encoded.dropFirst("matmind-focus-v1:".count))))
        XCTAssertFalse(String(decoding: raw, as: UTF8.self).contains("New saved note"))
    }

    func testOlderFocusFindsOnlyAnUnambiguousGoalByName() throws {
        let data = Data(#"{"id":"00000000-0000-0000-0000-000000000001","title":" Passing open guard ","children":[]}"#.utf8)
        let focus = try JSONDecoder().decode(TrainingFocus.self, from: data)
        XCTAssertNil(focus.goalID)
        let goal = MatGoal(id: "goal", title: "passing OPEN guard")
        XCTAssertEqual(focus.linkedGoal(in: [goal]), goal)
        XCTAssertNil(focus.linkedGoal(in: [goal, MatGoal(id: "duplicate", title: goal.title)]))
        XCTAssertNil(focus.linkedGoal(in: []))
    }

    func testUntouchedOptionalFocusDoesNotBlockPlanningOrCreateSavedContent() {
        let outline = TrainingFocusTree.optionalOutline([TrainingFocus(), TrainingFocus(title: "  ")])
        XCTAssertTrue(TrainingFocusTree.isValid(outline))
        XCTAssertEqual(SessionNoteCodec.encode(note: "Bring a gi", focus: outline), "Bring a gi")
    }

    func testOptionalFocusKeepsEnteredDetailsForValidation() {
        let detail = TrainingFocus(title: "Win the underhook")
        let incomplete = TrainingFocus(title: "", children: [detail])
        let outline = TrainingFocusTree.optionalOutline([TrainingFocus(), incomplete])
        XCTAssertEqual(outline, [incomplete])
        XCTAssertFalse(TrainingFocusTree.isValid(outline))

        let named = TrainingFocus(title: " Guard passing ", children: [detail])
        let saved = TrainingFocusTree.optionalOutline([TrainingFocus(), named])
        XCTAssertTrue(TrainingFocusTree.isValid(saved))
        XCTAssertEqual(saved.first?.title, "Guard passing")
        XCTAssertEqual(saved.first?.children, [detail])
    }
}

final class SessionDaySelectionTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }

    private func date(_ value: String) -> Date { ISO8601DateFormatter().date(from: value)! }
    private func day(_ year: Int, _ month: Int, _ day: Int, in calendar: Calendar? = nil) -> Date {
        let cal = calendar ?? self.calendar
        return cal.date(from: DateComponents(year: year, month: month, day: day))!
    }
    private func civil(_ dates: [Date], in calendar: Calendar? = nil) -> [String] {
        let cal = calendar ?? self.calendar
        return dates.map {
            let c = cal.dateComponents([.year, .month, .day], from: $0)
            return "\(c.year!)-\(c.month!)-\(c.day!)"
        }
    }

    func testEditingRevealsSavedDayAndKeepsExactlyOneSelection() {
        let saved = day(2027, 3, 15)
        var selection = SessionDaySelection(editing: saved, now: date("2026-11-05T21:42:00Z"), calendar: calendar)
        XCTAssertEqual(selection.selectedDates, [saved])
        XCTAssertTrue(selection.upcoming.isVisible(saved, calendar: calendar))
        selection.pick(saved, mode: .upcoming)
        XCTAssertEqual(selection.selectedDates, [saved], "Tapping the saved date cannot clear it")
        let replacement = day(2027, 4, 2)
        selection.pick(replacement, mode: .upcoming)
        XCTAssertEqual(selection.selectedDates, [replacement])
    }

    func testEditingCanMoveBetweenPastAndUpcomingWithoutChangingCreationLimits() {
        let now = date("2026-11-05T21:42:00Z")
        var editing = SessionDaySelection(editing: day(2026, 11, 21), now: now, calendar: calendar)
        editing.pick(day(2026, 11, 1), mode: .upcoming)
        XCTAssertEqual(editing.selectedDates, [day(2026, 11, 1)])
        editing.pick(day(2026, 12, 1), mode: .upcoming)
        XCTAssertEqual(editing.selectedDates, [day(2026, 12, 1)])
        let creating = SessionDaySelection(now: now, calendar: calendar)
        XCTAssertFalse(creating.isPlannable(day(2026, 11, 1)))
    }

    func testEditingPreservesOriginalOutsideNormalRangeAndAcrossMidnight() {
        let saved = day(2024, 1, 10)
        var selection = SessionDaySelection(editing: saved, now: date("2026-11-05T21:42:00Z"), calendar: calendar)
        XCTAssertTrue(selection.isPlannable(saved))
        XCTAssertTrue(selection.upcoming.isVisible(saved, calendar: calendar))
        selection.refresh(now: date("2026-11-06T21:42:00Z"), calendar: calendar)
        XCTAssertEqual(selection.selectedDates, [saved])
        XCTAssertTrue(selection.isPlannable(saved))
    }

    func testEditingRefreshKeepsCivilDateAcrossTimeZones() {
        var selection = SessionDaySelection(editing: day(2026, 11, 21), now: date("2026-11-05T21:42:00Z"), calendar: calendar)
        var tokyo = calendar
        tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        selection.refresh(now: date("2026-11-05T21:42:00Z"), calendar: tokyo)
        XCTAssertEqual(civil(selection.sortedSelectedDates, in: tokyo), ["2026-11-21"])
        XCTAssertTrue(selection.upcoming.isVisible(selection.sortedSelectedDates[0], calendar: tokyo))
    }

    func testPastDefaultsToYesterdayAndShowsTheLastTwoWeeks() {
        // Thursday, November 5, 2026.
        let selection = SessionDaySelection(now: date("2026-11-05T21:42:00Z"), calendar: calendar)
        XCTAssertEqual(civil([selection.pastDate]), ["2026-11-4"])
        XCTAssertEqual(selection.pastDateHint, "Yesterday")
        let grid = selection.past.collapsedGrid(calendar)
        XCTAssertEqual(civil([grid.first!, grid.last!]), ["2026-10-26", "2026-11-8"], "Last week and this week")
        XCTAssertEqual(selection.title(.past), "Oct 26 – Nov 8")
        XCTAssertEqual(selection.collapsedRange(.past), "Oct 26 – Nov 8")
        XCTAssertTrue(selection.isSelected(day(2026, 11, 4), mode: .past))
        XCTAssertTrue(selection.isPickable(day(2026, 11, 5), mode: .past), "A session earlier today can be logged")
        XCTAssertFalse(selection.isPickable(day(2026, 11, 6), mode: .past), "Tomorrow can't be logged")
        XCTAssertTrue(selection.isPickable(day(2025, 11, 5), mode: .past))
        XCTAssertFalse(selection.isPickable(day(2025, 11, 4), mode: .past), "Beyond the 12-month range")
        XCTAssertFalse(selection.canPageForward(.past))
        XCTAssertTrue(selection.canPageBack(.past))
        XCTAssertEqual(selection.accessibilityLabel(for: day(2026, 11, 4)), "Yesterday, Wednesday, November 4")
    }

    func testPastPicksOneDayFurtherBack() {
        var selection = SessionDaySelection(now: date("2026-11-05T21:42:00Z"), calendar: calendar)
        selection.pick(day(2026, 11, 2), mode: .past)
        XCTAssertEqual(civil([selection.pastDate]), ["2026-11-2"])
        XCTAssertFalse(selection.isSelected(day(2026, 11, 4), mode: .past), "Past keeps a single pick")
        XCTAssertEqual(selection.pastDateHint, "Mon, Nov 2")
        selection.pick(day(2026, 11, 6), mode: .past)
        XCTAssertEqual(civil([selection.pastDate]), ["2026-11-2"], "Future days can't be logged")

        selection.page(.past, forward: false)
        XCTAssertEqual(selection.title(.past), "Oct 12–25")
        XCTAssertEqual(selection.collapsedRange(.past), "Oct 12–25")
        XCTAssertEqual(selection.elsewhereSummary(.past), "Picked Mon, Nov 2")
        selection.pick(day(2026, 10, 14), mode: .past)
        XCTAssertNil(selection.elsewhereSummary(.past))

        selection.setExpanded(true, mode: .past)
        XCTAssertEqual(selection.title(.past), "October")
        selection.showMonth(offset: -2, mode: .past)
        XCTAssertEqual(selection.title(.past), "August")
        selection.setExpanded(false, mode: .past)
        XCTAssertEqual(selection.collapsedRange(.past), "Aug 24 – Sep 6", "Collapsing an earlier month shows its last two weeks")
        selection.setExpanded(true, mode: .past)
        selection.showMonth(offset: 12, mode: .past)
        XCTAssertEqual(selection.title(.past), "November")
        selection.setExpanded(false, mode: .past)
        XCTAssertEqual(selection.title(.past), "Oct 26 – Nov 8", "Collapsing the current month returns to the last two weeks")

        selection.showWeeks(offset: -200, mode: .past)
        XCTAssertEqual(civil([selection.past.visibleWeekStart]), ["2025-11-3"], "Stops at the week of the first loggable day")
        XCTAssertFalse(selection.canPageBack(.past))

        selection.resetPast()
        XCTAssertEqual(civil([selection.pastDate]), ["2026-11-4"])
        XCTAssertEqual(selection.title(.past), "Oct 26 – Nov 8")
    }

    func testLoggingTodayAllowsOnlyTimesThatPassed() {
        var selection = SessionDaySelection(now: date("2026-11-05T21:00:00Z"), calendar: calendar)
        XCTAssertFalse(selection.pastDateIsToday)
        selection.pick(day(2026, 11, 5), mode: .past)
        XCTAssertTrue(selection.pastDateIsToday)
        XCTAssertEqual(selection.pastDateHint, "Today")

        // 1:00 PM in Los Angeles.
        let now = date("2026-11-05T21:00:00Z")
        XCTAssertTrue(SessionTimeChoices.isAllowed("10:00 AM", latest: now, calendar: calendar))
        XCTAssertTrue(SessionTimeChoices.isAllowed("1:00 PM", latest: now, calendar: calendar))
        XCTAssertFalse(SessionTimeChoices.isAllowed("6:00 PM", latest: now, calendar: calendar))
        XCTAssertTrue(SessionTimeChoices.isAllowed("6:00 PM", latest: nil, calendar: calendar), "No limit on other days")
        XCTAssertEqual(SessionTimeChoices.fit("10:00 AM", latest: now, calendar: calendar), "10:00 AM", "A time that passed stays")
        XCTAssertEqual(SessionTimeChoices.fit("6:00 PM", latest: now, calendar: calendar), "12:15 PM", "Moves to the latest preset that passed")
        XCTAssertEqual(SessionTimeChoices.fit("6:00 PM", latest: date("2026-11-05T13:20:00Z"), calendar: calendar), "5:15 AM",
                       "Before the first preset, rounds now down to the quarter hour")

        selection.resetPast()
        XCTAssertEqual(civil([selection.pastDate]), ["2026-11-4"], "Switching tabs still defaults to yesterday")
    }

    func testLocalDayDoesNotAdvanceAtUTCMidnight() {
        let selection = SessionDaySelection(now: date("2026-11-06T02:00:00Z"), calendar: calendar)
        XCTAssertEqual(civil([selection.today]), ["2026-11-5"])
        XCTAssertEqual(civil([selection.pastDate]), ["2026-11-4"])
    }

    func testMonthGridStartsOnMondayAndPadsWeeks() {
        var selection = SessionDaySelection(now: date("2026-11-05T21:42:00Z"), calendar: calendar)
        XCTAssertEqual(selection.weekdaySymbols, ["M", "T", "W", "T", "F", "S", "S"])
        selection.setExpanded(true, mode: .upcoming)
        XCTAssertEqual(selection.title(.upcoming), "November")
        let grid = selection.visibleGrid(.upcoming)
        // November 1, 2026 is a Sunday: six blanks, then the 1st.
        XCTAssertEqual(grid.prefix(6).filter { $0 == nil }.count, 6)
        XCTAssertEqual(civil([grid[6]!]), ["2026-11-1"])
        XCTAssertEqual(grid.compactMap { $0 }.count, 30)
        XCTAssertEqual(grid.count % 7, 0)
    }

    func testCanPlanAcrossMonthsUpToAYearAhead() {
        var selection = SessionDaySelection(now: date("2026-11-05T21:42:00Z"), calendar: calendar)
        selection.setExpanded(true, mode: .upcoming)
        XCTAssertFalse(selection.canPageBack(.upcoming))
        XCTAssertFalse(selection.isPlannable(day(2026, 11, 4)), "Yesterday can't be planned")
        XCTAssertTrue(selection.isPlannable(day(2026, 11, 5)), "Today can be planned")
        XCTAssertTrue(selection.isPlannable(day(2027, 11, 5)))
        XCTAssertFalse(selection.isPlannable(day(2027, 11, 6)), "Beyond the 12-month horizon")

        selection.toggle(day(2026, 11, 4))
        XCTAssertTrue(selection.selectedDates.isEmpty)
        selection.toggle(day(2026, 11, 20))
        selection.showMonth(offset: 1)
        XCTAssertEqual(selection.title(.upcoming), "December")
        selection.toggle(day(2026, 12, 3))
        selection.toggle(day(2026, 12, 10))
        selection.showMonth(offset: 3)
        XCTAssertEqual(selection.title(.upcoming), "March 2027")
        selection.toggle(day(2027, 3, 18))
        XCTAssertEqual(civil(selection.sortedSelectedDates), ["2026-11-20", "2026-12-3", "2026-12-10", "2027-3-18"])
        XCTAssertEqual(selection.elsewhereSummary(.upcoming), "Also 1 in Nov, 2 in Dec")

        selection.toggle(day(2026, 12, 3))
        XCTAssertEqual(civil(selection.sortedSelectedDates), ["2026-11-20", "2026-12-10", "2027-3-18"])

        selection.showMonth(offset: 40)
        XCTAssertEqual(selection.title(.upcoming), "November 2027")
        XCTAssertFalse(selection.canPageForward(.upcoming))
        selection.showMonth(offset: -40)
        XCTAssertEqual(selection.title(.upcoming), "November")
        XCTAssertFalse(selection.canPageBack(.upcoming))
    }

    func testUpcomingShowsTwoWeeksAndExpandsToMonth() {
        // Saturday, November 7, 2026.
        var selection = SessionDaySelection(now: date("2026-11-07T20:00:00Z"), calendar: calendar)
        XCTAssertFalse(selection.upcoming.isExpanded)
        let grid = selection.upcoming.collapsedGrid(calendar)
        XCTAssertEqual(grid.count, 14)
        XCTAssertEqual(civil([grid.first!, grid.last!]), ["2026-11-2", "2026-11-15"])
        XCTAssertEqual(selection.visibleGrid(.upcoming).count, 14)
        XCTAssertEqual(grid.filter { selection.isPlannable($0) }.count, 9, "Even on a Saturday, nine days can be picked")
        XCTAssertEqual(selection.title(.upcoming), "Nov 2–15")
        XCTAssertEqual(selection.collapsedRange(.upcoming), "Nov 2–15")
        XCTAssertFalse(selection.canPageBack(.upcoming))

        selection.page(.upcoming, forward: true)
        XCTAssertEqual(selection.title(.upcoming), "Nov 16–29")
        XCTAssertEqual(selection.collapsedRange(.upcoming), "Nov 16–29")
        selection.page(.upcoming, forward: true)
        XCTAssertEqual(selection.collapsedRange(.upcoming), "Nov 30 – Dec 13")
        XCTAssertEqual(selection.monthMarker(for: day(2026, 12, 1), mode: .upcoming), "Dec")
        XCTAssertNil(selection.monthMarker(for: day(2026, 11, 30), mode: .upcoming))

        selection.toggle(day(2026, 11, 8))
        selection.toggle(day(2026, 12, 2))
        XCTAssertEqual(selection.elsewhereSummary(.upcoming), "Also 1 in Nov")

        selection.setExpanded(true, mode: .upcoming)
        XCTAssertEqual(selection.title(.upcoming), "December")
        XCTAssertNil(selection.collapsedRange(.upcoming))
        XCTAssertNil(selection.monthMarker(for: day(2026, 12, 1), mode: .upcoming))
        XCTAssertEqual(selection.visibleGrid(.upcoming).count % 7, 0)
        XCTAssertEqual(selection.elsewhereSummary(.upcoming), "Also 1 in Nov")

        selection.setExpanded(false, mode: .upcoming)
        XCTAssertEqual(civil([selection.upcoming.visibleWeekStart]), ["2026-11-30"], "Collapsing a later month shows its first week")
        selection.setExpanded(true, mode: .upcoming)
        selection.page(.upcoming, forward: false)
        XCTAssertEqual(selection.title(.upcoming), "November")
        selection.setExpanded(false, mode: .upcoming)
        XCTAssertEqual(selection.title(.upcoming), "Nov 2–15", "Collapsing the current month returns to the first weeks")
        XCTAssertEqual(selection.elsewhereSummary(.upcoming), "Also 1 in Dec")

        selection.showWeeks(offset: 200)
        XCTAssertEqual(civil([selection.upcoming.visibleWeekStart]), ["2027-11-1"], "Stops at the week of the last plannable day")
        XCTAssertFalse(selection.canPageForward(.upcoming))
    }

    func testRefreshAfterMidnightKeepsSelectedCivilDates() {
        var selection = SessionDaySelection(now: date("2026-11-04T21:42:00Z"), calendar: calendar)
        selection.pick(day(2026, 11, 2), mode: .past)
        selection.toggle(day(2026, 11, 4))
        selection.toggle(day(2026, 11, 6))
        XCTAssertTrue(selection.refresh(now: date("2026-11-05T21:42:00Z"), calendar: calendar))
        XCTAssertEqual(civil([selection.yesterday]), ["2026-11-4"])
        XCTAssertEqual(civil([selection.pastDate]), ["2026-11-2"], "The past pick stays on Monday, November 2")
        XCTAssertEqual(civil(selection.sortedSelectedDates), ["2026-11-6"], "Expired dates leave the selection; November 6 stays selected")
    }

    func testRefreshFallsBackWhenThePastPickLeavesTheRange() {
        var selection = SessionDaySelection(now: date("2026-11-05T20:00:00Z"), calendar: calendar)
        selection.setExpanded(true, mode: .past)
        selection.showMonth(offset: -12, mode: .past)
        selection.pick(day(2025, 11, 5), mode: .past)
        XCTAssertEqual(selection.pastDateHint, "Nov 5, 2025")
        XCTAssertEqual(selection.title(.past), "November 2025")
        XCTAssertTrue(selection.refresh(now: date("2026-11-07T20:00:00Z"), calendar: calendar))
        XCTAssertEqual(civil([selection.pastDate]), ["2026-11-6"], "Falls back to yesterday")
        XCTAssertNil(selection.elsewhereSummary(.past), "The calendar moves to show the pick")
    }

    func testRefreshAfterSeveralDaysDropsExpiredSelections() {
        var selection = SessionDaySelection(now: date("2026-11-01T20:00:00Z"), calendar: calendar)
        selection.toggle(day(2026, 11, 1))
        selection.toggle(day(2026, 11, 2))
        XCTAssertTrue(selection.refresh(now: date("2026-11-05T20:00:00Z"), calendar: calendar))
        XCTAssertTrue(selection.selectedDates.isEmpty)
        XCTAssertEqual(civil([selection.pastDate]), ["2026-10-31"], "The default yesterday pick is still in range")
    }

    func testRefreshIntoNewMonthMovesCalendarForward() {
        var selection = SessionDaySelection(now: date("2026-11-30T20:00:00Z"), calendar: calendar)
        selection.setExpanded(true, mode: .upcoming)
        XCTAssertEqual(selection.title(.upcoming), "December", "Expanding opens the month most of the two weeks fall in")
        selection.showMonth(offset: -1)
        XCTAssertEqual(selection.title(.upcoming), "November")
        selection.toggle(day(2026, 12, 15))
        XCTAssertTrue(selection.refresh(now: date("2026-12-01T20:00:00Z"), calendar: calendar))
        XCTAssertEqual(selection.title(.upcoming), "December")
        XCTAssertFalse(selection.canPageBack(.upcoming))
        XCTAssertEqual(civil(selection.sortedSelectedDates), ["2026-12-15"])
        selection.setExpanded(false, mode: .upcoming)
        XCTAssertEqual(selection.title(.upcoming), "Nov 30 – Dec 13")
        XCTAssertEqual(civil([selection.upcoming.visibleWeekStart]), ["2026-11-30"])
    }

    func testRefreshInSameLocalDayKeepsSelections() {
        var selection = SessionDaySelection(now: date("2026-11-05T09:00:00Z"), calendar: calendar)
        selection.pick(day(2026, 11, 2), mode: .past)
        selection.toggle(day(2026, 11, 6))
        selection.toggle(day(2027, 1, 8))
        XCTAssertFalse(selection.refresh(now: date("2026-11-06T02:00:00Z"), calendar: calendar))
        XCTAssertEqual(civil([selection.pastDate]), ["2026-11-2"])
        XCTAssertEqual(civil(selection.sortedSelectedDates), ["2026-11-6", "2027-1-8"])
    }

    func testTimezoneRefreshKeepsSelectedCalendarDates() {
        let now = date("2026-11-06T02:00:00Z")
        var selection = SessionDaySelection(now: now, calendar: calendar)
        selection.toggle(day(2026, 11, 6)) // November 6 and 7 in Los Angeles.
        selection.toggle(day(2026, 11, 7))
        var destination = calendar
        destination.timeZone = TimeZone(identifier: "Pacific/Kiritimati")!
        XCTAssertTrue(selection.refresh(now: now, calendar: destination))
        XCTAssertEqual(civil([selection.today], in: destination), ["2026-11-6"])
        XCTAssertEqual(civil(selection.sortedSelectedDates, in: destination), ["2026-11-6", "2026-11-7"])
        XCTAssertTrue(selection.isSelected(day(2026, 11, 6, in: destination), mode: .upcoming))
        XCTAssertEqual(civil([selection.pastDate], in: destination), ["2026-11-4"], "Wednesday stays picked")
        XCTAssertEqual(selection.calendar.timeZone, destination.timeZone)
    }

    func testCalendarDaysCrossFallBackAndYearBoundary() {
        let fallBack = SessionDaySelection(now: date("2026-11-02T08:30:00Z"), calendar: calendar)
        XCTAssertEqual(civil([fallBack.yesterday]), ["2026-11-1"])
        XCTAssertEqual(fallBack.today.timeIntervalSince(fallBack.yesterday), 25 * 60 * 60)
        var newYear = SessionDaySelection(now: date("2027-01-01T20:00:00Z"), calendar: calendar)
        XCTAssertEqual(civil([newYear.pastDate]), ["2026-12-31"])
        XCTAssertEqual(newYear.collapsedRange(.past), "Dec 21 – Jan 3")
        XCTAssertEqual(newYear.title(.past), "Dec 21 – Jan 3")
        newYear.page(.past, forward: false)
        XCTAssertEqual(newYear.title(.past), "Dec 7–20")
        newYear.setExpanded(true, mode: .past)
        XCTAssertEqual(newYear.title(.past), "December 2026")
        newYear.setExpanded(true, mode: .upcoming)
        XCTAssertEqual(newYear.title(.upcoming), "January")
        newYear.showMonth(offset: 12)
        XCTAssertEqual(newYear.title(.upcoming), "January 2028")
    }
}

final class MultiDayScheduleTests: XCTestCase {
    @MainActor
    func testAcceptingRecurringInvitationAcceptsAllFutureOccurrences() {
        let ui = AppModel(live: false)
        let start = Date().addingTimeInterval(86_400)
        func occurrence(_ id: String, _ offset: TimeInterval) -> Session {
            Session(id: id, title: "Partner drills", day: "Sat", date: 1, month: "Jan", time: "10:00 AM", gym: "Home gym",
                    organizer: "friend", people: [Attendee(id: "friend", status: .going), Attendee(id: "me", status: .invited)],
                    startsAt: start.addingTimeInterval(offset), seriesID: "series")
        }
        ui.upcoming = [occurrence("first", 0), occurrence("second", 7 * 86_400), occurrence("third", 14 * 86_400)]

        ui.rsvp("first", .going)

        XCTAssertTrue(ui.upcoming.allSatisfy { $0.status(of: "me") == .going })
        XCTAssertTrue(ui.pendingTrainingInvitations.isEmpty)
        ui.rsvp("second", .declined)
        XCTAssertEqual(ui.findSession("second")?.status(of: "me"), .declined, "A later date can still be declined individually")
        XCTAssertEqual(ui.findSession("third")?.status(of: "me"), .going)
    }

    @MainActor
    func testRecurringPreviewCreatesOneSeriesAndRetryDoesNotDuplicateDates() async throws {
        let ui = AppModel(live: false)
        let start = calendar.date(byAdding: .day, value: 1, to: Date())!
        var recurring = draft(title: "Partner drills")
        recurring.recurrence = SessionRecurrence()
        let request = SessionCreationRequest(draft: recurring.scheduled(on: [start], calendar: calendar)[0])
        let saved = await ui.createSessions([request], presentingResult: false)
        XCTAssertTrue(saved)
        let created = ui.upcoming.filter { $0.seriesID != nil }
        XCTAssertEqual(created.count, 5)
        XCTAssertEqual(Set(created.compactMap(\.seriesID)).count, 1)
        let retried = await ui.createSessions([request], presentingResult: false)
        XCTAssertTrue(retried)
        XCTAssertEqual(ui.upcoming.filter { $0.seriesID != nil }.count, 5)
        ui.stopRepeating(try XCTUnwrap(created.first).id)
        XCTAssertTrue(ui.upcoming.allSatisfy { $0.seriesID == nil })
    }

    func testRepeatingScheduleKeepsLocalTimeAcrossDSTAndHonorsInclusiveEnd() {
        let start = date("2027-03-07T18:00:00Z")
        let weekly = SessionRecurrence()
        let dates = weekly.dates(starting: start, calendar: calendar)
        XCTAssertEqual(dates.count, 5)
        XCTAssertEqual(dates[1], date("2027-03-14T17:00:00Z"))
        XCTAssertTrue(dates.allSatisfy { calendar.component(.hour, from: $0) == 10 })
        let bounded = SessionRecurrence(frequency: .fortnightly, endsOn: date("2027-03-21T07:00:00Z"))
        XCTAssertEqual(bounded.dates(starting: start, calendar: calendar), [start, date("2027-03-21T17:00:00Z")])
        XCTAssertEqual(bounded.endDateKey(calendar: calendar), "2027-03-21")
        let gap = weekly.dates(starting: date("2027-03-07T10:30:00Z"), calendar: calendar)
        XCTAssertEqual(gap[1], date("2027-03-14T10:30:00Z"), "A missing 2:30 AM shifts to 3:30 AM once")
        XCTAssertEqual(gap[2], date("2027-03-21T09:30:00Z"), "The next week returns to 2:30 AM")
        let fold = weekly.dates(starting: date("2027-10-31T08:30:00Z"), calendar: calendar)
        XCTAssertEqual(fold[1], date("2027-11-07T09:30:00Z"), "A repeated hour uses standard time, like PostgreSQL")
    }

    func testRepeatingDateSelectionUsesOneStartAndRestoresMultiSelect() {
        var selection = SessionDaySelection(now: date("2026-11-10T20:00:00Z"), calendar: calendar)
        let first = date("2026-11-14T08:00:00Z"), second = date("2026-11-21T08:00:00Z")
        selection.pick(first, mode: .upcoming)
        selection.pick(second, mode: .upcoming)
        selection.setRepeating(true)
        XCTAssertEqual(selection.sortedSelectedDates, [first])
        selection.pick(second, mode: .upcoming)
        selection.pick(second, mode: .upcoming)
        XCTAssertEqual(selection.sortedSelectedDates, [second])
        selection.setRepeating(false)
        selection.pick(first, mode: .upcoming)
        XCTAssertEqual(selection.sortedSelectedDates, [first, second])
    }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }

    private func date(_ value: String) -> Date { ISO8601DateFormatter().date(from: value)! }
    private func draft(title: String = "", time: String = "7:30 PM") -> SessionDraft {
        SessionDraft(title: title, day: "", date: 0, month: "", time: time, gym: "Home gym",
                     note: "Bring a gi", invited: ["friend"], privacy: .link, past: false,
                     focusItems: [TrainingFocus(title: "Passing")])
    }

    func testMultipleTimesKeepSameDayOccurrencesAndDeduplicateMinutes() throws {
        let original = draft(title: "Partner drills")
        let first = date("2026-11-05T00:30:00Z")
        let second = date("2026-11-05T02:00:00Z")
        let nextDay = date("2026-11-06T00:30:00Z")
        let scheduled = original.scheduled(at: [nextDay, second, first.addingTimeInterval(25), first], calendar: calendar)
        XCTAssertEqual(scheduled.compactMap(\.startsAt), [first, second, nextDay])
        XCTAssertEqual(scheduled.map(\.time), ["4:30 PM", "6:00 PM", "4:30 PM"])
        XCTAssertEqual(scheduled.map(\.date), [4, 4, 5])
        for occurrence in scheduled {
            XCTAssertEqual(occurrence.title, original.title)
            XCTAssertEqual(occurrence.gym, original.gym)
            XCTAssertEqual(occurrence.note, original.note)
            XCTAssertEqual(occurrence.invited, original.invited)
            XCTAssertEqual(occurrence.focusItems, original.focusItems)
            XCTAssertEqual(occurrence.privacy, original.privacy)
            XCTAssertEqual(occurrence.timezone, "America/Los_Angeles")
        }
        XCTAssertTrue(original.scheduled(at: [], calendar: calendar).isEmpty)
    }

    func testAdditionalTimesUpdateSuggestedTitlesAndPreserveDSTInstants() {
        let scheduled = draft(title: "Morning rolls").scheduled(at: [date("2026-11-06T17:00:00Z"), date("2026-11-07T02:00:00Z")], calendar: calendar)
        XCTAssertEqual(scheduled.map(\.title), ["Morning rolls", "Evening rolls"])
        // Both occurrences of 1:30 AM on the fall-back day represent distinct instants.
        let starts = [date("2026-11-01T08:30:00Z"), date("2026-11-01T09:30:00Z")]
        XCTAssertEqual(draft().scheduled(at: starts, calendar: calendar).compactMap(\.startsAt), starts)
    }

    @MainActor
    func testAdditionalSessionCreationKeepsTheEditorRouteAndPendingGoal() async throws {
        let ui = AppModel(live: false)
        let original = try XCTUnwrap(ui.findSession("s1"))
        let start = Date().addingTimeInterval(86400)
        let updated = await ui.editSession(original.id, title: "Partner drills", startsAt: start,
                                           gym: "Home gym", note: "Bring a gi")
        XCTAssertTrue(updated)
        let savedOriginal = ui.findSession(original.id)
        ui.go(.session(id: original.id))
        ui.pendingPlanGoal = "g2"
        let route = ui.path
        let tab = ui.tab
        let before = ui.upcoming.count
        let requests = draft(title: "Partner drills").scheduled(at: [start.addingTimeInterval(3600)], calendar: calendar)
            .map { SessionCreationRequest(draft: $0) }
        let created = await ui.createSessions(requests, presentingResult: false)
        XCTAssertTrue(created)
        XCTAssertEqual(ui.path, route)
        XCTAssertEqual(ui.tab, tab)
        XCTAssertEqual(ui.pendingPlanGoal, "g2", "Editing must not consume a different planning flow's goal")
        XCTAssertEqual(ui.findSession(original.id), savedOriginal, "Original RSVPs remain unchanged")
        XCTAssertEqual(ui.upcoming.count, before + 1)
        let retry = await ui.createSessions(requests, presentingResult: false)
        XCTAssertTrue(retry)
        XCTAssertEqual(ui.upcoming.count, before + 1, "Retry skips saved occurrences")
        XCTAssertEqual(ui.path, route)
    }

    func testNonconsecutiveDaysAreDistinctSortedAndShareTheEnteredDetailsAcrossYearBoundary() throws {
        let original = draft(title: "Partner drills")
        let scheduled = original.scheduled(on: [date("2027-01-02T20:00:00Z"), date("2026-12-31T20:00:00Z"), date("2027-01-02T22:00:00Z")], calendar: calendar)
        XCTAssertEqual(scheduled.map(\.date), [31, 2])
        XCTAssertEqual(scheduled.map(\.month), ["Dec", "Jan"])
        XCTAssertEqual(scheduled.map(\.title), ["Partner drills", "Partner drills"])
        for session in scheduled {
            XCTAssertEqual(session.gym, original.gym)
            XCTAssertEqual(session.note, original.note)
            XCTAssertEqual(session.invited, original.invited)
            XCTAssertEqual(session.privacy, original.privacy)
            XCTAssertEqual(session.focusItems, original.focusItems)
            XCTAssertEqual(session.timezone, calendar.timeZone.identifier)
            let start = try XCTUnwrap(session.startsAt)
            XCTAssertEqual(calendar.component(.hour, from: start), 19)
            XCTAssertEqual(calendar.component(.minute, from: start), 30)
        }
    }

    func testDefaultTitleIsTheSameForEverySelectedDay() {
        let scheduled = draft(time: "10:00 AM").scheduled(on: [date("2026-11-06T20:00:00Z"), date("2026-11-07T20:00:00Z"), date("2026-11-08T20:00:00Z")], calendar: calendar)
        XCTAssertEqual(scheduled.map(\.title), Array(repeating: "Jiu-Jitsu training", count: 3))
    }

    func testPrefilledTitleSurvivesDateAndTimeChanges() {
        let original = draft(title: SessionDraft.defaultTitle)
        let scheduled = original.scheduled(at: [date("2026-11-06T17:00:00Z"), date("2026-11-08T02:00:00Z")], calendar: calendar)
        XCTAssertEqual(scheduled.map(\.title), ["Jiu-Jitsu training", "Jiu-Jitsu training"])
    }

    func testClearedTitleCanStillLogAPastSession() throws {
        var original = draft(title: " \n ")
        original.past = true
        let scheduled = original.scheduled(on: [date("2026-11-01T20:00:00Z")], calendar: calendar)
        let session = try XCTUnwrap(scheduled.first)
        XCTAssertEqual(session.title, "Jiu-Jitsu training")
        XCTAssertTrue(session.past)
    }

    func testTimeStaysLocalAcrossDaylightSavingChange() throws {
        let scheduled = draft().scheduled(on: [date("2026-10-31T20:00:00Z"), date("2026-11-01T20:00:00Z")], calendar: calendar)
        let first = try XCTUnwrap(scheduled.first?.startsAt)
        let second = try XCTUnwrap(scheduled.last?.startsAt)
        XCTAssertEqual(calendar.component(.hour, from: first), 19)
        XCTAssertEqual(calendar.component(.hour, from: second), 19)
        XCTAssertEqual(second.timeIntervalSince(first), 25 * 60 * 60)
    }

    func testNoSelectionOrInvalidTimeDoesNotProduceSessions() {
        XCTAssertTrue(draft().scheduled(on: [], calendar: calendar).isEmpty)
        XCTAssertTrue(draft(time: "invalid").scheduled(on: [Date()], calendar: calendar).isEmpty)
    }

    @MainActor
    func testPreviewBatchCreatesUniqueSessionsAndAttachesGoalToEveryDay() async {
        let ui = AppModel(live: false)
        ui.planSession(forGoal: "g2")
        let scheduled = draft(title: "Partner drills").scheduled(on: [date("2026-11-03T20:00:00Z"), date("2026-11-05T20:00:00Z"), date("2026-11-07T20:00:00Z")], calendar: calendar)
        let requests = scheduled.map { SessionCreationRequest(draft: $0) }
        let before = ui.upcoming.count
        let result = await ui.createSessions(requests)
        XCTAssertTrue(result)
        let added = Array(ui.upcoming.suffix(3))
        XCTAssertEqual(ui.upcoming.count, before + 3)
        XCTAssertEqual(Set(added.map(\.id)).count, 3)
        XCTAssertTrue(added.allSatisfy { ui.goal(forSession: $0.id)?.id == "g2" })
        XCTAssertEqual(ui.tab, .training)
        XCTAssertTrue(ui.path.isEmpty)
        XCTAssertFalse(ui.busy)
        XCTAssertNil(ui.pendingPlanGoal)
    }

    @MainActor
    func testHabitHistoryIncludesUntrackedSessionsWithoutSavingCheckIns() {
        let ui = AppModel(live: false)
        ui.quickLogs = []
        let start = date("2026-12-01T12:00:00Z")
        let habit = BadHabit(id: "frames", title: "Late frames", createdAt: start)
        func session(_ id: String, day: Int, attended: Bool = true) -> Session {
            Session(id: id, title: id, day: "", date: 1, month: "Dec", time: "12:00 PM", gym: "Gym",
                    organizer: "me", people: [Attendee(id: "me", status: .going, attended: attended)],
                    startsAt: start.addingTimeInterval(Double(day) * 86_400))
        }
        ui.upcoming = [session("planned", day: 4, attended: false)]
        ui.toComplete = nil
        ui.drafts = []
        ui.completedSessions = [session("before", day: -2), session("backdated", day: -1),
                                session("other-habit", day: 0), session("skipped", day: 1), session("legacy", day: 2)]
        func reflection(_ id: String, _ habitID: String, _ outcome: BadHabitOutcome) -> PrivateReflection {
            PrivateReflection(id: id, sessionID: id, note: "", updatedAt: start,
                              checkIns: [BadHabitCheckIn(id: id, habitID: habitID, sessionID: id, outcome: outcome, createdAt: start)])
        }
        ui.privateReflections = [reflection("backdated", habit.id, .caughtMyself), reflection("other-habit", "another", .didAgain),
                                 reflection("legacy", habit.id, .untracked)]
        let entries = ui.habitSessionHistory(habit)
        XCTAssertEqual(entries.map(\.id), ["legacy", "skipped", "other-habit", "backdated"])
        XCTAssertEqual(entries.map(\.outcome), [.untracked, .untracked, .untracked, .caughtMyself])
        XCTAssertEqual(BadHabitOutcome.checkInChoices, [.didAgain, .caughtMyself])
        XCTAssertNil(ui.reflection(forSession: "skipped"))
        XCTAssertNil(ui.reflection(forSession: "legacy"))
    }

    @MainActor
    func testQuickLogHabitCanBeAddedMarkedClearedAndUndone() async throws {
        let ui = AppModel(live: false)
        ui.quickLogs = []
        let today = Date()
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: today)!
        let log = try XCTUnwrap(ui.logTrainingNow(yesterday))
        let skipped = try XCTUnwrap(ui.logTrainingNow(today))
        let habit = BadHabit(id: "frames", title: "Late frames", createdAt: today)
        let saved = await ui.saveQuickLogHabits(log.id, original: [:], outcomes: [habit.id: .caughtMyself], newHabit: habit)
        XCTAssertTrue(saved)
        let history = ui.habitSessionHistory(habit)
        let backdated = try XCTUnwrap(history.first { $0.id == log.id })
        XCTAssertTrue(Calendar.current.isDate(backdated.date, inSameDayAs: yesterday))
        XCTAssertEqual(backdated.outcome, .caughtMyself)
        XCTAssertEqual(history.first { $0.id == skipped.id }?.outcome, .untracked)
        let cleared = await ui.saveQuickLogHabits(log.id, original: [habit.id: .caughtMyself], outcomes: [:], newHabit: nil)
        XCTAssertTrue(cleared)
        XCTAssertEqual(ui.quickLogs.first { $0.id == log.id }?.habitOutcomes, [:])
        let undone = await ui.deleteQuickLog(skipped.id)
        XCTAssertTrue(undone)
        XCTAssertFalse(ui.habitSessionHistory(habit).contains { $0.id == skipped.id })
        XCTAssertTrue(ui.badHabits.contains(habit))
    }

    @MainActor
    func testPastSessionIsSavedBeforeOptionalReflection() async throws {
        let ui = AppModel(live: false)
        var past = draft(title: "Yesterday's rolls")
        past.past = true
        past.startsAt = Date().addingTimeInterval(-86_400)
        let originalPosts = ui.posts
        let request = SessionCreationRequest(draft: past)
        let rejected = await ui.createSessions([request, SessionCreationRequest(draft: past)])
        XCTAssertFalse(rejected)
        let result = await ui.createSessions([request])
        XCTAssertTrue(result)
        let session = try XCTUnwrap(ui.completedSessions.last)
        XCTAssertEqual(ui.path, [.session(id: session.id), .reflection(id: session.id, afterCompletion: true)])
        ui.finishHabitCheckIn(session.id, afterCompletion: true)
        XCTAssertEqual(ui.path, [.session(id: session.id), .complete(id: session.id)])
        ui.back()
        XCTAssertEqual(ui.path.last, .session(id: session.id))
        XCTAssertTrue(ui.canReflect(on: session))
        XCTAssertNil(ui.reflection(forSession: session.id))
        ui.go(.reflection(id: session.id, afterCompletion: false))
        let habit = BadHabit(id: "frames", title: "Late frames", createdAt: Date())
        let saved = await ui.savePrivateReflection(sessionID: session.id, note: "", outcomes: [habit.id: .caughtMyself], newHabits: [habit])
        XCTAssertTrue(saved)
        ui.finishHabitCheckIn(session.id, afterCompletion: false)
        XCTAssertEqual(ui.path, [.session(id: session.id)])
        XCTAssertTrue(ui.canShareMemory(for: session))
        XCTAssertEqual(ui.habitSessionHistory(habit).first(where: { $0.id == session.id })?.outcome, .caughtMyself)
        XCTAssertEqual(session.startsAt, past.startsAt)
        XCTAssertEqual(ui.posts, originalPosts)
        XCTAssertFalse(ui.sharedSessionIDs.contains(session.id))
    }
}

@MainActor
final class AppleCloudSignInTests: XCTestCase {
    func testAppleSignInRequiresAppleRatherThanGoogleToBeEnabled() throws {
        let enabled = try JSONDecoder().decode(CloudAuthSettings.self, from: Data(#"{"external":{"google":false,"apple":true}}"#.utf8))
        XCTAssertNoThrow(try enabled.requireApple())
        for fixture in [#"{"external":{"google":true,"apple":false}}"#, #"{"external":{"google":true}}"#, #"{"external":{}}"#] {
            let disabled = try JSONDecoder().decode(CloudAuthSettings.self, from: Data(fixture.utf8))
            XCTAssertThrowsError(try disabled.requireApple()) { error in
                XCTAssertEqual(error as? CloudSignInError, .appleUnavailable)
            }
        }
    }

    func testDismissingAppleSheetIsCancellation() {
        let error = NSError(domain: ASAuthorizationError.errorDomain, code: ASAuthorizationError.Code.canceled.rawValue)
        XCTAssertEqual(NativeCloudSignIn.appleSignInError(error) as? CloudSignInError, .cancelled)
    }

    func testInterruptedAppleAccountSetupRequestsAnotherAttemptWithoutLeakingFrameworkError() {
        let error = NSError(domain: ASAuthorizationError.errorDomain, code: ASAuthorizationError.Code.unknown.rawValue)
        XCTAssertTrue(NativeCloudSignIn.shouldRetryAppleSignIn(error, afterAppBackgrounded: true, retryCount: 0))
        XCTAssertFalse(NativeCloudSignIn.shouldRetryAppleSignIn(error, afterAppBackgrounded: false, retryCount: 0))
        XCTAssertFalse(NativeCloudSignIn.shouldRetryAppleSignIn(error, afterAppBackgrounded: true, retryCount: 1))
        let failed = NSError(domain: ASAuthorizationError.errorDomain, code: ASAuthorizationError.Code.failed.rawValue)
        XCTAssertFalse(NativeCloudSignIn.shouldRetryAppleSignIn(failed, afterAppBackgrounded: true, retryCount: 0))
        let normalized = NativeCloudSignIn.appleSignInError(error)
        XCTAssertEqual(normalized as? CloudSignInError, .appleInterrupted)
        XCTAssertEqual(normalized.localizedDescription, "Apple couldn’t finish sign-in. Tap Continue with Apple and try once more.")
        XCTAssertEqual(ProductTelemetry.errorCode(normalized), "provider_interrupted")
    }

    func testAppleFailuresAndUnrelatedErrorCodesAreNotHiddenAsCancellation() {
        let failures = [
            NSError(domain: ASAuthorizationError.errorDomain, code: ASAuthorizationError.Code.failed.rawValue),
            NSError(domain: NSURLErrorDomain, code: ASAuthorizationError.Code.canceled.rawValue)
        ]
        for failure in failures {
            let normalized = NativeCloudSignIn.appleSignInError(failure)
            XCTAssertNil(normalized as? CloudSignInError)
            let result = normalized as NSError
            XCTAssertEqual(result.domain, failure.domain)
            XCTAssertEqual(result.code, failure.code)
        }
    }

    func testWelcomeOffersNativeAppleButtonAndRoutesItsTapToApple() async throws {
        let ui = AppModel(live: true)
        let runtime = TrainingRuntimeStub()
        ui.runtime = runtime
        let requested = expectation(description: "Apple sign-in requested")
        requested.assertForOverFulfill = true
        runtime.command = { operation, payload in
            XCTAssertEqual(operation, "sign_in_apple")
            XCTAssertTrue(payload.isEmpty)
            requested.fulfill()
            return false
        }
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previousKeyWindow = scene.windows.first(where: \.isKeyWindow)
        let host = UIHostingController(rootView: WelcomeScreen().environment(ui).environment(\.scenePhase, .inactive))
        let window = UIWindow(windowScene: scene)
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
            previousKeyWindow?.makeKey()
        }
        host.view.layoutIfNeeded()
        func appleButton(in view: UIView) -> ASAuthorizationAppleIDButton? {
            if let button = view as? ASAuthorizationAppleIDButton { return button }
            return view.subviews.lazy.compactMap { appleButton(in: $0) }.first
        }
        let button = try XCTUnwrap(appleButton(in: host.view))
        XCTAssertTrue(button.isEnabled)
        XCTAssertGreaterThanOrEqual(button.bounds.height, MMLayout.tapTarget)
        button.sendActions(for: UIControl.Event.touchUpInside)
        button.sendActions(for: UIControl.Event.touchUpInside)
        await fulfillment(of: [requested], timeout: 2)
        XCTAssertFalse(ui.isSignedIn, "A provider request alone must never count as a successful sign-in")
    }
}

final class GoogleCloudSignInTests: XCTestCase {
    func testGoogleSignInRequiresAnEnabledServerProvider() throws {
        let enabled = try JSONDecoder().decode(CloudAuthSettings.self, from: Data(#"{"external":{"google":true,"apple":false}}"#.utf8))
        XCTAssertNoThrow(try enabled.requireGoogle())
        for fixture in [#"{"external":{"google":false}}"#, #"{"external":{}}"#] {
            let disabled = try JSONDecoder().decode(CloudAuthSettings.self, from: Data(fixture.utf8))
            XCTAssertThrowsError(try disabled.requireGoogle()) { error in
                XCTAssertEqual(error as? CloudSignInError, .googleUnavailable)
            }
        }
    }

    func testGoogleCallbackAcceptsOnlyTheAppAuthRouteWithOneCode() throws {
        let callback = try XCTUnwrap(URL(string: "matmind://auth?code=test-authorization-code"))
        XCTAssertEqual(try GoogleOAuthCallback.authorizationCode(from: callback), "test-authorization-code")
        for value in ["https://example.com/auth?code=test", "matmind://friend?code=test", "matmind://auth", "matmind://auth?code=", "matmind://auth?code=one&code=two"] {
            let url = try XCTUnwrap(URL(string: value))
            XCTAssertThrowsError(try GoogleOAuthCallback.authorizationCode(from: url)) { error in
                XCTAssertEqual(error as? CloudSignInError, .invalidCallback)
            }
        }
    }

    func testGoogleCallbackCancellationAndErrorsCannotBecomeSuccessfulSignIn() throws {
        let cancelled = try XCTUnwrap(URL(string: "matmind://auth?error=access_denied&code=ignored"))
        XCTAssertThrowsError(try GoogleOAuthCallback.authorizationCode(from: cancelled)) { error in
            XCTAssertEqual(error as? CloudSignInError, .cancelled)
        }
        let rejected = try XCTUnwrap(URL(string: "matmind://auth?error=server_error&error_description=internal-details&code=ignored"))
        XCTAssertThrowsError(try GoogleOAuthCallback.authorizationCode(from: rejected)) { error in
            XCTAssertEqual(error as? CloudSignInError, .providerRejected)
            XCTAssertFalse(error.localizedDescription.contains("internal-details"))
        }
        let emptyError = try XCTUnwrap(URL(string: "matmind://auth?error&code=ignored"))
        XCTAssertThrowsError(try GoogleOAuthCallback.authorizationCode(from: emptyError)) { error in
            XCTAssertEqual(error as? CloudSignInError, .providerRejected)
        }
    }
}

final class BackendSessionTests: XCTestCase {
    private let photo = Data([0xff, 0xd8, 0xff, 0xd9])
    private let expiryError = Data(#"{"statusCode":"400","error":"Unauthorized","message":"\"exp\" claim timestamp check failed"}"#.utf8)

    @MainActor
    func testStartupRestoresSavedAccountBeforeAnyNetworkRequest() async throws {
        let fixture = BackendHTTPFixture(failureStatus: 503, failureBody: Data())
        // Even a token needing renewal restores the local route without waiting for the server.
        let saved = CloudCredential(access_token: "old-token", refresh_token: "refresh",
                                    user: CloudUser(id: UUID().uuidString, email: "owner@example.com", created_at: "2026-10-12T08:30:00Z"))
        let (client, _) = try makeClient(credential: saved, fixture: fixture)
        let model = SocialAppModel(backend: client)
        await model.start()
        XCTAssertEqual(model.userID, saved.user.id)
        XCTAssertEqual(model.accountEmail, "owner@example.com")
        XCTAssertEqual(model.accountCreatedAt, saved.user.createdAt)
        let requests = await fixture.requests
        XCTAssertTrue(requests.isEmpty, "Restoring the session must not wait for refresh or token renewal")
        let ui = AppModel(live: true)
        LiveMatMindRuntime(model: model, ui: ui).sync()
        XCTAssertTrue(ui.isSignedIn, "The root must sync this route before revealing the app shell")
        XCTAssertEqual(ui.accountCreatedAt, model.accountCreatedAt)
    }

    @MainActor
    func testStartupWithoutSavedAccountResolvesToWelcome() async {
        let client = BackendClient(configuration: nil, loadCredential: { nil }, saveCredential: { _ in })
        let model = SocialAppModel(backend: client)
        await model.start()
        let ui = AppModel(live: true)
        LiveMatMindRuntime(model: model, ui: ui).sync()
        XCTAssertNil(model.userID)
        XCTAssertNil(model.snapshotOwner)
        XCTAssertFalse(ui.isSignedIn)
    }

    func testAccountEmailSupportsExistingKeychainRecords() throws {
        let payload = Data(#"{"email":"owner@example.com","exp":200}"#.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        let saved = try JSONSerialization.data(withJSONObject: [
            "access_token": "header.\(payload).signature", "refresh_token": "refresh", "user": ["id": "owner"]
        ])
        var credential = try JSONDecoder().decode(CloudCredential.self, from: saved)
        XCTAssertNil(credential.user.email, "Older builds discarded the email from the user object")
        XCTAssertEqual(credential.accountEmail, "owner@example.com")
        XCTAssertFalse(credential.needsRefresh(at: Date(timeIntervalSince1970: 100)))
        XCTAssertTrue(credential.needsRefresh(at: Date(timeIntervalSince1970: 140)))

        let user = try JSONDecoder().decode(CloudUser.self, from: Data(#"{"id":"owner","email":"updated@example.com"}"#.utf8))
        credential.user = user
        XCTAssertEqual(credential.accountEmail, "updated@example.com", "The Auth user takes precedence over older token claims")
        let roundTrip = try JSONDecoder().decode(CloudCredential.self, from: JSONEncoder().encode(credential))
        XCTAssertEqual(roundTrip.user.email, "updated@example.com")

        credential.user.email = nil
        for token in ["opaque", "header.%%%.signature", "header.bnVsbA.signature"] {
            credential.access_token = token
            XCTAssertNil(credential.accountEmail, "Unavailable emails stay empty without breaking the saved sign-in")
        }
    }

    func testAuthUserRestoresOnlyAConfirmedPhone() throws {
        let confirmed = try JSONDecoder().decode(CloudUser.self,
            from: Data(#"{"id":"owner","phone":"15550142233","phone_confirmed_at":"2026-11-12T10:00:00Z"}"#.utf8))
        XCTAssertEqual(confirmed.confirmedE164Phone, "+15550142233")

        let pending = try JSONDecoder().decode(CloudUser.self,
            from: Data(#"{"id":"owner","phone":"15550142233","phone_confirmed_at":null}"#.utf8))
        XCTAssertNil(pending.confirmedE164Phone)
    }

    @MainActor
    func testRestoredAccountEmailIsPrivateAndClearedOnSignOut() async throws {
        let fixture = BackendHTTPFixture(failureStatus: 403, failureBody: Data())
        let saved = CloudCredential(access_token: "fresh-token", refresh_token: "refresh",
                                    user: CloudUser(id: "owner", email: "owner@example.com"))
        let (client, _) = try makeClient(credential: saved, fixture: fixture)
        let model = SocialAppModel(backend: client)
        await model.start()
        XCTAssertEqual(model.accountEmail, "owner@example.com")
        model.snapshot.profiles = try JSONDecoder().decode([SocialRow].self, from: Data(#"[{"id":"owner","name":"Alex"},{"id":"partner","name":"Sam","email":"partner@example.com"}]"#.utf8))
        let ui = AppModel(live: true)
        let runtime = LiveMatMindRuntime(model: model, ui: ui)
        runtime.sync()
        XCTAssertEqual(ui.me.email, "owner@example.com")
        XCTAssertNil(ui.people["partner"]?.email, "Email must never come from shared profile rows")

        await model.logout()
        runtime.sync()
        XCTAssertNil(model.accountEmail)
        XCTAssertNil(ui.me.email, "The next account must not see the previous account's email")
    }

    @MainActor
    func testOpenMatLinksUseTrainingInvitationContinuationAndOpenMatDetails() async throws {
        let fixture = BackendHTTPFixture(failureStatus: 403, failureBody: Data(), openMatSharing: true)
        let fresh = CloudCredential(access_token: "fresh-token", refresh_token: "refresh", user: CloudUser(id: "owner"))
        let (client, _) = try makeClient(credential: fresh, fixture: fixture)
        let model = SocialAppModel(backend: client)
        let ui = AppModel(live: true)
        let runtime = LiveMatMindRuntime(model: model, ui: ui)
        ui.runtime = runtime
        let token = String(repeating: "a1", count: 32)
        let link = InvitationLinks.make(kind: "session", token: token, host: "mymatmonkey.com", httpsEnabled: true)
        model.handle(link)
        XCTAssertEqual(model.pendingLink, link, "Signed-out recipients retain the same pending invitation through sign-in")
        XCTAssertFalse(ui.isSignedIn)

        model.userID = "owner"
        _ = await runtime.connect(link.absoluteString)
        XCTAssertNil(model.error)
        XCTAssertNil(model.pendingLink)
        XCTAssertEqual(ui.path.last, .openMatDetail(id: "shared-mat"))
        let mat = try XCTUnwrap(ui.openMat("shared-mat"))
        XCTAssertEqual(mat.title, "Holiday open mat")
        XCTAssertFalse(mat.meGoing, "Opening details leaves the attendance choice unanswered")
        XCTAssertTrue(ui.upcoming.isEmpty, "A shared open mat does not create a duplicate training session")

        let copied = await runtime.copyOpenMatLink(mat.id)
        XCTAssertTrue(copied)
        XCTAssertEqual(UIPasteboard.general.url, model.link(kind: "session", token: token))
        let requests = await fixture.requests
        let commands = try requests.filter { $0.url?.path == "/rest/v1/rpc/command" }.map {
            try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap($0.httpBody)) as? [String: Any])
        }
        XCTAssertEqual(commands.compactMap { $0["operation"] as? String }, ["join_link", "open_mat_token"])
        XCTAssertEqual((commands[0]["payload"] as? [String: String])?["token"], token)
        XCTAssertEqual((commands[1]["payload"] as? [String: String])?["id"], mat.id)
    }

    @MainActor
    func testLiveFriendCodeAndScansSurviveInvitationHostChanges() async throws {
        let fixture = BackendHTTPFixture(failureStatus: 403, failureBody: Data())
        let fresh = CloudCredential(access_token: "fresh-token", refresh_token: "refresh", user: CloudUser(id: "owner"))
        let (client, _) = try makeClient(credential: fresh, fixture: fixture)
        let model = SocialAppModel(backend: client)
        model.userID = "owner"
        let ui = AppModel(live: true)
        let runtime = LiveMatMindRuntime(model: model, ui: ui)
        ui.runtime = runtime
        let token = String(repeating: "a1", count: 32)
        let generatedCode = await runtime.friendCode()
        let code = try XCTUnwrap(generatedCode)
        XCTAssertEqual(code, "matmind://friend/" + token)
        for value in [code, "https://matmindbjj.lovable.app/friend/" + token,
                      " \nhttps://matmonkey.lovable.app/friend/" + token + "\n "] {
            let friendID = await runtime.connect(value)
            XCTAssertEqual(friendID, "partner")
            XCTAssertNil(model.error)
            XCTAssertNil(model.pendingLink)
        }
        let requests = await fixture.requests
        let redemptions = try requests.filter { $0.url?.path == "/rest/v1/rpc/command" }.compactMap { request -> [String: Any]? in
            let command = try JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any]
            return command?["operation"] as? String == "redeem_friend" ? command : nil
        }
        XCTAssertEqual(redemptions.count, 3)
        for command in redemptions {
            XCTAssertEqual((command["payload"] as? [String: String])?["token"], token)
        }
    }

    func testOldKeychainSessionRefreshesBeforeSendingPhoto() async throws {
        // Existing installations stored no expires_at; the JWT exp still works.
        let payload = Data(#"{"exp":1}"#.utf8).base64EncodedString()
            .replacingOccurrences(of: "=", with: "")
        let old = CloudCredential(access_token: "header.\(payload).signature", refresh_token: "old-refresh", user: CloudUser(id: "owner"))
        let fixture = BackendHTTPFixture(failureStatus: 400, failureBody: expiryError)
        let (client, store) = try makeClient(credential: old, fixture: fixture)

        try await client.upload(photo, objectKey: "owner/avatar.jpg", bucket: "avatars")

        let requests = await fixture.requests
        XCTAssertEqual(requests.count, 2)
        XCTAssertEqual(requests.first?.url?.path, "/auth/v1/token")
        XCTAssertEqual(requests.last?.value(forHTTPHeaderField: "Authorization"), "Bearer fresh-token")
        let saved = try JSONDecoder().decode(CloudCredential.self, from: XCTUnwrap(store.read()))
        XCTAssertEqual(saved.refresh_token, "rotated-refresh")
        XCTAssertEqual(saved.access_token, "fresh-token")
    }

    func testLegacyStorageExpiryRefreshesAndRetriesIdenticalPhoto() async throws {
        let fixture = BackendHTTPFixture(failureStatus: 400, failureBody: expiryError)
        let (client, _) = try makeClient(fixture: fixture)

        try await client.upload(photo, objectKey: "owner/avatar.jpg", bucket: "avatars")

        let requests = await fixture.requests
        XCTAssertEqual(requests.count, 3)
        XCTAssertEqual(requests[0].url, requests[2].url)
        XCTAssertEqual(requests[0].httpBody, photo)
        XCTAssertEqual(requests[2].httpBody, photo)
        XCTAssertEqual(requests[2].httpMethod, "POST")
        XCTAssertEqual(requests[2].value(forHTTPHeaderField: "Content-Type"), "image/jpeg")
        XCTAssertEqual(requests[2].value(forHTTPHeaderField: "Authorization"), "Bearer fresh-token")
        XCTAssertNil(requests[1].value(forHTTPHeaderField: "Authorization"))
        let refreshBody = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(requests[1].httpBody)) as? [String: String])
        XCTAssertEqual(refreshBody["refresh_token"], "old-refresh")
    }

    func testConcurrentStorageFailuresShareOneRefresh() async throws {
        let fixture = BackendHTTPFixture(failureStatus: 400, failureBody: expiryError)
        let (client, _) = try makeClient(fixture: fixture)

        async let first: Void = client.upload(photo, objectKey: "owner/one.jpg", bucket: "avatars")
        async let second: Void = client.upload(photo, objectKey: "owner/two.jpg", bucket: "avatars")
        _ = try await (first, second)

        let requests = await fixture.requests
        XCTAssertEqual(requests.filter { $0.url?.path == "/auth/v1/token" }.count, 1)
        XCTAssertEqual(requests.filter { $0.value(forHTTPHeaderField: "Authorization") == "Bearer fresh-token" }.count, 2)
    }

    func testUploadValidationAndPermissionErrorsDoNotRefresh() async throws {
        for (status, body) in [(400, #"{"code":"InvalidMimeType","message":"Invalid MIME type"}"#),
                               (403, #"{"code":"AccessDenied","message":"new row violates row-level security policy"}"#)] {
            let fixture = BackendHTTPFixture(failureStatus: status, failureBody: Data(body.utf8))
            let (client, _) = try makeClient(fixture: fixture)
            do {
                try await client.upload(photo, objectKey: "owner/avatar.jpg", bucket: "avatars")
                XCTFail("Upload should fail")
            } catch { XCTAssertTrue(error is CloudError) }
            let requests = await fixture.requests
            XCTAssertEqual(requests.count, 1)
        }
    }

    func testStorageJWTCodeRetriesOnlyOnce() async throws {
        for (status, field) in [(400, "error"), (403, "code")] {
            let body = try JSONSerialization.data(withJSONObject: [field: "InvalidJWT", "message": "Invalid token"])
            let fixture = BackendHTTPFixture(failureStatus: status, failureBody: body, rejectFreshToken: true)
            let (client, _) = try makeClient(fixture: fixture)
            do {
                try await client.upload(photo, objectKey: "owner/avatar.jpg", bucket: "avatars")
                XCTFail("Repeated token rejection should fail")
            } catch { XCTAssertEqual(error.localizedDescription, "Invalid token") }
            let requests = await fixture.requests
            XCTAssertEqual(requests.count, 3)
        }
    }

    func testFailedRefreshDoesNotSendPhotoOrOverwriteSavedSession() async throws {
        let expired = CloudCredential(access_token: "old-token", refresh_token: "old-refresh", user: CloudUser(id: "owner"), expires_at: 1)
        let fixture = BackendHTTPFixture(failureStatus: 400, failureBody: expiryError, refreshStatus: 400)
        let (client, store) = try makeClient(credential: expired, fixture: fixture)
        do {
            try await client.upload(photo, objectKey: "owner/avatar.jpg", bucket: "avatars")
            XCTFail("Failed refresh should stop upload")
        } catch { XCTAssertEqual(error.localizedDescription, "Refresh token rejected") }
        let requests = await fixture.requests
        XCTAssertEqual(requests.count, 1)
        XCTAssertEqual(requests.first?.url?.path, "/auth/v1/token")
        let saved = try JSONDecoder().decode(CloudCredential.self, from: XCTUnwrap(store.read()))
        XCTAssertEqual(saved, expired)
    }

    func testDeadRefreshTokenEndsTheSessionWithAClearMessage() async throws {
        // Supabase Auth's reply when a refresh token was revoked or already rotated.
        let dead = Data(#"{"code":400,"error_code":"refresh_token_not_found","msg":"Invalid Refresh Token: Refresh Token Not Found"}"#.utf8)
        let expired = CloudCredential(access_token: "old-token", refresh_token: "old-refresh", user: CloudUser(id: "owner"), expires_at: 1)
        let fixture = BackendHTTPFixture(failureStatus: 400, failureBody: expiryError, refreshStatus: 400, refreshBody: dead)
        let (client, store) = try makeClient(credential: expired, fixture: fixture)
        do {
            _ = try await client.command("save_profile", payload: ["name": "Alex"])
            XCTFail("A dead refresh token should stop the command")
        } catch let error as CloudError {
            XCTAssertTrue(error.sessionExpired)
            XCTAssertEqual(error.message, "Your sign-in expired. Sign in again to keep going.")
        }
        let identity = await client.identity()
        XCTAssertNil(identity, "The dead session is dropped instead of being retried on every request")
        XCTAssertNil(store.read())
        let requests = await fixture.requests
        XCTAssertEqual(requests.map { $0.url?.path }, ["/auth/v1/token"], "The command itself is never sent")
    }

    func testRPCUnauthorizedRetryPreservesIdempotencyKeyAndPayload() async throws {
        let fixture = BackendHTTPFixture(failureStatus: 401, failureBody: Data(#"{"message":"JWT expired"}"#.utf8))
        let (client, _) = try makeClient(fixture: fixture)
        let key = UUID()
        _ = try await client.command("save_profile", payload: ["name": "Alex"], key: key)
        let requests = await fixture.requests
        XCTAssertEqual(requests.count, 3)
        let original = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(requests[0].httpBody)) as? NSDictionary)
        let retried = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(requests[2].httpBody)) as? NSDictionary)
        XCTAssertEqual(original, retried)
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(requests[2].httpBody)) as? [String: Any])
        XCTAssertEqual(body["idempotency_key"] as? String, key.uuidString)
        XCTAssertEqual((body["payload"] as? [String: String])?["name"], "Alex")
    }

    func testExpiryMarginAndMissingExpiry() {
        let now = Date(timeIntervalSince1970: 100)
        var credential = CloudCredential(access_token: "opaque", refresh_token: "refresh", user: CloudUser(id: "owner"))
        XCTAssertFalse(credential.needsRefresh(at: now))
        credential.expires_at = 160
        XCTAssertTrue(credential.needsRefresh(at: now))
        credential.expires_at = 161
        XCTAssertFalse(credential.needsRefresh(at: now))
    }

    @MainActor
    func testCancelledBackgroundRefreshDoesNotShowAlertOrClearSession() async throws {
        let fixture = BackendHTTPFixture(failureStatus: 403, failureBody: Data(), snapshotError: .cancelled)
        let (client, _) = try makeClient(fixture: fixture)
        let model = SocialAppModel(backend: client)
        model.userID = "owner"
        model.snapshot = SocialSnapshot(server_time: "previous-snapshot")

        await model.refresh()
        await model.refresh()

        XCTAssertNil(model.error)
        XCTAssertEqual(model.userID, "owner")
        XCTAssertEqual(model.snapshot.server_time, "previous-snapshot")
        let requests = await fixture.requests
        XCTAssertEqual(requests.count, 2, "Cancellation must release the refresh so a later attempt can run")
    }

    @MainActor
    func testOfflineRefreshExplainsHowToRecover() async throws {
        let fixture = BackendHTTPFixture(failureStatus: 403, failureBody: Data(), snapshotError: .notConnectedToInternet)
        let (client, _) = try makeClient(fixture: fixture)
        let model = SocialAppModel(backend: client)
        model.userID = "owner"

        await model.refresh()

        XCTAssertEqual(model.error, "No internet connection. Reconnect and try again.")
        model.reportRequestFailure(URLError(.cancelled))
        model.reportRequestFailure(CancellationError())
        XCTAssertEqual(model.error, SocialAppModel.offlineMessage)
    }

    @MainActor
    func testBackgroundRefreshStillReportsNetworkAndServerFailures() async throws {
        // A server message containing "cancelled" is a real failure, not an
        // NSURLErrorCancelled. Do not filter errors by their display text.
        for code: URLError.Code? in [.timedOut, nil] {
            let fixture = BackendHTTPFixture(failureStatus: 403, failureBody: Data(#"{"message":"cancelled"}"#.utf8), snapshotError: code)
            let (client, _) = try makeClient(fixture: fixture)
            let model = SocialAppModel(backend: client)
            model.userID = "owner"

            await model.refresh()

            XCTAssertEqual(model.error, code.map { URLError($0).localizedDescription } ?? "cancelled")
            XCTAssertEqual(model.userID, "owner")
        }
    }

    @MainActor
    func testCancelledViewTaskStillLoadsProfileThroughSharedRefresh() async throws {
        let started = expectation(description: "Snapshot request started")
        let fixture = BackendHTTPFixture(failureStatus: 403, failureBody: Data(), snapshotStarted: started, holdSnapshots: true)
        let fresh = CloudCredential(access_token: "fresh-token", refresh_token: "refresh", user: CloudUser(id: "owner"))
        let (client, _) = try makeClient(credential: fresh, fixture: fixture)
        let model = SocialAppModel(backend: client)
        model.userID = "owner"
        let originalView = Task { await model.refresh() }
        await fulfillment(of: [started], timeout: 5)

        originalView.cancel()
        let joined = expectation(description: "Replacement view requested refresh")
        let nextView = Task { joined.fulfill(); await model.refresh() }
        await fulfillment(of: [joined], timeout: 5)
        await fixture.releaseSnapshots()
        await originalView.value
        await nextView.value

        XCTAssertNil(model.error)
        XCTAssertEqual(model.userID, "owner")
        XCTAssertEqual(model.snapshot.server_time, "snapshot-loaded")
        let requests = await fixture.requests
        XCTAssertEqual(requests.count, 1, "Overlapping view and foreground refreshes should share a request")
    }

    @MainActor
    func testActivityPullFetchesNewPostsInsteadOfJoiningOlderBackgroundRead() async throws {
        let started = expectation(description: "Background snapshot started before publication")
        let fixture = BackendHTTPFixture(failureStatus: 403, failureBody: Data(), snapshotStarted: started, holdSnapshots: true)
        let fresh = CloudCredential(access_token: "fresh-token", refresh_token: "refresh", user: CloudUser(id: "owner"))
        let (client, _) = try makeClient(credential: fresh, fixture: fixture)
        let model = SocialAppModel(backend: client)
        model.userID = "owner"
        let background = Task { await model.refresh() }
        await fulfillment(of: [started], timeout: 30)
        let newPost = SocialRow(values: ["id": .string("new-memory"), "author": .string("owner"),
            "published_at": .string("2026-12-02T10:00:00Z"), "occurred_at": .string("2026-11-28T12:00:00Z")])
        await fixture.setSnapshotPosts([newPost])
        let ui = AppModel(live: true)
        let runtime = LiveMatMindRuntime(model: model, ui: ui)
        let finished = expectation(description: "Pull fetched publication without waiting for background read")
        let pull = Task { await runtime.refreshActivity(); finished.fulfill() }
        await fulfillment(of: [finished], timeout: 30)
        await fixture.releaseSnapshots()
        await pull.value
        await background.value
        runtime.sync()

        XCTAssertNil(model.error)
        XCTAssertFalse(model.busy)
        XCTAssertEqual(ui.feedPosts.map(\.id), ["new-memory"], "An older response cannot hide a newly fetched memory")
        let requests = await fixture.requests
        XCTAssertEqual(requests.filter { $0.url?.path == "/rest/v1/rpc/snapshot" }.count, 2)
    }

    @MainActor
    func testActivityOrdersByPublicationEvenAfterHydrationOrReorderedSnapshot() throws {
        let model = SocialAppModel()
        model.userID = "owner"
        func post(_ id: String, published: String, occurred: String) -> SocialRow {
            SocialRow(values: ["id": .string(id), "author": .string("owner"),
                "published_at": .string(published), "occurred_at": .string(occurred)])
        }
        let older = post("old", published: "2026-12-01T12:00:00Z", occurred: "2026-12-01T12:00:00Z")
        let latest = post("z", published: "2026-12-02T10:00:00Z", occurred: "2026-11-28T12:00:00Z")
        let tied = post("a", published: "2026-12-02T10:00:00.000Z", occurred: "2026-12-02T09:00:00Z")
        let ui = AppModel(live: true)
        let runtime = LiveMatMindRuntime(model: model, ui: ui)
        for rows in [[older, tied, latest], [latest, older, tied], [tied, latest, older]] {
            model.snapshot.posts = rows
            runtime.sync()
            XCTAssertEqual(ui.feedPosts.map(\.id), ["z", "a", "old"])
            XCTAssertEqual(rows.sorted(by: SocialRow.newestPostFirst).last?.id, "old", "Pagination uses publication order too")
        }
        XCTAssertEqual(ui.feedPosts.first?.occurredAt, latest.date("occurred_at"), "Display the training date independently of posting order")
    }

    @MainActor
    func testSavingProfileReplacesAnOlderRefresh() async throws {
        let started = expectation(description: "Pre-save snapshot started")
        let fixture = BackendHTTPFixture(failureStatus: 403, failureBody: Data(), snapshotStarted: started, holdSnapshots: true)
        let fresh = CloudCredential(access_token: "fresh-token", refresh_token: "refresh", user: CloudUser(id: "owner"))
        let (client, _) = try makeClient(credential: fresh, fixture: fixture)
        let model = SocialAppModel(backend: client)
        model.userID = "owner"
        let previousRefresh = Task { await model.refresh() }
        await fulfillment(of: [started], timeout: 5)

        let finished = expectation(description: "Save fetched the new profile without waiting for the old snapshot")
        let save = Task {
            let result = await model.perform("save_profile", ["name": "Alex"])
            finished.fulfill()
            return result
        }
        await fulfillment(of: [finished], timeout: 5)
        await fixture.releaseSnapshots()
        let result = await save.value
        await previousRefresh.value

        XCTAssertNotNil(result)
        XCTAssertNil(model.error)
        XCTAssertEqual(model.me?.text("name"), "Alex")
        XCTAssertEqual(model.snapshot.server_time, "profile-saved")
    }

    @MainActor
    func testMultiDayRetrySkipsCompletedDaysAndReusesReceiptAfterLostResponse() async throws {
        let fixture = BackendHTTPFixture(failureStatus: 403, failureBody: Data(), loseCreateResponseAt: 2)
        let fresh = CloudCredential(access_token: "fresh-token", refresh_token: "refresh", user: CloudUser(id: "owner"))
        let (client, _) = try makeClient(credential: fresh, fixture: fixture)
        let model = SocialAppModel(backend: client)
        model.userID = "owner"
        let ui = AppModel(live: true)
        let runtime = LiveMatMindRuntime(model: model, ui: ui)
        ui.runtime = runtime
        runtime.sync()
        ui.go(.create())
        let requests = creationRequests()

        let first = await ui.createSessions(requests)
        XCTAssertFalse(first)
        XCTAssertEqual(ui.createdCount(for: requests), 1)
        XCTAssertEqual(ui.path.last, .create())
        XCTAssertFalse(ui.busy)
        let savedBeforeRetry = await fixture.createdSessionCount
        XCTAssertEqual(savedBeforeRetry, 2, "The interrupted request committed before its response was lost")

        let retry = await ui.createSessions(requests)
        XCTAssertTrue(retry)
        XCTAssertNil(model.error)
        XCTAssertEqual(ui.createdCount(for: requests), 3)
        XCTAssertEqual(ui.tab, .training)
        XCTAssertTrue(ui.path.isEmpty)
        let savedAfterRetry = await fixture.createdSessionCount
        XCTAssertEqual(savedAfterRetry, 3, "Retry must not duplicate the day whose response was lost")
        let wireRequests = await fixture.requests
        let commands = try wireRequests.filter { $0.url?.path == "/rest/v1/rpc/command" }.map {
            try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap($0.httpBody)) as? [String: Any])
        }
        XCTAssertEqual(commands.compactMap { $0["idempotency_key"] as? String }, [requests[0].id, requests[1].id, requests[1].id, requests[2].id].map(\.uuidString))
        let retriedPayload = try XCTUnwrap(commands[2]["payload"] as? [String: Any])
        XCTAssertEqual(retriedPayload["timezone"] as? String, "America/Los_Angeles")
        XCTAssertEqual(retriedPayload["invited"] as? [String], ["friend"])
        let note = SessionNoteCodec.decode(try XCTUnwrap(retriedPayload["note"] as? String))
        XCTAssertEqual(note.note, "Bring a gi")
        XCTAssertEqual(note.focus.map(\.title), ["Guard passing"])
    }

    @MainActor
    func testAdditionalTimesRetryAfterLostResponseWithoutLeavingEditor() async throws {
        let fixture = BackendHTTPFixture(failureStatus: 403, failureBody: Data(), loseCreateResponseAt: 2)
        let fresh = CloudCredential(access_token: "fresh-token", refresh_token: "refresh", user: CloudUser(id: "owner"))
        let (client, _) = try makeClient(credential: fresh, fixture: fixture)
        let model = SocialAppModel(backend: client)
        model.userID = "owner"
        let ui = AppModel(live: true)
        let runtime = LiveMatMindRuntime(model: model, ui: ui)
        ui.runtime = runtime
        runtime.sync()
        ui.go(.session(id: "existing"))
        let route = ui.path
        let requests = creationRequests()
        let first = await ui.createSessions(requests, presentingResult: false)
        XCTAssertFalse(first)
        XCTAssertEqual(ui.createdCount(for: requests), 1)
        XCTAssertEqual(ui.path, route)
        let retry = await ui.createSessions(requests, presentingResult: false)
        XCTAssertTrue(retry)
        XCTAssertEqual(ui.createdCount(for: requests), 3)
        let saved = await fixture.createdSessionCount
        XCTAssertEqual(saved, 3, "A committed occurrence with a lost response must not be duplicated")
        XCTAssertEqual(ui.path, route)
        XCTAssertFalse(ui.busy)
    }

    @MainActor
    func testMultiDayCreationPresentsBeforeSingleBackgroundRefreshCompletes() async throws {
        let started = expectation(description: "Batch reconciliation started")
        let fixture = BackendHTTPFixture(failureStatus: 403, failureBody: Data(), snapshotStarted: started, holdSnapshots: true)
        let fresh = CloudCredential(access_token: "fresh-token", refresh_token: "refresh", user: CloudUser(id: "owner"))
        let (client, _) = try makeClient(credential: fresh, fixture: fixture)
        let model = SocialAppModel(backend: client)
        model.userID = "owner"
        let ui = AppModel(live: true)
        let runtime = LiveMatMindRuntime(model: model, ui: ui)
        ui.runtime = runtime
        runtime.sync()
        let requests = creationRequests()

        let result = await ui.createSessions(requests)

        XCTAssertTrue(result)
        XCTAssertEqual(ui.createdCount(for: requests), 3)
        XCTAssertEqual(ui.upcoming.count, 3, "Acknowledged rows should present without the snapshot")
        XCTAssertEqual(ui.tab, .training)
        XCTAssertFalse(ui.busy)
        await fulfillment(of: [started], timeout: 5)
        let inFlight = await fixture.requests
        XCTAssertEqual(inFlight.filter { $0.url?.path == "/rest/v1/rpc/snapshot" }.count, 1)
        XCTAssertFalse(inFlight.contains { $0.url?.path == "/rest/v1/sessions" }, "Rhythm history must not hold up presentation")

        await fixture.releaseSnapshots()
        let deadline = Date().addingTimeInterval(5)
        while model.snapshot.server_time != "snapshot-loaded", Date() < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(model.snapshot.server_time, "snapshot-loaded")
        XCTAssertEqual(ui.upcoming.count, 3)
        let saved = await fixture.createdSessionCount
        XCTAssertEqual(saved, 3)
        let completedRequests = await fixture.requests
        XCTAssertEqual(completedRequests.filter { $0.url?.path == "/rest/v1/rpc/snapshot" }.count, 1,
                       "A multi-day batch should reconcile once, not once per session")
    }

    @MainActor
    func testBadHabitAppearsBeforeBackgroundRefreshCompletes() async throws {
        let started = expectation(description: "Bad-habit reconciliation started")
        let fixture = BackendHTTPFixture(failureStatus: 403, failureBody: Data(), snapshotStarted: started, holdSnapshots: true)
        let credential = CloudCredential(access_token: "fresh-token", refresh_token: "refresh", user: CloudUser(id: "owner"))
        let (client, _) = try makeClient(credential: credential, fixture: fixture)
        let model = SocialAppModel(backend: client)
        model.userID = "owner"
        model.snapshot.profiles = [SocialRow(values: ["id": .string("owner"), "name": .string("Alex")])]
        model.snapshot.private_reflections_available = true
        model.snapshot.bad_habits = []
        model.snapshot.private_reflections = []
        model.snapshot.bad_habit_check_ins = []
        let ui = AppModel(live: true)
        let runtime = LiveMatMindRuntime(model: model, ui: ui)
        ui.runtime = runtime
        runtime.sync()

        let saved = await ui.addBadHabit("Late frames")

        XCTAssertTrue(saved)
        XCTAssertEqual(ui.badHabits.map(\.title), ["Late frames"])
        XCTAssertFalse(ui.busy)
        await fulfillment(of: [started], timeout: 5)
        let inFlight = await fixture.requests
        XCTAssertEqual(inFlight.filter { $0.url?.path == "/rest/v1/rpc/command" }.count, 1)
        XCTAssertEqual(inFlight.filter { $0.url?.path == "/rest/v1/rpc/snapshot" }.count, 1)
        XCTAssertFalse(inFlight.contains { $0.url?.path == "/rest/v1/sessions" },
                       "Rhythm history must not hold up the Bad habits editor")

        await fixture.releaseSnapshots()
        let deadline = Date().addingTimeInterval(5)
        while (model.snapshot.server_time != "snapshot-loaded" || ui.badHabits.first?.title != "Late frames"), Date() < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(model.snapshot.server_time, "snapshot-loaded")
        XCTAssertEqual(ui.badHabits.map(\.title), ["Late frames"])
    }

    @MainActor
    func testReflectionCheckInIsVisibleWhileRefreshIsPending() async throws {
        let started = expectation(description: "Reflection reconciliation started")
        let fixture = BackendHTTPFixture(failureStatus: 403, failureBody: Data(), snapshotStarted: started, holdSnapshots: true)
        let credential = CloudCredential(access_token: "fresh-token", refresh_token: "refresh", user: CloudUser(id: "owner"))
        let (client, _) = try makeClient(credential: credential, fixture: fixture)
        let model = SocialAppModel(backend: client)
        model.userID = "owner"
        let returned = expectation(description: "Save returned before the account refresh")
        let write = Task {
            let result = await model.perform("save_private_reflection", [
                "session_id": "session", "note": "Stayed focused",
                "new_habits": [["id": "habit", "title": "Late frames"]],
                "check_ins": [["habit_id": "habit", "outcome": "caught_myself"]]
            ])
            XCTAssertEqual(result?["id"]?.string, "reflection")
            returned.fulfill()
        }
        await fulfillment(of: [started, returned], timeout: 5)
        XCTAssertEqual(model.snapshot.private_reflections?.first?.text("note"), "Stayed focused")
        XCTAssertEqual(model.snapshot.bad_habits?.first?.id, "habit")
        XCTAssertEqual(model.snapshot.bad_habit_check_ins?.first?.text("outcome"), "caught_myself")
        await fixture.releaseSnapshots()
        await write.value
    }

    @MainActor
    func testFailedBadHabitDoesNotPublishOrRefresh() async throws {
        let fixture = BackendHTTPFixture(failureStatus: 403, failureBody: Data(), badHabitStatus: 409)
        let credential = CloudCredential(access_token: "fresh-token", refresh_token: "refresh", user: CloudUser(id: "owner"))
        let (client, _) = try makeClient(credential: credential, fixture: fixture)
        let model = SocialAppModel(backend: client)
        model.userID = "owner"
        model.snapshot.profiles = [SocialRow(values: ["id": .string("owner"), "name": .string("Alex")])]
        model.snapshot.private_reflections_available = true
        model.snapshot.bad_habits = []
        model.snapshot.private_reflections = []
        model.snapshot.bad_habit_check_ins = []
        let ui = AppModel(live: true)
        let runtime = LiveMatMindRuntime(model: model, ui: ui)
        ui.runtime = runtime
        runtime.sync()

        let saved = await ui.addBadHabit("Late frames")

        XCTAssertFalse(saved)
        XCTAssertTrue(ui.badHabits.isEmpty)
        XCTAssertTrue(ui.privateReflections.isEmpty)
        XCTAssertEqual(model.error, "Habit could not be saved")
        XCTAssertFalse(ui.busy)
        let requests = await fixture.requests
        XCTAssertEqual(requests.filter { $0.url?.path == "/rest/v1/rpc/command" }.count, 1)
        XCTAssertFalse(requests.contains { $0.url?.path == "/rest/v1/rpc/snapshot" })
    }

    @MainActor
    func testPastSessionAddsPartnersWithoutReloadingBetweenCommands() async throws {
        let started = expectation(description: "Past-session reconciliation started")
        let fixture = BackendHTTPFixture(failureStatus: 403, failureBody: Data(), snapshotStarted: started, holdSnapshots: true)
        let fresh = CloudCredential(access_token: "fresh-token", refresh_token: "refresh", user: CloudUser(id: "owner"))
        let (client, _) = try makeClient(credential: fresh, fixture: fixture)
        let model = SocialAppModel(backend: client)
        model.userID = "owner"
        let ui = AppModel(live: true)
        let runtime = LiveMatMindRuntime(model: model, ui: ui)
        ui.runtime = runtime
        runtime.sync()
        var draft = SessionDraft(title: "Morning rolls", day: "", date: 0, month: "", time: "9:00 AM", gym: "Home gym",
                                 note: "", invited: ["friend"], privacy: .friends, past: true)
        draft.startsAt = Date().addingTimeInterval(-3600)
        draft.timezone = "UTC"
        let request = SessionCreationRequest(draft: draft)

        let result = await ui.createSessions([request])

        XCTAssertTrue(result)
        let id = try XCTUnwrap(ui.completedSessions.first?.id)
        let session = try XCTUnwrap(ui.findSession(id))
        XCTAssertEqual(session.status(of: "friend"), .going)
        XCTAssertTrue(session.people.allSatisfy(\.attended))
        XCTAssertEqual(ui.path.last, .reflection(id: id, afterCompletion: true))
        await fulfillment(of: [started], timeout: 5)
        let inFlight = await fixture.requests
        let operations = try inFlight.filter { $0.url?.path == "/rest/v1/rpc/command" }.compactMap { request in
            let body = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(request.httpBody)) as? [String: Any])
            return body["operation"] as? String
        }
        XCTAssertEqual(operations, ["create_session", "manage_participant", "mark_training_done"])
        XCTAssertEqual(inFlight.filter { $0.url?.path == "/rest/v1/rpc/snapshot" }.count, 1,
                       "Partner saves must not trigger intermediate full reloads")

        await fixture.releaseSnapshots()
        let deadline = Date().addingTimeInterval(5)
        while model.snapshot.server_time != "snapshot-loaded", Date() < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(ui.findSession(id)?.status(of: "friend"), .going)
    }

    @MainActor
    func testSigningOutWhileCreationReconciliationIsInFlightKeepsAccountCleared() async throws {
        let started = expectation(description: "Creation reconciliation pending")
        let fixture = BackendHTTPFixture(failureStatus: 403, failureBody: Data(), snapshotStarted: started, holdSnapshots: true)
        let fresh = CloudCredential(access_token: "fresh-token", refresh_token: "refresh", user: CloudUser(id: "owner"))
        let (client, _) = try makeClient(credential: fresh, fixture: fixture)
        let model = SocialAppModel(backend: client)
        model.userID = "owner"
        let ui = AppModel(live: true)
        let runtime = LiveMatMindRuntime(model: model, ui: ui)
        ui.runtime = runtime
        runtime.sync()
        let requests = creationRequests()

        let result = await ui.createSessions(requests)

        XCTAssertTrue(result)
        await fulfillment(of: [started], timeout: 5)
        await model.logout()
        runtime.sync()
        await fixture.releaseSnapshots()
        try await Task.sleep(for: .milliseconds(50))

        XCTAssertNil(model.userID)
        XCTAssertTrue(model.snapshot.sessions.isEmpty)
        XCTAssertTrue(ui.upcoming.isEmpty)
        XCTAssertEqual(ui.createdCount(for: requests), 0)
        let saved = await fixture.createdSessionCount
        XCTAssertEqual(saved, 3)
        XCTAssertFalse(ui.busy)
        XCTAssertTrue(ui.path.isEmpty)
    }

    @MainActor
    func testUsernameLookupUsesRPCAndFailedFollowRestoresButton() async throws {
        let rows = try JSONDecoder().decode([SocialRow].self, from: Data(#"[{"id":"stranger","name":"Lena Park","username":"lena_park","belt":"white","stripes":1,"gym":"Home gym"}]"#.utf8))
        let fixture = BackendHTTPFixture(failureStatus: 403, failureBody: Data(), usernameRows: rows, followUsernameStatus: 409)
        let credential = CloudCredential(access_token: "fresh-token", refresh_token: "refresh", user: CloudUser(id: "owner"))
        let (client, _) = try makeClient(credential: credential, fixture: fixture)
        let model = SocialAppModel(backend: client)
        model.userID = "owner"
        let ui = AppModel(live: true)
        let runtime = LiveMatMindRuntime(model: model, ui: ui)
        ui.runtime = runtime
        runtime.sync()
        let found = try await ui.searchUsernames(" @LENA_ ")
        XCTAssertEqual(found.map(\.id), ["stranger"])
        XCTAssertTrue(ui.canFollow("stranger"))
        runtime.sync()
        XCTAssertEqual(ui.person("stranger").username, "lena_park", "A snapshot refresh retains lookup profile details")
        ui.setFollowing("stranger", true)
        ui.setFollowing("stranger", false)
        XCTAssertTrue(ui.isFollowing("stranger"), "A second tap is ignored while saving")
        let deadline = Date().addingTimeInterval(5)
        while ui.pendingFollows.contains("stranger"), Date() < deadline { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(ui.pendingFollows.isEmpty)
        XCTAssertFalse(ui.isFollowing("stranger"), "Rejected follows restore the prior state")
        let requests = await fixture.requests
        let lookup = try XCTUnwrap(requests.first { $0.url?.path == "/rest/v1/rpc/search_usernames" })
        let searchBody = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(lookup.httpBody)) as? [String: String])
        XCTAssertEqual(searchBody, ["query": "lena_"])
        let commands = requests.filter { $0.url?.path == "/rest/v1/rpc/command" }
        XCTAssertEqual(commands.count, 1)
        let command = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(commands.first?.httpBody)) as? [String: Any])
        XCTAssertEqual(command["operation"] as? String, "follow_username")
        XCTAssertEqual(command["payload"] as? [String: String], ["username": "lena_park", "user_id": "stranger"])
        model.userID = nil
        runtime.sync()
        XCTAssertTrue(ui.usernamePeople.isEmpty)
    }

    @MainActor
    func testCommentSendRefreshesOnlyItsPostWithoutGlobalSpinner() async throws {
        let started = expectation(description: "Comment request in flight")
        let fixture = BackendHTTPFixture(failureStatus: 403, failureBody: Data(),
                                         commentStarted: started, holdComments: true)
        let credential = CloudCredential(access_token: "fresh-token", refresh_token: "refresh", user: CloudUser(id: "owner"))
        let (client, _) = try makeClient(credential: credential, fixture: fixture)
        let model = SocialAppModel(backend: client)
        model.userID = "owner"
        model.snapshot.posts = [SocialRow(values: ["id": .string("post"), "author": .string("owner")])]
        let ui = AppModel(live: true)
        let runtime = LiveMatMindRuntime(model: model, ui: ui)
        ui.runtime = runtime
        runtime.sync()

        ui.calendarSnapshotReady = true
        let submission = try XCTUnwrap(ui.submitComment("post", " Great rounds "))
        XCTAssertTrue(ui.calendarSnapshotReady, "Sending updates only the thread, without rebuilding calendar state")
        XCTAssertEqual(ui.post("post")?.comments.map(\.text), ["Great rounds"], "The row appears in the tap, before yielding")
        XCTAssertEqual(ui.post("post")?.comments.first?.id, submission.id)
        XCTAssertEqual(ui.post("post")?.comments.first?.sending, true)
        XCTAssertNil(ui.post("post")?.comments.first?.cloudID)
        XCTAssertNil(ui.submitComment("post", "Great rounds"), "A repeated tap must not create another request")
        await fulfillment(of: [started], timeout: 5)
        XCTAssertFalse(model.busy)
        XCTAssertFalse(ui.busy)
        runtime.sync()
        XCTAssertEqual(ui.post("post")?.comments.first?.id, submission.id, "An unrelated sync retains the optimistic row")
        model.snapshot.comments = [SocialRow(values: ["id": .string("saved-comment"), "post_id": .string("post"),
            "author": .string("owner"), "body": .string("Great rounds")])]
        runtime.sync()
        XCTAssertEqual(ui.post("post")?.comments.count, 1, "A read that sees the saved row must not duplicate it")
        XCTAssertEqual(ui.post("post")?.comments.first?.id, submission.id)
        await fixture.releaseComments()
        let saved = await submission.save.value
        XCTAssertTrue(saved)
        XCTAssertEqual(ui.post("post")?.comments.map(\.text), ["Great rounds"])
        XCTAssertEqual(ui.post("post")?.comments.first?.cloudID, "saved-comment")
        XCTAssertEqual(ui.post("post")?.comments.first?.sending, false)
        XCTAssertEqual(ui.post("post")?.comments.first?.id, submission.id, "Confirmation must reuse the same row")
        runtime.sync()
        XCTAssertEqual(ui.post("post")?.comments.first?.id, submission.id, "Later syncs must not recreate comment rows")
        let requests = await fixture.requests
        XCTAssertEqual(requests.map { $0.url?.path }, ["/rest/v1/rpc/command", "/rest/v1/rpc/post_details"])
        let detail = try XCTUnwrap(JSONSerialization.jsonObject(with: try XCTUnwrap(requests.last?.httpBody)) as? [String: String])
        XCTAssertEqual(detail, ["post_id": "post"])
    }

    @MainActor
    func testRejectedCommentDoesNotRefreshOrAddAnUnsavedRow() async throws {
        let fixture = BackendHTTPFixture(failureStatus: 403, failureBody: Data(), commentStatus: 403)
        let credential = CloudCredential(access_token: "fresh-token", refresh_token: "refresh", user: CloudUser(id: "owner"))
        let (client, _) = try makeClient(credential: credential, fixture: fixture)
        let model = SocialAppModel(backend: client)
        model.userID = "owner"
        let saved = await model.addComment(postID: "post", body: "Great rounds")
        XCTAssertFalse(saved)
        XCTAssertTrue(model.snapshot.comments.isEmpty)
        XCTAssertNotNil(model.error)
        XCTAssertFalse(model.busy)
        let requests = await fixture.requests
        XCTAssertEqual(requests.map { $0.url?.path }, ["/rest/v1/rpc/command"])
    }

    @MainActor
    func testOptimisticCommentFailureRemovesRowAndKeepsRecoverableDraft() async throws {
        let started = expectation(description: "Rejected comment in flight")
        let fixture = BackendHTTPFixture(failureStatus: 403, failureBody: Data(),
                                         commentStarted: started, holdComments: true, commentStatus: 403)
        let credential = CloudCredential(access_token: "fresh-token", refresh_token: "refresh", user: CloudUser(id: "owner"))
        let (client, _) = try makeClient(credential: credential, fixture: fixture)
        let model = SocialAppModel(backend: client)
        model.userID = "owner"
        model.snapshot.posts = [SocialRow(values: ["id": .string("post"), "author": .string("owner")])]
        let ui = AppModel(live: true)
        let runtime = LiveMatMindRuntime(model: model, ui: ui)
        ui.runtime = runtime
        runtime.sync()
        let submission = try XCTUnwrap(ui.submitComment("post", "Keep this draft"))
        XCTAssertEqual(ui.post("post")?.comments.count, 1)
        await fulfillment(of: [started], timeout: 5)
        await fixture.releaseComments()
        let saved = await submission.save.value
        XCTAssertFalse(saved)
        XCTAssertEqual(ui.post("post")?.comments.count, 0)
        XCTAssertEqual(ui.failedCommentDrafts["post"], "Keep this draft", "Failure survives leaving the composer")
        XCTAssertNotNil(model.error)
        runtime.sync()
        XCTAssertEqual(ui.post("post")?.comments.count, 0)
    }

    @MainActor
    func testSavedCommentSurvivesFailedConfirmationReadAndReconcilesLater() async throws {
        let fixture = BackendHTTPFixture(failureStatus: 403, failureBody: Data(), commentDetailsStatus: 503)
        let credential = CloudCredential(access_token: "fresh-token", refresh_token: "refresh", user: CloudUser(id: "owner"))
        let (client, _) = try makeClient(credential: credential, fixture: fixture)
        let model = SocialAppModel(backend: client)
        model.userID = "owner"
        model.snapshot.posts = [SocialRow(values: ["id": .string("post"), "author": .string("owner")])]
        let ui = AppModel(live: true)
        let runtime = LiveMatMindRuntime(model: model, ui: ui)
        ui.runtime = runtime
        runtime.sync()
        let submission = try XCTUnwrap(ui.submitComment("post", "Great rounds"))
        let saved = await submission.save.value
        XCTAssertTrue(saved, "A successful write must not become a retry when the follow-up read fails")
        XCTAssertEqual(ui.post("post")?.comments.map(\.id), [submission.id])
        XCTAssertEqual(ui.post("post")?.comments.first?.sending, false)
        XCTAssertTrue(ui.failedCommentDrafts.isEmpty)
        await fixture.setCommentDetailsStatus(200)
        await model.hydratePost("post")
        runtime.sync()
        XCTAssertEqual(ui.post("post")?.comments.map(\.id), [submission.id])
        XCTAssertEqual(ui.post("post")?.comments.first?.cloudID, "saved-comment")
    }

    @MainActor
    func testPendingCommentCannotReturnAfterSignOut() async throws {
        let started = expectation(description: "Comment in flight during sign-out")
        let fixture = BackendHTTPFixture(failureStatus: 403, failureBody: Data(),
                                         commentStarted: started, holdComments: true, commentStatus: 403)
        let credential = CloudCredential(access_token: "fresh-token", refresh_token: "refresh", user: CloudUser(id: "owner"))
        let (client, _) = try makeClient(credential: credential, fixture: fixture)
        let model = SocialAppModel(backend: client)
        model.userID = "owner"
        model.snapshot.posts = [SocialRow(values: ["id": .string("post"), "author": .string("owner")])]
        let ui = AppModel(live: true)
        let runtime = LiveMatMindRuntime(model: model, ui: ui)
        ui.runtime = runtime
        runtime.sync()
        let submission = try XCTUnwrap(ui.submitComment("post", "Private draft"))
        await fulfillment(of: [started], timeout: 5)
        model.userID = nil
        runtime.sync()
        await fixture.releaseComments()
        let saved = await submission.save.value
        XCTAssertFalse(saved)
        XCTAssertTrue(ui.posts.isEmpty)
        XCTAssertTrue(ui.failedCommentDrafts.isEmpty)
    }

    @MainActor
    func testLikeUpdatesUIBeforeNetworkCompletesWithoutSpinnerOrReload() async throws {
        let started = expectation(description: "Like request in flight")
        let fixture = BackendHTTPFixture(failureStatus: 403, failureBody: Data(), likeStarted: started, holdLikes: true)
        let credential = CloudCredential(access_token: "fresh-token", refresh_token: "refresh", user: CloudUser(id: "owner"))
        let (client, _) = try makeClient(credential: credential, fixture: fixture)
        let model = SocialAppModel(backend: client)
        model.userID = "owner"
        model.snapshot.posts = [SocialRow(values: ["id": .string("post"), "author": .string("owner")])]
        let ui = AppModel(live: true)
        let runtime = LiveMatMindRuntime(model: model, ui: ui)
        ui.runtime = runtime
        runtime.sync()

        ui.like("post")
        XCTAssertEqual(ui.post("post")?.likes, ["me"], "The tap must update before yielding to the network")
        let save = try XCTUnwrap(model.setLike("post", liked: true))
        await fulfillment(of: [started], timeout: 5)
        XCTAssertFalse(model.busy)
        XCTAssertFalse(ui.busy)
        runtime.sync()
        XCTAssertEqual(ui.post("post")?.likes, ["me"], "Other UI syncs must retain the pending like")
        await fixture.releaseLikes()
        await save.value
        let requests = await fixture.requests
        XCTAssertEqual(requests.filter { $0.url?.path == "/rest/v1/rpc/command" }.count, 1)
        XCTAssertFalse(requests.contains { $0.url?.path == "/rest/v1/rpc/snapshot" })
        XCTAssertEqual(ui.posts.count, 1)
    }

    @MainActor
    func testRapidUnlikeWaitsForLikeAndKeepsLatestLocalChoice() async throws {
        let started = expectation(description: "First like request in flight")
        let fixture = BackendHTTPFixture(failureStatus: 403, failureBody: Data(), likeStarted: started, holdLikes: true)
        let credential = CloudCredential(access_token: "fresh-token", refresh_token: "refresh", user: CloudUser(id: "owner"))
        let (client, _) = try makeClient(credential: credential, fixture: fixture)
        let model = SocialAppModel(backend: client)
        model.userID = "owner"
        let save = try XCTUnwrap(model.setLike("post", liked: true))
        await fulfillment(of: [started], timeout: 5)
        model.setLike("post", liked: false)
        XCTAssertTrue(model.snapshot.likes.isEmpty)
        let beforeRelease = await fixture.requests
        XCTAssertEqual(beforeRelease.count, 1, "Writes for one post must not race")
        await fixture.releaseLikes()
        await save.value
        XCTAssertTrue(model.snapshot.likes.isEmpty)
        let requests = await fixture.requests
        let choices = try requests.map {
            let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap($0.httpBody)) as? [String: Any])
            return try XCTUnwrap((body["payload"] as? [String: Any])?["liked"] as? Bool)
        }
        XCTAssertEqual(choices, [true, false])
        await model.refresh()
        XCTAssertTrue(model.snapshot.likes.isEmpty, "The server must also end unliked")
    }

    @MainActor
    func testFailedLikeRestoresOnlyOwnReaction() async throws {
        let fixture = BackendHTTPFixture(failureStatus: 403, failureBody: Data(), likeStatus: 403)
        let credential = CloudCredential(access_token: "fresh-token", refresh_token: "refresh", user: CloudUser(id: "owner"))
        let (client, _) = try makeClient(credential: credential, fixture: fixture)
        let model = SocialAppModel(backend: client)
        model.userID = "owner"
        let partner = SocialRow(values: ["post_id": .string("post"), "user_id": .string("partner")])
        model.snapshot.likes = [partner]
        let save = try XCTUnwrap(model.setLike("post", liked: true))
        XCTAssertEqual(model.snapshot.likes.count, 2)
        await save.value
        XCTAssertEqual(model.snapshot.likes, [partner])
        XCTAssertNotNil(model.error)
        XCTAssertFalse(model.busy)
    }

    @MainActor
    func testRefreshKeepsPendingLikeUntilServerAcknowledges() async throws {
        let likeStarted = expectation(description: "Like request in flight")
        let snapshotStarted = expectation(description: "Older snapshot in flight")
        let fixture = BackendHTTPFixture(failureStatus: 403, failureBody: Data(), snapshotStarted: snapshotStarted,
                                         holdSnapshots: true, likeStarted: likeStarted, holdLikes: true)
        let credential = CloudCredential(access_token: "fresh-token", refresh_token: "refresh", user: CloudUser(id: "owner"))
        let (client, _) = try makeClient(credential: credential, fixture: fixture)
        let model = SocialAppModel(backend: client)
        model.userID = "owner"
        let olderRead = Task { await model.refresh() }
        await fulfillment(of: [snapshotStarted], timeout: 5)
        let save = try XCTUnwrap(model.setLike("post", liked: true))
        await fulfillment(of: [likeStarted], timeout: 5)
        await fixture.releaseSnapshots()
        await olderRead.value
        XCTAssertEqual(model.snapshot.likes.count, 1, "A refresh must not undo an in-flight tap")

        // A second read captures the old server value while the write is still pending.
        await model.refresh()
        XCTAssertEqual(model.snapshot.likes.count, 1)
        await fixture.releaseLikes()
        await save.value
        await model.refresh()
        XCTAssertEqual(model.snapshot.likes.count, 1, "A fresh authoritative read confirms the saved like")
    }

    @MainActor
    func testReadStartedBeforeLikeCannotOverwriteItsCompletedSave() async throws {
        let started = expectation(description: "Old snapshot in flight")
        let fixture = BackendHTTPFixture(failureStatus: 403, failureBody: Data(), snapshotStarted: started, holdSnapshots: true)
        let credential = CloudCredential(access_token: "fresh-token", refresh_token: "refresh", user: CloudUser(id: "owner"))
        let (client, _) = try makeClient(credential: credential, fixture: fixture)
        let model = SocialAppModel(backend: client)
        model.userID = "owner"
        let read = Task { await model.refresh() }
        await fulfillment(of: [started], timeout: 5)
        let save = try XCTUnwrap(model.setLike("post", liked: true))
        await save.value
        await fixture.releaseSnapshots()
        await read.value
        XCTAssertEqual(model.snapshot.likes.count, 1)
    }

    @MainActor
    func testLikeCompletionAfterLogoutCannotRestoreAccountData() async throws {
        let started = expectation(description: "Like request in flight")
        let fixture = BackendHTTPFixture(failureStatus: 403, failureBody: Data(), likeStarted: started, holdLikes: true)
        let credential = CloudCredential(access_token: "fresh-token", refresh_token: "refresh", user: CloudUser(id: "owner"))
        let (client, _) = try makeClient(credential: credential, fixture: fixture)
        let model = SocialAppModel(backend: client)
        model.userID = "owner"
        let save = try XCTUnwrap(model.setLike("post", liked: true))
        await fulfillment(of: [started], timeout: 5)
        await model.logout()
        await fixture.releaseLikes()
        await save.value
        XCTAssertNil(model.userID)
        XCTAssertTrue(model.snapshot.likes.isEmpty)
    }

    @MainActor
    func testQuickLogUndoUpdatesInTapAndMatchAcknowledgementDoesNotShowSpinner() async throws {
        let started = expectation(description: "Match acknowledgement in flight")
        let fixture = BackendHTTPFixture(failureStatus: 403, failureBody: Data(), acknowledgementStarted: started)
        let credential = CloudCredential(access_token: "fresh-token", refresh_token: "refresh", user: CloudUser(id: "owner"))
        let (client, _) = try makeClient(credential: credential, fixture: fixture)
        let model = SocialAppModel(backend: client)
        model.userID = "owner"
        model.snapshot.profiles = [SocialRow(values: ["id": .string("owner"), "name": .string("Alex")])]
        model.snapshot.quick_logs = []; model.snapshot.training_days = []
        model.snapshot.log_matches = []; model.snapshot.shared_session_ids = []
        let ui = AppModel(live: true)
        let runtime = LiveMatMindRuntime(model: model, ui: ui)
        ui.runtime = runtime
        runtime.sync()
        let log = try XCTUnwrap(ui.logTrainingNow(Date()))
        _ = await ui.quickLogSaves[log.id]?.value
        let toast = try XCTUnwrap(ui.toast)
        // A refresh can deliver a match while the quick-log Undo is still displayed.
        model.snapshot.log_matches = [SocialRow(values: ["id": .string("match"), "session_id": .string("session")])]
        runtime.sync()
        let undo = try XCTUnwrap(ui.undoTrainingToastNow(toast.id))
        XCTAssertTrue(ui.quickLogs.isEmpty, "Removal happens inside the tap, without yielding to any task")
        XCTAssertNil(ui.toast)
        XCTAssertFalse(model.busy)
        await undo.value
        await fulfillment(of: [started], timeout: 5)
        XCTAssertFalse(model.busy, "Undo's follow-up sync must not show a spinner for bookkeeping")
        XCTAssertTrue(ui.quickLogs.isEmpty)
        // Repeated syncs while the acknowledgement is pending cannot resubmit it.
        ui.trainingUndo = nil
        runtime.sync()
        runtime.sync()
        await fixture.releaseAcknowledgements()
        let deadline = Date().addingTimeInterval(5)
        while model.snapshot.log_matches?.isEmpty == false, Date() < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(model.snapshot.log_matches, [])
        let requests = await fixture.requests
        let operations = try requests.filter { $0.url?.path == "/rest/v1/rpc/command" }.map {
            let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap($0.httpBody)) as? [String: Any])
            return body["operation"] as? String
        }
        XCTAssertEqual(operations.filter { $0 == "acknowledge_log_match" }.count, 1)
        XCTAssertFalse(requests.contains { $0.url?.path == "/rest/v1/rpc/snapshot" }, "Neither Undo nor acknowledgement reloads the feed")
    }

    private func creationRequests() -> [SessionCreationRequest] {
        let draft = SessionDraft(title: "Partner drills", day: "", date: 0, month: "", time: "6:00 PM", gym: "Home gym",
                                 note: "Bring a gi", invited: ["friend"], privacy: .friends, past: false,
                                 focusItems: [TrainingFocus(title: "Guard passing")])
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let dates = ["2026-11-03T20:00:00Z", "2026-11-05T20:00:00Z", "2026-11-07T20:00:00Z"].map { ISO8601DateFormatter().date(from: $0)! }
        return draft.scheduled(on: dates, calendar: calendar).map { SessionCreationRequest(draft: $0) }
    }

    @MainActor
    func testNarrowedAudienceRemovesCachedPostPhotosAndCommentsDuringHydration() async throws {
        let fixture = BackendHTTPFixture(failureStatus: 403, failureBody: Data())
        let fresh = CloudCredential(access_token: "fresh-token", refresh_token: "refresh", user: CloudUser(id: "owner"))
        let (client, _) = try makeClient(credential: fresh, fixture: fixture)
        let model = SocialAppModel(backend: client)
        model.userID = "owner"
        model.snapshot.posts = [SocialRow(values: ["id": .string("post"), "session_id": .string("session")])]
        model.snapshot.media = [SocialRow(values: ["id": .string("photo"), "session_id": .string("session"), "owner": .string("guest")])]
        model.snapshot.photo_comments = [SocialRow(values: ["id": .string("comment"), "media_id": .string("photo")])]
        // No private session membership; an empty post response means audience access was removed.
        await model.hydratePost("post")
        XCTAssertTrue(model.snapshot.posts.isEmpty)
        XCTAssertTrue(model.snapshot.media.isEmpty)
        XCTAssertTrue(model.snapshot.photo_comments?.isEmpty == true)
        XCTAssertNil(model.error)
    }

    func testLargeVideoResumesFromServerOffsetAfterInterruption() async throws {
        let fixture = BackendHTTPFixture(failureStatus: 403, failureBody: Data())
        let owner = UUID().uuidString
        let credential = CloudCredential(access_token: "fresh-token", refresh_token: "refresh", user: CloudUser(id: owner))
        let (backend, _) = try makeClient(credential: credential, fixture: fixture)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("resume-\(owner).mp4")
        let chunk = 6 * 1024 * 1024
        try Data(repeating: 7, count: chunk + 5).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        do {
            try await backend.upload(file: file, objectKey: owner + "/clip.mp4", contentType: "video/mp4", owner: owner)
            XCTFail("Expected the final chunk to be interrupted")
        } catch let error as ResumableUploadInterruption {
            XCTAssertEqual((error.underlying as? CloudError)?.status, 503)
        }
        try await backend.upload(file: file, objectKey: owner + "/clip.mp4", contentType: "video/mp4", owner: owner)
        let requests = await fixture.requests
        XCTAssertEqual(requests.compactMap(\.httpMethod), ["POST", "PATCH", "PATCH", "HEAD", "PATCH"])
        XCTAssertEqual(requests.last?.value(forHTTPHeaderField: "Upload-Offset"), String(chunk))
        XCTAssertEqual(requests.last?.httpBody?.count, 5)
    }

    func testGoalVideoResumesAndACompletedAttachmentIsReused() async throws {
        let fixture = BackendHTTPFixture(failureStatus: 403, failureBody: Data())
        let owner = UUID().uuidString
        let credential = CloudCredential(access_token: "fresh-token", refresh_token: "refresh", user: CloudUser(id: owner))
        let (client, _) = try makeClient(credential: credential, fixture: fixture)
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(owner + ".mov")
        try Data(repeating: 9, count: 6 * 1024 * 1024 + 5).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let key = try await client.uploadGoalAttachment(file, owner: owner)
        let first = await fixture.requests
        let transfers = first.filter { $0.url?.path.hasPrefix("/storage/v1/upload/resumable") == true }
        XCTAssertEqual(transfers.compactMap(\.httpMethod), ["POST", "PATCH", "PATCH", "HEAD", "PATCH"])
        let metadata = try XCTUnwrap(transfers.first?.value(forHTTPHeaderField: "Upload-Metadata"))
        XCTAssertTrue(metadata.contains("bucketName " + Data("goal-media".utf8).base64EncodedString()))
        XCTAssertTrue(metadata.contains("objectName " + Data(key.utf8).base64EncodedString()))
        XCTAssertEqual(transfers.last?.httpBody?.count, 5)
        let (reopened, _) = try makeClient(credential: credential, fixture: fixture)
        let reused = try await reopened.uploadGoalAttachment(file, owner: owner)
        XCTAssertEqual(reused, key)
        let after = await fixture.requests
        XCTAssertEqual(after.dropFirst(first.count).compactMap(\.httpMethod), ["GET"])
    }

    private func makeClient(credential: CloudCredential = CloudCredential(access_token: "old-token", refresh_token: "old-refresh", user: CloudUser(id: "owner")), fixture: BackendHTTPFixture) throws -> (BackendClient, BackendCredentialStore) {
        let host = UUID().uuidString.lowercased() + ".example.com"
        BackendURLProtocol.register(host: host, fixture: fixture)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [BackendURLProtocol.self]
        let session = URLSession(configuration: configuration)
        addTeardownBlock {
            session.invalidateAndCancel()
            BackendURLProtocol.unregister(host: host)
        }
        let store = BackendCredentialStore(try JSONEncoder().encode(credential))
        let backend = BackendClient(configuration: BackendConfiguration(url: URL(string: "https://" + host)!, key: "test-publishable-key"),
                                    session: session, loadCredential: store.read, saveCredential: store.write, deleteCredential: store.clear)
        return (backend, store)
    }
}

private final class BackendCredentialStore {
    private let lock = NSLock()
    private var data: Data?
    init(_ data: Data) { self.data = data }
    func read() -> Data? { lock.lock(); defer { lock.unlock() }; return data }
    func write(_ data: Data) { lock.lock(); defer { lock.unlock() }; self.data = data }
    func clear() { lock.lock(); defer { lock.unlock() }; data = nil }
}

private actor BackendHTTPFixture {
    private var goalVideoUploaded = false
    private(set) var requests: [URLRequest] = []
    let failureStatus: Int
    let failureBody: Data
    let rejectFreshToken: Bool
    let refreshStatus: Int
    let refreshBody: Data?
    let snapshotError: URLError.Code?
    let snapshotStarted: XCTestExpectation?
    private var holdSnapshots: Bool
    private var snapshotWaiters: [CheckedContinuation<Void, Never>] = []
    private var snapshotPosts: [SocialRow] = []
    func setSnapshotPosts(_ posts: [SocialRow]) { snapshotPosts = posts }
    private var profileSaved = false
    private let likeStarted: XCTestExpectation?
    private let likeStatus: Int
    private var holdLikes: Bool
    private var likeWaiters: [CheckedContinuation<Void, Never>] = []
    private var likedPosts: Set<String> = []
    private let commentStarted: XCTestExpectation?
    private let commentStatus: Int
    private var holdComments: Bool
    private var commentWaiters: [CheckedContinuation<Void, Never>] = []
    private var savedComment: [String: String]?
    private var commentDetailsStatus: Int
    private let acknowledgementStarted: XCTestExpectation?
    private var holdAcknowledgements: Bool
    private var acknowledgementWaiters: [CheckedContinuation<Void, Never>] = []
    private let rhythmRows: [RhythmSession]
    private let usernameRows: [SocialRow]
    private let followUsernameStatus: Int
    private let openMatSharing: Bool
    private let badHabitStatus: Int
    private let loseCreateResponseAt: Int?
    private var createAttempts = 0
    private var createReceipts: [String: (payload: Data, id: String)] = [:]
    private var managedParticipants: [String: Set<String>] = [:]
    private var completedSessions: Set<String> = []
    private var savedBadHabits: [SocialRow] = []
    var createdSessionCount: Int { createReceipts.count }

    init(failureStatus: Int, failureBody: Data, rejectFreshToken: Bool = false, refreshStatus: Int = 200, refreshBody: Data? = nil,
         snapshotError: URLError.Code? = nil, snapshotStarted: XCTestExpectation? = nil, holdSnapshots: Bool = false, loseCreateResponseAt: Int? = nil, rhythmRows: [RhythmSession] = [], usernameRows: [SocialRow] = [], followUsernameStatus: Int = 200,
         likeStarted: XCTestExpectation? = nil, holdLikes: Bool = false, likeStatus: Int = 200,
         acknowledgementStarted: XCTestExpectation? = nil, openMatSharing: Bool = false,
         commentStarted: XCTestExpectation? = nil, holdComments: Bool = false, commentStatus: Int = 200,
         commentDetailsStatus: Int = 200, badHabitStatus: Int = 200) {
        self.failureStatus = failureStatus
        self.failureBody = failureBody
        self.rejectFreshToken = rejectFreshToken
        self.refreshStatus = refreshStatus
        self.refreshBody = refreshBody
        self.snapshotError = snapshotError
        self.snapshotStarted = snapshotStarted
        self.holdSnapshots = holdSnapshots
        self.loseCreateResponseAt = loseCreateResponseAt
        self.rhythmRows = rhythmRows
        self.usernameRows = usernameRows
        self.followUsernameStatus = followUsernameStatus
        self.openMatSharing = openMatSharing
        self.badHabitStatus = badHabitStatus
        self.likeStarted = likeStarted
        self.holdLikes = holdLikes
        self.likeStatus = likeStatus
        self.acknowledgementStarted = acknowledgementStarted
        self.holdAcknowledgements = acknowledgementStarted != nil
        self.commentStarted = commentStarted
        self.holdComments = holdComments
        self.commentStatus = commentStatus
        self.commentDetailsStatus = commentDetailsStatus
    }

    func setCommentDetailsStatus(_ status: Int) { commentDetailsStatus = status }

    func releaseComments() {
        holdComments = false
        let waiters = commentWaiters
        commentWaiters = []
        for waiter in waiters { waiter.resume() }
    }

    func releaseAcknowledgements() {
        holdAcknowledgements = false
        let waiters = acknowledgementWaiters
        acknowledgementWaiters = []
        for waiter in waiters { waiter.resume() }
    }

    func releaseLikes() {
        holdLikes = false
        let waiters = likeWaiters
        likeWaiters = []
        for waiter in waiters { waiter.resume() }
    }

    func releaseSnapshots() {
        holdSnapshots = false
        let waiters = snapshotWaiters
        snapshotWaiters = []
        for waiter in waiters { waiter.resume() }
    }

    private func createdRows() throws -> (sessions: [SocialRow], participants: [SocialRow]) {
        var sessions: [SocialRow] = []
        var participants: [SocialRow] = []
        for receipt in createReceipts.values.sorted(by: { $0.id < $1.id }) {
            guard let payload = try JSONSerialization.jsonObject(with: receipt.payload) as? [String: Any] else { continue }
            func text(_ key: String) -> String { payload[key] as? String ?? "" }
            sessions.append(SocialRow(values: [
                "id": .string(receipt.id),
                "organizer": .string("owner"),
                "title": .string(text("title")),
                "starts_at": .string(text("starts_at")),
                "timezone": .string(text("timezone")),
                "venue": .string(text("venue")),
                "note": .string(text("note")),
                "join_mode": .string(text("join_mode")),
                "status": .string(completedSessions.contains(receipt.id) ? "completed" : "planned"),
                "version": .number(completedSessions.contains(receipt.id) ? 1 : 0)
            ]))
            participants.append(SocialRow(values: [
                "session_id": .string(receipt.id), "user_id": .string("owner"),
                "rsvp": .string("going"), "attended": .bool(completedSessions.contains(receipt.id))
            ]))
            for invited in payload["invited"] as? [String] ?? [] {
                participants.append(SocialRow(values: [
                    "session_id": .string(receipt.id), "user_id": .string(invited),
                    "rsvp": .string("invited"), "attended": .bool(false)
                ]))
            }
            for person in managedParticipants[receipt.id] ?? [] {
                participants.removeAll {
                    $0.text("session_id") == receipt.id && $0.text("user_id") == person
                }
                participants.append(SocialRow(values: [
                    "session_id": .string(receipt.id), "user_id": .string(person),
                    "rsvp": .string("going"), "attended": .bool(completedSessions.contains(receipt.id))
                ]))
            }
        }
        return (sessions, participants)
    }

    func respond(to original: URLRequest) async throws -> (Int, Data) {
        var request = original
        // URLSession may move a POST body into a stream for URLProtocol.
        if request.httpBody == nil, let stream = request.httpBodyStream {
            stream.open(); defer { stream.close() }
            var bytes = Data()
            var buffer = [UInt8](repeating: 0, count: 1024)
            while stream.hasBytesAvailable {
                let count = stream.read(&buffer, maxLength: buffer.count)
                if count <= 0 { break }
                bytes.append(contentsOf: buffer.prefix(count))
            }
            request.httpBody = bytes
        }
        requests.append(request)
        if request.url?.path == "/rest/v1/rpc/snapshot", let snapshotError { throw URLError(snapshotError) }
        if request.url?.path == "/auth/v1/token" {
            // Keep refresh in flight while another upload receives its rejection.
            try await Task.sleep(nanoseconds: 50_000_000)
            if refreshStatus != 200 { return (refreshStatus, refreshBody ?? Data(#"{"message":"Refresh token rejected"}"#.utf8)) }
            let refreshed = CloudCredential(access_token: "fresh-token", refresh_token: "rotated-refresh", user: CloudUser(id: "owner"), expires_at: Date().timeIntervalSince1970 + 3600)
            return (200, try JSONEncoder().encode(refreshed))
        }
        if request.value(forHTTPHeaderField: "Authorization") != "Bearer fresh-token" || rejectFreshToken {
            return (failureStatus, failureBody)
        }
        if request.url?.path.hasPrefix("/storage/v1/object/info/goal-media/") == true && request.httpMethod == "GET" {
            return goalVideoUploaded ? (200, Data("{}".utf8)) : (400, Data(#"{"code":"NoSuchKey","message":"Object not found"}"#.utf8))
        }
        if request.url?.path.hasPrefix("/storage/v1/upload/resumable") == true {
            switch request.httpMethod {
            case "POST": return (201, Data())
            case "HEAD": return (200, Data())
            case "PATCH":
                let finalChunk = request.value(forHTTPHeaderField: "Upload-Offset") == "6291456"
                let resumed = requests.contains { $0.httpMethod == "HEAD" && $0.url?.path.hasPrefix("/storage/v1/upload/resumable/") == true }
                if finalChunk && resumed { goalVideoUploaded = true }
                return (finalChunk && !resumed ? 503 : 204, Data())
            default: return (405, Data())
            }
        }
        if request.url?.path == "/rest/v1/sessions" {
            let items = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let offset = Int(items.first { $0.name == "offset" }?.value ?? "0") ?? 0
            let limit = Int(items.first { $0.name == "limit" }?.value ?? "200") ?? 200
            return (200, try JSONEncoder().encode(Array(rhythmRows.dropFirst(offset).prefix(limit))))
        }
        if request.url?.path == "/rest/v1/rpc/search_usernames" {
            return (200, try JSONEncoder().encode(usernameRows))
        }
        if request.url?.path == "/rest/v1/rpc/post_details", let savedComment {
            if commentDetailsStatus != 200 { return (commentDetailsStatus, Data(#"{"message":"Thread unavailable"}"#.utf8)) }
            return (200, try JSONSerialization.data(withJSONObject: [
                "posts": [["id": savedComment["post_id"]!, "author": "owner"]],
                "comments": [savedComment]
            ]))
        }
        if openMatSharing, request.url?.path == "/rest/v1/rpc/open_mat_board" {
            return (200, Data(#"{"admin":false,"mine":[],"review":[],"live":[{"id":"shared-mat","created_by":"partner","creator_name":"Sam","title":"Holiday open mat","venue":"Gym","city":"San Francisco","weekday":6,"starts_minute":660,"ends_minute":780,"timezone":"America/Los_Angeles","style":"both","amenities":[],"status":"live","me_going":false,"going_ids":[],"going_count":0}]}"#.utf8))
        }
        if request.url?.path == "/rest/v1/rpc/command", let body = request.httpBody,
           let command = try JSONSerialization.jsonObject(with: body) as? [String: Any],
           command["operation"] as? String == "follow_username" {
            return (followUsernameStatus, Data(#"{"message":"Username unavailable. Search again"}"#.utf8))
        }
        if request.url?.path == "/rest/v1/rpc/command",
           let body = request.httpBody,
           let command = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
           command["operation"] as? String == "save_profile" { profileSaved = true }
        if request.url?.path == "/rest/v1/rpc/command", let body = request.httpBody,
           let command = try JSONSerialization.jsonObject(with: body) as? [String: Any] {
            if command["operation"] as? String == "add_comment", let payload = command["payload"] as? [String: String] {
                if holdComments {
                    commentStarted?.fulfill()
                    await withCheckedContinuation { commentWaiters.append($0) }
                }
                if commentStatus != 200 { return (commentStatus, Data(#"{"message":"Comment could not be saved"}"#.utf8)) }
                savedComment = ["id": "saved-comment", "post_id": payload["post_id"]!, "author": "owner",
                                "body": payload["body"]!, "created_at": "2026-11-12T06:00:00Z"]
                return (200, Data("{}".utf8))
            }
            if command["operation"] as? String == "acknowledge_log_match" {
                if holdAcknowledgements {
                    acknowledgementStarted?.fulfill()
                    await withCheckedContinuation { acknowledgementWaiters.append($0) }
                }
                return (200, Data("{}".utf8))
            }
            if command["operation"] as? String == "set_like", let payload = command["payload"] as? [String: Any],
               let postID = payload["post_id"] as? String, let liked = payload["liked"] as? Bool {
                if holdLikes {
                    likeStarted?.fulfill()
                    await withCheckedContinuation { likeWaiters.append($0) }
                }
                if likeStatus != 200 { return (likeStatus, Data(#"{"message":"Like could not be saved"}"#.utf8)) }
                if liked { likedPosts.insert(postID) } else { likedPosts.remove(postID) }
                return (200, Data("{}".utf8))
            }
            if command["operation"] as? String == "manage_participant", let payload = command["payload"] as? [String: Any],
               let sessionID = payload["session_id"] as? String, let person = payload["user_id"] as? String {
                var people = managedParticipants[sessionID] ?? []
                if payload["remove"] as? Bool == true { people.remove(person) } else { people.insert(person) }
                managedParticipants[sessionID] = people
                return (200, Data("{}".utf8))
            }
            if command["operation"] as? String == "mark_training_done", let payload = command["payload"] as? [String: Any],
               let sessionID = payload["session_id"] as? String {
                completedSessions.insert(sessionID)
                return (200, Data("{}".utf8))
            }
            if command["operation"] as? String == "save_private_reflection" {
                return (200, Data(#"{"session_id":"session","id":"reflection"}"#.utf8))
            }
            if command["operation"] as? String == "add_bad_habit", let payload = command["payload"] as? [String: Any],
               let title = payload["title"] as? String {
                guard badHabitStatus == 200 else {
                    return (badHabitStatus, Data(#"{"message":"Habit could not be saved"}"#.utf8))
                }
                let timestamp = "2026-12-03T08:00:00Z"
                let id = "20000000-0000-0000-0000-000000000002"
                savedBadHabits = [SocialRow(values: [
                    "id": .string(id), "title": .string(title), "created_at": .string(timestamp)
                ])]
                return (200, try JSONSerialization.data(withJSONObject: ["id": id]))
            }
            if command["operation"] as? String == "friend_token" {
                return (200, try JSONSerialization.data(withJSONObject: ["token": String(repeating: "a1", count: 32)]))
            }
            if command["operation"] as? String == "redeem_friend" {
                return (200, Data(#"{"id":"partner"}"#.utf8))
            }
            if openMatSharing, command["operation"] as? String == "join_link" {
                return (200, Data(#"{"open_mat_id":"shared-mat"}"#.utf8))
            }
            if openMatSharing, command["operation"] as? String == "open_mat_token" {
                return (200, try JSONSerialization.data(withJSONObject: ["token": String(repeating: "a1", count: 32)]))
            }
        }
        if request.url?.path == "/rest/v1/rpc/command", let body = request.httpBody,
           let command = try JSONSerialization.jsonObject(with: body) as? [String: Any],
           command["operation"] as? String == "create_session",
           let key = command["idempotency_key"] as? String, let payload = command["payload"] as? [String: Any] {
            createAttempts += 1
            let encoded = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
            let receipt = createReceipts[key] ?? (payload: encoded, id: UUID().uuidString)
            guard receipt.payload == encoded else { return (409, Data(#"{"message":"Idempotency key reused with different payload"}"#.utf8)) }
            createReceipts[key] = receipt
            if createAttempts == loseCreateResponseAt { throw URLError(.networkConnectionLost) }
            return (200, try JSONSerialization.data(withJSONObject: ["id": receipt.id]))
        }
        if request.url?.path == "/rest/v1/rpc/snapshot" {
            var snapshot = SocialSnapshot(server_time: profileSaved ? "profile-saved" : "snapshot-loaded")
            snapshot.posts = snapshotPosts
            snapshot.likes = likedPosts.map { SocialRow(values: ["post_id": .string($0), "user_id": .string("owner")]) }
            let created = try createdRows()
            snapshot.sessions = created.sessions
            snapshot.participants = created.participants
            if !savedBadHabits.isEmpty {
                snapshot.private_reflections_available = true
                snapshot.bad_habits = savedBadHabits
                snapshot.private_reflections = []
                snapshot.bad_habit_check_ins = []
                snapshot.profiles.append(SocialRow(values: ["id": .string("owner"), "name": .string("Alex")]))
            }
            if profileSaved {
                snapshot.profiles = try JSONDecoder().decode([SocialRow].self, from: Data(#"[{"id":"owner","name":"Alex"}]"#.utf8))
            }
            if holdSnapshots {
                holdSnapshots = false
                snapshotStarted?.fulfill()
                await withCheckedContinuation { snapshotWaiters.append($0) }
            }
            return (200, try JSONEncoder().encode(snapshot))
        }
        return (200, Data("{}".utf8))
    }
}

private final class BackendURLProtocol: URLProtocol {
    private static let lock = NSLock()
    private static var fixtures: [String: BackendHTTPFixture] = [:]
    private var responseTask: Task<Void, Never>?

    static func register(host: String, fixture: BackendHTTPFixture) {
        lock.lock(); defer { lock.unlock() }; fixtures[host] = fixture
    }
    static func unregister(host: String) {
        lock.lock(); defer { lock.unlock() }; fixtures[host] = nil
    }
    private static func fixture(for request: URLRequest) -> BackendHTTPFixture? {
        lock.lock(); defer { lock.unlock() }; return fixtures[request.url?.host ?? ""]
    }
    override class func canInit(with request: URLRequest) -> Bool { fixture(for: request) != nil }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let fixture = Self.fixture(for: request), let url = request.url else { return }
        responseTask = Task {
            do {
                let (status, data) = try await fixture.respond(to: request)
                var headers = ["Content-Type": "application/json"]
                if url.path.hasPrefix("/storage/v1/upload/resumable") {
                    headers["Location"] = "/storage/v1/upload/resumable/fixture"
                    headers["Upload-Offset"] = request.value(forHTTPHeaderField: "Upload-Offset") == "6291456" ? "6291461" : "6291456"
                }
                let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: headers)!
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: data)
                client?.urlProtocolDidFinishLoading(self)
            } catch { client?.urlProtocol(self, didFailWithError: error) }
        }
    }
    override func stopLoading() { responseTask?.cancel() }
}

@MainActor
final class PlaceSearchTests: XCTestCase {
    func testShortQueriesDoNotSearchAndClearingCancelsPendingResults() {
        var clients: [PlaceSearchTestClient] = []
        let search = PlaceSearch { let client = PlaceSearchTestClient(); clients.append(client); return client }
        search.updateQuery(" R ")
        XCTAssertTrue(clients.isEmpty)
        XCTAssertEqual(search.state, .idle)
        search.updateQuery("  Ralph Gracie  ")
        XCTAssertEqual(clients.first?.queries, ["Ralph Gracie"])
        XCTAssertEqual(search.state, .searching)
        search.updateQuery("Ralph Gracie ")
        XCTAssertEqual(clients.count, 1, "Whitespace changes do not send another lookup")
        search.updateQuery("")
        XCTAssertTrue(clients[0].cancelled)
        clients[0].complete(.success([PlaceSuggestion(title: "Late gym", subtitle: "Old address")]))
        XCTAssertEqual(search.state, .idle)
        XCTAssertTrue(search.suggestions.isEmpty, "A dismissed dropdown cannot reopen from a late result")
    }

    func testNewQueryRejectsOlderSuccessAndFailureCallbacks() {
        var clients: [PlaceSearchTestClient] = []
        let search = PlaceSearch { let client = PlaceSearchTestClient(); clients.append(client); return client }
        search.updateQuery("Ralph")
        search.updateQuery("Gracie")
        XCTAssertTrue(clients[0].cancelled)
        let current = PlaceSuggestion(title: "Gracie Academy", subtitle: "123 Main Street")
        clients[1].complete(.success([current]))
        clients[0].complete(.success([PlaceSuggestion(title: "Other gym", subtitle: "Old address")]))
        clients[0].complete(.failure(URLError(.cancelled)))
        XCTAssertEqual(search.suggestions, [current])
        XCTAssertEqual(search.state, .ready)
    }

    func testAddressesDistinguishSameNameVenuesAndResultsAreLimited() {
        let client = PlaceSearchTestClient()
        let search = PlaceSearch { client }
        search.updateQuery("Academy")
        let first = PlaceSuggestion(title: "Academy", subtitle: "First Street")
        let second = PlaceSuggestion(title: "Academy", subtitle: "Second Street")
        let extra = (1...8).map { PlaceSuggestion(title: "Gym \($0)", subtitle: "Street \($0)") }
        client.complete(.success([first, first, second, PlaceSuggestion(title: "", subtitle: "")] + extra))
        XCTAssertEqual(Array(search.suggestions.prefix(2)), [first, second])
        XCTAssertEqual(search.suggestions.count, 5)
        XCTAssertEqual(Set(search.suggestions).count, 5)
    }

    func testFailedAndEmptySearchesKeepManualVenueEntryAvailable() {
        var clients: [PlaceSearchTestClient] = []
        let search = PlaceSearch { let client = PlaceSearchTestClient(); clients.append(client); return client }
        search.updateQuery("Private training space")
        clients[0].complete(.failure(URLError(.notConnectedToInternet)))
        XCTAssertEqual(search.query, "Private training space")
        XCTAssertEqual(search.state, .unavailable)
        XCTAssertTrue(search.suggestions.isEmpty)
        search.updateQuery("Different venue")
        clients[1].complete(.success([]))
        XCTAssertEqual(search.query, "Different venue")
        XCTAssertEqual(search.state, .ready)
        XCTAssertTrue(search.suggestions.isEmpty)
    }
}

@MainActor
private final class PlaceSearchTestClient: PlaceSearchClient {
    var queries: [String] = []
    var cancelled = false
    private var completion: ((Result<[PlaceSuggestion], Error>) -> Void)?
    func search(_ query: String, completion: @escaping (Result<[PlaceSuggestion], Error>) -> Void) {
        queries.append(query)
        self.completion = completion
    }
    func cancel() { cancelled = true }
    // Keep the callback to exercise responses that were already in flight at cancellation.
    func complete(_ result: Result<[PlaceSuggestion], Error>) { completion?(result) }
}

final class GoalSharingTests: XCTestCase {
    @MainActor
    func testPreviewSharingInvitesTrainingPartnersAndRemembersWhoHasIt() async {
        let ui = AppModel(live: false)
        let shared = await ui.shareGoal("g1", with: ["sarah", "me"])
        XCTAssertTrue(shared)
        XCTAssertEqual(ui.recipients(ofGoal: "g1"), ["sarah": "pending"], "You never invite yourself")
        XCTAssertEqual(ui.toast?.message, "Shared with Sarah")
        let nobody = await ui.shareGoal("g1", with: [])
        XCTAssertFalse(nobody)
        ui.deleteGoal("g1")
        XCTAssertTrue(ui.recipients(ofGoal: "g1").isEmpty, "Deleting a goal stops sharing it")
    }

    @MainActor
    func testInvitationWaitsForPublishedAttachmentsAndFailedPublishingCanRetry() async throws {
        let ui = AppModel(live: false)
        let runtime = TrainingRuntimeStub()
        ui.runtime = runtime
        let goal = try XCTUnwrap(ui.goals.first)
        let expected = goal.allMedia.isEmpty ? "Preparing note…" : "Uploading attachments…"
        var invites = 0
        var canPublish = false
        runtime.publishNote = { _ in
            XCTAssertEqual(ui.toast?.message, expected)
            return canPublish ? "published" : nil
        }
        runtime.command = { operation, payload in
            XCTAssertEqual(operation, "share_goal")
            XCTAssertEqual(payload["goal_id"] as? String, "published")
            XCTAssertEqual(ui.toast?.message, "Sharing with 2 training partners…")
            invites += 1
            return true
        }
        ui.sharedGoalIDs[goal.id] = nil
        let first = await ui.shareGoal(goal.id, with: ["one", "two"])
        XCTAssertFalse(first)
        XCTAssertEqual(invites, 0)
        XCTAssertNil(ui.toast)
        canPublish = true
        let second = await ui.shareGoal(goal.id, with: ["one", "two"])
        XCTAssertTrue(second)
        XCTAssertEqual(invites, 1)
        XCTAssertEqual(ui.toast?.message, "Shared with 2 training partners")
        ui.runtime = nil
    }

    @MainActor
    func testAcceptingMovesAnInvitationToSharedAndDecliningRemovesIt() async {
        let ui = AppModel(live: false)
        XCTAssertEqual(ui.goalInvites.map(\.id), ["sg-berimbolo"])
        XCTAssertEqual(ui.acceptedSharedGoals.map(\.id), ["sg-single-leg", "sg-closed-guard"], "Newest first")
        XCTAssertTrue(ui.notifications.contains { $0.kind == .goalShare && $0.unread })

        let accepted = await ui.respondToSharedGoal("sg-berimbolo", accept: true)
        XCTAssertTrue(accepted)
        XCTAssertTrue(ui.goalInvites.isEmpty)
        XCTAssertEqual(ui.acceptedSharedGoals.first?.id, "sg-berimbolo")
        XCTAssertFalse(ui.notifications.contains { $0.kind == .goalShare && $0.unread }, "Answering reads the alert")
        XCTAssertEqual(ui.toast?.message, "Berimbolo entries is in Shared")

        _ = await ui.respondToSharedGoal("sg-closed-guard", accept: false)
        XCTAssertNil(ui.sharedGoal("sg-closed-guard"))
        XCTAssertEqual(ui.toast?.message, "Removed from Shared")
    }

    func testSharedGoalSummarySaysWhatsInside() {
        let goal = SharedGoal(id: "x", owner: "sarah", title: "Single leg", links: ["https://a.example", "https://b.example"],
                              photos: ["a"], parts: [GoalPart(title: "Entry", photos: ["b", "c"]),
                                                     GoalPart(title: "Pipe", link: "https://youtu.be/x")])
        XCTAssertEqual(goal.contentsSummary, "2 parts · 3 photos · 3 links")
        XCTAssertEqual(SharedGoal(id: "y", owner: "sarah", title: "Empty").contentsSummary, "")
        XCTAssertEqual(AppNotification.Kind(rawValue: "goal_share"), .goalShare)
    }

    func testSnapshotsCachedBeforeGoalSharingStillDecode() throws {
        let old = try JSONDecoder().decode(SocialSnapshot.self, from: Data(#"{"server_time":null,"profiles":[],"friendships":[],"sessions":[],"participants":[],"posts":[],"tags":[],"likes":[],"comments":[],"credits":[],"media":[],"notifications":[]}"#.utf8))
        XCTAssertNil(old.shared_goals)
        XCTAssertNil(old.goal_shares)
    }

    @MainActor
    func testSharedGoalSyncPreservesNoteReferenceAssociations() throws {
        let model = SocialAppModel(backend: BackendClient(configuration: nil, loadCredential: { nil }, saveCredential: { _ in }))
        model.userID = "me-id"
        let json = #"""
        {"id":"shared-notes","owner":"partner","client_id":"original","title":"Single leg","photos":[],
         "parts":[{"id":"setup","title":"Setup","notes":"Compatibility preview","link":"https://example.com/legacy","photos":[],
          "noteItems":[{"id":"entry","text":"Collar tie","links":["https://example.com/entry"],"photos":[],"videos":[]},
                       {"id":"finish","text":"Turn the corner","links":["https://example.com/finish"],"photos":[],"videos":[]}]}]}
        """#
        model.snapshot.shared_goals = [try JSONDecoder().decode(SocialRow.self, from: Data(json.utf8))]
        let share = #"{"goal_id":"shared-notes","recipient":"me-id","status":"accepted"}"#
        model.snapshot.goal_shares = [try JSONDecoder().decode(SocialRow.self, from: Data(share.utf8))]
        let ui = AppModel(live: true)
        let runtime = LiveMatMindRuntime(model: model, ui: ui)
        runtime.sync()
        let part = try XCTUnwrap(ui.sharedGoal("shared-notes")?.parts.first)
        XCTAssertEqual(part.resolvedNotes.map(\.id), ["entry", "finish"])
        XCTAssertEqual(part.resolvedNotes[0].links, ["https://example.com/entry"])
        XCTAssertEqual(part.resolvedNotes[1].links, ["https://example.com/finish"])
        XCTAssertFalse(part.resolvedNotes.flatMap(\.links).contains("https://example.com/legacy"), "Compatibility fields must not duplicate the modern notes")
    }

    @MainActor
    func testLiveSyncSeparatesGoalsSharedWithYouFromYourOwn() throws {
        let json = #"""
        {"profiles":[{"id":"me-id","name":"Dani","belt":"purple","stripes":2,"gym":"Tidewater","username":"dani"},
                     {"id":"sarah-id","name":"Sarah Lee","belt":"blue","stripes":3,"gym":"Tidewater","username":"sarah"}],
         "friendships":[],"sessions":[],"participants":[],"posts":[],"tags":[],"likes":[],"comments":[],"credits":[],"media":[],
         "notifications":[{"id":"goal-note","recipient":"me-id","actor":"sarah-id","kind":"goal_update","entity_id":"cloud-1","message":"updated Single leg finish","created_at":"2026-11-04T10:00:00Z"}],
         "shared_goals":[
           {"id":"cloud-1","owner":"sarah-id","client_id":"g9","title":"Single leg finish","notes":"Head on the hip",
            "links":["https://example.com/a"],"photos":[],"media":["sarah-id/aa.jpg"],
            "parts":[{"id":"p1","title":"Run the pipe","notes":"","link":"https://youtu.be/x","photos":["sarah-id/aa.jpg"]}]},
           {"id":"cloud-2","owner":"me-id","client_id":"g1","title":"Knee cut","notes":"","links":[],"photos":[],"parts":[],"media":[]}],
         "goal_shares":[
           {"goal_id":"cloud-1","recipient":"me-id","status":"pending","via":"link","created_at":"2026-11-03T10:00:00Z"},
           {"goal_id":"cloud-2","recipient":"sarah-id","status":"accepted","via":"friend","created_at":"2026-11-03T09:00:00Z"}]}
        """#
        let model = SocialAppModel(backend: BackendClient(configuration: nil, loadCredential: { nil }, saveCredential: { _ in }))
        model.userID = "me-id"
        model.snapshot = try JSONDecoder().decode(SocialSnapshot.self, from: Data(json.utf8))
        let ui = AppModel(live: true)
        let runtime = LiveMatMindRuntime(model: model, ui: ui)
        runtime.sync()

        XCTAssertEqual(ui.sharedGoals.map(\.id), ["cloud-1"], "Your own shared goal is not in Shared")
        let shared = try XCTUnwrap(ui.sharedGoal("cloud-1"))
        XCTAssertEqual(shared.owner, "sarah-id")
        XCTAssertEqual(shared.status, .pending)
        XCTAssertEqual(shared.parts.map(\.title), ["Run the pipe"])
        XCTAssertEqual(shared.parts.first?.link, "https://youtu.be/x")
        XCTAssertTrue(shared.parts.first?.photos.isEmpty ?? false, "Photos appear once downloaded")
        XCTAssertEqual(ui.person("sarah-id").name, "Sarah Lee", "The sender is known even when not a friend")
        XCTAssertEqual(ui.sharedGoalIDs, ["g1": "cloud-2"])
        XCTAssertEqual(ui.recipients(ofGoal: "g1"), ["sarah-id": "accepted"])
        let notification = try XCTUnwrap(ui.notifications.first)
        XCTAssertEqual(notification.kind, .goalUpdate)
        XCTAssertEqual(notification.session, shared.id)
        XCTAssertEqual(notification.who, shared.owner)
        XCTAssertEqual(notification.text, "updated Single leg finish")
        XCTAssertTrue(notification.unread)
    }

    @MainActor
    func testGoalLinksAreAcceptedLikeOtherInvitations() {
        let model = SocialAppModel(backend: BackendClient(configuration: nil, loadCredential: { nil }, saveCredential: { _ in }))
        let token = String(repeating: "a", count: 64)
        let link = URL(string: "matmind://goal/" + token)!
        model.handle(link)
        XCTAssertEqual(model.pendingLink, link)
        model.pendingLink = nil
        model.handle(URL(string: "matmind://elsewhere/" + token)!)
        XCTAssertNil(model.pendingLink)
        XCTAssertEqual(InvitationLinks.make(kind: "goal", token: token, host: "matmonkey.lovable.app", httpsEnabled: true).absoluteString,
                       "https://matmonkey.lovable.app/goal/" + token)
    }
}

@MainActor
final class MonkeyTests: XCTestCase {
    func testMonkeyCodesRoundTripAndMatchTheServerFormat() throws {
        // Mirrors the profiles.monkey check in 20261104170000_monkey_avatars.sql.
        let server = try NSRegularExpression(pattern: "^(happy|grin|focused|tired|side|tapped)\\.(ink-900|ink-700|ink-500|coral-700|sky-700|plum-700|mint-700)\\.(clean|tuft|fringe|mohawk|topknot|curls)$")
        for mood in MMMonkeyLook.Mood.allCases {
            for fur in MMMonkeyLook.Fur.allCases {
                for haircut in MMMonkeyLook.Haircut.allCases {
                    let look = MMMonkeyLook(mood: mood, fur: fur, haircut: haircut)
                    XCTAssertEqual(MMMonkeyLook(code: look.code), look)
                    XCTAssertEqual(server.numberOfMatches(in: look.code, range: NSRange(look.code.startIndex..., in: look.code)), 1, look.code)
                }
            }
        }
        XCTAssertEqual(MMMonkeyLook(code: "grin.coral-700.topknot"), MMMonkeyLook(mood: .grin, fur: .ginger, haircut: .topknot))
    }

    func testMonkeyExtrasRoundTripAndMatchTheServerFormat() throws {
        // Mirrors the profiles.monkey_extras check in 20261107040000_monkey_extras.sql.
        let server = try NSRegularExpression(pattern: "^(none|earguards|headband)\\.(none|specs|shades|goggles|bandit|luchador|sleep)\\.(none|mouthguard)$")
        let heads: [MMMonkeyLook.Head?] = [nil] + MMMonkeyLook.Head.allCases
        let eyes: [MMMonkeyLook.Eyes?] = [nil] + MMMonkeyLook.Eyes.allCases
        let mouths: [MMMonkeyLook.Mouth?] = [nil] + MMMonkeyLook.Mouth.allCases
        for head in heads {
            for eye in eyes {
                for mouth in mouths {
                    let look = MMMonkeyLook(mood: .grin, fur: .ginger, haircut: .tuft, head: head, eyes: eye, mouth: mouth)
                    XCTAssertEqual(MMMonkeyLook(code: look.code, extras: look.extrasCode), look)
                    if look.hasExtras {
                        XCTAssertEqual(server.numberOfMatches(in: look.extrasCode, range: NSRange(look.extrasCode.startIndex..., in: look.extrasCode)), 1, look.extrasCode)
                    } else {
                        XCTAssertEqual(look.extrasCode, "", "nothing worn sends an empty value")
                    }
                }
            }
        }
        XCTAssertEqual(MMMonkeyLook(code: "grin.coral-700.tuft", extras: "headband.shades.mouthguard"),
                       MMMonkeyLook(mood: .grin, fur: .ginger, haircut: .tuft, head: .headband, eyes: .shades, mouth: .mouthguard))
        XCTAssertEqual(MMMonkeyLook(mood: .happy, head: .earguards, mouth: .mouthguard).wornExtras, ["Ear guards", "Mouthguard"])
    }

    func testUnknownExtrasStillShowTheMonkey() {
        let bare = MMMonkeyLook(mood: .happy, fur: .midnight, haircut: .clean)
        for extras in ["", "crown.none.none", "specs.none.none", "headband.shades", "headband.shades.mouthguard.extra"] {
            XCTAssertEqual(MMMonkeyLook(code: "happy.ink-900.clean", extras: extras), bare, extras)
        }
    }

    func testUnknownOrMissingMonkeysMeanJustTheName() {
        for code in ["", "happy.ink-900", "angry.ink-900.tuft", "happy.sun-600.tuft", "happy.ink-900.afro", "happy.ink-900.tuft.extra"] {
            XCTAssertNil(MMMonkeyLook(code: code), code)
        }
    }

#if DEBUG
    func testPreviewMembersGetOneInvitationAndSavingAnswersIt() async {
        let ui = AppModel(live: false)
        ui.enterDemo()
        XCTAssertNil(ui.me.monkey)
        XCTAssertTrue(ui.shouldAskForMonkey, "an account without a monkey is asked on Activity")
        ui.go(.notifications())
        XCTAssertFalse(ui.shouldAskForMonkey, "never over a pushed screen")
        ui.back()

        let look = MMMonkeyLook(mood: .focused, fur: .charcoal, haircut: .mohawk)
        let saved = await ui.saveMonkey(look)
        XCTAssertTrue(saved)
        XCTAssertEqual(ui.me.monkey, look)
        XCTAssertFalse(ui.shouldAskForMonkey)
    }

    func testMembersWithAnOlderMonkeyHearAboutExtrasOnce() {
        let ui = AppModel(live: false)
        ui.run(.monkeyExtras)
        XCTAssertNotNil(ui.me.monkey)
        XCTAssertFalse(ui.shouldAskForMonkey, "they already have a monkey")
        XCTAssertTrue(ui.shouldAnnounceExtras, "a monkey without extras gets the new-gear sheet on Activity")
        ui.go(.notifications())
        XCTAssertFalse(ui.shouldAnnounceExtras, "never over a pushed screen")
        ui.back()
        ui.setTab(.training)
        XCTAssertFalse(ui.shouldAnnounceExtras, "only on Activity")
        ui.setTab(.activity)
        ui.editingMonkey = true
        XCTAssertFalse(ui.shouldAnnounceExtras, "not while the builder is open")
        ui.editingMonkey = false
        XCTAssertTrue(ui.shouldAnnounceExtras)
        ui.answerExtrasPrompt()
        XCTAssertFalse(ui.shouldAnnounceExtras, "Try on extras or Maybe later: it doesn't come back")
    }

    func testExtrasSheetSkipsMembersWhoAlreadyMetExtras() async {
        let wearing = AppModel(live: false)
        wearing.run(.monkeyExtras)
        wearing.me.monkey?.eyes = .shades
        XCTAssertFalse(wearing.shouldAnnounceExtras, "already wearing extras")

        let saved = AppModel(live: false)
        saved.run(.monkeyExtras)
        let didSave = await saved.saveMonkey(MMMonkeyLook(mood: .grin, fur: .ginger, haircut: .tuft))
        XCTAssertTrue(didSave)
        XCTAssertFalse(saved.shouldAnnounceExtras, "saving from the builder means they've seen the Extras tab")

        let noMonkey = AppModel(live: false)
        noMonkey.enterDemo()
        XCTAssertTrue(noMonkey.shouldAskForMonkey)
        XCTAssertFalse(noMonkey.shouldAnnounceExtras, "no monkey yet: they get Your monkey's waiting instead")
    }

    func testWidgetSheetComesOnceTheMonkeySheetsAreAnswered() {
        let ui = AppModel(live: false)
        ui.run(.widgetAnnouncement)
        XCTAssertTrue(ui.shouldAnnounceWidget, "Quick Log, no Your rhythm widget: the sheet waits on Activity")
        ui.go(.notifications())
        XCTAssertFalse(ui.shouldAnnounceWidget, "never over a pushed screen")
        ui.back()
        ui.setTab(.goals)
        XCTAssertFalse(ui.shouldAnnounceWidget, "only on Activity")
        ui.setTab(.activity)
        ui.hasRhythmWidget = true
        XCTAssertFalse(ui.shouldAnnounceWidget, "already on a home screen")
        ui.hasRhythmWidget = nil
        XCTAssertFalse(ui.shouldAnnounceWidget, "never on a guess before WidgetKit answers")
        ui.hasRhythmWidget = false
        XCTAssertTrue(ui.shouldAnnounceWidget)
        ui.answerWidgetPrompt()
        XCTAssertFalse(ui.shouldAnnounceWidget, "Got it or Maybe later: it doesn't come back")
    }

    func testWhatsNewShowsOneSheetPerLaunch() {
        let extras = AppModel(live: false)
        extras.run(.monkeyExtras)
        XCTAssertTrue(extras.shouldAnnounceExtras)
        extras.noteAnnouncementShown()
        XCTAssertFalse(extras.shouldAnnounceExtras, "a sheet already showed this launch")

        let ui = AppModel(live: false)
        ui.run(.widgetAnnouncement)
        ui.noteAnnouncementShown()
        XCTAssertFalse(ui.shouldAnnounceWidget, "never right after another sheet in the same launch")

        let skipped = AppModel(live: false)
        skipped.run(.widgetAnnouncement)
        skipped.me.monkey = nil
        XCTAssertTrue(skipped.shouldAnnounceWidget, "Maybe later on the monkey still hears about the widget")
    }

    func testExistingMemberWithoutConfirmedPhoneGetsPhoneInvitationFirst() {
        withWhatsNewAccount { account in
            let ui = liveWhatsNewModel(account: account, calendarStampAnswered: false)
            ui.contactDiscovery = .unconfirmed

            XCTAssertTrue(ui.shouldAskForPhoneDiscovery)
            XCTAssertFalse(ui.shouldAnnounceCalendarStamp, "The phone invitation comes before older announcements")
            XCTAssertFalse(ui.shouldAnnounceWidget)
            ui.noteAnnouncementShown()
            XCTAssertFalse(ui.shouldAskForPhoneDiscovery, "What's-new sheets still show only once per launch")
        }
    }

    func testPhoneInvitationAnswerIsAccountScopedAndConfirmedMembersSkipIt() {
        withWhatsNewAccount { account in
            let ui = liveWhatsNewModel(account: account)
            ui.contactDiscovery = .unconfirmed
            XCTAssertTrue(ui.shouldAskForPhoneDiscovery)
            ui.answerPhoneDiscoveryPrompt()

            let nextLaunch = liveWhatsNewModel(account: account)
            nextLaunch.contactDiscovery = .unconfirmed
            XCTAssertFalse(nextLaunch.shouldAskForPhoneDiscovery, "Maybe later or a swipe is remembered")

            let other = liveWhatsNewModel(account: account + "-other", calendarStampAnswered: false)
            other.contactDiscovery = .unconfirmed
            XCTAssertTrue(other.shouldAskForPhoneDiscovery, "A different account gets its own invitation")
            other.contactDiscovery = ContactDiscovery(phoneConfirmed: true, phoneHint: "4567", discoverable: true)
            XCTAssertFalse(other.shouldAskForPhoneDiscovery, "A confirmed number needs no invitation")
        }
    }

    func testWhatsNewWaitsForPhoneStatusBeforeChoosingAnAnnouncement() {
        withWhatsNewAccount { account in
            let ui = liveWhatsNewModel(account: account)
            ui.contactDiscovery = nil
            ui.contactDiscoveryChecked = false
            XCTAssertFalse(ui.shouldAskForPhoneDiscovery)
            XCTAssertFalse(ui.shouldAnnounceWidget, "A slower status request cannot let a lower-priority sheet win")
        }
    }

    func testWidgetAnnouncementDoesNotAppearOverOnboarding() {
        let ui = AppModel(live: false)
        ui.run(.widgetAnnouncement)
        ui.onboardingRollCall = true
        XCTAssertFalse(ui.shouldAnnounceWidget, "onboarding presents its own widget introduction")
        ui.finishProfileOnboarding()
        XCTAssertFalse(ui.shouldAnnounceWidget, "finishing onboarding answers the widget introduction")
    }

    func testMaybeLaterStopsTheInvitation() {
        let ui = AppModel(live: false)
        ui.enterDemo()
        ui.answerMonkeyPrompt()
        XCTAssertNil(ui.me.monkey)
        XCTAssertFalse(ui.shouldAskForMonkey, "Maybe later: the Account row is the way back in")
    }
#endif

    func testUpgradeRecoversSkippedExtrasThenIntroducesWidgetOnNextLaunch() {
        withWhatsNewAccount { account in
            // Earlier builds wrote this even when the member never saw the sheet.
            UserDefaults.standard.set(true, forKey: "matmonkeys.extrasPrompt.\(account)")
            let upgraded = liveWhatsNewModel(account: account)
            XCTAssertTrue(upgraded.shouldAnnounceExtras)
            XCTAssertFalse(upgraded.shouldAnnounceWidget, "The extras invitation comes first")

            upgraded.noteAnnouncementShown()
            upgraded.answerExtrasPrompt()
            upgraded.loadMonkeyPrompt(account: account)
            XCTAssertFalse(upgraded.shouldAnnounceExtras)
            XCTAssertFalse(upgraded.shouldAnnounceWidget, "One introduction per launch")

            let nextLaunch = liveWhatsNewModel(account: account)
            XCTAssertFalse(nextLaunch.shouldAnnounceExtras, "A real answer survives relaunch")
            XCTAssertTrue(nextLaunch.shouldAnnounceWidget)
            nextLaunch.answerWidgetPrompt()

            let afterWidgetAnswer = liveWhatsNewModel(account: account)
            XCTAssertFalse(afterWidgetAnswer.shouldAnnounceWidget, "Widget answers also survive relaunch")
        }
    }

    func testExtrasRecoveryPreservesExistingWidgetAnswer() {
        withWhatsNewAccount { account in
            UserDefaults.standard.set(true, forKey: "matmonkeys.extrasPrompt.\(account)")
            UserDefaults.standard.set(true, forKey: "matmonkeys.widgetPrompt.\(account)")
            let upgraded = liveWhatsNewModel(account: account)
            XCTAssertTrue(upgraded.shouldAnnounceExtras)
            upgraded.answerExtrasPrompt()

            let nextLaunch = liveWhatsNewModel(account: account)
            XCTAssertFalse(nextLaunch.shouldAnnounceWidget, "The old race did not corrupt widget answers")
        }
    }

    func testInterruptedProfileSetupKeepsWidgetAnnouncementAsFallback() {
        withWhatsNewAccount { account in
            let setup = liveWhatsNewModel(account: account, settingUp: true)
            XCTAssertFalse(setup.shouldAnnounceExtras)
            XCTAssertFalse(setup.shouldAnnounceWidget)

            let nextLaunch = liveWhatsNewModel(account: account)
            XCTAssertFalse(nextLaunch.shouldAnnounceExtras, "New members meet extras in the builder")
            XCTAssertTrue(nextLaunch.shouldAnnounceWidget)
        }
    }

    func testOnboardingWidgetAnswerSurvivesRelaunchAndStaysScopedToAccount() {
        withWhatsNewAccount { account in
            let setup = liveWhatsNewModel(account: account, settingUp: true, calendarStampAnswered: false)
            setup.onboardingRollCall = true
            setup.onboardingPhone = "+15550142233"
            // Finishing the final stamp step also remembers the earlier widget step.
            setup.finishProfileOnboarding()
            XCTAssertFalse(setup.onboardingRollCall)
            XCTAssertNil(setup.onboardingPhone)
            XCTAssertTrue(setup.widgetPromptAnswered)
            XCTAssertTrue(setup.calendarStampPromptAnswered)

            let nextLaunch = liveWhatsNewModel(account: account, calendarStampAnswered: false)
            XCTAssertTrue(nextLaunch.widgetPromptAnswered)
            XCTAssertFalse(nextLaunch.shouldAnnounceWidget, "onboarding already introduced widgets")
            XCTAssertFalse(nextLaunch.shouldAnnounceCalendarStamp, "onboarding already introduced stamps")

            withWhatsNewAccount { otherAccount in
                let other = liveWhatsNewModel(account: otherAccount, settingUp: true, calendarStampAnswered: false)
                XCTAssertFalse(other.widgetPromptAnswered, "another new member still gets an introduction")
                XCTAssertFalse(other.calendarStampPromptAnswered)
            }
        }
    }

    func testRecoveredExtrasAnswersRemainScopedToTheirAccount() {
        withWhatsNewAccount { first in
            withWhatsNewAccount { second in
                liveWhatsNewModel(account: first).answerExtrasPrompt()
                XCTAssertFalse(liveWhatsNewModel(account: first).shouldAnnounceExtras)
                XCTAssertTrue(liveWhatsNewModel(account: second).shouldAnnounceExtras)
            }
        }
    }

    func testCalendarStampIntroductionPresentsInUIKitHostWithInactiveSwiftUIScene() async throws {
        let account = "calendar-stamp-host-test-\(UUID().uuidString)"
        defer { UserDefaults.standard.removeObject(forKey: "matmonkeys.profileStampPrompt.v1.\(account)") }
        let ui = liveWhatsNewModel(account: account, calendarStampAnswered: false)
        ui.me.monkey = MMMonkeyLook(mood: .happy, head: .earguards, eyes: .specs)
        ui.posts = [Post(id: "stamp-route-example", organizer: "me", title: "Training memory", gym: "",
                         date: "", ago: "", participants: ["me"], caption: "", likes: [], extraLikes: 0, comments: [],
                         occurredAt: Date())]
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previousKeyWindow = scene.windows.first(where: \.isKeyWindow)
        let host = UIHostingController(rootView: MMAppShell()
            .environment(ui)
            // UIKit hosting must not depend on SwiftUI's App/Scene lifecycle.
            .environment(\.scenePhase, .inactive))
        let window = UIWindow(windowScene: scene)
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer {
            host.dismiss(animated: false)
            window.isHidden = true
            window.rootViewController = nil
            previousKeyWindow?.makeKey()
        }
        host.view.layoutIfNeeded()
        // Allow the hosted view to install its lifecycle subscriptions.
        try await Task.sleep(for: .milliseconds(100))
        NotificationCenter.default.post(name: UIApplication.willResignActiveNotification, object: nil)
        try await Task.sleep(for: .seconds(1.4))
        XCTAssertFalse(ui.calendarStampPromptVisible, "Do not present while UIKit is inactive")
        XCTAssertFalse(ui.announcedThisLaunch, "A cancelled presentation must not use up the announcement")
        NotificationCenter.default.post(name: UIApplication.didBecomeActiveNotification, object: nil)

        let deadline = Date().addingTimeInterval(5)
        while (!ui.announcedThisLaunch || host.presentedViewController == nil || host.presentedViewController?.isBeingPresented == true), Date() < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertTrue(ui.calendarStampPromptVisible, "A signed-in UIKit launch presents the introduction")
        XCTAssertTrue(ui.announcedThisLaunch, "Only actual sheet appearance counts as an announcement")
        XCTAssertNotNil(host.presentedViewController, "Verify a real modal, rather than just model eligibility")
        XCTAssertFalse(ui.calendarStampPromptAnswered, "Presentation alone must not persist a dismissal")
        XCTAssertTrue(ui.quickLogs.isEmpty, "Showing the sample calendar never creates training")

        let screenshot = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let attachment = XCTAttachment(image: screenshot)
        attachment.name = "Calendar stamp introduction in the signed-in UIKit host"
        attachment.lifetime = .keepAlways
        add(attachment)

        ui.calendarStampPromptVisible = false
        let dismissalDeadline = Date().addingTimeInterval(3)
        while host.presentedViewController != nil, Date() < dismissalDeadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        ui.showActivityCalendar()
        let navigationDeadline = Date().addingTimeInterval(3)
        while ui.profileActivityRequest != nil, Date() < navigationDeadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertEqual(ui.tab, .profile, "See my stamps opens Stats")
        XCTAssertNil(ui.profileActivityRequest, "The profile consumes the request to select Activity")
        XCTAssertEqual(ui.posts.map(\.id), ["stamp-route-example"], "Previewing and opening stamps preserve history")
        host.view.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(500))
        let destination = XCTAttachment(image: UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        })
        destination.name = "See my stamps opens Stats Activity"
        destination.lifetime = .keepAlways
        add(destination)
    }

    func testProfileStampsAreIntroducedEvenAfterDismissingTheOldQuickLogPrompt() {
        withWhatsNewAccount { account in
            UserDefaults.standard.set(true, forKey: "matmonkeys.calendarStampPrompt.v1.\(account)")
            let ui = liveWhatsNewModel(account: account, calendarStampAnswered: false)
            XCTAssertFalse(ui.calendarStampPromptAnswered)
            XCTAssertTrue(ui.shouldAnnounceCalendarStamp, "This introduction is for the monthly monkey stamps")
            ui.answerCalendarStampPrompt()
            XCTAssertFalse(liveWhatsNewModel(account: account, calendarStampAnswered: false).shouldAnnounceCalendarStamp)
        }
    }

    func testCalendarStampIntroductionPersistsDismissalPerAccount() {
        withWhatsNewAccount { account in
            let firstLaunch = liveWhatsNewModel(account: account, calendarStampAnswered: false)
            XCTAssertTrue(firstLaunch.shouldAnnounceCalendarStamp)
            firstLaunch.noteAnnouncementShown()
            // Show my calendar, Maybe later and a swipe all use the same dismissal action.
            firstLaunch.answerCalendarStampPrompt()
            XCTAssertTrue(firstLaunch.calendarStampPromptAnswered)

            let nextLaunch = liveWhatsNewModel(account: account, calendarStampAnswered: false)
            XCTAssertFalse(nextLaunch.shouldAnnounceCalendarStamp)
            withWhatsNewAccount { otherAccount in
                XCTAssertTrue(liveWhatsNewModel(account: otherAccount, calendarStampAnswered: false).shouldAnnounceCalendarStamp)
            }
        }
    }

    func testHabitIntroductionWaitsForBothTrackingPathsAndRemembersDismissal() {
        withWhatsNewAccount { account in
            let ui = liveWhatsNewModel(account: account, calendarStampAnswered: false)
            XCTAssertFalse(ui.shouldIntroduceHabits)
            ui.quickLogHabitsAvailable = true
            ui.privateReflectionsAvailable = true
            XCTAssertFalse(ui.shouldIntroduceHabits, "Stamps have priority")
            ui.answerCalendarStampPrompt()
            XCTAssertTrue(ui.shouldIntroduceHabits)
            XCTAssertFalse(ui.shouldAnnounceExtras)
            ui.quickLogHabitsAvailable = false
            XCTAssertFalse(ui.shouldIntroduceHabits)
            ui.quickLogHabitsAvailable = true
            ui.privateReflectionsAvailable = false
            XCTAssertFalse(ui.shouldIntroduceHabits)
            ui.privateReflectionsAvailable = true
            ui.setTab(.training)
            XCTAssertFalse(ui.shouldIntroduceHabits)
            ui.setTab(.activity)
            ui.noteAnnouncementShown()
            ui.finishHabitIntroduction(showStats: false)
            XCTAssertEqual(ui.tab, .activity)
            XCTAssertNil(ui.badHabitStatsRequest)
            let reopened = liveWhatsNewModel(account: account)
            reopened.quickLogHabitsAvailable = true
            reopened.privateReflectionsAvailable = true
            XCTAssertFalse(reopened.shouldIntroduceHabits)
            withWhatsNewAccount { otherAccount in
                let other = liveWhatsNewModel(account: otherAccount)
                other.quickLogHabitsAvailable = true
                other.privateReflectionsAvailable = true
                XCTAssertTrue(other.shouldIntroduceHabits)
            }
        }
    }

    func testFinishingHabitIntroductionOpensStatsWithoutSavingSampleData() {
        let ui = AppModel(live: false)
        ui.run(.habitIntroduction)
        XCTAssertTrue(ui.shouldIntroduceHabits)
        let originalLogs = ui.quickLogs
        let originalHabits = ui.badHabits
        ui.finishHabitIntroduction(showStats: true)
        XCTAssertEqual(ui.tab, .profile)
        XCTAssertNotNil(ui.badHabitStatsRequest)
        XCTAssertEqual(ui.quickLogs, originalLogs)
        XCTAssertEqual(ui.badHabits, originalHabits)
        XCTAssertTrue(ui.privateReflections.isEmpty)
    }

    func testCalendarStampIntroductionTakesPriorityWithoutStackingAnnouncements() {
        withWhatsNewAccount { account in
            let ui = liveWhatsNewModel(account: account, calendarStampAnswered: false)
            XCTAssertTrue(ui.shouldAnnounceCalendarStamp)
            XCTAssertFalse(ui.shouldAnnounceExtras)
            XCTAssertFalse(ui.shouldAnnounceWidget)
            ui.answerExtrasPrompt()
            XCTAssertFalse(ui.shouldAnnounceWidget, "Calendar stamps also precede an otherwise eligible widget introduction")
            ui.me.monkey = nil
            XCTAssertFalse(ui.shouldAskForMonkey)
            ui.noteAnnouncementShown()
            ui.answerCalendarStampPrompt()
            XCTAssertFalse(ui.shouldAnnounceCalendarStamp)
            XCTAssertFalse(ui.shouldAskForMonkey, "Never follow a calendar introduction with another sheet")

            let nextLaunch = liveWhatsNewModel(account: account, calendarStampAnswered: false)
            XCTAssertTrue(nextLaunch.shouldAnnounceWidget, "Older introductions are still available on a later launch")
        }
    }

    func testCalendarStampIntroductionWaitsForActivityAndProfile() {
        withWhatsNewAccount { account in
            let ui = liveWhatsNewModel(account: account, calendarStampAnswered: false)
            ui.quickTrainingLogBackendAvailable = false
            XCTAssertTrue(ui.shouldAnnounceCalendarStamp, "Profile stamps do not depend on quick logging")
            ui.quickTrainingLogBackendAvailable = true
            ui.setTab(.goals)
            XCTAssertFalse(ui.shouldAnnounceCalendarStamp)
            ui.setTab(.activity)
            ui.go(.notifications())
            XCTAssertFalse(ui.shouldAnnounceCalendarStamp)
            ui.back()
            ui.onboardingRollCall = true
            XCTAssertFalse(ui.shouldAnnounceCalendarStamp)
            ui.onboardingRollCall = false
            ui.editingMonkey = true
            XCTAssertFalse(ui.shouldAnnounceCalendarStamp)
            ui.editingMonkey = false
            ui.widgetPromptVisible = true
            XCTAssertFalse(ui.shouldAnnounceCalendarStamp)
            ui.widgetPromptVisible = false
            ui.widgetQuickLogRequest = UUID()
            XCTAssertFalse(ui.shouldAnnounceCalendarStamp, "Do not interrupt a widget's quick-log action")
            ui.widgetQuickLogRequest = nil
            XCTAssertTrue(ui.shouldAnnounceCalendarStamp)
            ui.me.name = ""
            XCTAssertFalse(ui.shouldAnnounceCalendarStamp)
            ui.me.name = "Alex"
            ui.isSignedIn = false
            XCTAssertFalse(ui.shouldAnnounceCalendarStamp)
        }
    }

    func testCalendarStampIntroductionDoesNotRepeatAfterOnboarding() {
        withWhatsNewAccount { account in
            let setup = liveWhatsNewModel(account: account, settingUp: true, calendarStampAnswered: false)
            XCTAssertFalse(setup.shouldAnnounceCalendarStamp)
            setup.onboardingRollCall = true
            setup.finishProfileOnboarding()
            XCTAssertFalse(setup.shouldAnnounceCalendarStamp, "Onboarding already introduced stamps")
            XCTAssertTrue(setup.calendarStampPromptAnswered)
            XCTAssertFalse(liveWhatsNewModel(account: account, calendarStampAnswered: false).shouldAnnounceCalendarStamp)
        }
    }

    func testOnboardingMonkeyStampPreviewAndDestinationInUIKitHost() async throws {
        let account = "onboarding-stamp-host-\(UUID().uuidString)"
        defer {
            for prefix in ["widgetPrompt", "profileStampPrompt.v1", "extrasPrompt.v2", "badHabitIntroduction.v1"] {
                UserDefaults.standard.removeObject(forKey: "matmonkeys.\(prefix).\(account)")
            }
        }
        let ui = liveWhatsNewModel(account: account, settingUp: true, calendarStampAnswered: false)
        ui.me.monkey = MMMonkeyLook(mood: .happy, head: .earguards, eyes: .specs)
        ui.onboardingRollCall = true
        ui.beginOnboardingIntroductions()
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previousKeyWindow = scene.windows.first(where: \.isKeyWindow)
        let host = UIHostingController(rootView: MMAppShell().environment(ui).environment(\.scenePhase, .inactive))
        let window = UIWindow(windowScene: scene)
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer {
            host.dismiss(animated: false)
            window.isHidden = true
            window.rootViewController = nil
            previousKeyWindow?.makeKey()
        }
        let widgetDeadline = Date().addingTimeInterval(5)
        while host.presentedViewController == nil || host.presentedViewController?.isBeingPresented == true,
              Date() < widgetDeadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertNotNil(host.presentedViewController, "Widget setup appears directly after profile setup")
        try await Task.sleep(for: .milliseconds(500))
        // Follow both swipe dismissals through the real sheet presenter.
        ui.onboardingIntroductionVisible = false
        let habitDeadline = Date().addingTimeInterval(5)
        while (ui.onboardingIntroduction != .habits || !ui.onboardingIntroductionVisible
               || host.presentedViewController == nil || host.presentedViewController?.isBeingPresented == true), Date() < habitDeadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertEqual(ui.onboardingIntroduction, .habits)
        ui.onboardingIntroductionVisible = false
        let stampDeadline = Date().addingTimeInterval(5)
        while (ui.onboardingIntroduction != .stamps || !ui.onboardingIntroductionVisible
               || host.presentedViewController == nil), Date() < stampDeadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertEqual(ui.onboardingIntroduction, .stamps)
        XCTAssertTrue(ui.onboardingIntroductionVisible)
        XCTAssertTrue(ui.onboardingRollCall)
        XCTAssertTrue(ui.widgetPromptAnswered)
        XCTAssertFalse(ui.calendarStampPromptAnswered)
        try await Task.sleep(for: .seconds(1))
        let preview = XCTAttachment(image: UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        })
        preview.name = "First-time onboarding monkey stamps"
        preview.lifetime = .keepAlways
        add(preview)

        XCTAssertFalse(ui.dismissOnboardingIntroduction(showStamps: true))
        let destinationDeadline = Date().addingTimeInterval(5)
        while (host.presentedViewController != nil || ui.profileActivityRequest != nil), Date() < destinationDeadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertFalse(ui.onboardingRollCall)
        XCTAssertTrue(ui.calendarStampPromptAnswered)
        XCTAssertEqual(ui.tab, .profile)
        XCTAssertNil(ui.profileActivityRequest)
        XCTAssertTrue(ui.posts.isEmpty)
        XCTAssertTrue(ui.quickLogs.isEmpty)
        let destination = XCTAttachment(image: UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        })
        destination.name = "Onboarding See my stamps opens Stats Activity"
        destination.lifetime = .keepAlways
        add(destination)
    }

    func testOnboardingWidgetsContinueToStampsBeforeFinishingSetup() {
        withWhatsNewAccount { account in
            let ui = liveWhatsNewModel(account: account, settingUp: true, calendarStampAnswered: false)
            ui.onboardingRollCall = true
            ui.beginOnboardingIntroductions()
            XCTAssertEqual(ui.onboardingIntroduction, .widgets)
            XCTAssertTrue(ui.onboardingIntroductionVisible)
            ui.continueOnboardingAfterWidgets()
            XCTAssertTrue(ui.widgetPromptAnswered)
            XCTAssertEqual(ui.onboardingIntroduction, .habits)
            ui.continueOnboardingAfterHabits()
            XCTAssertTrue(ui.habitIntroductionAnswered)
            XCTAssertTrue(ui.badHabits.isEmpty)
            XCTAssertTrue(ui.quickLogs.isEmpty)
            XCTAssertEqual(ui.onboardingIntroduction, .stamps)
            ui.beginOnboardingIntroductions()
            XCTAssertEqual(ui.onboardingIntroduction, .stamps, "A repeated start cannot restart widget setup")
            XCTAssertTrue(ui.onboardingRollCall, "The stamp preview is still part of onboarding")
            XCTAssertFalse(ui.calendarStampPromptAnswered)
            XCTAssertFalse(ui.dismissOnboardingIntroduction(showStamps: true))
            XCTAssertFalse(ui.onboardingRollCall)
            XCTAssertFalse(ui.onboardingIntroductionVisible)
            XCTAssertTrue(ui.calendarStampPromptAnswered)
            XCTAssertEqual(ui.tab, .profile)
            XCTAssertNotNil(ui.profileActivityRequest)
            XCTAssertTrue(ui.quickLogs.isEmpty)
            let nextLaunch = liveWhatsNewModel(account: account, calendarStampAnswered: false)
            XCTAssertFalse(nextLaunch.shouldAnnounceCalendarStamp)
            XCTAssertFalse(nextLaunch.shouldAnnounceWidget)
            XCTAssertTrue(nextLaunch.habitIntroductionAnswered)
        }
    }

    func testSwipingWidgetSetupStillIntroducesStampsAndCanBeSkipped() {
        withWhatsNewAccount { account in
            let ui = liveWhatsNewModel(account: account, settingUp: true, calendarStampAnswered: false)
            ui.onboardingRollCall = true
            ui.beginOnboardingIntroductions()
            ui.onboardingIntroductionVisible = false
            XCTAssertTrue(ui.dismissOnboardingIntroduction(), "Re-present habits after the widget swipe settles")
            XCTAssertEqual(ui.onboardingIntroduction, .habits)
            ui.resumeOnboardingIntroduction(account: ui.quickLogAccount)
            ui.onboardingIntroductionVisible = false
            XCTAssertTrue(ui.dismissOnboardingIntroduction(), "Skipping habits still leads to stamps")
            XCTAssertTrue(ui.habitIntroductionAnswered)
            XCTAssertEqual(ui.onboardingIntroduction, .stamps)
            XCTAssertTrue(ui.onboardingRollCall)
            XCTAssertFalse(ui.calendarStampPromptAnswered)
            ui.resumeOnboardingIntroduction(account: ui.quickLogAccount)
            XCTAssertTrue(ui.onboardingIntroductionVisible)
            ui.onboardingIntroductionVisible = false
            XCTAssertFalse(ui.dismissOnboardingIntroduction())
            XCTAssertFalse(ui.onboardingRollCall)
            XCTAssertTrue(ui.calendarStampPromptAnswered)
            XCTAssertEqual(ui.tab, .activity, "Maybe later or a swipe finishes on Activity")
            XCTAssertNil(ui.profileActivityRequest)
        }
    }

    func testInterruptedWidgetSetupKeepsTheStampAnnouncementAsFallback() {
        withWhatsNewAccount { account in
            let ui = liveWhatsNewModel(account: account, settingUp: true, calendarStampAnswered: false)
            ui.onboardingRollCall = true
            ui.beginOnboardingIntroductions()
            ui.continueOnboardingAfterWidgets()
            let nextLaunch = liveWhatsNewModel(account: account, calendarStampAnswered: false)
            XCTAssertTrue(nextLaunch.widgetPromptAnswered)
            XCTAssertFalse(nextLaunch.calendarStampPromptAnswered)
            XCTAssertTrue(nextLaunch.shouldAnnounceCalendarStamp)
            ui.clearLiveData()
            ui.resumeOnboardingIntroduction(account: account)
            XCTAssertFalse(ui.onboardingIntroductionVisible, "A delayed sheet never returns after sign-out")
        }
    }

    func testShowActivityCalendarDoesNotCreateTrainingAndSignOutClearsRequest() {
        withWhatsNewAccount { account in
            let ui = liveWhatsNewModel(account: account, calendarStampAnswered: false)
            ui.setTab(.profile)
            ui.go(.friends)
            ui.widgetProfileSectionRequest = UUID()
            ui.showActivityCalendar()
            XCTAssertEqual(ui.tab, .profile)
            XCTAssertNil(ui.widgetProfileSectionRequest, "The stamp introduction takes precedence over an older widget request")
            XCTAssertTrue(ui.path.isEmpty)
            XCTAssertNotNil(ui.profileActivityRequest)
            XCTAssertTrue(ui.quickLogs.isEmpty, "Opening the calendar never records training")
            XCTAssertFalse(ui.calendarStampPromptAnswered, "Only dismissing the introduction marks it answered")
            ui.clearLiveData()
            XCTAssertNil(ui.profileActivityRequest)
            XCTAssertFalse(ui.calendarStampPromptVisible)
            XCTAssertFalse(ui.shouldAnnounceCalendarStamp)
        }
    }

    func testDelayedStampDismissalDoesNotOverrideManualTrainingTab() {
        withWhatsNewAccount { account in
            let ui = liveWhatsNewModel(account: account, calendarStampAnswered: false)
            ui.setTab(.training)

            // A sheet's onDismiss callback may arrive after the tab tap that dismissed
            // or raced it. The direct member choice must remain authoritative.
            ui.showActivityCalendar()

            XCTAssertEqual(ui.tab, .training)
            XCTAssertNil(ui.profileActivityRequest)
            XCTAssertTrue(ui.quickLogs.isEmpty)
        }
    }

    private func liveWhatsNewModel(account: String, settingUp: Bool = false, calendarStampAnswered: Bool = true) -> AppModel {
        let ui = AppModel(live: true)
        ui.isSignedIn = true
        ui.me.name = "Alex"
        ui.me.monkey = MMMonkeyLook(mood: .happy)
        ui.quickTrainingLogBackendAvailable = true
        ui.hasRhythmWidget = false
        ui.loadMonkeyPrompt(account: account, settingUp: settingUp)
        // Existing announcement tests isolate their feature from the phone invitation.
        ui.contactDiscovery = ContactDiscovery(phoneConfirmed: true, phoneHint: "1234", discoverable: true)
        ui.contactDiscoveryChecked = true
        // Existing announcement tests isolate the older flows; calendar tests opt in above.
        if calendarStampAnswered { ui.answerCalendarStampPrompt() }
        return ui
    }

    private func withWhatsNewAccount(_ body: (String) -> Void) {
        let account = "whats-new-test-\(UUID().uuidString)"
        defer {
            for prefix in ["monkeyPrompt", "extrasPrompt", "extrasPrompt.v2", "widgetPrompt", "calendarStampPrompt.v1", "profileStampPrompt.v1", "phoneDiscoveryPrompt.v1", "badHabitIntroduction.v1"] {
                UserDefaults.standard.removeObject(forKey: "matmonkeys.\(prefix).\(account)")
            }
        }
        body(account)
    }
}

final class TrainingCalendarTests: XCTestCase {
    @MainActor func testStampsMatchHomeEntriesInsteadOfCountingPosts() throws {
        let ui = AppModel(live: true)
        ui.quickTrainingLogBackendAvailable = true
        let day = TrainingCalendar.calendar.startOfDay(for: Date())
        let yesterday = try XCTUnwrap(TrainingCalendar.calendar.date(byAdding: .day, value: -1, to: day))
        let session = Session(id: "confirmed", title: "Rolls", day: "Tue", date: 10, month: "Nov", time: "12:00", gym: "Gym", organizer: "me",
                              people: [Attendee(id: "me", status: .going, attended: true)], startsAt: day)
        // The same session can occur in more than one local collection.
        ui.completedSessions = [session]
        ui.upcoming = [session]
        let post = Post(id: "shared", organizer: "me", title: "Rolls", gym: "Gym", date: "", ago: "",
                        participants: ["me"], caption: "", likes: [], extraLikes: 0, comments: [],
                        occurredAt: day, sessionID: session.id)
        let duplicate = Post(id: "duplicate", organizer: "me", title: "Rolls", gym: "Gym", date: "", ago: "",
                             participants: ["me"], caption: "", likes: [], extraLikes: 0, comments: [],
                             occurredAt: day, sessionID: session.id)
        let stale = Post(id: "stale", organizer: "me", title: "Old post", gym: "", date: "", ago: "",
                         participants: ["me"], caption: "", likes: [], extraLikes: 0, comments: [], occurredAt: day)
        ui.posts = [post, duplicate, stale]
        ui.quickLogs = [QuickLog(id: "today", loggedOn: TrainingCalendar.key(day), loggedAt: day, timezone: "UTC"),
                        QuickLog(id: "backdated", loggedOn: TrainingCalendar.key(yesterday), loggedAt: day, timezone: "Pacific/Kiritimati")]

        func count(_ date: Date) -> Int {
            ui.trainingStampHistory().items.filter { TrainingCalendar.calendar.isDate($0.day, inSameDayAs: date) }.count
        }
        XCTAssertEqual(ui.entryCount(day), 2)
        XCTAssertEqual(count(day), ui.entryCount(day), "Sharing and duplicate posts must not add stamps")
        XCTAssertEqual(count(yesterday), ui.entryCount(yesterday), "Backdated logs belong on the selected day")
        XCTAssertEqual(ui.trainingStampHistory().items.first { $0.post.sessionID == session.id }?.post.id, post.id)

        ui.posts = []
        XCTAssertEqual(count(day), 2, "Unshared attendance counts even when its post is absent")
        XCTAssertEqual(ui.trainingStampHistory().items.first { $0.post.sessionID == session.id }?.unsharedSessionID, session.id)
        ui.quickLogs.removeAll { $0.id == "today" }
        XCTAssertEqual(count(day), ui.entryCount(day), "Removal or Undo updates both views")
        ui.completedSessions = []
        ui.upcoming[0].people[0].attended = false
        XCTAssertEqual(count(day), 0, "An open plan is not a confirmed entry")
        ui.clearLiveData()
        XCTAssertTrue(ui.trainingStampHistory().items.isEmpty)
        ui.quickTrainingLogBackendAvailable = true
        ui.quickLogs = [QuickLog(id: "first", loggedOn: TrainingCalendar.key(day), loggedAt: day, timezone: "UTC"),
                        QuickLog(id: "second", loggedOn: TrainingCalendar.key(day), loggedAt: day, timezone: "UTC")]
        XCTAssertEqual(count(day), 2, "Quick-log-only days get the same ×2 stamp as Home")
        XCTAssertEqual(count(day), ui.entryCount(day))
    }

    @MainActor func testDaySheetClassificationAndCountsDaysNotEntries() {
        let ui = AppModel(live: true)
        let day = TrainingCalendar.calendar.startOfDay(for: Date())
        let key = TrainingCalendar.key(day)
        ui.quickLogs = [QuickLog(id: "a", loggedOn: key, loggedAt: day, timezone: "UTC"),
                        QuickLog(id: "b", loggedOn: key, loggedAt: day, timezone: "UTC")]
        XCTAssertEqual(ui.entryCount(day), 2)
        XCTAssertEqual(ui.trainedDays(TrainingCalendar.week(day)), 1)
        XCTAssertEqual(ui.trainingTap(day), .entries)
        XCTAssertEqual(ui.trainingTap(day, isActivity: true), .quickLog, "Filled dates without plans add directly from Activity")
        let plan = Session(id: "p", title: "No-gi", day: "Wed", date: 4, month: "Nov", time: "19:00", gym: "Gym", organizer: "me",
                           people: [Attendee(id: "me", status: .going)], startsAt: day)
        ui.upcoming = [plan]
        XCTAssertEqual(ui.trainingTap(day), .entries, "Planned days no longer open a chooser")
        XCTAssertEqual(ui.trainingTap(day, isActivity: true), .quickLog, "A planned Activity day logs like any other day")
        ui.quickLogs = []
        XCTAssertEqual(ui.entryCount(day), 0, "A plan is not an entry")
        XCTAssertEqual(ui.trainingTap(day, isActivity: true), .quickLog, "An empty planned day logs straight away")
        XCTAssertEqual(ui.trainedDays(TrainingCalendar.week(day)), 0, "Live rhythm dates come from the rhythm query")
        ui.rhythmSessionDates = [day]
        XCTAssertEqual(ui.trainedDays(TrainingCalendar.week(day)), 1, "A started plan counts as a trained day in the rhythm")
        ui.rhythmSessionDates = nil
        let future = TrainingCalendar.calendar.date(byAdding: .day, value: 1, to: day)!
        ui.upcoming[0].startsAt = future
        XCTAssertEqual(ui.trainingTap(future), .disabled, "A future plan cannot be logged")
        XCTAssertEqual(ui.trainingTap(future, isActivity: true), .disabled, "Future planned days cannot be logged early")
        XCTAssertEqual(ui.trainingTap(day), .quickLog)
        XCTAssertEqual(ui.trainingTap(day, isActivity: true), .quickLog)
        ui.upcoming = []
        XCTAssertEqual(ui.trainingTap(future, isActivity: true), .disabled, "Future dates without a plan stay disabled")
    }
    @MainActor func testTrainingCompletionCTAExcludesFutureGuestAndAlreadyLoggedSessions() async throws {
        let ui = AppModel(live: false), now = Date()
        let session = Session(id: "needs-log", title: "Past rolls", day: "Wed", date: 4, month: "Nov", time: "19:00", gym: "Gym", organizer: "me",
                              people: [Attendee(id: "me", status: .going), Attendee(id: "kenji", status: .going)], startsAt: now.addingTimeInterval(-60))
        ui.upcoming = [session]; ui.completedSessions = []; ui.drafts = []; ui.toComplete = nil
        ui.quickLogs = []; ui.sharedSessionIDs = []; ui.posts = []
        XCTAssertTrue(ui.canCompleteTraining(session, now: now))
        XCTAssertNil(ui.trainingCompletionStatus(session))

        await ui.addQuickLog(now)
        XCTAssertTrue(ui.canCompleteTraining(session, now: now), "A separate date-only quick log does not complete the plan")
        let marked = await ui.markTrainingDone(session)
        XCTAssertTrue(marked)
        XCTAssertTrue(ui.posts.isEmpty)
        XCTAssertFalse(ui.canCompleteTraining(session, now: now), "Attendance logged without a photo removes the completion CTA")
        XCTAssertEqual(ui.trainingCompletionStatus(session), .completed, "Attendance without a photo shows Completed")
        XCTAssertTrue(ui.canShareTrainingMemory(session, now: now), "Checked-in training still offers a memory without changing Completed")
        await ui.undoTrainingToast(try XCTUnwrap(ui.toast?.id))
        XCTAssertTrue(ui.canCompleteTraining(session, now: now), "Undo makes the unlogged session actionable again")
        XCTAssertNil(ui.trainingCompletionStatus(session))
        XCTAssertFalse(ui.canShareTrainingMemory(session, now: now), "An open plan uses Complete & Share instead")

        ui.upcoming[0].startsAt = now.addingTimeInterval(60)
        XCTAssertFalse(ui.canCompleteTraining(session, now: now), "Use the current schedule after an edit, even with a stale card")
        ui.upcoming = [session]
        ui.upcoming[0].organizer = "kenji"
        XCTAssertFalse(ui.canCompleteTraining(session, now: now), "Guests cannot share a host's session")
        ui.upcoming = [session]
        ui.upcoming[0].people[0].attended = true
        XCTAssertFalse(ui.canCompleteTraining(session, now: now), "A logged participant does not need another completion")
        XCTAssertEqual(ui.trainingCompletionStatus(session), .completed, "Use current attendance even with a stale card")

        let photos: [String?] = [nil, "sample-photo"]
        for photo in photos {
            ui.upcoming = [session]; ui.completedSessions = []; ui.sharedSessionIDs = []; ui.posts = []
            XCTAssertTrue(ui.canCompleteTraining(session, now: now))
            XCTAssertNotNil(ui.publish(session.id, photo: photo, caption: photo == nil ? "Good rounds" : "", people: session.going))
            XCTAssertFalse(ui.canCompleteTraining(session, now: now), "Photo and note-only posts both remove the CTA")
            XCTAssertEqual(ui.trainingCompletionStatus(session), .completed, "Photo and note-only posts both show Completed")
            ui.completedSessions = []; ui.upcoming = [session]
            XCTAssertFalse(ui.canCompleteTraining(session, now: now), "A published session stays logged even when completion history is not loaded")
            ui.posts = []
            XCTAssertEqual(ui.trainingCompletionStatus(session), .completed, "Completed status survives feed pagination or post removal")
            XCTAssertFalse(ui.canShareTrainingMemory(session, now: now), "Publication state, including note-only posts, survives feed pagination")
        }
    }

    @MainActor func testPastTrainingMemoryActionTracksUnpublishedMediaAndGuestContribution() async throws {
        let ui = AppModel(live: false), now = Date()
        let session = Session(id: "memory", title: "Past rolls", day: "Wed", date: 4, month: "Nov", time: "19:00", gym: "Gym", organizer: "me",
                              people: [Attendee(id: "me", status: .going, attended: true)], startsAt: now.addingTimeInterval(-60), photos: ["saved-photo"])
        ui.upcoming = []; ui.drafts = []; ui.toComplete = nil
        ui.completedSessions = [session]; ui.sharedSessionIDs = []; ui.posts = []
        XCTAssertTrue(ui.canShareTrainingMemory(session, now: now), "Saving a photo alone is not publishing a memory")
        XCTAssertNotNil(ui.publish(session.id, photo: "saved-photo", caption: "", people: session.going))
        XCTAssertFalse(ui.canShareTrainingMemory(session, now: now))
        XCTAssertEqual(ui.trainingCompletionStatus(session), .completed)

        var guestSession = session
        guestSession.organizer = "kenji"
        ui.completedSessions = [guestSession]
        XCTAssertFalse(ui.canShareTrainingMemory(guestSession, now: now), "A published session has no sharing prompt")
        ui.sharedSessionIDs = []
        XCTAssertTrue(ui.canShareTrainingMemory(guestSession, now: now))
        let posted = await ui.postParticipantPhoto(session.id, photo: "guest-photo", replacing: nil)
        XCTAssertTrue(posted)
        XCTAssertTrue(ui.canShareTrainingMemory(guestSession, now: now), "A saved contribution can still be reopened for replacement")
        XCTAssertEqual(ui.trainingCompletionStatus(guestSession), .completed)

        ui.completedSessions = [guestSession]
        ui.completedSessions[0].people[0].attended = false
        XCTAssertFalse(ui.canShareTrainingMemory(guestSession, now: now), "A guest must have checked in")
        for status in [RSVP.invited, .declined] {
            ui.completedSessions[0].people[0] = Attendee(id: "me", status: status, attended: true)
            XCTAssertFalse(ui.canShareTrainingMemory(guestSession, now: now))
        }
        ui.completedSessions = []; ui.upcoming = [session]
        ui.upcoming[0].startsAt = now.addingTimeInterval(60)
        ui.upcoming[0].people[0].attended = false
        ui.sharedSessionIDs = []
        XCTAssertFalse(ui.canShareTrainingMemory(session, now: now), "An edited future session has no past-memory action")
        ui.clearLiveData()
        XCTAssertFalse(ui.canShareTrainingMemory(session, now: now), "Account clearing removes stale card eligibility")
    }

    @MainActor func testTrainingCardSharingAndHabitCheckInResolveIndependently() async throws {
        let ui = AppModel(live: false), now = Date()
        let session = Session(id: "actions", title: "Past rolls", day: "Wed", date: 4, month: "Nov", time: "19:00", gym: "Gym", organizer: "me",
                              people: [Attendee(id: "me", status: .going, attended: true)], startsAt: now.addingTimeInterval(-60))
        ui.upcoming = []; ui.drafts = []; ui.toComplete = nil
        ui.completedSessions = [session]; ui.sharedSessionIDs = []; ui.posts = []
        ui.privateReflectionsAvailable = true; ui.privateReflections = []; ui.badHabits = []
        XCTAssertTrue(ui.canShareTrainingMemory(session, now: now))
        XCTAssertTrue(ui.canCheckInTraining(session, now: now))
        ui.sharedSessionIDs = [session.id]
        XCTAssertFalse(ui.canShareTrainingMemory(session, now: now))
        XCTAssertTrue(ui.canViewTrainingMemory(session, now: now))
        XCTAssertTrue(ui.canCheckInTraining(session, now: now), "Publishing does not resolve a private habit check-in")
        let noteSaved = await ui.savePrivateReflection(sessionID: session.id, note: "Private note only", outcomes: [:], newHabits: [])
        XCTAssertTrue(noteSaved)
        XCTAssertTrue(ui.canCheckInTraining(session, now: now), "A private note is not a habit outcome")
        let habit = BadHabit(id: "frames", title: "Late frames", createdAt: now)
        let checkedIn = await ui.savePrivateReflection(sessionID: session.id, note: "", outcomes: [habit.id: .caughtMyself], newHabits: [habit])
        XCTAssertTrue(checkedIn)
        XCTAssertTrue(ui.canCheckInTraining(session, now: now), "A saved check-in stays available for review and editing")
        XCTAssertFalse(try XCTUnwrap(ui.reflection(forSession: session.id)).checkIns.isEmpty)
        ui.sharedSessionIDs = []
        XCTAssertTrue(ui.canShareTrainingMemory(session, now: now), "A habit check-in does not publish a memory")
        ui.privateReflections = []
        ui.completedSessions[0].people[0].attended = false
        XCTAssertFalse(ui.canCheckInTraining(session, now: now), "Use current attendance even with a stale card")
        ui.completedSessions = [session]
        ui.privateReflectionsAvailable = false
        XCTAssertFalse(ui.canCheckInTraining(session, now: now))
    }

    @MainActor func testViewTrainingMemoryOpensCachedAndPaginatedPost() async throws {
        let ui = AppModel(live: false), now = Date()
        let session = Session(id: "memory-session", title: "Past rolls", day: "Wed", date: 4, month: "Nov", time: "19:00", gym: "Gym", organizer: "me",
                              people: [Attendee(id: "me", status: .going, attended: true)], startsAt: now.addingTimeInterval(-60))
        ui.upcoming = []; ui.drafts = []; ui.toComplete = nil; ui.posts = []
        ui.completedSessions = [session]; ui.sharedSessionIDs = []
        XCTAssertFalse(ui.canViewTrainingMemory(session, now: now))
        _ = try XCTUnwrap(ui.publish(session.id, photo: nil, caption: "Good rounds", people: ["me"]))
        let post = try XCTUnwrap(ui.posts.first)
        XCTAssertTrue(ui.canViewTrainingMemory(session, now: now))
        await ui.openTrainingMemory(session)
        XCTAssertEqual(ui.path.last, .post(id: post.id))
        ui.path = []; ui.posts = []
        let runtime = TrainingRuntimeStub()
        runtime.memoryLookup = { id in XCTAssertEqual(id, session.id); return post.id }
        ui.runtime = runtime
        await ui.openTrainingMemory(session)
        XCTAssertEqual(ui.path.last, .post(id: post.id), "View memory resolves posts outside the current feed")
        ui.path = []
        runtime.memoryLookup = { _ in nil }
        await ui.openTrainingMemory(session)
        XCTAssertTrue(ui.path.isEmpty)
        XCTAssertEqual(ui.toast?.message, "Couldn't open the memory. Try again.")
    }

    @MainActor func testViewTrainingMemoryDoesNotNavigateAfterAccountClearing() async {
        let ui = AppModel(live: false), now = Date(), runtime = TrainingRuntimeStub()
        let session = Session(id: "memory-session", title: "Past rolls", day: "Wed", date: 4, month: "Nov", time: "19:00", gym: "Gym", organizer: "me",
                              people: [Attendee(id: "me", status: .going, attended: true)], startsAt: now.addingTimeInterval(-60))
        ui.upcoming = []; ui.drafts = []; ui.toComplete = nil; ui.posts = []
        ui.completedSessions = [session]; ui.sharedSessionIDs = [session.id]; ui.runtime = runtime
        let started = expectation(description: "Post lookup started")
        var pending: CheckedContinuation<String?, Never>?
        runtime.memoryLookup = { _ in
            started.fulfill()
            return await withCheckedContinuation { pending = $0 }
        }
        let lookup = Task { await ui.openTrainingMemory(session) }
        await fulfillment(of: [started], timeout: 1)
        ui.clearLiveData()
        pending?.resume(returning: "old-account-post")
        await lookup.value
        XCTAssertTrue(ui.path.isEmpty)
    }

    @MainActor func testPastCardRetirementKeepsRhythmAndSessionHistory() throws {
        let ui = AppModel(live: false), now = Date()
        let session = Session(id: "retired", title: "Older rolls", day: "Mon", date: 1, month: "Dec", time: "19:00", gym: "Gym", organizer: "me",
                              people: [Attendee(id: "me", status: .going, attended: true)], startsAt: now.addingTimeInterval(-3 * 86_400))
        ui.upcoming = []; ui.drafts = []; ui.toComplete = nil
        ui.completedSessions = [session]; ui.sharedSessionIDs = []; ui.privateReflections = []
        XCTAssertTrue(ui.isRetiredTrainingCard(session, now: now))
        XCTAssertFalse(ui.isRetiredTrainingCard(session, now: now.addingTimeInterval(-1)), "Keep the card until the full 72-hour window passes")
        XCTAssertEqual(ui.trainingSessions(past: true, relativeTo: now).map(\.id), [session.id], "Retirement never filters underlying training history")
        XCTAssertNotNil(ui.findSession(session.id))
        XCTAssertTrue(ui.calendarSessions.contains { $0.id == session.id }, "Rhythm retains the session")
        ui.sharedSessionIDs = [session.id]
        XCTAssertFalse(ui.isRetiredTrainingCard(session, now: now), "Published memories keep their card")
        ui.sharedSessionIDs = []
        ui.privateReflections = [PrivateReflection(id: "check", sessionID: session.id, note: "", updatedAt: now,
                                                  checkIns: [BadHabitCheckIn(id: "outcome", habitID: "habit", sessionID: session.id, outcome: .didAgain, createdAt: now)])]
        XCTAssertFalse(ui.isRetiredTrainingCard(session, now: now), "A habit outcome keeps the card even without a memory")
        ui.privateReflections[0].checkIns = []
        ui.privateReflections[0].note = "Private note"
        XCTAssertTrue(ui.isRetiredTrainingCard(session, now: now), "A note alone is not a habit check-in")
    }

    func testMergeWindowIncludesExactlyThreeHoursAndRequiresSameLocalDay() {
        let day = TrainingCalendar.calendar.startOfDay(for: Date())
        let start = day.addingTimeInterval(12 * 3600)
        let s = Session(id: "p", title: "No-gi", day: "Wed", date: 4, month: "Nov", time: "12:00", gym: "Gym", organizer: "me", people: [], startsAt: start)
        var log = QuickLog(id: "a", loggedOn: TrainingCalendar.key(start), loggedAt: start.addingTimeInterval(-10800), timezone: TimeZone.current.identifier)
        XCTAssertTrue(TrainingCalendar.matches(log, session: s))
        log.loggedAt = start.addingTimeInterval(10801)
        XCTAssertFalse(TrainingCalendar.matches(log, session: s))
        log.loggedAt = start; log.loggedOn = "1999-01-01"
        XCTAssertFalse(TrainingCalendar.matches(log, session: s))
    }
    @MainActor func testHostCompletionAndUndoAffectJoinedParticipantsOnly() async {
        let ui = AppModel(live: false)
        let now = Date()
        let s = Session(id: "host", title: "No-gi", day: "Wed", date: 4, month: "Nov", time: "19:00", gym: "Gym", organizer: "me",
                        people: [Attendee(id: "me", status: .going), Attendee(id: "kenji", status: .going), Attendee(id: "sarah", status: .invited)], startsAt: now)
        ui.upcoming = [s]; ui.completedSessions = []; ui.quickLogs = []; ui.posts = []; ui.toComplete = nil; ui.drafts = []
        await ui.markTrainingDone(s)
        XCTAssertEqual(ui.daySessions(now).count, 1)
        XCTAssertEqual(ui.completedSessions.first?.people.filter(\.attended).map(\.id), ["me", "kenji"])
        XCTAssertTrue(ui.posts.isEmpty)
        XCTAssertEqual(ui.toast?.message, "Marked done for you and Kenji")
        await ui.trainingUndo?()
        XCTAssertTrue(ui.completedSessions.isEmpty)
        XCTAssertEqual(ui.upcoming.first, s)
    }
    @MainActor func testGuestCompletionHasNoSharePromptAndCannotPublish() async {
        let ui = AppModel(live: false)
        let s = Session(id: "guest", title: "No-gi", day: "Wed", date: 4, month: "Nov", time: "19:00", gym: "Gym", organizer: "kenji",
                        people: [Attendee(id: "me", status: .going), Attendee(id: "kenji", status: .going)], startsAt: Date())
        ui.upcoming = [s]; ui.completedSessions = []; ui.posts = []
        await ui.markTrainingDone(s)
        XCTAssertEqual(ui.upcoming.first?.people.filter(\.attended).map(\.id), ["me"])
        XCTAssertTrue(ui.completedSessions.isEmpty, "Guest attendance never completes the host plan")
        XCTAssertNil(ui.publish(s.id, photo: "photo", caption: "", people: s.going))
        await ui.trainingUndo?()
        XCTAssertEqual(ui.upcoming.first, s)
    }
}

extension TrainingCalendarTests {
    @MainActor func testUndeployedBackendNeverReceivesQuickLogWrites() async {
        let ui = AppModel(live: true), runtime = TrainingRuntimeStub()
        ui.runtime = runtime
        var requests = 0
        runtime.command = { _, _ in requests += 1; return true }
        let plan = Session(id: "pending", title: "Past rolls", day: "Wed", date: 4, month: "Nov", time: "19:00", gym: "Gym", organizer: "me",
                           people: [Attendee(id: "me", status: .going)], startsAt: Date().addingTimeInterval(-60))
        ui.upcoming = [plan]
        XCTAssertFalse(ui.quickTrainingLogEnabled)
        let logged = await ui.addQuickLog(Date())
        let deleted = await ui.deleteQuickLog("missing")
        let marked = await ui.markTrainingDone(plan)
        XCTAssertFalse(logged)
        XCTAssertFalse(deleted)
        XCTAssertFalse(marked)
        XCTAssertEqual(requests, 0)
        XCTAssertTrue(ui.quickLogs.isEmpty)
        XCTAssertNil(ui.toast)
        ui.quickTrainingLogBackendAvailable = true
        XCTAssertTrue(ui.quickTrainingLogEnabled)
        ui.clearLiveData()
        XCTAssertFalse(ui.quickTrainingLogEnabled, "Account clearing also disables the deferred backend feature")
    }

    @MainActor func testQuickLogUndoNeverCreatesSessionOrPost() async {
        let ui = AppModel(live: false)
        ui.quickLogs = []; ui.upcoming = []; ui.completedSessions = []; ui.posts = []; ui.drafts = []; ui.toComplete = nil
        let day = TrainingCalendar.calendar.startOfDay(for: Date())
        await ui.addQuickLog(day)
        XCTAssertEqual(ui.entryCount(day), 1)
        XCTAssertTrue(ui.trainingSessions(past: true).isEmpty)
        XCTAssertTrue(ui.trainingSessions(past: false).isEmpty)
        XCTAssertTrue(ui.posts.isEmpty)
        let toastID = ui.toast!.id
        await ui.undoTrainingToast(toastID)
        XCTAssertEqual(ui.entryCount(day), 0)
        XCTAssertNil(ui.toast)
        XCTAssertNil(ui.trainingUndo)
    }
    @MainActor func testLiveHistorySurvivesSchedulePaginationAndAccountClearing() throws {
        let model = SocialAppModel(); model.userID = "owner"
        model.snapshot.profiles = [SocialRow(values: ["id": .string("owner"), "name": .string("Alex")])]
        model.snapshot.training_days = try JSONDecoder().decode([SocialRow].self, from: Data(#"""
        [{"day":"2026-11-04","quick_log_count":0,"sessions":[{"id":"older","organizer":"owner","title":"Older rolls","starts_at":"2026-11-04T12:00:00Z","venue":"Gym","status":"completed"}]}]
        """#.utf8))
        model.snapshot.participants = try JSONDecoder().decode([SocialRow].self, from: Data(#"""
        [{"session_id":"older","user_id":"owner","rsvp":"going","attended":true}]
        """#.utf8))
        model.snapshot.shared_session_ids = ["older"]
        let ui = AppModel(live: true)
        let runtime = LiveMatMindRuntime(model: model, ui: ui)
        runtime.sync()
        let start = try XCTUnwrap(ui.findSession("older")?.startsAt)
        XCTAssertEqual(ui.entryCount(start), 1, "History must not depend on the schedule's 100-session page")
        XCTAssertFalse(ui.quickTrainingLogEnabled, "A partial snapshot does not enable undeployed operations")
        model.snapshot.quick_logs = []; model.snapshot.log_matches = []
        runtime.sync()
        XCTAssertTrue(ui.quickTrainingLogEnabled, "Only a complete backend feature snapshot enables live quick logging")
        XCTAssertFalse(ui.canCompleteTraining(try XCTUnwrap(ui.findSession("older"))), "Previously shared sessions must not get a completion CTA after feed pagination or post deletion")
        ui.clearLiveData()
        XCTAssertTrue(ui.calendarSessions.isEmpty)
        XCTAssertTrue(ui.quickLogs.isEmpty)
        XCTAssertTrue(ui.sharedSessionIDs.isEmpty)
        XCTAssertNil(ui.trainingUndo)
    }
}

#if DEBUG
extension TrainingCalendarTests {
    @MainActor func testPreviewIncludesCompletedUnsharedPlanAndQuickLogs() throws {
        let ui = AppModel.uiReviewPreview()
        XCTAssertFalse(ui.quickLogs.isEmpty)
        let completed = try XCTUnwrap(ui.completedSessions.first)
        XCTAssertFalse(ui.canCompleteTraining(completed), "A session already logged without a photo must not get a completion CTA")
        XCTAssertFalse(ui.openPlans(Date()).isEmpty, "Today keeps a planned session for the calendar badge")
    }
}
#endif

@MainActor
private final class TrainingRuntimeStub: AppRuntime, QuickLogDayRuntime {
    var daySave: @MainActor (QuickLogDayWrite) async -> QuickLogDaySave = { _ in .rejected }
    func saveQuickLogDay(_ write: QuickLogDayWrite, owner: String) async -> QuickLogDaySave {
        await daySave(write)
    }
    var memoryLookup: @MainActor (String) async -> String? = { _ in nil }
    func trainingMemoryPostID(_ sessionID: String) async -> String? { await memoryLookup(sessionID) }
    var busy = false
    var command: @MainActor (String, [String: Any]) async -> Bool = { _, _ in false }
    func perform(_ operation: String, _ payload: [String: Any]) async -> Bool { await command(operation, payload) }
    func setLike(_ postID: String, liked: Bool) { Task { _ = await command("set_like", ["post_id": postID, "liked": liked]) } }
    func authenticate() async {}
    func signOut() async {}
    func partners(of personID: String) async -> [Person]? { nil }
    func searchUsernames(_ query: String) async throws -> [Person] { [] }
    func enableNotifications() async -> String? { nil }
    func create(_ draft: SessionDraft, key: UUID) async -> String? { nil }
    func saveSessionPhoto(_ sessionID: String, photo: String) async -> Bool { false }
    func postParticipantPhoto(_ sessionID: String, photo: String, comment: String, replacing: String?) async -> Bool { false }
    func removeParticipantPhoto(_ sessionID: String, photoID: String) async -> Bool { false }
    func publish(_ sessionID: String, photo: String?, caption: String, people: [String]) async -> PublishResult? { nil }
    func saveAvatar(_ jpeg: Data) async -> Bool { false }
    func friendCode() async -> String? { nil }
    func connect(_ value: String) async -> String? { nil }
    func sessionInvitationURL(_ sessionID: String) async -> URL? { nil }
    func copySessionLink(_ sessionID: String) async {}
    var focusSave: @MainActor (String, [TrainingFocus]) async -> Bool = { _, _ in false }
    func saveFocus(_ sessionID: String, _ items: [TrainingFocus]) async -> Bool { await focusSave(sessionID, items) }
    func editSession(_ sessionID: String, title: String, startsAt: Date, gym: String, note: String, focusItems: [TrainingFocus], addedGuests: [String], removedGuests: [String]) async -> Bool { false }
    var publishNote: @MainActor (MatGoal) async -> String? = { _ in nil }
    func publishGoal(_ goal: MatGoal) async -> String? { await publishNote(goal) }
    func copyGoalLink(_ sharedID: String) async -> Bool { false }
    func scannerView(found: @escaping (String) -> Void) -> AnyView { AnyView(EmptyView()) }
    func exportView() -> AnyView { AnyView(EmptyView()) }
}

final class TechniqueTrendTests: XCTestCase {
    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return value
    }

    private func date(_ day: String, calendar: Calendar? = nil) -> Date {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar ?? self.calendar
        formatter.timeZone = (calendar ?? self.calendar).timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.date(from: day + " 12:00")!
    }

    private func log(_ id: String, _ day: String) -> QuickLog {
        QuickLog(id: id, loggedOn: day, loggedAt: date(day), timezone: calendar.timeZone.identifier)
    }

    func testTechniqueDisclosureStartsCollapsedAndKeepsOnlyOneChartOpen() {
        var disclosure = TechniqueTrendDisclosure()

        XCTAssertNil(disclosure.expandedID)
        XCTAssertFalse(disclosure.isExpanded("ankle-lock"))

        disclosure.toggle("ankle-lock")
        XCTAssertTrue(disclosure.isExpanded("ankle-lock"))

        disclosure.toggle("arm-drag")
        XCTAssertFalse(disclosure.isExpanded("ankle-lock"))
        XCTAssertTrue(disclosure.isExpanded("arm-drag"))

        disclosure.toggle("arm-drag")
        XCTAssertNil(disclosure.expandedID)
    }

    func testFirstLogCreatesOnlyItsTechniqueAndNoDefaults() throws {
        let entry = log("a", "2026-11-05")
        let history = TechniqueTrendHistory(logs: [entry], hitsByID: ["a": [QuickLogHit(id: "heel-hook", name: "Heel hook", count: 2)]],
                                            now: date("2026-11-05"), calendar: calendar)
        let trend = try XCTUnwrap(history.trends.first)
        XCTAssertEqual(history.trends.count, 1)
        XCTAssertEqual(history.currentDayIndex, 3)
        XCTAssertEqual(trend.thisWeek, [0, 0, 0, 2, 0, 0, 0])
        XCTAssertEqual(trend.thisWeekTotal, 2)
        XCTAssertEqual(trend.lastWeekTotal, 0)
    }

    func testMultipleLogsSumByDayAndComparePreviousMondayThroughSunday() throws {
        let logs = [log("a", "2026-10-26"), log("b", "2026-11-01"), log("c", "2026-11-02"), log("d", "2026-11-02"), log("e", "2026-11-05")]
        let counts = ["a": 4, "b": 7, "c": 2, "d": 3, "e": 1]
        let hits = counts.mapValues { [QuickLogHit(id: "armbar", name: "Armbar", count: $0)] }
        let history = TechniqueTrendHistory(logs: logs, hitsByID: hits, now: date("2026-11-05"), calendar: calendar)
        let trend = try XCTUnwrap(history.trends.first)
        XCTAssertEqual(trend.lastWeek, [4, 0, 0, 0, 0, 0, 7])
        XCTAssertEqual(trend.thisWeek, [5, 0, 0, 1, 0, 0, 0])
        XCTAssertEqual(trend.thisWeekTotal, 6)
        XCTAssertEqual(trend.lastWeekTotal, 11)
    }

    func testMonthlyBucketsUseCalendarDaysAndKeepUnequalMonthLengths() throws {
        let logs = [log("old", "2026-09-30"), log("a", "2026-10-01"), log("b", "2026-10-31"),
                    log("c", "2026-11-01"), log("d", "2026-11-01"), log("today", "2026-11-05"),
                    log("future", "2026-11-06")]
        let counts = ["old": 99, "a": 2, "b": 4, "c": 3, "d": 5, "today": 1, "future": 99]
        let hits = counts.mapValues { [QuickLogHit(id: "armbar", name: "Armbar", count: $0)] }
        let history = TechniqueTrendHistory(logs: logs + [logs[3]], hitsByID: hits,
                                            now: date("2026-11-05"), calendar: calendar)
        let trend = try XCTUnwrap(history.trends.first)
        XCTAssertEqual(history.currentMonthDayIndex, 4)
        XCTAssertEqual(trend.thisMonth.count, 30)
        XCTAssertEqual(trend.lastMonth.count, 31)
        XCTAssertEqual(trend.thisMonth[0], 8)
        XCTAssertEqual(trend.thisMonth[4], 1)
        XCTAssertEqual(trend.thisMonthTotal, 9)
        XCTAssertEqual(trend.lastMonth[0], 2)
        XCTAssertEqual(trend.lastMonth[30], 4)
        XCTAssertEqual(trend.lastMonthTotal, 6)
    }

    func testMonthlyRolloverHandlesLeapFebruaryAndMarchDST() throws {
        let logs = [log("jan", "2024-01-31"), log("feb", "2024-02-29"), log("mar", "2024-03-10")]
        let hits = ["jan": 2, "feb": 3, "mar": 4].mapValues {
            [QuickLogHit(id: "armbar", name: "Armbar", count: $0)]
        }
        let february = TechniqueTrendHistory(logs: logs, hitsByID: hits,
                                             now: date("2024-02-29"), calendar: calendar)
        XCTAssertEqual(february.trends.first?.thisMonth.count, 29)
        XCTAssertEqual(february.trends.first?.thisMonth[28], 3)
        XCTAssertEqual(february.trends.first?.lastMonth[30], 2)
        let march = TechniqueTrendHistory(logs: logs, hitsByID: hits,
                                          now: date("2024-03-10"), calendar: calendar)
        XCTAssertEqual(march.currentMonthDayIndex, 9)
        XCTAssertEqual(march.trends.first?.lastMonth.count, 29)
        XCTAssertEqual(march.trends.first?.lastMonthTotal, 3)
        XCTAssertEqual(march.trends.first?.thisMonth[9], 4)
        XCTAssertEqual(march.trends.first?.thisMonthTotal, 4)
    }

    func testMonthlyRolloverMovesDecemberIntoPreviousMonthOnJanuaryFirst() throws {
        let logs = [log("dec", "2025-12-31"), log("jan", "2026-01-01")]
        let hits = ["dec": 5, "jan": 2].mapValues {
            [QuickLogHit(id: "armbar", name: "Armbar", count: $0)]
        }
        let history = TechniqueTrendHistory(logs: logs, hitsByID: hits,
                                            now: date("2026-01-01"), calendar: calendar)
        let trend = try XCTUnwrap(history.trends.first)
        XCTAssertEqual(history.currentMonthDayIndex, 0)
        XCTAssertEqual(trend.thisMonth[0], 2)
        XCTAssertEqual(trend.thisMonthTotal, 2)
        XCTAssertEqual(trend.lastMonth[30], 5)
        XCTAssertEqual(trend.lastMonthTotal, 5)
    }

    func testDeletedLogsAndUnloggedPresetsDoNotCreateCharts() {
        let orphaned = ["removed": [QuickLogHit(id: "heel-hook", name: "Heel hook", count: 4)]]
        let history = TechniqueTrendHistory(logs: [log("date-only", "2026-11-05")], hitsByID: orphaned,
                                            now: date("2026-11-05"), calendar: calendar)
        XCTAssertTrue(history.trends.isEmpty)
    }

    func testReaddedTechniqueUsesItsSavedNameAcrossIDsAndNeverCountsALogTwice() throws {
        let old = log("old", "2026-10-27"), recent = log("new", "2026-11-05")
        let history = TechniqueTrendHistory(logs: [old, recent, recent], hitsByID: [
            "old": [QuickLogHit(id: "old-id", name: " armbar ", count: 4)],
            "new": [QuickLogHit(id: "new-id", name: "Armbar", count: 2)]
        ], now: date("2026-11-05"), calendar: calendar)
        XCTAssertEqual(history.trends.count, 1)
        let trend = try XCTUnwrap(history.trends.first)
        XCTAssertEqual(trend.name, "Armbar")
        XCTAssertEqual(trend.lastWeekTotal, 4)
        XCTAssertEqual(trend.thisWeekTotal, 2)
    }

    func testFutureInvalidAndNonpositiveRecordsCannotCreateOrDistortAChart() {
        var invalid = log("invalid", "2026-11-05")
        invalid.loggedOn = "not-a-day"
        let logs = [invalid, log("future", "2026-11-06"), log("zero", "2026-11-05")]
        let positive = [QuickLogHit(id: "heel-hook", name: "Heel hook", count: 5)]
        let history = TechniqueTrendHistory(logs: logs, hitsByID: ["invalid": positive, "future": positive, "zero": [
            QuickLogHit(id: "a", name: "Armbar", count: 0), QuickLogHit(id: "b", name: "Back take", count: -1), QuickLogHit(id: "c", name: " ", count: 3)
        ]], now: date("2026-11-05"), calendar: calendar)
        XCTAssertTrue(history.trends.isEmpty)
    }

    func testTechniqueWithOnlyOlderHistoryKeepsItsChartWithoutFabricatingRecentReps() throws {
        let history = TechniqueTrendHistory(logs: [log("old", "2026-09-01")], hitsByID: [
            "old": [QuickLogHit(id: "triangle", name: "Triangle", count: 8)]
        ], now: date("2026-11-05"), calendar: calendar)
        let trend = try XCTUnwrap(history.trends.first)
        XCTAssertEqual(trend.name, "Triangle")
        XCTAssertEqual(trend.thisWeekTotal, 0)
        XCTAssertEqual(trend.lastWeekTotal, 0)
    }

    func testMondayStartsFreshAndMovesSundayIntoLastWeekAcrossDST() throws {
        let hits = ["sunday": [QuickLogHit(id: "armbar", name: "Armbar", count: 3)]]
        let logs = [log("sunday", "2026-11-01")]
        let sunday = TechniqueTrendHistory(logs: logs, hitsByID: hits, now: date("2026-11-01"), calendar: calendar)
        XCTAssertEqual(sunday.currentDayIndex, 6)
        XCTAssertEqual(sunday.trends.first?.thisWeekTotal, 3)
        let monday = TechniqueTrendHistory(logs: logs, hitsByID: hits, now: date("2026-11-02"), calendar: calendar)
        XCTAssertEqual(monday.currentDayIndex, 0)
        XCTAssertEqual(monday.trends.first?.lastWeek, [0, 0, 0, 0, 0, 0, 3])
        XCTAssertEqual(monday.trends.first?.thisWeekTotal, 0)
    }

    func testLoggedDateControlsTheBucketRatherThanTheSaveTimestampOrDeviceTimezone() throws {
        let backdated = QuickLog(id: "a", loggedOn: "2026-10-30", loggedAt: date("2026-11-05"), timezone: "Pacific/Auckland")
        var auckland = calendar
        auckland.timeZone = TimeZone(identifier: "Pacific/Auckland")!
        let history = TechniqueTrendHistory(logs: [backdated], hitsByID: ["a": [QuickLogHit(id: "armbar", name: "Armbar", count: 2)]],
                                            now: date("2026-11-05", calendar: auckland), calendar: auckland)
        XCTAssertEqual(history.trends.first?.lastWeek, [0, 0, 0, 0, 2, 0, 0])
        XCTAssertEqual(history.trends.first?.thisWeekTotal, 0)
    }

    @MainActor func testSavedCountsAppearImmediatelyAndUndoAndAccountClearingRemoveThem() async throws {
        let ui = AppModel(live: false)
        ui.quickLogs = []
        let saved = await ui.addQuickLog(Date(), counts: ["heel-hook": 2])
        XCTAssertTrue(saved)
        var history = TechniqueTrendHistory(logs: ui.quickLogs, hitsByID: ui.quickLogHitsByID)
        XCTAssertEqual(history.trends.first?.thisWeekTotal, 2)
        ui.removeQuickLogTechnique("heel-hook")
        history = TechniqueTrendHistory(logs: ui.quickLogs, hitsByID: ui.quickLogHitsByID)
        XCTAssertEqual(history.trends.first?.thisWeekTotal, 2, "Removing a preset never erases logged history")
        let toast = try XCTUnwrap(ui.toast)
        await ui.undoTrainingToast(toast.id)
        XCTAssertTrue(TechniqueTrendHistory(logs: ui.quickLogs, hitsByID: ui.quickLogHitsByID).trends.isEmpty)
        ui.clearLiveData()
        XCTAssertTrue(TechniqueTrendHistory(logs: ui.quickLogs, hitsByID: ui.quickLogHitsByID).trends.isEmpty)
    }
}

#if DEBUG
extension TechniqueTrendTests {
    @MainActor func testQuickLogMockIncludesHitsAndNoLogStateCanSaveAndUndoItsFirstHits() async throws {
        let ui = AppModel.quickTrainingLogMock(.quickLogs)
        var history = TechniqueTrendHistory(logs: ui.quickLogs, hitsByID: ui.quickLogHitsByID)
        XCTAssertFalse(ui.quickLogs.isEmpty)
        XCTAssertEqual(Set(history.trends.map(\.name)), Set(["Heel hook", "Armbar", "Back take"]))
        XCTAssertEqual(history.trends.first { $0.id == "heel hook" }?.thisWeekTotal, 3)

        ui.loadQuickLogMock(.noQuickLogs)
        XCTAssertEqual(ui.tab, .profile)
        XCTAssertTrue(ui.quickLogs.isEmpty)
        history = TechniqueTrendHistory(logs: ui.quickLogs, hitsByID: ui.quickLogHitsByID)
        XCTAssertTrue(history.trends.isEmpty, "No quick logs must show the empty-state invitation")

        let saved = await ui.addQuickLog(Date(), counts: ["heel-hook": 1])
        XCTAssertTrue(saved)
        history = TechniqueTrendHistory(logs: ui.quickLogs, hitsByID: ui.quickLogHitsByID)
        XCTAssertEqual(history.trends.first?.thisWeekTotal, 1, "The first saved hits replace the monkey with charts")
        let toast = try XCTUnwrap(ui.toast)
        await ui.undoTrainingToast(toast.id)
        XCTAssertTrue(ui.quickLogs.isEmpty)
        XCTAssertTrue(TechniqueTrendHistory(logs: ui.quickLogs, hitsByID: ui.quickLogHitsByID).trends.isEmpty)

        let live = AppModel(live: true)
        live.loadQuickLogMock(.quickLogs)
        live.loadQuickLogMock(.noQuickLogs)
        XCTAssertTrue(live.quickLogs.isEmpty)
        XCTAssertTrue(live.quickLogHitsByID.isEmpty)
    }

    @MainActor func testExplicitStatsPreviewSeedsTwoWeeksWithoutLiveData() {
        let now = date("2026-11-05")
        let ui = AppModel(live: false)
        ui.loadQuickLogMock(.techniqueStats, now: now)
        let history = TechniqueTrendHistory(logs: ui.quickLogs, hitsByID: ui.quickLogHitsByID, now: now)
        XCTAssertEqual(ui.tab, .profile)
        XCTAssertEqual(Set(history.trends.map(\.name)), Set(["Heel hook", "Armbar", "Back take"]))
        XCTAssertTrue(history.trends.allSatisfy { $0.lastWeekTotal > 0 })
        XCTAssertTrue(ui.quickLogs.allSatisfy { $0.loggedOn <= TrainingCalendar.key(now) })
        XCTAssertNil(ui.runtime)
        let live = AppModel(live: true)
        live.loadQuickLogMock(.techniqueStats, now: now)
        XCTAssertTrue(live.quickLogs.isEmpty)
        XCTAssertTrue(live.quickLogHitsByID.isEmpty)
    }
}
#endif

final class QuickLogTechniqueTests: XCTestCase {
    @MainActor func testLiveSaveMatchesLowercaseServerIDsAndUndoRemovesItsHitDetails() async throws {
        let ui = AppModel(live: true), runtime = TrainingRuntimeStub()
        ui.runtime = runtime
        ui.quickTrainingLogBackendAvailable = true
        runtime.command = { operation, payload in
            guard let id = payload["id"] as? String else { return false }
            let serverID = UUID(uuidString: id)!.uuidString.lowercased()
            if operation == "create_quick_log" {
                XCTAssertEqual(id, serverID, "Local hit keys must use Postgres's UUID representation")
                let hits = payload["hits"] as? [[String: Any]]
                XCTAssertEqual(hits?.first?["id"] as? String, "heel-hook")
                XCTAssertEqual(hits?.first?["count"] as? Int, 3, "Counts are created atomically with the server log")
                XCTAssertEqual((payload["techniques"] as? [[String: Any]])?.count, 3)
                ui.quickLogs = [QuickLog(id: serverID, loggedOn: payload["logged_on"] as! String,
                                        loggedAt: Date(), timezone: payload["timezone"] as! String)]
                return true
            }
            if operation == "delete_quick_log" {
                ui.quickLogs.removeAll { $0.id == serverID }
                return true
            }
            return false
        }
        let saved = await ui.addQuickLog(Date(), counts: ["heel-hook": 3])
        XCTAssertTrue(saved)
        let log = try XCTUnwrap(ui.quickLogs.first)
        XCTAssertEqual(ui.quickLogHitsByID[log.id]?.first?.count, 3)
        XCTAssertEqual(TechniqueTrendHistory(logs: ui.quickLogs, hitsByID: ui.quickLogHitsByID).trends.first?.thisWeekTotal, 3)
        let toast = try XCTUnwrap(ui.toast)
        await ui.undoTrainingToast(toast.id)
        XCTAssertTrue(ui.quickLogs.isEmpty)
        XCTAssertTrue(ui.quickLogHitsByID.isEmpty)
    }

    @MainActor func testServerSnapshotRestoresCustomTechniqueAndCountsOnAnotherInstall() throws {
        let owner = UUID().uuidString.lowercased()
        defer { UserDefaults.standard.removeObject(forKey: "matmonkeys.quickLogTechniques.\(owner)") }
        let model = SocialAppModel()
        model.userID = owner
        model.snapshot.profiles = [SocialRow(values: ["id": .string(owner), "name": .string("Alex")])]
        let logID = UUID().uuidString.lowercased()
        let stamp = ISO8601DateFormatter().string(from: Date())
        model.snapshot.quick_log_details_available = true
        model.snapshot.quick_log_techniques = [SocialRow(values: ["id": .string("guillotine"), "name": .string("Guillotine")])]
        model.snapshot.quick_logs = [SocialRow(values: [
            "id": .string(logID), "logged_on": .string(TrainingCalendar.key(Date())),
            "logged_at": .string(stamp), "timezone": .string("UTC"),
            "hits": .array([.object(["id": .string("guillotine"), "name": .string("Guillotine"), "count": .number(2)])])
        ])]
        model.snapshot.training_days = []; model.snapshot.log_matches = []; model.snapshot.shared_session_ids = []
        let ui = AppModel(live: true)
        LiveMatMindRuntime(model: model, ui: ui).sync()
        XCTAssertEqual(ui.quickLogTechniques, [QuickLogTechnique(id: "guillotine", name: "Guillotine")])
        XCTAssertEqual(ui.quickLogHitsByID[logID], [QuickLogHit(id: "guillotine", name: "Guillotine", count: 2)])
    }

    @MainActor func testNewAppleAccountDoesNotMigrateTechniquesBeforeProfileSetup() {
        let owner = UUID().uuidString.lowercased()
        let model = SocialAppModel(backend: BackendClient(configuration: nil, loadCredential: { nil }, saveCredential: { _ in }))
        model.userID = owner
        model.snapshot.quick_log_details_available = true
        model.snapshot.quick_log_techniques = nil
        model.snapshot.quick_logs = []
        model.snapshot.training_days = []
        model.snapshot.log_matches = []
        model.snapshot.shared_session_ids = []
        let ui = AppModel(live: true)
        let runtime = LiveMatMindRuntime(model: model, ui: ui)
        ui.runtime = runtime

        runtime.sync()

        XCTAssertNil(model.me)
        XCTAssertFalse(ui.quickTrainingLogEnabled)
        XCTAssertNil(ui.quickLogMigration,
                     "The profile form must not be covered by a profile-required migration error")
        XCTAssertNil(model.error)
    }

    @MainActor func testExistingServerSettingsCannotEraseAnUnmergedDeviceCache() async throws {
        let owner = UUID().uuidString.lowercased()
        let storageKey = "matmonkeys.quickLogTechniques.\(owner)"
        let recoveryKey = "matmonkeys.quickLogRecoveryMerge.v2.\(owner)"
        let logID = UUID().uuidString.lowercased()
        let cache: [String: Any] = [
            "techniques": [["id": "guillotine", "name": "Guillotine"]],
            "hitsByID": [logID: [["id": "guillotine", "name": "Guillotine", "count": 2]]]
        ]
        UserDefaults.standard.set(try JSONSerialization.data(withJSONObject: cache), forKey: storageKey)
        defer {
            UserDefaults.standard.removeObject(forKey: storageKey)
            UserDefaults.standard.removeObject(forKey: recoveryKey)
        }
        let ui = AppModel(live: true), runtime = TrainingRuntimeStub()
        ui.runtime = runtime
        let log = QuickLog(id: logID, loggedOn: TrainingCalendar.key(Date()), loggedAt: Date(), timezone: "UTC")
        ui.loadQuickLogTechniques(account: owner)
        ui.quickLogs = [log]
        XCTAssertTrue(ui.preservingLegacyQuickLogDetails)
        ui.applyServerQuickLogs([log], serverDetailsAuthoritative: !ui.preservingLegacyQuickLogDetails)
        XCTAssertEqual(ui.quickLogHitsByID[logID]?.first?.count, 2)

        var migrationPayload: [String: Any] = [:]
        var finish: CheckedContinuation<Bool, Never>?
        let started = expectation(description: "Recovery merge started")
        runtime.command = { operation, payload in
            guard operation == "migrate_quick_log_details" else { return false }
            migrationPayload = payload
            started.fulfill()
            return await withCheckedContinuation { finish = $0 }
        }
        ui.applyServerQuickLogTechniques([QuickLogTechnique(id: "armbar", name: "Armbar")], detailsAvailable: true)
        await fulfillment(of: [started], timeout: 1)
        XCTAssertEqual(ui.quickLogTechniques.map(\.name), ["Guillotine"], "Server settings wait for the recovery merge")
        let logs = migrationPayload["logs"] as? [[String: Any]]
        let hits = logs?.first?["hits"] as? [[String: Any]]
        XCTAssertEqual(hits?.first?["name"] as? String, "Guillotine")
        XCTAssertEqual(hits?.first?["count"] as? Int, 2)
        let migration = try XCTUnwrap(ui.quickLogMigration)
        finish?.resume(returning: true)
        let migrated = await migration.value
        XCTAssertTrue(migrated)
        XCTAssertFalse(ui.preservingLegacyQuickLogDetails)
        XCTAssertTrue(UserDefaults.standard.bool(forKey: recoveryKey))
    }

    @MainActor func testLaterCountEditsAreSerializedToTheServer() async throws {
        let ui = AppModel(live: true), runtime = TrainingRuntimeStub()
        ui.runtime = runtime
        ui.quickTrainingLogBackendAvailable = true
        let log = QuickLog(id: UUID().uuidString.lowercased(), loggedOn: TrainingCalendar.key(Date()),
                           loggedAt: Date(), timezone: "UTC")
        ui.quickLogs = [log]
        var savedCounts: [Int] = []
        var finishFirst: CheckedContinuation<Bool, Never>?
        let firstStarted = expectation(description: "First count save started")
        runtime.command = { operation, payload in
            guard operation == "save_quick_log_hits" else { return false }
            let hits = payload["hits"] as? [[String: Any]] ?? []
            savedCounts.append(hits.first?["count"] as? Int ?? 0)
            if savedCounts.count == 1 {
                firstStarted.fulfill()
                return await withCheckedContinuation { finishFirst = $0 }
            }
            return true
        }
        ui.setQuickLogHits(log.id, counts: ["heel-hook": 2])
        let save = try XCTUnwrap(ui.quickLogHitSaves[log.id])
        await fulfillment(of: [firstStarted], timeout: 1)
        ui.setQuickLogHits(log.id, counts: ["heel-hook": 3])
        finishFirst?.resume(returning: true)
        await save.value
        XCTAssertEqual(savedCounts, [2, 3], "A slow earlier save cannot overwrite the latest count")
        XCTAssertNil(ui.quickLogHitSaves[log.id])
    }

    @MainActor func testLiveSnapshotRecoversAndPersistsLegacyUppercaseHitKeys() throws {
        let owner = UUID().uuidString.lowercased()
        let key = "matmonkeys.quickLogTechniques.\(owner)"
        let upper = "ABCDEFAB-1234-4567-89AB-ABCDEFABCDEF"
        let lower = upper.lowercased()
        let cache: [String: Any] = [
            "techniques": [["id": "heel-hook", "name": "Heel hook"]],
            "hitsByID": [upper: [["id": "heel-hook", "name": "Heel hook", "count": 5]]]
        ]
        UserDefaults.standard.set(try JSONSerialization.data(withJSONObject: cache), forKey: key)
        defer { UserDefaults.standard.removeObject(forKey: key) }
        let model = SocialAppModel()
        model.userID = owner
        let rows: [[String: Any]] = [["id": lower, "logged_on": TrainingCalendar.key(Date()),
                                    "logged_at": ISO8601DateFormatter().string(from: Date()), "timezone": TimeZone.current.identifier]]
        model.snapshot.quick_logs = try JSONDecoder().decode([SocialRow].self, from: JSONSerialization.data(withJSONObject: rows))
        model.snapshot.training_days = []; model.snapshot.log_matches = []; model.snapshot.shared_session_ids = []
        let ui = AppModel(live: true)
        let runtime = LiveMatMindRuntime(model: model, ui: ui)
        runtime.sync()
        XCTAssertNil(ui.quickLogHitsByID[upper])
        XCTAssertEqual(ui.quickLogHitsByID[lower]?.first?.count, 5)
        XCTAssertEqual(TechniqueTrendHistory(logs: ui.quickLogs, hitsByID: ui.quickLogHitsByID).trends.first?.thisWeekTotal, 5)
        runtime.sync()
        XCTAssertEqual(ui.quickLogHitsByID[lower]?.first?.count, 5, "A refresh keeps the recovered chart data")
        let migrated = try XCTUnwrap(UserDefaults.standard.data(forKey: key))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: migrated) as? [String: Any])
        let hits = try XCTUnwrap(object["hitsByID"] as? [String: Any])
        XCTAssertNil(hits[upper])
        XCTAssertNotNil(hits[lower], "Migration must persist for the next launch")
        let reopened = AppModel(live: true)
        reopened.loadQuickLogTechniques(account: owner)
        XCTAssertEqual(reopened.quickLogHitsByID[lower]?.first?.count, 5)
    }

    @MainActor func testLegacyKeyCollisionsPreferCanonicalDataAndKeepPreviewIDs() throws {
        let suite = "quick-log-tests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let upper = "ABCDEFAB-1234-4567-89AB-ABCDEFABCDEF", lower = upper.lowercased()
        let cache: [String: Any] = ["techniques": [], "hitsByID": [
            upper: [["id": "heel-hook", "name": "Heel hook", "count": 5]],
            lower: [["id": "heel-hook", "name": "Heel hook", "count": 2]],
            "Mock-Log": [["id": "armbar", "name": "Armbar", "count": 1]]
        ]]
        defaults.set(try JSONSerialization.data(withJSONObject: cache), forKey: "matmonkeys.quickLogTechniques.owner")
        let ui = AppModel(live: false)
        ui.loadQuickLogTechniques(account: "owner", defaults: defaults)
        XCTAssertEqual(ui.quickLogHitsByID.count, 2)
        XCTAssertEqual(ui.quickLogHitsByID[lower]?.first?.count, 2, "The same log must never be counted twice")
        XCTAssertEqual(ui.quickLogHitsByID["Mock-Log"]?.first?.count, 1)
        XCTAssertTrue(ui.quickLogTechniques.isEmpty, "An empty saved preset list stays empty")
    }

    @MainActor func testLatestListPersistsIncludingAnIntentionallyEmptyList() throws {
        let suite = "quick-log-tests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let ui = AppModel(live: false)
        ui.loadQuickLogTechniques(account: "owner", defaults: defaults)
        let triangle = try XCTUnwrap(ui.addQuickLogTechnique("  Triangle\n"))
        ui.removeQuickLogTechnique("back-take")
        ui.loadQuickLogTechniques(account: "owner", defaults: defaults)
        XCTAssertEqual(ui.quickLogTechniques.map(\.name), ["Heel hook", "Armbar", "Triangle"], "Refresh must not replace the latest list")
        let reopened = AppModel(live: false)
        reopened.loadQuickLogTechniques(account: "owner", defaults: defaults)
        XCTAssertEqual(reopened.quickLogTechniques.last, triangle)
        for technique in reopened.quickLogTechniques { reopened.removeQuickLogTechnique(technique.id) }
        let empty = AppModel(live: false)
        empty.loadQuickLogTechniques(account: "owner", defaults: defaults)
        XCTAssertTrue(empty.quickLogTechniques.isEmpty, "An empty saved list must not resurrect the defaults")
    }

    @MainActor func testCustomNamesRejectBlanksAndCaseInsensitiveDuplicates() throws {
        let ui = AppModel(live: false)
        XCTAssertNil(ui.addQuickLogTechnique(" \n "))
        XCTAssertNil(ui.addQuickLogTechnique(" HEEL HOOK "))
        let custom = try XCTUnwrap(ui.addQuickLogTechnique("D’Arce from half guard"))
        XCTAssertEqual(custom.name, "D’Arce from half guard")
        XCTAssertEqual(ui.quickLogTechniques.count, 4)
    }

    @MainActor func testRemovingAndUndoingDoesNotChangeSavedReps() async throws {
        let ui = AppModel(live: false)
        ui.quickLogs = []
        let saved = await ui.addQuickLog(Date(), counts: ["heel-hook": 2, "back-take": 1])
        XCTAssertTrue(saved)
        let log = try XCTUnwrap(ui.quickLogs.first)
        let backTake = try XCTUnwrap(ui.quickLogTechniques.first { $0.id == "back-take" })
        ui.removeQuickLogTechnique(backTake.id)
        XCTAssertEqual(ui.quickLogHitsByID[log.id]?.map(\.name), ["Heel hook", "Back take"])
        XCTAssertEqual(ui.quickLogHitsByID[log.id]?.map(\.count), [2, 1])
        ui.restoreQuickLogTechnique(backTake, at: 1)
        ui.restoreQuickLogTechnique(backTake, at: 1)
        XCTAssertEqual(ui.quickLogTechniques, QuickLogTechnique.defaults, "Undo restores order without duplicates")
        XCTAssertEqual(ui.quickLogs, [log])
    }

    @MainActor func testOlderDayUsesLatestListAndSavesOnlyItsOwnPositiveCounts() async throws {
        let ui = AppModel(live: false)
        ui.quickLogs = []
        let yesterday = try XCTUnwrap(TrainingCalendar.calendar.date(byAdding: .day, value: -1, to: Date()))
        let todaySaved = await ui.addQuickLog(Date(), counts: ["heel-hook": 5])
        XCTAssertTrue(todaySaved)
        let today = try XCTUnwrap(ui.quickLogs.first)
        let triangle = try XCTUnwrap(ui.addQuickLogTechnique("Triangle"))
        ui.removeQuickLogTechnique("back-take")
        let olderSaved = await ui.addQuickLog(yesterday, counts: [triangle.id: 2, "heel-hook": 0, "armbar": -1, "back-take": 9, "unknown": 4])
        XCTAssertTrue(olderSaved)
        let older = try XCTUnwrap(ui.dayLogs(yesterday).first)
        XCTAssertEqual(ui.quickLogHitsByID[older.id], [QuickLogHit(id: triangle.id, name: "Triangle", count: 2)])
        XCTAssertEqual(ui.quickLogHitsByID[today.id]?.map(\.count), [5])
        XCTAssertEqual(ui.quickLogTechniques.map(\.name), ["Heel hook", "Armbar", "Triangle"])
        XCTAssertTrue(ui.quickLogHits(counts: [:]).isEmpty, "Opening again starts fresh, without copying earlier counts")
        XCTAssertTrue(ui.posts.allSatisfy { $0.id != older.id })
    }

    @MainActor func testCountsAndPresetsRemainIsolatedBetweenAccountsAndRelaunches() async throws {
        let suite = "quick-log-tests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let ui = AppModel(live: false)
        ui.loadQuickLogTechniques(account: "alice", defaults: defaults)
        ui.quickLogs = []
        let triangle = try XCTUnwrap(ui.addQuickLogTechnique("Triangle"))
        let saved = await ui.addQuickLog(Date(), counts: [triangle.id: 3])
        XCTAssertTrue(saved)
        let log = try XCTUnwrap(ui.quickLogs.first)
        let reopened = AppModel(live: false)
        reopened.loadQuickLogTechniques(account: "alice", defaults: defaults)
        XCTAssertEqual(reopened.quickLogHitsByID[log.id]?.first?.count, 3)
        reopened.clearLiveData()
        XCTAssertEqual(reopened.quickLogTechniques, QuickLogTechnique.defaults)
        XCTAssertTrue(reopened.quickLogHitsByID.isEmpty)
        reopened.loadQuickLogTechniques(account: "bob", defaults: defaults)
        XCTAssertEqual(reopened.quickLogTechniques, QuickLogTechnique.defaults)
        XCTAssertTrue(reopened.quickLogHitsByID.isEmpty)
        reopened.loadQuickLogTechniques(account: "alice", defaults: defaults)
        XCTAssertEqual(reopened.quickLogTechniques.last, triangle)
        XCTAssertEqual(reopened.quickLogHitsByID[log.id]?.first?.count, 3)
    }

    @MainActor func testEmptyCountsCannotCreateATrainingEntry() async {
        let ui = AppModel(live: false)
        ui.quickLogs = []
        let saved = await ui.addQuickLog(Date(), counts: ["heel-hook": 0])
        XCTAssertFalse(saved)
        XCTAssertTrue(ui.quickLogs.isEmpty)
        XCTAssertTrue(ui.quickLogHitsByID.isEmpty)
        XCTAssertNil(ui.trainingUndo)
    }

    @MainActor func testFailedSaveRetainsListAndDoesNotPersistCounts() async throws {
        let ui = AppModel(live: true), runtime = TrainingRuntimeStub()
        ui.runtime = runtime
        ui.quickTrainingLogBackendAvailable = true
        let triangle = try XCTUnwrap(ui.addQuickLogTechnique("Triangle"))
        let saved = await ui.addQuickLog(Date(), counts: [triangle.id: 2])
        XCTAssertFalse(saved)
        XCTAssertTrue(ui.quickLogs.isEmpty)
        XCTAssertTrue(ui.quickLogHitsByID.isEmpty)
        XCTAssertEqual(ui.quickLogTechniques.last, triangle, "List changes survive a log save failure")
    }

    @MainActor func testUndoLogRemovesCountsButKeepsTheLatestTechniqueList() async throws {
        let ui = AppModel(live: false)
        ui.quickLogs = []
        let triangle = try XCTUnwrap(ui.addQuickLogTechnique("Triangle"))
        let saved = await ui.addQuickLog(Date(), counts: [triangle.id: 1])
        XCTAssertTrue(saved)
        let toast = try XCTUnwrap(ui.toast)
        await ui.undoTrainingToast(toast.id)
        XCTAssertTrue(ui.quickLogs.isEmpty)
        XCTAssertTrue(ui.quickLogHitsByID.isEmpty)
        XCTAssertEqual(ui.quickLogTechniques.last, triangle)
    }

    @MainActor func testPendingSaveCannotWriteCountsIntoANewAccount() async {
        let ui = AppModel(live: true), runtime = TrainingRuntimeStub()
        ui.runtime = runtime
        ui.quickTrainingLogBackendAvailable = true
        let started = expectation(description: "Technique log started")
        var resume: CheckedContinuation<Bool, Never>?
        runtime.command = { _, _ in
            started.fulfill()
            return await withCheckedContinuation { resume = $0 }
        }
        let save = Task { await ui.addQuickLog(Date(), counts: ["heel-hook": 2]) }
        await fulfillment(of: [started], timeout: 1)
        ui.clearLiveData()
        resume?.resume(returning: true)
        let saved = await save.value
        XCTAssertFalse(saved)
        XCTAssertTrue(ui.quickLogHitsByID.isEmpty)
        XCTAssertNil(ui.quickLogAccount)
    }
}

extension TrainingCalendarTests {
    @MainActor func testUnstartedPlanIsDisabledButSeparateQuickLogStillWorks() async {
        let ui = AppModel(live: false)
        let start = Date().addingTimeInterval(60)
        let plan = Session(id: "later", title: "Later rolls", day: "Wed", date: 4, month: "Nov", time: "19:00", gym: "Gym", organizer: "me",
                           people: [Attendee(id: "me", status: .going)], startsAt: start)
        ui.upcoming = [plan]; ui.completedSessions = []; ui.quickLogs = []; ui.toComplete = nil; ui.drafts = []
        XCTAssertFalse(ui.canMarkTrainingDone(plan, now: start.addingTimeInterval(-1)))
        XCTAssertTrue(ui.canMarkTrainingDone(plan, now: start))
        let saved = await ui.markTrainingDone(plan)
        XCTAssertFalse(saved)
        XCTAssertEqual(ui.upcoming.first, plan)
        let day = TrainingCalendar.calendar.startOfDay(for: Date())
        let logged = await ui.addQuickLog(day)
        XCTAssertTrue(logged)
        XCTAssertEqual(ui.entryCount(day), 1)
        XCTAssertEqual(ui.trainingTap(day), .entries, "A planned day with a quick log opens its entries like any other day")
        XCTAssertEqual(ui.upcoming.first, plan)
    }

    @MainActor func testCompletionUndoIsUnavailableAfterPublishing() async throws {
        let ui = AppModel(live: false)
        let plan = Session(id: "published", title: "Rolls", day: "Wed", date: 4, month: "Nov", time: "19:00", gym: "Gym", organizer: "me",
                           people: [Attendee(id: "me", status: .going)], startsAt: Date().addingTimeInterval(-60))
        ui.upcoming = [plan]; ui.completedSessions = []; ui.posts = []; ui.quickLogs = []; ui.toComplete = nil
        await ui.markTrainingDone(plan)
        let id = try XCTUnwrap(ui.toast?.id)
        XCTAssertTrue(ui.canUndoTrainingToast(id))
        XCTAssertNotNil(ui.publish(plan.id, photo: nil, caption: "Good rolls", people: ["me"]))
        XCTAssertFalse(ui.canUndoTrainingToast(id))
        await ui.undoTrainingToast(id)
        XCTAssertEqual(ui.posts.count, 1)
        XCTAssertTrue(ui.completedSessions.contains { $0.id == plan.id })
        XCTAssertTrue(ui.upcoming.isEmpty)
    }

    @MainActor func testFailedQuickLogBlocksDuplicateTapsAndLeavesStateUnchanged() async {
        let ui = AppModel(live: true), runtime = TrainingRuntimeStub()
        ui.runtime = runtime
        ui.quickTrainingLogBackendAvailable = true
        let started = expectation(description: "Save started")
        var resume: CheckedContinuation<Bool, Never>?
        var requests = 0
        runtime.command = { _, _ in
            requests += 1; started.fulfill()
            return await withCheckedContinuation { resume = $0 }
        }
        let day = TrainingCalendar.calendar.startOfDay(for: Date())
        let first = Task { await ui.addQuickLog(day) }
        await fulfillment(of: [started], timeout: 1)
        XCTAssertTrue(ui.savingTraining)
        let duplicate = await ui.addQuickLog(day)
        XCTAssertFalse(duplicate)
        XCTAssertEqual(requests, 1)
        resume?.resume(returning: false)
        let saved = await first.value
        XCTAssertFalse(saved)
        XCTAssertFalse(ui.savingTraining)
        XCTAssertTrue(ui.quickLogs.isEmpty)
        XCTAssertNil(ui.trainingUndo)
        XCTAssertTrue(ui.path.isEmpty)
    }

    @MainActor func testFailedCompletionLeavesPlanOpenAndCreatesNoUndo() async {
        let ui = AppModel(live: true), runtime = TrainingRuntimeStub()
        ui.runtime = runtime
        ui.quickTrainingLogBackendAvailable = true
        let plan = Session(id: "failure", title: "Rolls", day: "Wed", date: 4, month: "Nov", time: "19:00", gym: "Gym", organizer: "me",
                           people: [Attendee(id: "me", status: .going)], startsAt: Date().addingTimeInterval(-60))
        ui.upcoming = [plan]
        let saved = await ui.markTrainingDone(plan)
        XCTAssertFalse(saved)
        XCTAssertEqual(ui.upcoming.first, plan)
        XCTAssertTrue(ui.completedSessions.isEmpty)
        XCTAssertNil(ui.trainingUndo)
        XCTAssertTrue(ui.path.isEmpty)
    }

    @MainActor func testAccountClearingDiscardsPendingTrainingResult() async {
        let ui = AppModel(live: true), runtime = TrainingRuntimeStub()
        ui.runtime = runtime
        ui.quickTrainingLogBackendAvailable = true
        let started = expectation(description: "Save started")
        var resume: CheckedContinuation<Bool, Never>?
        runtime.command = { _, _ in
            started.fulfill()
            return await withCheckedContinuation { resume = $0 }
        }
        let save = Task { await ui.addQuickLog(Date()) }
        await fulfillment(of: [started], timeout: 1)
        ui.clearLiveData()
        resume?.resume(returning: true)
        let saved = await save.value
        XCTAssertFalse(saved)
        XCTAssertTrue(ui.quickLogs.isEmpty)
        XCTAssertNil(ui.toast)
        XCTAssertNil(ui.trainingUndo)
        XCTAssertFalse(ui.savingTraining)
    }
}

extension TrainingCalendarTests {
    @MainActor func testQuickLogsStayOnActivityWithoutReturningPastPlansToComingUp() async {
        let ui = AppModel(live: false)
        let plan = Session(id: "c", title: "Rolls", day: "Wed", date: 4, month: "Nov", time: "19:00", gym: "Gym", organizer: "me",
                           people: [Attendee(id: "me", status: .going)], startsAt: Date().addingTimeInterval(-60))
        ui.upcoming = [plan]; ui.completedSessions = []; ui.toComplete = nil; ui.posts = []; ui.quickLogs = []; ui.drafts = []; ui.discoverableSessions = []
        ui.setTab(.activity)
        XCTAssertEqual(ui.trainingTap(Date(), isActivity: true), .quickLog, "Tapping a planned day logs it straight away")
        await ui.addQuickLog(Date())
        await ui.addQuickLog(Date())
        XCTAssertEqual(ui.tab, .activity)
        XCTAssertTrue(ui.path.isEmpty)
        XCTAssertTrue(ui.posts.isEmpty)
        XCTAssertEqual(ui.entryCount(Date()), 2)
        XCTAssertEqual(ui.trainedDays(TrainingCalendar.week(Date())), 1)
        XCTAssertEqual(ui.trainingTap(Date()), .entries)
        XCTAssertEqual(ui.trainingTap(Date(), isActivity: true), .quickLog, "Every tap adds a quick log, planned or not")
        XCTAssertTrue(ui.activityPlans().isEmpty, "Quick logging does not return a past plan to Coming up")
        await ui.undoTrainingToast(ui.toast!.id)
        XCTAssertEqual(ui.entryCount(Date()), 1)
        XCTAssertEqual(ui.upcoming.first, plan)
        await ui.markTrainingDone(plan)
        XCTAssertTrue(ui.activityPlans().isEmpty)
        XCTAssertEqual(ui.trainingTap(Date()), .entries)
        XCTAssertEqual(ui.trainingTap(Date(), isActivity: true), .quickLog, "Closing the plan doesn't change quick logging")
    }
}

extension TrainingCalendarTests {
    @MainActor func testStripAddsToConfirmedDayWithoutAllowingUntap() async {
        let ui = AppModel(live: false)
        let day = Date()
        let session = Session(id: "confirmed", title: "Night training", day: "Wed", date: 4, month: "Nov", time: "19:00", gym: "Gym", organizer: "me",
                              people: [Attendee(id: "me", status: .going, attended: true)], startsAt: day.addingTimeInterval(-60))
        ui.upcoming = []; ui.completedSessions = [session]; ui.toComplete = nil; ui.drafts = []; ui.quickLogs = []; ui.posts = []
        XCTAssertNotNil(ui.publish(session.id, photo: nil, caption: "Good rolls", people: ["me"]))
        await ui.addQuickLog(day)
        await ui.addQuickLog(day)
        XCTAssertEqual(ui.entryCount(day), 3)
        XCTAssertEqual(ui.trainedDays(TrainingCalendar.week(day)), 1)
        XCTAssertTrue(ui.canRemoveQuickLog(on: day))
        let removed = await ui.removeLatestQuickLog(on: day)
        XCTAssertTrue(removed, "The badge removes a quick log, never the confirmed session")
        XCTAssertEqual(ui.entryCount(day), 2)
        XCTAssertEqual(ui.dayLogs(day).count, 1)
        XCTAssertEqual(ui.daySessions(day).map(\.id), [session.id])
        XCTAssertEqual(ui.posts.count, 1)
        XCTAssertTrue(ui.sharedSessionIDs.contains(session.id))
        XCTAssertTrue(ui.path.isEmpty)
    }

    @MainActor func testStripRemovesQuickLogButKeepsPlan() async {
        let ui = AppModel(live: false)
        let day = Date()
        let session = Session(id: "planned", title: "Planned rolls", day: "Wed", date: 4, month: "Nov", time: "19:00", gym: "Gym", organizer: "me",
                              people: [Attendee(id: "me", status: .going)], startsAt: day.addingTimeInterval(-60))
        let log = QuickLog(id: "private-log", loggedOn: TrainingCalendar.key(day), loggedAt: day, timezone: TimeZone.current.identifier)
        ui.upcoming = [session]; ui.completedSessions = []; ui.toComplete = nil; ui.drafts = []; ui.quickLogs = [log]
        XCTAssertTrue(ui.canRemoveQuickLog(on: day))
        let removed = await ui.removeLatestQuickLog(on: day)
        XCTAssertTrue(removed)
        XCTAssertTrue(ui.quickLogs.isEmpty)
        XCTAssertEqual(ui.upcoming.first, session, "Removing a quick log leaves the plan open")
        XCTAssertEqual(ui.entryCount(day), 0)
    }

    @MainActor func testStripRemovesNewestLogAndClearsOnlyAnEmptyDay() async {
        let ui = AppModel(live: false)
        let day = Date(), key = TrainingCalendar.key(Date())
        let earlier = QuickLog(id: "earlier", loggedOn: key, loggedAt: day.addingTimeInterval(-1), timezone: TimeZone.current.identifier)
        let latest = QuickLog(id: "latest", loggedOn: key, loggedAt: day, timezone: TimeZone.current.identifier)
        ui.upcoming = []; ui.completedSessions = []; ui.toComplete = nil; ui.drafts = []; ui.quickLogs = [earlier, latest]
        await ui.removeLatestQuickLog(on: day)
        XCTAssertEqual(ui.quickLogs, [earlier])
        XCTAssertEqual(ui.entryCount(day), 1)
        await ui.removeLatestQuickLog(on: day)
        XCTAssertEqual(ui.entryCount(day), 0)
        XCTAssertEqual(ui.trainedDays(TrainingCalendar.week(day)), 0)
    }

    @MainActor func testFailedStripRemovalPreservesCounterAndBlocksDuplicateTaps() async {
        let ui = AppModel(live: true), runtime = TrainingRuntimeStub()
        ui.runtime = runtime
        ui.quickTrainingLogBackendAvailable = true
        let day = Date()
        let otherDay = TrainingCalendar.calendar.date(byAdding: .day, value: -1, to: day)!
        let earlier = QuickLog(id: "earlier", loggedOn: TrainingCalendar.key(day), loggedAt: day.addingTimeInterval(-60), timezone: TimeZone.current.identifier)
        let log = QuickLog(id: "log", loggedOn: TrainingCalendar.key(day), loggedAt: day, timezone: TimeZone.current.identifier)
        let other = QuickLog(id: "other", loggedOn: TrainingCalendar.key(otherDay), loggedAt: otherDay, timezone: TimeZone.current.identifier)
        ui.quickLogs = [earlier, log, other]
        let started = expectation(description: "Removal started")
        var resume: CheckedContinuation<Bool, Never>?
        var requests = 0
        runtime.command = { operation, payload in
            XCTAssertEqual(operation, "delete_quick_log")
            if payload["id"] as? String == other.id { return true }
            requests += 1; started.fulfill()
            return await withCheckedContinuation { resume = $0 }
        }
        let first = Task { await ui.removeLatestQuickLog(on: day) }
        await fulfillment(of: [started], timeout: 1)
        XCTAssertFalse(ui.busy, "A slow removal must not lock the app")
        XCTAssertFalse(ui.canRemoveQuickLog(on: day), "The remaining log cannot be removed until this request settles")
        XCTAssertTrue(ui.canRemoveQuickLog(on: otherDay))
        let duplicate = await ui.removeLatestQuickLog(on: day)
        XCTAssertFalse(duplicate)
        XCTAssertEqual(requests, 1)
        let otherRemoved = await ui.removeLatestQuickLog(on: otherDay)
        XCTAssertTrue(otherRemoved, "Other days stay usable while a delete is stalled")
        resume?.resume(returning: false)
        let removed = await first.value
        XCTAssertFalse(removed)
        XCTAssertEqual(ui.quickLogs, [earlier, log])
        XCTAssertEqual(ui.entryCount(day), 2)
        XCTAssertTrue(ui.canRemoveQuickLog(on: day), "Failure restores removal for retry")
        XCTAssertFalse(ui.savingTraining)
    }
}

#if DEBUG
extension TrainingCalendarTests {
    @MainActor func testQuickLogMockSeedsCompletedAndSharedStates() throws {
        let mock = AppModel.quickTrainingLogMock(.hostPlan)
        let open = try XCTUnwrap(mock.findSession("mock-today"))
        let completed = try XCTUnwrap(mock.findSession("mock-completed"))
        let shared = try XCTUnwrap(mock.findSession("mock-shared"))
        let post = try XCTUnwrap(mock.posts.first { $0.id == "mock-shared-post" })
        XCTAssertTrue(mock.canCompleteTraining(open))
        XCTAssertNil(mock.trainingCompletionStatus(open))
        XCTAssertFalse(mock.canCompleteTraining(completed))
        XCTAssertEqual(mock.trainingCompletionStatus(completed), .completed)
        XCTAssertTrue(mock.canShareTrainingMemory(completed))
        XCTAssertFalse(mock.canCompleteTraining(shared))
        XCTAssertEqual(mock.trainingCompletionStatus(shared), .completed)
        XCTAssertFalse(mock.canShareTrainingMemory(shared))
        XCTAssertEqual(post.title, shared.title)
        XCTAssertEqual(post.occurredAt, shared.startsAt)
        XCTAssertEqual(post.participants, shared.going)
        mock.sharedSessionIDs = []
        mock.loadQuickLogMock(.hostPlan)
        XCTAssertEqual(mock.trainingCompletionStatus(shared), .completed, "Reset restores the completed state for a shared session")
        XCTAssertEqual(mock.posts.filter { $0.id == "mock-shared-post" }.count, 1)
    }

    @MainActor func testPromptAndQuickLogMockKeepsPlanUntilCompletion() async throws {
        let mock = AppModel.quickTrainingLogMock(.upcomingPrompt)
        let now = Date()
        let first = try XCTUnwrap(mock.quickLogActivityPrompt(keeping: nil, now: now))
        XCTAssertEqual(first.id, "mock-today", "Start with the closest upcoming training")
        XCTAssertGreaterThan(mock.startDate(of: first), now)
        mock.activityQuickLogPromptID = first.id
        let before = mock.entryCount(now)
        let logged = await mock.addQuickLog(now)
        XCTAssertTrue(logged)
        XCTAssertEqual(mock.entryCount(now), before + 1)
        XCTAssertEqual(mock.quickLogActivityPrompt(keeping: mock.activityQuickLogPromptID)?.id, first.id)
        XCTAssertNil(mock.trainingCompletionStatus(first), "A quick tap keeps the planned session open")

        mock.startMockPromptPlan()
        let started = try XCTUnwrap(mock.findSession(first.id))
        XCTAssertTrue(mock.canMarkTrainingDone(started))
        // Even much later, retain the current plan instead of jumping to a closer future one.
        let later = mock.startDate(of: try XCTUnwrap(mock.findSession("mock-future"))).addingTimeInterval(-1)
        XCTAssertEqual(mock.quickLogActivityPrompt(keeping: first.id, now: later)?.id, first.id)
        let completed = await mock.markTrainingDone(started)
        XCTAssertTrue(completed)
        XCTAssertEqual(mock.quickLogActivityPrompt(keeping: first.id)?.id, "mock-future")
        XCTAssertFalse(mock.isLive)
        XCTAssertNil(mock.runtime)

        let revision = mock.quickLogMockRevision
        mock.loadQuickLogMock(.upcomingPrompt)
        XCTAssertNotEqual(mock.quickLogMockRevision, revision)
        XCTAssertNil(mock.activityQuickLogPromptID)
        XCTAssertEqual(mock.quickLogActivityPrompt(keeping: nil)?.id, "mock-today")
    }

    @MainActor func testQuickLogMockRunsLocallyAndResetRestoresFixtures() async {
        let mock = AppModel.quickTrainingLogMock(.quickLogs)
        let day = Date(), posts = mock.posts
        XCTAssertFalse(mock.isLive)
        XCTAssertNil(mock.runtime)
        XCTAssertTrue(mock.isSignedIn)
        XCTAssertEqual(mock.tab, .activity)
        XCTAssertFalse(mock.shouldAskForMonkey)
        XCTAssertEqual(mock.entryCount(day), 2)
        XCTAssertTrue(mock.canRemoveQuickLog(on: day))
        await mock.addQuickLog(day)
        XCTAssertEqual(mock.entryCount(day), 3)
        await mock.removeLatestQuickLog(on: day)
        XCTAssertEqual(mock.entryCount(day), 2)
        XCTAssertEqual(mock.posts, posts)
        mock.go(.session(id: "mock-completed"))
        mock.loadQuickLogMock(.quickLogs)
        XCTAssertEqual(mock.entryCount(Date()), 2)
        XCTAssertEqual(mock.posts.count, posts.count)
        XCTAssertTrue(mock.path.isEmpty)
        XCTAssertNil(mock.toast)
        XCTAssertNil(mock.runtime)
    }

    @MainActor func testQuickLogMockHostAndGuestCompletionAreLocal() async throws {
        for scenario in [QuickLogMockScenario.hostPlan, .guestPlan] {
            let mock = AppModel.quickTrainingLogMock(scenario)
            let plan = try XCTUnwrap(mock.openPlans(Date()).first)
            let before = mock.posts.count
            XCTAssertNil(mock.runtime)
            XCTAssertTrue(mock.canMarkTrainingDone(plan))
            let saved = await mock.markTrainingDone(plan)
            XCTAssertTrue(saved)
            XCTAssertEqual(mock.posts.count, before, "Attendance never auto-publishes")
            let done = try XCTUnwrap(mock.findSession(plan.id))
            XCTAssertTrue(done.people.first { $0.id == "me" }!.attended)
            if scenario == .hostPlan {
                XCTAssertTrue(done.people.allSatisfy(\.attended))
                XCTAssertNotNil(mock.publish(plan.id, photo: nil, caption: "Good rolls", people: plan.going))
                XCTAssertEqual(mock.posts.count, before + 1)
            } else {
                XCTAssertFalse(done.people.first { $0.id == "kenji" }!.attended)
                XCTAssertNil(mock.publish(plan.id, photo: nil, caption: "Good rolls", people: plan.going))
                let removed = await mock.removeOwnTrainingAttendance(done)
                XCTAssertTrue(removed)
                XCTAssertTrue(mock.daySessions(Date()).isEmpty)
            }
            mock.loadQuickLogMock(scenario)
            XCTAssertEqual(mock.posts.count, before)
            XCTAssertTrue(mock.canMarkTrainingDone(try XCTUnwrap(mock.openPlans(Date()).first)))
        }
    }

    @MainActor func testQuickLogMockStartsLaterAndCannotLoadIntoLiveModel() throws {
        let mock = AppModel.quickTrainingLogMock(.startsLater)
        let plan = try XCTUnwrap(mock.openPlans(Date()).first)
        XCTAssertFalse(mock.canMarkTrainingDone(plan))
        XCTAssertGreaterThan(try XCTUnwrap(plan.startsAt), Date())
        let live = AppModel(live: true)
        live.me.name = "Live account"
        live.loadQuickLogMock(.quickLogs)
        XCTAssertTrue(live.isLive)
        XCTAssertEqual(live.me.name, "Live account")
        XCTAssertTrue(live.posts.isEmpty)
        XCTAssertTrue(live.quickLogs.isEmpty)
        XCTAssertFalse(live.isSignedIn)
    }
}
#endif

final class ProfileHeatmapTests: XCTestCase {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return c
    }
    private func date(_ value: String) -> Date { ISO8601DateFormatter().date(from: value)! }

    func testGridHasSeventeenMondayWeeksAndCountsDaysOnce() {
        let now = date("2026-11-05T04:00:00Z") // Wednesday evening in Los Angeles.
        let history = ProfileRhythmHistory(dates: [date("2026-11-04T16:00:00Z"), date("2026-11-05T02:00:00Z"), date("2026-11-03T16:00:00Z")], now: now, calendar: calendar)
        XCTAssertEqual(history.weeks.count, 17)
        XCTAssertEqual(history.weeks.flatMap { $0 }.count, 119)
        XCTAssertEqual(history.weeks.first?.first, date("2026-07-13T07:00:00Z"))
        XCTAssertEqual(history.visibleCount, 2, "Multiple sessions on the same local day fill only one square")
        XCTAssertTrue(history.isFuture(date("2026-11-05T20:00:00Z")))
        XCTAssertFalse(history.isFuture(date("2026-11-04T23:00:00Z")))
    }
    func testLoggedDayKeysAndSessionsShareTheSameVisibleSquares() {
        // After the DST change, early Nov 2 UTC is still Nov 1 in Los Angeles.
        let now = date("2026-11-02T06:30:00Z")
        let history = ProfileRhythmHistory(dates: [date("2026-11-01T09:30:00Z")], now: now, calendar: calendar,
                                           loggedDays: ["2026-10-31", "2026-11-01", "2026-11-02", "2025-10-31", "invalid"])
        XCTAssertTrue(history.isTrained(date("2026-11-01T04:00:00Z")), "The Oct 31 quick log fills its local day")
        XCTAssertTrue(history.isTrained(now))
        XCTAssertFalse(history.isTrained(date("2026-11-02T20:00:00Z")))
        XCTAssertEqual(history.visibleCount, 2, "A session and a log on the same day count once")
    }

    func testCalendarDaysSurviveDaylightSavingAndYearBoundary() {
        let history = ProfileRhythmHistory(dates: [date("2026-11-01T08:30:00Z"), date("2026-11-01T09:30:00Z")], now: date("2026-11-03T20:00:00Z"), calendar: calendar)
        XCTAssertEqual(history.visibleCount, 1, "The repeated DST hour is still one local day")
        XCTAssertTrue(history.weeks.allSatisfy { $0.count == 7 })
        let newYear = ProfileRhythmHistory(dates: [], now: date("2027-01-01T20:00:00Z"), calendar: calendar)
        XCTAssertEqual(newYear.weeks.last?.first, date("2026-12-28T08:00:00Z"))
    }
    func testUnsharedAndPhotoFreeSessionsCountButExcludedAttendanceDoesNot() {
        let now = date("2026-11-05T20:00:00Z")
        var record = RhythmSession(id: "log", starts_at: "2026-11-04T19:00:00Z", status: "planned", organizer: "me",
                                   session_participants: [.init(user_id: "me", rsvp: "going", attended: false)])
        XCTAssertNotNil(record.loggedDate(for: "me", now: now), "A past session log does not require completion, a post or a photo")
        record.status = "completed"
        XCTAssertNil(record.loggedDate(for: "me", now: now), "A correction removes an unattended completed session")
        record.session_participants[0].attended = true
        XCTAssertNotNil(record.loggedDate(for: "me", now: now))
        for rsvp in ["invited", "declined"] {
            record.session_participants[0].rsvp = rsvp
            XCTAssertNil(record.loggedDate(for: "me", now: now))
        }
        record.session_participants[0].rsvp = "going"; record.status = "cancelled"
        XCTAssertNil(record.loggedDate(for: "me", now: now))
        record.status = "planned"; record.starts_at = "2026-11-06T19:00:00Z"
        XCTAssertNil(record.loggedDate(for: "me", now: now), "Future plans do not count")
        XCTAssertNil(record.loggedDate(for: "someone-else", now: now))
    }
    @MainActor func testRuntimeUsesFullHistoryOutsideTheScheduleAndFeedPages() throws {
        let model = SocialAppModel(); model.userID = "owner"
        let now = date("2026-11-05T20:00:00Z")
        model.snapshot.rhythm_sessions = [RhythmSession(id: "unshared", starts_at: "2026-11-04T19:00:00Z", status: "planned", organizer: "owner",
                                                       session_participants: [.init(user_id: "owner", rsvp: "going", attended: false)])]
        let ui = AppModel(live: true)
        let runtime = LiveMatMindRuntime(model: model, ui: ui)
        runtime.sync(now: now)
        XCTAssertTrue(ui.posts.isEmpty); XCTAssertTrue(ui.upcoming.isEmpty)
        XCTAssertEqual(ui.trainingRhythm(now: now, calendar: calendar).visibleCount, 1)
        ui.clearLiveData()
        XCTAssertEqual(ui.trainingRhythm(now: now, calendar: calendar).visibleCount, 0)
    }
    func testReadQueryIsOwnerScopedAndBounded() throws {
        let path = BackendClient.rhythmPath(owner: "owner", from: date("2026-07-13T07:00:00Z"), through: date("2026-11-05T20:00:00Z"), offset: 200, pageSize: 200)
        let parts = try XCTUnwrap(URLComponents(string: "https://example.com/" + path))
        let items = parts.queryItems ?? []
        XCTAssertEqual(parts.path, "/rest/v1/sessions")
        XCTAssertEqual(items.first { $0.name == "session_participants.user_id" }?.value, "eq.owner")
        XCTAssertEqual(items.first { $0.name == "session_participants.rsvp" }?.value, "eq.going")
        XCTAssertEqual(items.filter { $0.name == "starts_at" }.count, 2)
        XCTAssertEqual(items.first { $0.name == "offset" }?.value, "200")
        XCTAssertFalse(path.contains("posts")); XCTAssertFalse(path.contains("media"))
    }
}

extension BackendSessionTests {
    func testHeatmapReadPaginatesBeyondTheScheduleLimitWithoutWrites() async throws {
        let rows = (0..<205).map { index in
            RhythmSession(id: "s\(index)", starts_at: "2026-11-04T12:00:00Z", status: "planned", organizer: "owner",
                          session_participants: [.init(user_id: "owner", rsvp: "going", attended: false)])
        }
        let fixture = BackendHTTPFixture(failureStatus: 401, failureBody: Data(), rhythmRows: rows)
        let credential = CloudCredential(access_token: "fresh-token", refresh_token: "refresh", user: CloudUser(id: "owner"), expires_at: Date().timeIntervalSince1970 + 3600)
        let (client, _) = try makeClient(credential: credential, fixture: fixture)
        let result = try await client.rhythmSessions(owner: "owner")
        XCTAssertEqual(result.count, 205)
        let requests = await fixture.requests
        XCTAssertEqual(requests.count, 2)
        XCTAssertTrue(requests.allSatisfy { $0.httpMethod == "GET" && $0.url?.path == "/rest/v1/sessions" })
        let offsets = requests.map { URLComponents(url: $0.url!, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "offset" }?.value }
        XCTAssertEqual(offsets, ["0", "200"])
    }
}


extension TrainingCalendarTests {
    @MainActor func testCompletingPlanOffersPrivateCheckInThenOptionalMemory() async throws {
        let ui = AppModel(live: false)
        let plan = Session(id: "optional-memory", title: "Gi rounds", day: "Tue", date: 1, month: "Dec",
                           time: "6:00 PM", gym: "Gym", organizer: "me", people: [Attendee(id: "me", status: .going)],
                           startsAt: Date().addingTimeInterval(-3600))
        ui.upcoming = [plan]
        ui.path = [.session(id: plan.id)]
        let previousPosts = ui.posts

        await ui.completeTrainingAndContinue(plan)
        XCTAssertEqual(ui.path, [.session(id: plan.id), .reflection(id: plan.id, afterCompletion: true)])
        let habit = BadHabit(id: "late-frames", title: "Late frames", createdAt: Date())
        let saved = await ui.savePrivateReflection(sessionID: plan.id, note: "", outcomes: [habit.id: .caughtMyself], newHabits: [habit])
        XCTAssertTrue(saved)
        ui.finishHabitCheckIn(plan.id, afterCompletion: true)
        XCTAssertEqual(ui.path, [.session(id: plan.id), .complete(id: plan.id)])
        ui.back()
        XCTAssertEqual(ui.path, [.session(id: plan.id)])
        XCTAssertEqual(ui.posts, previousPosts)
        XCTAssertEqual(ui.reflection(forSession: plan.id)?.checkIns.first?.outcome, .caughtMyself)
        XCTAssertTrue(ui.canShareMemory(for: plan))

        let memory = try XCTUnwrap(ui.publish(plan.id, media: [], caption: "Good rounds", people: plan.going))
        XCTAssertEqual(memory.post.caption, "Good rounds")
        XCTAssertFalse(ui.canShareMemory(for: plan))
    }

    @MainActor func testPlanCompletionWaitsForExplicitPublish() async throws {
        let ui = AppModel(live: false)
        let plan = Session(id: "quick-log-plan", title: "Open training", day: "Thu", date: 5, month: "Nov", time: "16:30", gym: "Ralph Gracie", organizer: "me",
                           people: [Attendee(id: "me", status: .going), Attendee(id: "kenji", status: .going), Attendee(id: "sarah", status: .invited)],
                           note: "Work on guard retention", focusItems: [TrainingFocus(title: "Frames")], startsAt: Date().addingTimeInterval(-60))
        ui.upcoming = [plan]; ui.completedSessions = []; ui.posts = []; ui.quickLogs = []; ui.toComplete = nil; ui.drafts = []
        ui.path = []

        ui.go(.complete(id: plan.id))
        XCTAssertEqual(ui.path, [.complete(id: plan.id)])
        XCTAssertEqual(ui.findSession(plan.id), plan)
        XCTAssertNil(ui.trainingCompletionStatus(plan))
        XCTAssertNil(ui.toast)
        XCTAssertTrue(ui.quickLogs.isEmpty)
        XCTAssertTrue(ui.completedSessions.isEmpty)
        XCTAssertTrue(ui.posts.isEmpty)
        ui.back()
        XCTAssertEqual(ui.findSession(plan.id), plan, "Closing the composer leaves the plan unchanged")

        ui.go(.complete(id: plan.id))
        let saved = await ui.saveSessionPhoto(plan.id, photo: "training-photo")
        XCTAssertTrue(saved)
        var withPhoto = plan
        withPhoto.photos = ["training-photo"]
        XCTAssertEqual(ui.findSession(plan.id), withPhoto, "Saving a photo must preserve all plan details and attendance")
        XCTAssertNil(ui.trainingCompletionStatus(plan))
        XCTAssertTrue(ui.posts.isEmpty)
        ui.back()
        XCTAssertNil(ui.trainingCompletionStatus(plan), "A photo alone does not complete the plan")
        let result = try XCTUnwrap(ui.publish(plan.id, photo: "training-photo", caption: "", people: plan.going))
        XCTAssertEqual(result.post.photo, "training-photo")
        XCTAssertEqual(result.post.focusItems, plan.focusItems)
        XCTAssertEqual(ui.completedSessions.count, 1)
        XCTAssertEqual(ui.completedSessions.first?.id, plan.id)
        XCTAssertEqual(ui.completedSessions.first?.note, plan.note)
        XCTAssertEqual(ui.completedSessions.first?.startsAt, plan.startsAt)
        XCTAssertEqual(ui.completedSessions.first?.gym, plan.gym)
        XCTAssertEqual(ui.completedSessions.first?.people.filter(\.attended).map(\.id), ["me", "kenji"])
        XCTAssertEqual(ui.posts.count, 1)
        XCTAssertTrue(ui.quickLogs.isEmpty)
        XCTAssertTrue(ui.upcoming.isEmpty)
        XCTAssertEqual(ui.trainingCompletionStatus(plan), .completed)
        XCTAssertFalse(ui.canCompleteTraining(plan))
    }
}

extension TrainingCalendarTests {
    @MainActor func testActivityTapLogsPlannedDayAndLaterHitsFeedTechniqueCharts() async throws {
        let ui = AppModel(live: false)
        let plan = Session(id: "today-plan", title: "Rolls", day: "Thu", date: 5, month: "Nov", time: "07:00", gym: "Gym", organizer: "me",
                           people: [Attendee(id: "me", status: .going)], startsAt: Date().addingTimeInterval(-60))
        ui.upcoming = [plan]; ui.completedSessions = []; ui.toComplete = nil; ui.drafts = []; ui.quickLogs = []; ui.posts = []
        let created = await ui.createQuickLog(Date(), inline: true)
        let log = try XCTUnwrap(created)
        XCTAssertEqual(ui.dayLogs(Date()).map(\.id), [log.id])
        XCTAssertEqual(ui.toast?.inline, true, "Activity keeps Training logged · Undo on the week card")
        XCTAssertTrue(ui.canUndoTrainingToast(try XCTUnwrap(ui.toast?.id)))
        XCTAssertEqual(ui.upcoming.first, plan, "A quick log never completes the plan")
        XCTAssertFalse(ui.openPlans(Date()).isEmpty, "The calendar badge stays")
        XCTAssertNil(ui.quickLogHitsByID[log.id], "A tap alone adds nothing to the technique charts")

        ui.setQuickLogHits(log.id, counts: ["heel-hook": 2, "armbar": 1, "back-take": 0])
        XCTAssertEqual(ui.quickLogHitsByID[log.id]?.map(\.count), [2, 1])
        let history = TechniqueTrendHistory(logs: ui.quickLogs, hitsByID: ui.quickLogHitsByID)
        XCTAssertEqual(history.trends.first { $0.id == "heel hook" }?.thisWeekTotal, 2)
        XCTAssertEqual(history.trends.first { $0.id == "armbar" }?.thisWeekTotal, 1)

        ui.setQuickLogHits(log.id, counts: [:])
        XCTAssertNil(ui.quickLogHitsByID[log.id])
        ui.setQuickLogHits("missing", counts: ["heel-hook": 1])
        XCTAssertNil(ui.quickLogHitsByID["missing"], "Hits only attach to an existing quick log")
    }

    @MainActor func testLaterHitsKeepSnapshotsForRemovedTechniques() async throws {
        let ui = AppModel(live: false)
        ui.upcoming = []; ui.completedSessions = []; ui.toComplete = nil; ui.drafts = []; ui.quickLogs = []
        let created = await ui.createQuickLog(Date(), inline: true)
        let log = try XCTUnwrap(created)
        ui.setQuickLogHits(log.id, counts: ["armbar": 3])
        ui.removeQuickLogTechnique("armbar")
        ui.setQuickLogHits(log.id, counts: ["heel-hook": 1])
        XCTAssertEqual(Set(ui.quickLogHitsByID[log.id]?.map(\.name) ?? []), ["Heel hook", "Armbar"])
    }

    @MainActor func testRhythmCountsQuickLogsAndStartedPlans() {
        let ui = AppModel(live: false)
        let calendar = TrainingCalendar.calendar, now = Date()
        let yesterday = calendar.date(byAdding: .day, value: -1, to: now)!
        let twoDaysAgo = calendar.date(byAdding: .day, value: -2, to: now)!
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now)!
        func plan(_ id: String, _ start: Date, organizer: String = "me", status: RSVP = .going) -> Session {
            Session(id: id, title: "Rolls", day: "Thu", date: 5, month: "Nov", time: "07:00", gym: "Gym", organizer: organizer,
                    people: [Attendee(id: "me", status: status), Attendee(id: "kenji", status: .going)], startsAt: start)
        }
        ui.upcoming = [plan("hosted", yesterday), plan("invited", twoDaysAgo, organizer: "kenji", status: .invited), plan("later", tomorrow)]
        ui.completedSessions = []; ui.toComplete = nil; ui.drafts = []; ui.posts = []
        ui.quickLogs = [QuickLog(id: "log", loggedOn: TrainingCalendar.key(twoDaysAgo), loggedAt: twoDaysAgo, timezone: TimeZone.current.identifier)]
        let planDays = ui.rhythmPlanDays(now: now)
        XCTAssertTrue(ui.isTrainedDay(yesterday, planDays: planDays), "A started plan you host counts")
        XCTAssertTrue(ui.isTrainedDay(twoDaysAgo, planDays: planDays), "A quick log counts")
        XCTAssertFalse(planDays.contains(calendar.startOfDay(for: twoDaysAgo)), "An unanswered invitation is not a plan of yours")
        XCTAssertFalse(ui.isTrainedDay(tomorrow, planDays: planDays), "A future plan has not been trained yet")
        let rhythm = ui.quickLogRhythm(now: now)
        XCTAssertTrue(rhythm.isTrained(yesterday))
        XCTAssertTrue(rhythm.isTrained(twoDaysAgo))
        XCTAssertFalse(rhythm.isTrained(tomorrow))
        XCTAssertEqual(rhythm.visibleCount, 2)
    }
}

extension TrainingCalendarTests {
    @MainActor private func liveQuickLogModel() -> (AppModel, TrainingRuntimeStub) {
        let ui = AppModel(live: true), runtime = TrainingRuntimeStub()
        ui.runtime = runtime
        ui.quickTrainingLogBackendAvailable = true
        return (ui, runtime)
    }

    @MainActor func testDayQueueReplaysFirstRequestAndKeepsLatestTapVisible() async throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let account = UUID().uuidString, day = Date()
        let (ui, runtime) = liveQuickLogModel()
        ui.loadQuickLogTechniques(account: account, defaults: defaults)
        ui.quickLogDayAvailable = true
        let started = expectation(description: "First write started")
        var held: CheckedContinuation<QuickLogDaySave, Never>?
        var original: QuickLogDayWrite?
        runtime.daySave = { write in
            original = write
            started.fulfill()
            return await withCheckedContinuation { held = $0 }
        }
        let first = try XCTUnwrap(ui.toggleQueuedDay(day))
        await fulfillment(of: [started], timeout: 1)
        XCTAssertNil(ui.toggleQueuedDay(day))
        let latest = try XCTUnwrap(ui.toggleQueuedDay(day))
        ui.applyServerQuickLogs([first])
        XCTAssertEqual(ui.dayLogs(day), [latest])

        ui.resetTrainingActions()
        held?.resume(returning: .accepted(first, []))
        let (restored, transport) = liveQuickLogModel()
        restored.loadQuickLogTechniques(account: account, defaults: defaults)
        restored.quickLogDayAvailable = true
        let drained = expectation(description: "First and latest writes replayed")
        var writes: [QuickLogDayWrite] = []
        transport.daySave = { write in
            writes.append(write)
            if writes.count == 2 { drained.fulfill() }
            return .accepted(write.row, write.removed)
        }
        restored.applyServerQuickLogs([])
        XCTAssertEqual(restored.dayLogs(day), [latest])
        await fulfillment(of: [drained], timeout: 1)
        XCTAssertEqual(writes.map { $0.row?.id }, [first.id, latest.id])
        XCTAssertEqual(writes.first?.key, original?.key)
        XCTAssertTrue(writes.last?.removed.contains(first.id) == true)
        restored.applyServerQuickLogs([first])
        XCTAssertEqual(restored.dayLogs(day), [latest])
    }

    @MainActor func testUntrackDayClearsLegacyDuplicatesAndHitsButKeepsPlansAndAttendance() async throws {
        let ui = AppModel(live: false)
        let day = Date()
        let otherDay = TrainingCalendar.calendar.date(byAdding: .day, value: -1, to: day)!
        let plan = Session(id: "plan", title: "Rolls", day: "Mon", date: 1, month: "Dec", time: "18:00", gym: "Gym", organizer: "me",
                           people: [Attendee(id: "me", status: .going)], startsAt: day)
        let attended = Session(id: "attended", title: "Class", day: "Mon", date: 1, month: "Dec", time: "17:00", gym: "Gym", organizer: "me",
                               people: [Attendee(id: "me", status: .going, attended: true)], startsAt: day)
        ui.upcoming = [plan]; ui.completedSessions = [attended]; ui.toComplete = nil; ui.drafts = []
        ui.quickLogs = [
            QuickLog(id: "old", loggedOn: TrainingCalendar.key(day), loggedAt: day.addingTimeInterval(-60), timezone: "UTC"),
            QuickLog(id: "new", loggedOn: TrainingCalendar.key(day), loggedAt: day, timezone: "UTC"),
            QuickLog(id: "other", loggedOn: TrainingCalendar.key(otherDay), loggedAt: otherDay, timezone: "UTC"),
        ]
        ui.setQuickLogHits("old", counts: ["heel-hook": 2])
        XCTAssertTrue(ui.isQuickLogDayTracked(day))
        let removal = try XCTUnwrap(ui.untrackQuickLogDayNow(day))
        XCTAssertFalse(ui.isQuickLogDayTracked(day), "The Quick Log stamp clears immediately, even with attendance")
        XCTAssertTrue(ui.isTrainedDay(day, planDays: []), "Attendance still counts in Stats")
        XCTAssertTrue(ui.dayLogs(day).isEmpty, "One tap clears all quick logs immediately")
        XCTAssertEqual(ui.dayLogs(otherDay).map(\.id), ["other"])
        let saved = await removal.value
        XCTAssertTrue(saved)
        XCTAssertNil(ui.quickLogHitsByID["old"])
        XCTAssertEqual(ui.upcoming, [plan])
        XCTAssertEqual(ui.daySessions(day).map(\.id), [attended.id])
        XCTAssertFalse(ui.isUntrackingQuickLogDay(day))
        XCTAssertNotNil(ui.logTrainingNow(day), "The cleared day can be tracked again")
        XCTAssertTrue(ui.isQuickLogDayTracked(day))
        XCTAssertEqual(ui.dayLogs(day).count, 1)
    }

    @MainActor func testUntrackDayWaitsForPendingCreateAndIgnoresRepeatRemoval() async throws {
        let (ui, runtime) = liveQuickLogModel()
        let createStarted = expectation(description: "Create started")
        var resumeCreate: CheckedContinuation<Bool, Never>?
        var operations: [String] = []
        runtime.command = { operation, _ in
            operations.append(operation)
            if operation == "create_quick_log" {
                createStarted.fulfill()
                return await withCheckedContinuation { resumeCreate = $0 }
            }
            return true
        }
        let day = Date()
        let log = try XCTUnwrap(ui.logTrainingNow(day))
        await fulfillment(of: [createStarted], timeout: 1)
        let removal = try XCTUnwrap(ui.untrackQuickLogDayNow(day))
        XCTAssertTrue(ui.dayLogs(day).isEmpty)
        XCTAssertFalse(ui.canUndoActivityTraining)
        XCTAssertTrue(ui.isUntrackingQuickLogDay(day))
        XCTAssertNil(ui.untrackQuickLogDayNow(day))
        XCTAssertFalse(ui.busy)
        ui.applyServerQuickLogs([log])
        XCTAssertTrue(ui.dayLogs(day).isEmpty, "A stale snapshot cannot re-track the day")
        resumeCreate?.resume(returning: true)
        let saved = await removal.value
        XCTAssertTrue(saved)
        XCTAssertEqual(operations, ["create_quick_log", "delete_quick_log"])
        XCTAssertFalse(ui.isUntrackingQuickLogDay(day))
        XCTAssertTrue(ui.dayLogs(day).isEmpty)
    }

    @MainActor func testFailedUntrackRestoresLogsAndHitsAndAllowsRetry() async throws {
        let (ui, runtime) = liveQuickLogModel()
        let day = Date()
        let log = QuickLog(id: "saved", loggedOn: TrainingCalendar.key(day), loggedAt: day, timezone: "UTC",
                           hits: [QuickLogHit(id: "heel-hook", name: "Heel hook", count: 2)])
        ui.applyServerQuickLogs([log], serverDetailsAuthoritative: true)
        runtime.command = { _, _ in false }
        let removal = try XCTUnwrap(ui.untrackQuickLogDayNow(day))
        XCTAssertTrue(ui.dayLogs(day).isEmpty)
        let saved = await removal.value
        XCTAssertFalse(saved)
        XCTAssertEqual(ui.dayLogs(day).map(\.id), ["saved"])
        XCTAssertEqual(ui.quickLogHitsByID["saved"]?.first?.count, 2)
        XCTAssertTrue(ui.canRemoveQuickLog(on: day))
        XCTAssertEqual(ui.toast?.message, "Couldn't untrack the day. Try again.")
        runtime.command = { _, _ in true }
        let retry = try XCTUnwrap(ui.untrackQuickLogDayNow(day))
        let retried = await retry.value
        XCTAssertTrue(retried)
        XCTAssertTrue(ui.dayLogs(day).isEmpty)
    }

    @MainActor func testOneTapLogAppearsBeforeTheLiveSaveFinishesAndRapidTapsEachCount() async throws {
        let (ui, runtime) = liveQuickLogModel()
        var pending: [CheckedContinuation<Bool, Never>] = []
        var operations: [String] = []
        let started = expectation(description: "Both saves started")
        started.expectedFulfillmentCount = 2
        runtime.command = { operation, _ in
            operations.append(operation); started.fulfill()
            return await withCheckedContinuation { pending.append($0) }
        }
        let day = Date()
        let first = try XCTUnwrap(ui.logTrainingNow(day))
        XCTAssertEqual(ui.dayLogs(day).map(\.id), [first.id], "The day fills before the server answers")
        XCTAssertEqual(ui.toast?.message, "Training logged")
        XCTAssertEqual(ui.toast?.inline, true)
        XCTAssertFalse(ui.savingTraining, "A one-tap save never locks the app")
        XCTAssertFalse(ui.busy)
        let second = try XCTUnwrap(ui.logTrainingNow(day), "A second tap while the first is saving adds another log")
        let saves = [ui.quickLogSaves[first.id], ui.quickLogSaves[second.id]].compactMap { $0 }
        XCTAssertEqual(saves.count, 2)
        await fulfillment(of: [started], timeout: 1)
        XCTAssertEqual(operations, ["create_quick_log", "create_quick_log"])
        pending.forEach { $0.resume(returning: true) }
        for save in saves { let saved = await save.value; XCTAssertTrue(saved) }
        XCTAssertEqual(ui.entryCount(day), 2)
        XCTAssertTrue(ui.quickLogSaves.isEmpty)
    }

    @MainActor func testFailedOneTapSaveTakesTheLogBackOffWithInlineError() async throws {
        let (ui, runtime) = liveQuickLogModel()
        runtime.command = { _, _ in false }
        let day = Date()
        let log = try XCTUnwrap(ui.logTrainingNow(day))
        ui.setQuickLogHits(log.id, counts: ["heel-hook": 2])
        XCTAssertNotNil(ui.quickLogHitsByID[log.id])
        let save = try XCTUnwrap(ui.quickLogSaves[log.id])
        let saved = await save.value
        XCTAssertFalse(saved)
        XCTAssertTrue(ui.dayLogs(day).isEmpty)
        XCTAssertNil(ui.quickLogHitsByID[log.id], "Hits counted on a log that failed to save are dropped too")
        XCTAssertEqual(ui.toast?.message, "Couldn't save training. Try again.")
        XCTAssertEqual(ui.toast?.variant, .danger)
        XCTAssertEqual(ui.toast?.inline, true)
        XCTAssertNil(ui.trainingUndo)
    }

    @MainActor func testUndoWaitsForAPendingSaveSoTheDeleteNeverOvertakesTheCreate() async throws {
        let (ui, runtime) = liveQuickLogModel()
        var operations: [String] = []
        var resume: CheckedContinuation<Bool, Never>?
        let started = expectation(description: "Create started")
        runtime.command = { operation, _ in
            operations.append(operation)
            guard operation == "create_quick_log" else { return true }
            started.fulfill()
            return await withCheckedContinuation { resume = $0 }
        }
        let day = Date()
        let log = try XCTUnwrap(ui.logTrainingNow(day))
        let toast = try XCTUnwrap(ui.toast)
        await fulfillment(of: [started], timeout: 1)
        let undo = try XCTUnwrap(ui.undoTrainingToastNow(toast.id))
        XCTAssertEqual(operations, ["create_quick_log"], "Undo waits for the create")
        XCTAssertFalse(ui.quickLogs.contains { $0.id == log.id }, "The UI removes the log while its create is still pending")
        XCTAssertNil(ui.toast)
        XCTAssertFalse(ui.busy, "Undo does not block the app while waiting for the create")
        ui.applyServerQuickLogs([log])
        XCTAssertTrue(ui.dayLogs(day).isEmpty, "A stale snapshot cannot undo the local removal")
        resume?.resume(returning: true)
        await undo.value
        XCTAssertEqual(operations, ["create_quick_log", "delete_quick_log"])
        XCTAssertFalse(ui.quickLogs.contains { $0.id == log.id })
        ui.applyServerQuickLogs([])
        XCTAssertTrue(ui.dayLogs(day).isEmpty, "An undone log never comes back from the local list")
        ui.applyServerQuickLogs([log])
        XCTAssertTrue(ui.dayLogs(day).isEmpty, "Even a late read after the delete must not resurrect the log")
    }

    @MainActor func testUndoRemovesLogAndCountsBeforeDeleteFinishesAndAllowsAnotherLog() async throws {
        let (ui, runtime) = liveQuickLogModel()
        runtime.command = { _, _ in true }
        let day = Date()
        let log = try XCTUnwrap(ui.logTrainingNow(day))
        _ = await ui.quickLogSaves[log.id]?.value
        ui.setQuickLogHits(log.id, counts: ["heel-hook": 3])
        let toast = try XCTUnwrap(ui.toast)
        let started = expectation(description: "Delete started")
        var resume: CheckedContinuation<Bool, Never>?
        var deletes = 0
        runtime.command = { operation, _ in
            guard operation == "delete_quick_log" else { return true }
            deletes += 1
            started.fulfill()
            return await withCheckedContinuation { resume = $0 }
        }
        let undo = Task { await ui.undoTrainingToast(toast.id) }
        await fulfillment(of: [started], timeout: 1)
        XCTAssertTrue(ui.dayLogs(day).isEmpty)
        XCTAssertTrue(TechniqueTrendHistory(logs: ui.quickLogs, hitsByID: ui.quickLogHitsByID).trends.isEmpty, "Counts disappear with the log before the delete finishes")
        XCTAssertNil(ui.toast)
        XCTAssertFalse(ui.busy)
        await ui.undoTrainingToast(toast.id)
        XCTAssertEqual(deletes, 1, "A repeated Undo tap must not submit another delete")
        ui.applyServerQuickLogs([log])
        XCTAssertTrue(ui.dayLogs(day).isEmpty)
        let next = try XCTUnwrap(ui.logTrainingNow(day), "Logging remains available while Undo saves")
        _ = await ui.quickLogSaves[next.id]?.value
        let nextToast = ui.toast?.id
        resume?.resume(returning: true)
        await undo.value
        XCTAssertEqual(ui.dayLogs(day).map(\.id), [next.id])
        XCTAssertNil(ui.quickLogHitsByID[log.id])
        XCTAssertEqual(ui.toast?.id, nextToast, "An older Undo result cannot dismiss a newer log's toast")
    }

    @MainActor func testFailedUndoRestoresLogCountsAndRetryWithoutLosingNewLogs() async throws {
        let (ui, runtime) = liveQuickLogModel()
        runtime.command = { _, _ in true }
        let day = Date()
        let log = try XCTUnwrap(ui.logTrainingNow(day))
        _ = await ui.quickLogSaves[log.id]?.value
        ui.setQuickLogHits(log.id, counts: ["heel-hook": 4])
        let toast = try XCTUnwrap(ui.toast)
        let started = expectation(description: "Delete started")
        var resume: CheckedContinuation<Bool, Never>?
        runtime.command = { operation, _ in
            guard operation == "delete_quick_log" else { return true }
            started.fulfill()
            return await withCheckedContinuation { resume = $0 }
        }
        let undo = Task { await ui.undoTrainingToast(toast.id) }
        await fulfillment(of: [started], timeout: 1)
        XCTAssertTrue(ui.dayLogs(day).isEmpty)
        // An unrelated server log arriving during the request must survive rollback.
        let other = QuickLog(id: "other", loggedOn: log.loggedOn, loggedAt: day.addingTimeInterval(-60), timezone: log.timezone)
        ui.applyServerQuickLogs([log, other])
        resume?.resume(returning: false)
        await undo.value
        XCTAssertEqual(Set(ui.dayLogs(day).map(\.id)), [log.id, other.id])
        XCTAssertEqual(ui.quickLogHitsByID[log.id]?.first?.count, 4)
        let retry = try XCTUnwrap(ui.toast)
        XCTAssertEqual(retry.message, "Couldn't undo. Try again.")
        XCTAssertTrue(ui.canUndoTrainingToast(retry.id))
        runtime.command = { _, _ in true }
        await ui.undoTrainingToast(retry.id)
        XCTAssertEqual(ui.dayLogs(day).map(\.id), [other.id])
        XCTAssertNil(ui.quickLogHitsByID[log.id])
    }

    @MainActor func testUndoOfFailedCreateStaysRemovedWithoutSendingDeleteOrShowingSaveError() async throws {
        let (ui, runtime) = liveQuickLogModel()
        let started = expectation(description: "Create started")
        var resume: CheckedContinuation<Bool, Never>?
        var operations: [String] = []
        runtime.command = { operation, _ in
            operations.append(operation)
            started.fulfill()
            return await withCheckedContinuation { resume = $0 }
        }
        let log = try XCTUnwrap(ui.logTrainingNow(Date()))
        let toast = try XCTUnwrap(ui.toast)
        await fulfillment(of: [started], timeout: 1)
        let undo = Task { await ui.undoTrainingToast(toast.id) }
        let deadline = Date().addingTimeInterval(1)
        while !ui.quickLogs.isEmpty, Date() < deadline { await Task.yield() }
        XCTAssertTrue(ui.quickLogs.isEmpty)
        resume?.resume(returning: false)
        await undo.value
        XCTAssertEqual(operations, ["create_quick_log"])
        XCTAssertTrue(ui.quickLogs.isEmpty)
        XCTAssertNil(ui.toast)
        ui.applyServerQuickLogs([log])
        XCTAssertTrue(ui.quickLogs.isEmpty)
    }

    @MainActor func testUndoResultAfterAccountClearingCannotRestoreLogOrToast() async throws {
        let (ui, runtime) = liveQuickLogModel()
        runtime.command = { _, _ in true }
        let log = try XCTUnwrap(ui.logTrainingNow(Date()))
        _ = await ui.quickLogSaves[log.id]?.value
        let toast = try XCTUnwrap(ui.toast)
        let started = expectation(description: "Delete started")
        var resume: CheckedContinuation<Bool, Never>?
        runtime.command = { _, _ in
            started.fulfill()
            return await withCheckedContinuation { resume = $0 }
        }
        let undo = Task { await ui.undoTrainingToast(toast.id) }
        await fulfillment(of: [started], timeout: 1)
        ui.clearLiveData()
        resume?.resume(returning: false)
        await undo.value
        XCTAssertTrue(ui.quickLogs.isEmpty)
        XCTAssertTrue(ui.quickLogHitsByID.isEmpty)
        XCTAssertNil(ui.toast)
    }

    @MainActor func testSnapshotsKeepSavedLogsUntilTheServerReturnsThem() async throws {
        let (ui, runtime) = liveQuickLogModel()
        runtime.command = { _, _ in true }
        let day = Date()
        let log = try XCTUnwrap(ui.logTrainingNow(day))
        let save = try XCTUnwrap(ui.quickLogSaves[log.id])
        _ = await save.value
        let other = QuickLog(id: "server-log", loggedOn: TrainingCalendar.key(day), loggedAt: day.addingTimeInterval(-60), timezone: TimeZone.current.identifier)
        ui.applyServerQuickLogs([other])
        XCTAssertEqual(Set(ui.dayLogs(day).map(\.id)), [other.id, log.id], "A snapshot read before the save keeps the new log on screen")
        ui.applyServerQuickLogs([other, log])
        XCTAssertEqual(ui.dayLogs(day).count, 2, "Once returned by the server it isn't listed twice")
        ui.applyServerQuickLogs([other])
        XCTAssertEqual(ui.dayLogs(day).map(\.id), [other.id], "After the server has returned it, the server's list wins")
    }

    @MainActor func testAccountClearingDiscardsAPendingOneTapSave() async throws {
        let (ui, runtime) = liveQuickLogModel()
        var resume: CheckedContinuation<Bool, Never>?
        let started = expectation(description: "Create started")
        runtime.command = { _, _ in
            started.fulfill()
            return await withCheckedContinuation { resume = $0 }
        }
        let log = try XCTUnwrap(ui.logTrainingNow(Date()))
        let save = try XCTUnwrap(ui.quickLogSaves[log.id])
        await fulfillment(of: [started], timeout: 1)
        ui.clearLiveData()
        resume?.resume(returning: false)
        let saved = await save.value
        XCTAssertFalse(saved)
        XCTAssertTrue(ui.quickLogs.isEmpty)
        XCTAssertNil(ui.toast, "A result for the previous account shows nothing in the next one")
        ui.applyServerQuickLogs([])
        XCTAssertTrue(ui.quickLogs.isEmpty)
    }
}


final class OptimisticFocusChecklistTests: XCTestCase {
    @MainActor
    private func fixture() -> (AppModel, TrainingRuntimeStub, Session) {
        let ui = AppModel(live: true)
        let runtime = TrainingRuntimeStub()
        ui.runtime = runtime
        let session = Session(id: "focus-session", title: "Open mat", day: "Tue", date: 3, month: "Nov",
                              time: "10 AM", gym: "Academy", organizer: "me", privacy: .friends,
                              people: [Attendee(id: "me", status: .going)],
                              focusItems: [TrainingFocus(title: "Passing", children: [TrainingFocus(title: "Underhook")], goalID: "goal"),
                                           TrainingFocus(title: "Escapes")], startsAt: Date().addingTimeInterval(-60))
        ui.upcoming = [session]
        return (ui, runtime, session)
    }

    @MainActor
    func testRapidChecksRenderImmediatelyAndSaveSeriallyAgainstRefreshedOutline() async throws {
        let (ui, runtime, session) = fixture()
        let started = expectation(description: "First save suspended")
        var release: CheckedContinuation<Bool, Never>?
        var writes: [[TrainingFocus]] = []
        runtime.focusSave = { _, items in
            writes.append(items)
            if writes.count == 1 {
                return await withCheckedContinuation { release = $0; started.fulfill() }
            }
            return true
        }
        let first = session.focusItems[0].id, second = session.focusItems[1].id
        ui.setSessionFocusCompleted(session.id, itemID: first, completed: true)
        XCTAssertTrue(ui.displayedFocusItems(for: session)[0].isCompleted, "No network wait before rendering")
        XCTAssertFalse(ui.busy)
        let save = try XCTUnwrap(ui.focusCheckSaves[session.id])
        await fulfillment(of: [started], timeout: 2)
        ui.setSessionFocusCompleted(session.id, itemID: first, completed: false)
        ui.setSessionFocusCompleted(session.id, itemID: second, completed: true)
        XCTAssertEqual(ui.displayedFocusItems(for: session).map(\.isCompleted), [false, true])
        XCTAssertEqual(writes.count, 1, "Taps queue behind the current versioned write")
        // A refresh can update other fields while the first write is in flight.
        ui.upcoming[0].focusItems[0].title = "Updated passing"
        let refreshed = try XCTUnwrap(ui.findSession(session.id))
        XCTAssertEqual(ui.displayedFocusItems(for: refreshed).map(\.isCompleted), [false, true])
        release?.resume(returning: true)
        await save.value
        XCTAssertEqual(writes.count, 2)
        XCTAssertEqual(writes.last?.map(\.isCompleted), [false, true])
        XCTAssertEqual(writes.last?.first?.title, "Updated passing")
        XCTAssertEqual(writes.last?.first?.children, session.focusItems[0].children)
        XCTAssertEqual(writes.last?.first?.goalID, "goal")
        XCTAssertEqual(ui.findSession(session.id)?.focusItems.map(\.isCompleted), [false, true])
        XCTAssertNil(ui.focusCheckSaves[session.id])
        XCTAssertFalse(ui.busy)
    }

    @MainActor
    func testFailedSaveRollsBackChecksAndAllowsRetry() async throws {
        let (ui, runtime, session) = fixture()
        let item = session.focusItems[0].id
        ui.setSessionFocusCompleted(session.id, itemID: item, completed: true)
        let failed = try XCTUnwrap(ui.focusCheckSaves[session.id])
        XCTAssertTrue(ui.displayedFocusItems(for: session)[0].isCompleted)
        await failed.value
        XCTAssertEqual(ui.displayedFocusItems(for: session), session.focusItems)
        XCTAssertEqual(ui.findSession(session.id), session)
        XCTAssertNotNil(ui.toast)
        runtime.focusSave = { _, _ in true }
        ui.setSessionFocusCompleted(session.id, itemID: item, completed: true)
        let retry = try XCTUnwrap(ui.focusCheckSaves[session.id])
        await retry.value
        XCTAssertTrue(try XCTUnwrap(ui.findSession(session.id)).focusItems[0].isCompleted)
    }

    @MainActor
    func testAccountResetDiscardsPendingChecksAndIgnoresLateCompletion() async throws {
        let (ui, runtime, session) = fixture()
        let started = expectation(description: "Save suspended")
        var release: CheckedContinuation<Bool, Never>?
        runtime.focusSave = { _, _ in
            await withCheckedContinuation { release = $0; started.fulfill() }
        }
        ui.setSessionFocusCompleted(session.id, itemID: session.focusItems[0].id, completed: true)
        let save = try XCTUnwrap(ui.focusCheckSaves[session.id])
        await fulfillment(of: [started], timeout: 2)
        ui.clearLiveData()
        release?.resume(returning: true)
        await save.value
        XCTAssertNil(ui.findSession(session.id))
        XCTAssertEqual(ui.displayedFocusItems(for: session), session.focusItems)
        XCTAssertNil(ui.toast)
        XCTAssertTrue(ui.focusCheckSaves.isEmpty)
    }
}

final class FollowSuggestionTests: XCTestCase {
    @MainActor
    func testSuggestionsGiveOneReasonEachStrongestFirst() async {
        let ui = AppModel(live: false)
        await ui.loadFollowSuggestions()
        let suggestions = ui.followSuggestions()
        XCTAssertEqual(Set(suggestions.map(\.id)).count, suggestions.count, "Each person appears once")
        XCTAssertFalse(suggestions.contains { $0.id == "me" || ui.isFollowing($0.id) || ui.friendship($0.id) != nil },
                       "Never yourself or people you already train with")
        func rank(_ reason: FollowSuggestion.Reason) -> Int {
            switch reason {
            case .contact: return 0
            case .partners: return 1
            case .gym: return 2
            }
        }
        XCTAssertEqual(suggestions.map { rank($0.reason) }, suggestions.map { rank($0.reason) }.sorted(),
                       "Contacts, then partners' partners, then gym mates")
        XCTAssertEqual(Set(suggestions.map { rank($0.reason) }), [0, 1, 2], "The sample shows all three sources")
        let partnerCounts = suggestions.compactMap { s -> Int? in if case .partners(let ids) = s.reason { ids.count } else { nil } }
        XCTAssertEqual(partnerCounts, partnerCounts.sorted(by: >), "Most shared partners first")
        XCTAssertTrue(suggestions.allSatisfy { s in
            if case .gym(let gym) = s.reason { gym == ui.me.gym } else { true }
        })
        XCTAssertGreaterThan(suggestions.count, AppModel.followSuggestionLimit, "The sample overflows into See all")
    }

    @MainActor
    func testContactsWinOverOtherReasons() {
        let ui = AppModel(live: false)
        guard let rafa = ui.circle.first(where: { !$0.mutual.isEmpty && !ui.isFollowing($0.id) }) else { return XCTFail("needs a circle member") }
        ui.rememberContactMatches([ui.person(rafa.id)])
        XCTAssertEqual(ui.followSuggestions().first { $0.id == rafa.id }?.reason, .contact)
    }

    @MainActor
    func testDismissHidesUntilSomeoneNewQualifies() async {
        let ui = AppModel(live: false)
        await ui.loadFollowSuggestions()
        XCTAssertTrue(ui.showsFollowSuggestions())
        let previous = ui.dismissFollowSuggestions()
        XCTAssertNil(previous)
        XCTAssertFalse(ui.showsFollowSuggestions(), "The x hides the card at once")
        ui.undoDismissFollowSuggestions(previous)
        XCTAssertTrue(ui.showsFollowSuggestions(), "Undo brings it back")

        ui.dismissFollowSuggestions()
        let newcomer = Person(id: "newcomer", name: "Zoe Quinn", belt: .white, stripes: 0, gym: ui.me.gym, hue: .sky, username: "zoeq")
        ui.gymMates.append(newcomer)
        XCTAssertTrue(ui.showsFollowSuggestions(), "A new gym mate brings the card back")
        ui.dismissFollowSuggestions()
        XCTAssertFalse(ui.showsFollowSuggestions())
        ui.gymMates.removeAll { $0.id == "newcomer" }
        XCTAssertFalse(ui.showsFollowSuggestions(), "Someone leaving the list doesn't bring it back")
    }

    @MainActor
    func testFollowingFromTheCardRemovesTheTile() async {
        let ui = AppModel(live: false)
        await ui.loadFollowSuggestions()
        guard let gymMate = ui.followSuggestions().first(where: { if case .gym = $0.reason { true } else { false } }) else {
            return XCTFail("needs a gym mate")
        }
        XCTAssertTrue(ui.canFollow(gymMate.id), "Gym mates can be followed like a username match")
        ui.setFollowing(gymMate.id, true)
        XCTAssertTrue(ui.isFollowing(gymMate.id))
        XCTAssertFalse(ui.followSuggestions().contains { $0.id == gymMate.id })
        XCTAssertTrue(ui.followSuggestions(keeping: [gymMate.id]).contains { $0.id == gymMate.id },
                      "The tile stays briefly to say Following")
    }

    @MainActor
    func testNoGymMeansNoGymMatesAndNothingLeftHidesTheCard() async {
        let ui = AppModel(live: false)
        ui.me.gym = "  "
        await ui.loadFollowSuggestions()
        XCTAssertTrue(ui.gymMates.isEmpty)
        XCTAssertFalse(ui.followSuggestions().contains { if case .gym = $0.reason { true } else { false } })
        ui.contactSuggestions = []
        ui.circle = []
        XCTAssertTrue(ui.followSuggestions().isEmpty)
        XCTAssertFalse(ui.showsFollowSuggestions(), "Nobody eligible, no card")
    }

    @MainActor
    func testDismissalIsReadPerAccount() {
        let defaults = UserDefaults(suiteName: "follow-suggestions-\(UUID().uuidString)")!
        defaults.set(["rafa", "tom"], forKey: "matmonkeys.followSuggestions.dismissed.account-a")
        let ui = AppModel(live: false)
        ui.loadFollowSuggestionState(account: "account-a", defaults: defaults)
        XCTAssertEqual(ui.dismissedSuggestionIDs, ["rafa", "tom"])
        ui.loadFollowSuggestionState(account: "account-b", defaults: defaults)
        XCTAssertNil(ui.dismissedSuggestionIDs, "Another account starts with the card showing")
    }
}

final class RollCallTests: XCTestCase {
    @MainActor
    func testOnboardingIntroductionsDoNotWaitForContactMatching() {
        let ui = AppModel(live: false)
        ui.isSignedIn = true
        ui.onboardingRollCall = true

        ui.beginOnboardingIntroductions()
        XCTAssertTrue(ui.onboardingIntroductionVisible)
        XCTAssertEqual(ui.onboardingIntroduction, .widgets)
    }

    @MainActor
    func testSearchFindsSavedNamesAndUsernames() {
        let dani = Person(id: "dani", name: "Daniela Ruiz", belt: .blue, stripes: 0, gym: "Northside", hue: .mint, username: "dani_rolls")
        let match = RollCallMatch(person: dani, contactName: "Coach Quỳnh/Lộc")
        let result = RollCallResult(matches: [match])

        XCTAssertEqual(result.searching(for: "  \n "), result, "Clearing search restores the full list in its original order")
        XCTAssertEqual(result.searching(for: "  QUYNH  ").matches, [match])
        XCTAssertEqual(result.searching(for: "loc").matches, [match])
        XCTAssertEqual(result.searching(for: "coach").matches, [match])
        XCTAssertEqual(result.searching(for: "daniela").matches, [match])
        XCTAssertEqual(result.searching(for: "@DANI").matches, [match])
        XCTAssertEqual(result.searching(for: "nobody here"), RollCallResult(matches: []))
    }

    func testPhoneNumbersNormalizeToE164() {
        XCTAssertEqual(PhoneNumbers.e164("(555) 123-4567", callingCode: "1"), "+15551234567")
        XCTAssertEqual(PhoneNumbers.e164("1 555 123 4567", callingCode: "1"), "+15551234567")
        XCTAssertEqual(PhoneNumbers.e164("+1 (555) 123-4567 ext. 89", callingCode: "44"), "+15551234567")
        XCTAssertEqual(PhoneNumbers.e164("011 44 20 7946 0958", callingCode: "1"), "+442079460958")
        XCTAssertEqual(PhoneNumbers.e164("07700 900123", callingCode: "44"), "+447700900123")
        XCTAssertEqual(PhoneNumbers.e164("00 33 6 12 34 56 78", callingCode: "44"), "+33612345678")
        XCTAssertEqual(PhoneNumbers.e164("06 1234 5678", callingCode: "39"), "+390612345678")
        XCTAssertEqual(PhoneNumbers.e164("8 912 345-67-89", callingCode: "7"), "+79123456789")
        XCTAssertNil(PhoneNumbers.e164("555-1234", callingCode: "1"), "local numbers without an area code can't match")
        XCTAssertNil(PhoneNumbers.e164("1-800-FLOWERS", callingCode: "1"), "vanity numbers are skipped")
        XCTAssertNil(PhoneNumbers.e164("07700 900123", callingCode: nil), "national numbers need a region")
        XCTAssertNil(PhoneNumbers.e164("+0 123 456 789", callingCode: "1"))
        XCTAssertNil(PhoneNumbers.e164("", callingCode: "1"))
        XCTAssertEqual(PhoneNumbers.callingCode(region: "gb"), "44")
        XCTAssertEqual(PhoneNumbers.callingCode(region: "US"), "1")
        XCTAssertNil(PhoneNumbers.callingCode(region: nil))
    }

    @MainActor
    func testRollCallResultKeepsOneCardPerMatchedMember() {
        let dani = Person(id: "dani", name: "Dani Ruiz", belt: .blue, stripes: 0, gym: "Northside", hue: .mint, username: "dani")
        let marcus = Person(id: "marcus", name: "Marcus Okafor", belt: .brown, stripes: 1, gym: "Atlas", hue: .sky, username: "marcus")
        let me = Person(id: "me", name: "Me", belt: .blue, stripes: 0, gym: "Atlas", hue: .sun, username: "myself")
        let entries = [
            ContactBook.Entry(name: "Dani nogi Tues", phones: ["+15550000001"]),
            ContactBook.Entry(name: "Dani work", phones: ["+15550000002", "+15550000001"]),
            ContactBook.Entry(name: "Marcus", phones: ["+15550000003"]),
            ContactBook.Entry(name: "Nina Larsen", phones: ["+15550000004", "+15550000005"]),
            ContactBook.Entry(name: "My number", phones: ["+15550000006"]),
            ContactBook.Entry(name: "Marcus work", phones: ["+15550000003"])
        ]
        let result = AppModel.rollCallResult(entries: entries,
                                             matched: ["+15550000001": dani, "+15550000003": marcus, "+15550000006": me])
        let daniMatch = RollCallMatch(person: dani, contactName: "Dani nogi Tues")
        let marcusMatch = RollCallMatch(person: marcus, contactName: "Marcus")
        XCTAssertEqual(result.matches, [daniMatch, marcusMatch])
        XCTAssertEqual(result.trainingPartners(following: ["marcus"]), [marcusMatch])
        XCTAssertEqual(result.newPartners(following: ["marcus"]), [daniMatch])
        XCTAssertEqual(result.searching(for: "MARCUS").trainingPartners(following: ["marcus"]), [marcusMatch])
        XCTAssertTrue(result.newPartners(following: ["dani", "marcus"]).isEmpty)
        XCTAssertEqual(result.trainingPartners(following: ["dani", "marcus"]), result.matches)
        XCTAssertEqual(result.newPartners(following: []), result.matches, "Unfollowing makes a contact available to follow again")
    }

    @MainActor
    func testDemoRollCallFollowsEveryPickWithOneTap() async throws {
        let ui = AppModel(live: false)
        let result = try await ui.runRollCall()
        XCTAssertFalse(result.matches.isEmpty)
        let newPartners = result.newPartners(following: ui.following)
        XCTAssertFalse(newPartners.isEmpty)
        XCTAssertTrue(newPartners.allSatisfy { !ui.isFollowing($0.id) && ui.canFollow($0.id) })
        let existingPartners = result.trainingPartners(following: ui.following)
        XCTAssertFalse(existingPartners.isEmpty)
        ui.followFromRollCall(newPartners.map(\.id))
        XCTAssertTrue(result.matches.allSatisfy { ui.isFollowing($0.id) })
        let again = try await ui.runRollCall()
        XCTAssertEqual(again.matches, result.matches, "Resync keeps already-followed contacts visible")
        XCTAssertEqual(again.trainingPartners(following: ui.following), result.matches)
        XCTAssertTrue(again.newPartners(following: ui.following).isEmpty, "Existing partners never enter the follow picks")
        XCTAssertTrue(existingPartners.allSatisfy { ui.isFollowing($0.id) })
    }

    @MainActor
    func testFindMeByNumberNeedsAConfirmedNumber() async {
        let ui = AppModel(live: false)
        await ui.loadContactDiscovery()
        XCTAssertEqual(ui.contactDiscovery, .unconfirmed)
        let switchedOn = await ui.setContactDiscovery(true)
        XCTAssertFalse(switchedOn)
        let badCode = await ui.confirmPhone("+15550001234", code: "12")
        XCTAssertNotNil(badCode)
        let confirmed = await ui.confirmPhone("+15550001234", code: "123456")
        XCTAssertNil(confirmed)
        XCTAssertEqual(ui.contactDiscovery, ContactDiscovery(phoneConfirmed: true, phoneHint: "1234", discoverable: true))
        let switchedOff = await ui.setContactDiscovery(false)
        XCTAssertTrue(switchedOff)
        XCTAssertEqual(ui.contactDiscovery?.discoverable, false)
    }

    func testContactDiscoveryDecodesServerStatus() throws {
        let status = try JSONDecoder().decode(ContactDiscovery.self,
            from: Data(#"{"phone_confirmed":true,"phone_hint":"4567","discoverable":false}"#.utf8))
        XCTAssertEqual(status, ContactDiscovery(phoneConfirmed: true, phoneHint: "4567", discoverable: false))
    }

    @MainActor
    func testOnboardingPresetStartsWithWidgetsInsteadOfRollCall() async throws {
        let ui = AppModel(live: false)
        ui.run(.onboardingRollCall)
        try await Task.sleep(for: .seconds(1))
        XCTAssertTrue(ui.onboardingRollCall)
        XCTAssertTrue(ui.onboardingIntroductionVisible)
        XCTAssertEqual(ui.onboardingIntroduction, .widgets)
        ui.resetPeopleLookup()
        XCTAssertFalse(ui.onboardingRollCall)
    }

    // MARK: - Story share

    func testStoryTrackHoldsEndsAndPassesThroughKeys() {
        let track = StoryTrack((0, 0), (0.5, 10), (1, 4))
        XCTAssertEqual(track(-1), 0)
        XCTAssertEqual(track(0.5), 10, accuracy: 0.0001)
        XCTAssertEqual(track(0.25), 5, accuracy: 0.0001)
        XCTAssertEqual(track(2), 4)
    }

    func testStoryPeopleListReadsLikeASentence() {
        XCTAssertEqual(StoryContent.list([]), "")
        XCTAssertEqual(StoryContent.list(["You"]), "You")
        XCTAssertEqual(StoryContent.list(["You", "Sam"]), "You & Sam")
        XCTAssertEqual(StoryContent.list(["You", "Sam", "Kenji"]), "You, Sam & Kenji")
    }

    func testDuoBumpNeedsAPartner() {
        XCTAssertFalse(StoryMove.available(hasPartner: false).contains(.duoBump))
        XCTAssertEqual(StoryMove.available(hasPartner: true), StoryMove.allCases)
    }

    @MainActor
    func testStoryContentPutsYouFirstAndKeepsPartnerHue() throws {
        let ui = AppModel(live: false)
        let post = try XCTUnwrap(ui.posts.first { $0.participants.contains("me") && $0.participants.count > 1 })
        let story = StoryContent(post: post, mm: ui, photo: nil)
        XCTAssertTrue(story.people.hasPrefix("You"))
        let partner = try XCTUnwrap(post.participants.first { $0 != "me" })
        XCTAssertEqual(story.partnerName, ui.person(partner).firstName)
        XCTAssertEqual(story.partnerHue, ui.person(partner).hue)
    }

    @MainActor
    func testStoryExportWritesAPortraitLoop() async throws {
        let ui = AppModel(live: false)
        let post = try XCTUnwrap(ui.posts.first)
        let story = StoryContent(post: post, mm: ui, photo: UIImage(named: post.gallery.first ?? ""))
        let url = try await StoryVideoExporter.export(move: .ossBow, content: story, showNames: true)
        defer { try? FileManager.default.removeItem(at: url) }
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        XCTAssertEqual(duration, StoryMove.ossBow.duration * 3, accuracy: 0.1)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first)
        let size = try await track.load(.naturalSize)
        XCTAssertEqual(size.width, 1080)
        XCTAssertEqual(size.height, 1920)
    }
}

final class ProductTelemetryTests: XCTestCase {
    private func isolated() -> (ProductTelemetry, UserDefaults) {
        let defaults = UserDefaults(suiteName: "telemetry-tests-\(UUID().uuidString)")!
        return (ProductTelemetry(defaults: defaults), defaults)
    }
    func testDisabledUntilOptInAndRerendersDoNotCountAsOpens() async {
        let (telemetry, _) = isolated()
        await telemetry.lifecycle(active: true, screen: "welcome")
        let disabled = await telemetry.batch(owner: nil)
        XCTAssertTrue(disabled.isEmpty)
        _ = await telemetry.consent(true)
        let now = Date()
        await telemetry.lifecycle(active: true, now: now, screen: "welcome")
        await telemetry.lifecycle(active: true, now: now.addingTimeInterval(2), screen: "welcome")
        var events = await telemetry.batch(owner: nil)
        XCTAssertEqual(events.count, 1)
        await telemetry.lifecycle(active: false, now: now.addingTimeInterval(3), screen: "welcome")
        await telemetry.lifecycle(active: true, now: now.addingTimeInterval(1804), screen: "welcome")
        events = await telemetry.batch(owner: nil)
        XCTAssertEqual(events.count, 2)
        XCTAssertNotEqual(events.first?["session_id"], events.last?["session_id"])
    }
    func testAnonymousIdentitySurvivesRestartAndLinksAtSignIn() async throws {
        let (telemetry, defaults) = isolated()
        _ = await telemetry.consent(true)
        await telemetry.record("app_opened", screen: "welcome")
        let before = await telemetry.batch(owner: nil)
        let restarted = ProductTelemetry(defaults: defaults)
        await restarted.identify("account-a")
        let after = await restarted.batch(owner: "account-a")
        XCTAssertEqual(before.first?["event_id"], after.first?["event_id"])
        XCTAssertEqual(before.first?["anonymous_id"], after.first?["anonymous_id"])
    }
    func testAccountSwitchRequiresNewConsentAndKeepsQueuesSeparate() async {
        let (telemetry, _) = isolated()
        await telemetry.identify("account-a")
        _ = await telemetry.consent(true)
        await telemetry.record("navigation_clicked", screen: "training", properties: ["tab_id": "training"])
        let old = await telemetry.batch(owner: "account-a")
        await telemetry.identify(nil)
        await telemetry.identify("account-b")
        let enabled = await telemetry.enabled()
        XCTAssertFalse(enabled)
        _ = await telemetry.consent(true)
        await telemetry.record("app_opened", screen: "activity")
        let other = await telemetry.batch(owner: "account-b")
        XCTAssertEqual(other.count, 1)
        XCTAssertNotEqual(old.first?["anonymous_id"], other.first?["anonymous_id"])
        XCTAssertFalse(other.contains { $0["user_id"]?.string == "account-a" })
    }
    func testDiskRetryKeepsIDsAndConsentWithdrawalRemainsPendingOffline() async {
        let (telemetry, defaults) = isolated()
        await telemetry.identify("account-a")
        _ = await telemetry.consent(true)
        let key = UUID()
        let first = await telemetry.context(key: key, screen: "create")
        let restarted = ProductTelemetry(defaults: defaults)
        let retry = await restarted.context(key: key, screen: "create")
        XCTAssertEqual(first, retry)
        await restarted.record("quick_log_tapped", screen: "quick_log")
        _ = await restarted.consent(false)
        let queued = await restarted.batch(owner: "account-a")
        XCTAssertTrue(queued.isEmpty)
        let pending = await restarted.pendingConsent(owner: "account-a")
        XCTAssertEqual(pending?["enabled"], .bool(false))
        if let pending { await restarted.acknowledgeConsent(pending) }
        let cleared = await restarted.pendingConsent(owner: "account-a")
        XCTAssertNil(cleared)
    }
}

extension TrainingCalendarTests {
    @MainActor func testActivityUndoRemovesEachAdditionNewestFirstWithinWindow() async throws {
        let ui = AppModel(live: false)
        ui.quickLogs = []
        let first = try XCTUnwrap(ui.logTrainingNow(Date()))
        let second = try XCTUnwrap(ui.logTrainingNow(Date()))
        let third = try XCTUnwrap(ui.logTrainingNow(Date()))
        ui.setQuickLogHits(second.id, counts: ["heel-hook": 2])

        XCTAssertTrue(ui.canUndoActivityTraining)
        XCTAssertTrue(ui.canUndoTrainingToast(try XCTUnwrap(ui.toast?.id)))
        // Unrelated feedback must not take away Undo during its window.
        ui.showToast("Profile updated")
        let undoThird = try XCTUnwrap(ui.undoActivityTrainingNow())
        XCTAssertEqual(ui.quickLogs.map(\.id), [first.id, second.id])
        XCTAssertTrue(ui.canUndoActivityTraining)
        let undoSecond = try XCTUnwrap(ui.undoActivityTrainingNow())
        XCTAssertEqual(ui.quickLogs.map(\.id), [first.id])
        XCTAssertNil(ui.quickLogHitsByID[second.id])
        let undoFirst = try XCTUnwrap(ui.undoActivityTrainingNow())
        XCTAssertTrue(ui.quickLogs.isEmpty)
        XCTAssertFalse(ui.canUndoActivityTraining)
        XCTAssertNil(ui.undoActivityTrainingNow())
        await undoThird.value
        await undoSecond.value
        await undoFirst.value
        XCTAssertFalse(ui.quickLogs.contains { $0.id == third.id })
    }

    @MainActor func testActivityUndoCanRemoveMultipleLogsWhileCreatesArePending() async throws {
        let (ui, runtime) = liveQuickLogModel()
        var creates: [CheckedContinuation<Bool, Never>] = []
        var deleted: [String] = []
        let started = expectation(description: "Both creates started")
        started.expectedFulfillmentCount = 2
        runtime.command = { operation, values in
            if operation == "create_quick_log" {
                started.fulfill()
                return await withCheckedContinuation { creates.append($0) }
            }
            if operation == "delete_quick_log", let id = values["id"] as? String { deleted.append(id) }
            return true
        }
        let first = try XCTUnwrap(ui.logTrainingNow(Date()))
        let second = try XCTUnwrap(ui.logTrainingNow(Date()))
        await fulfillment(of: [started], timeout: 1)
        let undoSecond = try XCTUnwrap(ui.undoActivityTrainingNow())
        let undoFirst = try XCTUnwrap(ui.undoActivityTrainingNow())
        XCTAssertTrue(ui.quickLogs.isEmpty)
        XCTAssertFalse(ui.canUndoActivityTraining)
        XCTAssertTrue(deleted.isEmpty)
        creates.forEach { $0.resume(returning: true) }
        await undoSecond.value
        await undoFirst.value
        XCTAssertEqual(Set(deleted), [first.id, second.id])
        XCTAssertTrue(ui.quickLogs.isEmpty)
    }

    @MainActor func testFailedActivityUndoKeepsEarlierAndRestoredLogsAvailable() async throws {
        let (ui, runtime) = liveQuickLogModel()
        runtime.command = { _, _ in true }
        let first = try XCTUnwrap(ui.logTrainingNow(Date()))
        let second = try XCTUnwrap(ui.logTrainingNow(Date()))
        _ = await ui.quickLogSaves[first.id]?.value
        _ = await ui.quickLogSaves[second.id]?.value
        runtime.command = { _, _ in false }
        await ui.undoActivityTrainingNow()?.value
        XCTAssertEqual(ui.activityUndoLogIDs, [first.id, second.id])
        XCTAssertTrue(ui.canUndoActivityTraining)
        runtime.command = { _, _ in true }
        await ui.undoActivityTrainingNow()?.value
        XCTAssertEqual(ui.quickLogs.map(\.id), [first.id])
        await ui.undoActivityTrainingNow()?.value
        XCTAssertTrue(ui.quickLogs.isEmpty)
    }

    @MainActor func testActivityUndoExpiresAfterThreeSeconds() async throws {
        let ui = AppModel(live: false)
        XCTAssertFalse(ui.canUndoActivityTraining)
        let log = try XCTUnwrap(ui.logTrainingNow(Date()))
        XCTAssertTrue(ui.canUndoActivityTraining)
        try await Task.sleep(for: .milliseconds(3200))
        XCTAssertFalse(ui.canUndoActivityTraining)
        XCTAssertNil(ui.undoActivityTrainingNow())
        XCTAssertTrue(ui.quickLogs.contains { $0.id == log.id })
    }

    @MainActor func testActivityUndoClearsWhenSwitchingTabs() throws {
        let ui = AppModel(live: false)
        let log = try XCTUnwrap(ui.logTrainingNow(Date()))
        XCTAssertTrue(ui.canUndoActivityTraining)
        ui.tab = .training
        XCTAssertFalse(ui.canUndoActivityTraining)
        ui.tab = .activity
        XCTAssertFalse(ui.canUndoActivityTraining)
        XCTAssertNil(ui.undoActivityTrainingNow())
        XCTAssertTrue(ui.quickLogs.contains { $0.id == log.id })
        _ = try XCTUnwrap(ui.logTrainingNow(Date()))
        XCTAssertTrue(ui.canUndoActivityTraining)
    }

    @MainActor func testActivityUndoClearsOnAccountSwitchAndReset() throws {
        let ui = AppModel(live: false)
        ui.loadQuickLogTechniques(account: "undo-account-a")
        _ = try XCTUnwrap(ui.logTrainingNow(Date()))
        XCTAssertTrue(ui.canUndoActivityTraining)
        ui.loadQuickLogTechniques(account: "undo-account-b")
        XCTAssertFalse(ui.canUndoActivityTraining)
        XCTAssertNil(ui.undoActivityTrainingNow())
        _ = try XCTUnwrap(ui.logTrainingNow(Date()))
        ui.resetTrainingActions()
        XCTAssertFalse(ui.canUndoActivityTraining)
        XCTAssertTrue(ui.activityUndoLogIDs.isEmpty)
    }
}

final class OpenMatTests: XCTestCase {
    func testDraftPayloadUsesServerValuesAndCatchesProblems() throws {
        var draft = OpenMatDraft()
        XCTAssertEqual(draft.problem, "Add the gym.")
        draft.venue = "  Ralph Gracie SF "
        XCTAssertEqual(draft.problem, "Pick your gym from the suggestions so we can put it on the map.")
        draft.city = "San Francisco"
        draft.starts = "11:00 AM"
        draft.amenities = [.towels, .showers, .nailClippers]
        draft.style = .nogi
        XCTAssertNil(draft.problem)

        let payload = draft.payload
        XCTAssertEqual(payload["title"] as? String, "Ralph Gracie SF", "The gym name is the title")
        XCTAssertEqual(payload["venue"] as? String, "Ralph Gracie SF")
        XCTAssertEqual(payload["weekday"] as? Int, 6)
        XCTAssertEqual(payload["starts_minute"] as? Int, 660)
        XCTAssertEqual(payload["ends_minute"] as? Int, 780, "Kept for two hours after the start")
        XCTAssertEqual(OpenMatDraft.endMinute(after: 23 * 60), 24 * 60, "Never past midnight")
        XCTAssertEqual(payload["style"] as? String, "nogi")
        XCTAssertEqual(payload["amenities"] as? [String], ["showers", "nail_clippers", "towels"], "Amenities keep the form's order")
        XCTAssertNil(payload["id"], "A new open mat has no id")
        XCTAssertNil(payload["occurs_on"], "Weekly open mats have no single date")
    }

    func testOneOffPayloadUsesItsDateAndParking() throws {
        var draft = OpenMatDraft()
        draft.venue = "Ralph Gracie SF"
        draft.city = "San Francisco"
        draft.repeats = false
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        draft.date = try XCTUnwrap(calendar.date(byAdding: .day, value: -1, to: today))
        XCTAssertEqual(draft.problem, "Pick a date that hasn't happened yet.")

        draft.date = try XCTUnwrap(calendar.date(byAdding: .day, value: 10, to: today))
        draft.amenities = [.parking, .showers]
        XCTAssertNil(draft.problem)
        let payload = draft.payload
        XCTAssertEqual(payload["occurs_on"] as? String, OpenMat.dayText(draft.date))
        XCTAssertEqual(payload["weekday"] as? Int, OpenMat.isoWeekday(draft.date), "The weekday follows the date")
        XCTAssertEqual(payload["amenities"] as? [String], ["showers", "parking"])
        XCTAssertEqual(OpenMatAmenity.parking.icon, "square-parking")

        var mat = OpenMat(id: "once", createdBy: "me", creatorName: "Dani", title: "Holiday open mat", venue: "Gym",
                          city: "San Francisco", weekday: 6, occursOn: "2026-11-14", startsMinute: 600, endsMinute: 720,
                          style: .both, amenities: [], status: .live)
        XCTAssertEqual(mat.schedule, "Sat, Nov 14 · 10:00 AM")
        XCTAssertEqual(OpenMatDraft(mat).repeats, false)
        var edited = OpenMatDraft(mat)
        edited.venue = "  New Gym  "
        XCTAssertEqual(edited.payload["title"] as? String, "New Gym", "Fixing a listing uses the updated gym")
        mat.occursOn = nil
        XCTAssertEqual(mat.schedule, "Every Saturday · 10:00 AM")
    }

    func testClockAndNextDate() throws {
        XCTAssertEqual(OpenMat.clock(0), "12:00 AM")
        XCTAssertEqual(OpenMat.clock(780), "1:00 PM")
        XCTAssertEqual(OpenMatDraft.minutes("6:30 AM"), 390)

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        let saturday = OpenMat(id: "m", createdBy: "me", creatorName: "Dani", title: "Saturday open mat", venue: "Gym",
                               city: "San Francisco", weekday: 6, startsMinute: 660, endsMinute: 780, style: .both,
                               amenities: [], status: .live)
        func at(_ text: String) -> Date {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = calendar.timeZone
            formatter.dateFormat = "yyyy-MM-dd HH:mm"
            return formatter.date(from: text)!
        }
        func day(_ date: Date) -> Int { calendar.component(.day, from: date) }
        XCTAssertEqual(day(saturday.nextDate(calendar: calendar, now: at("2026-11-10 09:00"))), 14, "Tuesday points to Saturday")
        XCTAssertEqual(day(saturday.nextDate(calendar: calendar, now: at("2026-11-14 12:00"))), 14, "Today until it ends")
        XCTAssertEqual(day(saturday.nextDate(calendar: calendar, now: at("2026-11-14 13:30"))), 21, "Next week once it ends")

        var fromServer = saturday
        fromServer.nextOn = "2026-11-21"
        let ticket = fromServer.ticket(calendar: calendar)
        XCTAssertEqual(ticket.day, "Sat")
        XCTAssertEqual(ticket.date, 21)
        XCTAssertEqual(ticket.month, "Nov")
        XCTAssertEqual(ticket.time, "11:00 AM")
        XCTAssertEqual(ticket.gym, "Gym")
        XCTAssertEqual(ticket.title, "Gym", "Older custom titles display the gym name")
    }

    func testCancelledOpenMatBoardDecodingAndCompatibility() throws {
        let legacy = Data(#"{"admin":false,"mine":[],"live":[],"review":[]}"#.utf8)
        XCTAssertNil(try JSONDecoder().decode(OpenMatBoardRows.self, from: legacy).cancelled)
        let cancelled = Data(#"{"admin":false,"mine":[],"live":[],"review":[],"cancelled":[{"id":"m","status":"archived","next_on":"2026-11-14"}]}"#.utf8)
        let rows = try JSONDecoder().decode(OpenMatBoardRows.self, from: cancelled)
        XCTAssertEqual(rows.cancelled?.first?.id, "m")
        XCTAssertEqual(rows.cancelled?.first?.text("status"), "archived")
        XCTAssertTrue(rows.live.isEmpty)
    }

    @MainActor
    func testCancelledOpenMatsStayOutsideDiscoveryAndDetails() async throws {
        let ui = AppModel(live: false)
        ui.reset()
        await ui.loadOpenMats()
        var cancelled = try XCTUnwrap(ui.openMatsNearby.first)
        cancelled.status = .archived
        cancelled.nextOn = "2026-11-14"
        ui.openMatBoard.live.removeAll { $0.id == cancelled.id }
        ui.openMatBoard.review.removeAll { $0.id == cancelled.id }
        ui.openMatBoard.cancelled = [cancelled]
        XCTAssertFalse(ui.openMatsNearby.contains { $0.id == cancelled.id })
        XCTAssertNil(ui.openMat(cancelled.id), "Cancelled cards never resolve to details")
        await ui.setOpenMatGoing(cancelled.id, true)
        XCTAssertEqual(ui.openMatBoard.cancelled, [cancelled], "Joining cannot mutate a cancelled card")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let future = try XCTUnwrap(OpenMat.day("2027-01-01", calendar: calendar))
        XCTAssertEqual(OpenMat.dayText(cancelled.nextDate(calendar: calendar, now: future), calendar: calendar), "2026-11-14")
    }

    func testNotificationsOpenTheOpenMatScreens() {
        XCTAssertEqual(AppNotification.Kind(rawValue: "open_mat_live"), .openMatLive)
        XCTAssertEqual(AppNotification.destination(kind: .openMatLive, entityID: "m"), .openMatDetail(id: "m"), "Approval opens the open mat")
        XCTAssertEqual(AppNotification.destination(kind: .openMatCancelled, entityID: "m"), .openMats)
        XCTAssertEqual(AppNotification.Kind(rawValue: "open_mat_nearby"), .openMatNearby)
        XCTAssertEqual(AppNotification.destination(kind: .openMatNearby, entityID: "m"), .openMatDetail(id: "m"), "A new open mat nearby opens it")
        XCTAssertTrue(AppNotification.Kind.openMatNearby.isOpenMat, "It comes from the Mat Monkey team")
        XCTAssertFalse(AppNotification.Kind.openMatCancelled.isOpenMat, "Unpublishing comes from the organizer, not the team")
        XCTAssertEqual(AppNotification.destination(kind: .openMatSentBack, entityID: "m"), .openMatFeedback(id: "m"))
        XCTAssertEqual(AppNotification.destination(kind: .openMatReview, entityID: "m"), .openMatReview)
        XCTAssertNil(AppNotification.destination(kind: .openMatSentBack, entityID: nil))
    }

    @MainActor
    func testPreviewJourneyFromSubmissionToJoining() async throws {
        let ui = AppModel(live: false)
        ui.reset()
        await ui.loadOpenMats()
        XCTAssertEqual(ui.openMatCity, "San Francisco")
        XCTAssertTrue(ui.openMatBoard.admin, "The preview reviews its own submissions")
        let nearby = ui.openMatsNearby.count

        var draft = OpenMatDraft()
        draft.venue = "Tidewater BJJ"
        draft.city = "San Francisco"
        draft.amenities = [.showers]
        let sent = await ui.submitOpenMat(draft)
        XCTAssertTrue(sent)
        let mine = try XCTUnwrap(ui.pendingOpenMat)
        XCTAssertEqual(mine.status, .inReview)
        XCTAssertTrue(ui.openMatBoard.review.contains { $0.id == mine.id })

        let withoutNote = await ui.reviewOpenMat(mine.id, approve: false, note: "  ")
        XCTAssertFalse(withoutNote, "Sending back needs a note")
        let sentBack = await ui.reviewOpenMat(mine.id, approve: false, note: "Saturdays are no-gi only.")
        XCTAssertTrue(sentBack)
        XCTAssertEqual(ui.openMat(mine.id)?.status, .sentBack)
        let note = try XCTUnwrap(ui.notifications.first)
        XCTAssertEqual(note.kind, .openMatSentBack)
        XCTAssertEqual(note.quote, "Saturdays are no-gi only.")
        XCTAssertEqual(note.destination, .openMatFeedback(id: mine.id))

        var fix = OpenMatDraft(try XCTUnwrap(ui.openMat(mine.id)))
        fix.style = .nogi
        let resent = await ui.submitOpenMat(fix)
        XCTAssertTrue(resent)
        XCTAssertEqual(ui.openMat(mine.id)?.status, .inReview)
        XCTAssertEqual(ui.openMat(mine.id)?.style, .nogi)

        let approved = await ui.reviewOpenMat(mine.id, approve: true, note: "")
        XCTAssertTrue(approved)
        XCTAssertEqual(ui.openMatsNearby.count, nearby + 1, "Live for the city")
        XCTAssertEqual(ui.notifications.first?.kind, .openMatLive)

        await ui.setOpenMatGoing(mine.id, true)
        let going = try XCTUnwrap(ui.openMatsNearby.first { $0.id == mine.id })
        XCTAssertTrue(going.meGoing)
        XCTAssertEqual(going.goingCount, 1)

        let unpublished = await ui.unpublishOpenMat(mine.id)
        XCTAssertTrue(unpublished)
        XCTAssertNil(ui.openMat(mine.id), "Unpublished open mats leave every list")
        XCTAssertEqual(ui.openMatsNearby.count, nearby)
    }

    @MainActor
    func testLiveSubmitSendsTheCommand() async {
        let ui = AppModel(live: true), runtime = TrainingRuntimeStub()
        var sent: [(String, [String: Any])] = []
        runtime.command = { operation, payload in
            sent.append((operation, payload))
            return true
        }
        ui.runtime = runtime
        var draft = OpenMatDraft()
        draft.id = "existing"
        draft.venue = "10th Planet SF"
        draft.city = "San Francisco"
        draft.weekday = 7
        let saved = await ui.submitOpenMat(draft)
        XCTAssertTrue(saved)
        XCTAssertEqual(sent.map(\.0), ["submit_open_mat"])
        XCTAssertEqual(sent.first?.1["id"] as? String, "existing", "Fixing resends the same open mat")
        XCTAssertEqual(sent.first?.1["title"] as? String, "10th Planet SF")
        XCTAssertFalse(ui.savingOpenMat)

        let review = await ui.reviewOpenMat("existing", approve: false, note: "")
        XCTAssertFalse(review, "No command without a note")
        XCTAssertEqual(sent.count, 1)

        let unpublished = await ui.unpublishOpenMat("existing")
        XCTAssertTrue(unpublished)
        XCTAssertEqual(sent.last?.0, "unpublish_open_mat")
        XCTAssertEqual(sent.last?.1["id"] as? String, "existing")

        XCTAssertTrue(ui.openMatBoard.alerts, "City open mat alerts are on by default")
    }
}


final class SessionInvitationLinkCacheTests: XCTestCase {
    @MainActor func testReusesPreparedLinkAndRefreshesBeforeExpiry() async throws {
        var now = Date()
        let cache = SessionInvitationLinkCache(now: { now })
        let url = try XCTUnwrap(URL(string: "https://mymatmonkey.com/session/test"))
        var calls = 0
        let fetch: @MainActor () async -> SessionInvitationLinkCache.Link? = {
            calls += 1
            return .init(url: url, expiresAt: now.addingTimeInterval(120))
        }
        let prepared = await cache.url(for: "session", owner: "host", fetch: fetch)
        let shared = await cache.url(for: "session", owner: "host", fetch: fetch)
        XCTAssertEqual(prepared, url)
        XCTAssertEqual(shared, url)
        XCTAssertEqual(calls, 1)
        now = now.addingTimeInterval(61)
        _ = await cache.url(for: "session", owner: "host", fetch: fetch)
        XCTAssertEqual(calls, 2, "Refresh before the server's expiration, without extending it locally")
    }

    @MainActor func testPreparationAndTapShareOneRequest() async throws {
        let cache = SessionInvitationLinkCache()
        let url = try XCTUnwrap(URL(string: "https://mymatmonkey.com/session/test"))
        var calls = 0
        var release: CheckedContinuation<SessionInvitationLinkCache.Link?, Never>?
        let fetch: @MainActor () async -> SessionInvitationLinkCache.Link? = {
            calls += 1
            return await withCheckedContinuation { release = $0 }
        }
        let preparation = Task { await cache.url(for: "session", owner: "host", fetch: fetch) }
        while release == nil { await Task.yield() }
        let tap = Task { await cache.url(for: "session", owner: "host", fetch: fetch) }
        await Task.yield()
        release?.resume(returning: .init(url: url, expiresAt: Date().addingTimeInterval(3600)))
        let prepared = await preparation.value
        let shared = await tap.value
        XCTAssertEqual(prepared, url)
        XCTAssertEqual(shared, url)
        XCTAssertEqual(calls, 1)
    }

    @MainActor func testFailureRetriesAndSignOutDiscardsPendingResult() async throws {
        let cache = SessionInvitationLinkCache()
        let failed = await cache.url(for: "session", owner: "host") { nil }
        XCTAssertNil(failed)
        let url = try XCTUnwrap(URL(string: "https://mymatmonkey.com/session/test"))
        var release: CheckedContinuation<SessionInvitationLinkCache.Link?, Never>?
        let preparation = Task {
            await cache.url(for: "session", owner: "host") {
                await withCheckedContinuation { release = $0 }
            }
        }
        while release == nil { await Task.yield() }
        cache.reset(owner: nil)
        release?.resume(returning: .init(url: url, expiresAt: Date().addingTimeInterval(3600)))
        let stale = await preparation.value
        XCTAssertNil(stale, "An old account's request must never return a shareable URL after sign-out")
        var calls = 0
        let retried = await cache.url(for: "session", owner: "other") {
            calls += 1
            return .init(url: url, expiresAt: Date().addingTimeInterval(3600))
        }
        XCTAssertEqual(retried, url)
        XCTAssertEqual(calls, 1)
    }
}
