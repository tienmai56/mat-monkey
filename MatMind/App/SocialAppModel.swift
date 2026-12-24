import SwiftUI
import SwiftData
import os

@MainActor @Observable final class SocialAppModel {
    let backend: BackendClient
    let archive = LocalArchiveModel()
    private(set) var snapshotRevision = 0
    var snapshot = SocialSnapshot() { didSet { snapshotRevision &+= 1 } }
    private(set) var fullyLoadedPhotoComments: Set<String> = []
    var userID: String?
    /// Runs for explicit logout, account deletion and session-expiry logout alike.
    @ObservationIgnored var beforeSignOut: (() async -> Void)?
    /// The account `snapshot` was read for, from the cache or the server. Nil while
    /// `snapshot` is still the empty placeholder, so a missing profile row there
    /// doesn't read as "no profile yet".
    private(set) var validatedOwner: String?
    private(set) var snapshotOwner: String?
    var accountEmail: String?
    var accountCreatedAt: Date?
    var error: String?
    var message: String?
    var busy = false
    var moreFeed = true
    var tab = 0
    var pendingLink: URL?
    private var epoch = UUID()
    private var trainingRevision = 0
    @ObservationIgnored private var refreshRequest: (id: UUID, likeRevision: Int, task: Task<SocialSnapshot, Error>)?
    private struct LocalLike {
        var liked: Bool
        var revision: Int
        var pending: Bool
    }
    private var likeRevision = 0
    private var localLikes: [String: LocalLike] = [:]
    @ObservationIgnored private var likeTasks: [String: Task<Void, Never>] = [:]
    private let latency = OSSignposter(subsystem: "com.tienmai.matmonkey", category: "Mobile latency")
    @ObservationIgnored private let cacheStore = SocialCacheWriter()
    @ObservationIgnored private var cacheTicket = UUID()
    @ObservationIgnored private var cacheWriter: Task<Void, Never>?
    private var cache: ModelContainer?
    private let signIn = NativeCloudSignIn()
    init(backend: BackendClient = BackendClient()) {
        self.backend = backend
        do {
            _ = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            cache = try ModelContainer(for: CachedSocialState.self, LocalSocialDraft.self)
        }
        catch { self.error = "Local cache could not open: \(error.localizedDescription). Original training files are unchanged." }
        _ = MMFont.registered
    }
    var me: SocialRow? { snapshot.profiles.first { $0.id == userID } }
    var friendIDs: [String] { snapshot.friendships.map { $0.text("a") == userID ? $0.text("b") : $0.text("a") } }
    func person(_ id: String) -> String { snapshot.profiles.first { $0.id == id }?.text("name") ?? "Training partner" }
    func attendees(_ session: String) -> [SocialRow] { snapshot.participants.filter { $0.text("session_id") == session } }
    func session(_ id: String) -> SocialRow? { snapshot.sessions.first { $0.id == id } ?? snapshot.activity_sessions?.first { $0.id == id } }
    func postPeople(_ id: String) -> [String] { snapshot.tags.filter { $0.text("post_id") == id }.map { $0.text("user_id") } }
    /// Restore local identity and content first; the root refreshes after showing the cache.
    func start() async {
        let interval = latency.beginInterval("Restore account", id: latency.makeSignpostID())
        defer { latency.endInterval("Restore account", interval) }
        userID = await backend.identity()
        await ProductTelemetry.shared.identify(userID)
        accountEmail = await backend.accountEmail()
        accountCreatedAt = await backend.accountCreatedAt()
        if let userID { await restoreCache(userID) }
        Task(priority: .utility) { await archive.discover() }
    }
    func refresh(force: Bool = false) async {
        let interval = latency.beginInterval("Refresh", id: latency.makeSignpostID())
        defer { latency.endInterval("Refresh", interval) }
        guard userID != nil else { return }
        if force { refreshRequest?.task.cancel(); refreshRequest = nil }
        let generation = epoch
        let request: (id: UUID, likeRevision: Int, task: Task<SocialSnapshot, Error>)
        if let refreshRequest {
            request = refreshRequest
        } else {
            // This read belongs to the signed-in model. SwiftUI can cancel its
            // calling view task while switching from Google sign-in to setup.
            request = (UUID(), likeRevision, Task { [backend] in try await backend.snapshot() })
            refreshRequest = request
        }
        defer { if refreshRequest?.id == request.id { refreshRequest = nil } }
        do {
            var latest = try await request.task.value
            let email = await backend.accountEmail()
            let createdAt = await backend.accountCreatedAt()
            guard generation == epoch, refreshRequest?.id == request.id else { return }
            accountEmail = email
            accountCreatedAt = createdAt
            reconcileLikes(in: &latest, readRevision: request.likeRevision)
            fullyLoadedPhotoComments = []
            latest.rhythm_sessions = snapshot.rhythm_sessions
            feedRevision = UUID()
            feedCursor = latest.posts.sorted(by: SocialRow.newestPostFirst).last
            validatedOwner = userID
            if latest.private_history_deferred == true {
                latest.private_reflections_available = snapshot.private_reflections_available
                latest.bad_habit_removal_available = snapshot.bad_habit_removal_available
                latest.bad_habits = snapshot.bad_habits
                latest.private_reflections = snapshot.private_reflections
                latest.bad_habit_check_ins = snapshot.bad_habit_check_ins
                latest.quick_log_habit_check_ins = snapshot.quick_log_habit_check_ins
            }
            snapshot = latest; snapshotOwner = userID; moreFeed = latest.posts.count == 30; persistCache()
            if latest.private_history_deferred == true { loadPrivateHistoryIfNeeded() }
        } catch {
            guard generation == epoch, refreshRequest?.id == request.id else { return }
            fail(error)
        }
    }
    func hydrateTraining(_ id: String) async {
        guard snapshot.mobile_latency_v1 == true else { await refresh(force: true); return }
        let generation = epoch
        let revision = trainingRevision
        do {
            let rows = try await backend.trainingDestination(id)
            guard generation == epoch, revision == trainingRevision, !Task.isCancelled else { return }
            refreshRequest?.task.cancel(); refreshRequest = nil
            snapshot.invitation_previews = (snapshot.invitation_previews ?? []).filter { $0.id != id } + (rows["invitation_previews"] ?? [])
            snapshot.training_invitations = (snapshot.training_invitations ?? []).filter { $0.id != id } + (rows["training_invitations"] ?? [])
            let session = rows["sessions"]?.first
            snapshot.sessions.removeAll { $0.id == id }
            snapshot.activity_sessions?.removeAll { $0.id == id }
            let participants = rows["participants"] ?? []
            if let session {
                if session.text("organizer") == userID || participants.contains(where: { $0.text("user_id") == userID }) {
                    snapshot.sessions.append(session)
                } else { snapshot.activity_sessions?.append(session) }
            }
            snapshot.participants.removeAll { $0.text("session_id") == id }
            snapshot.participants += participants
            snapshot.media.removeAll { $0.text("session_id") == id }
            snapshot.media += rows["media"] ?? []
            persistCache()
        } catch { if generation == epoch { fail(error) } }
    }
    func hydratePost(_ id: String) async {
        let interval = latency.beginInterval("Open memory", id: latency.makeSignpostID())
        defer { latency.endInterval("Open memory", interval) }
        let generation = epoch
        let readRevision = likeRevision
        do {
            let rows = try await backend.postDetails(id)
            guard generation == epoch else { return }
            if (rows["posts"] ?? []).isEmpty {
                // A host may narrow the audience while this memory is open.
                let sessionIDs = Set(snapshot.posts.filter { $0.id == id }.map { $0.text("session_id") })
                snapshot.posts.removeAll { $0.id == id }
                snapshot.comments.removeAll { $0.text("post_id") == id }
                snapshot.likes.removeAll { $0.text("post_id") == id }
                snapshot.tags.removeAll { $0.text("post_id") == id }
                let privateSessions = Set(snapshot.sessions.map(\.id))
                let hiddenMedia = Set(snapshot.media.filter {
                    sessionIDs.contains($0.text("session_id")) && !privateSessions.contains($0.text("session_id")) && $0.text("owner") != userID
                }.map(\.id))
                snapshot.media.removeAll { hiddenMedia.contains($0.id) }
                snapshot.photo_comments?.removeAll { hiddenMedia.contains($0.text("media_id")) }
                persistCache()
                await finishCacheWrite()
                return
            }
            applyPostDetails(rows, post: id, revision: readRevision)
            persistCache()
        } catch { if generation == epoch { fail(error) } }
    }
    private func applyPostDetails(_ rows: [String: [SocialRow]], post id: String, revision readRevision: Int) {
        func merged(_ old: [SocialRow], _ new: [SocialRow]) -> [SocialRow] { old.filter { item in !new.contains(where:{$0.id==item.id}) } + new }
        snapshot.posts = merged(snapshot.posts,rows["posts"] ?? [])
        snapshot.profiles = merged(snapshot.profiles,rows["profiles"] ?? [])
        // Detail media is authoritative for current guest slots. Do not keep a
        // replaced/removed contribution alive by merging its old cached row.
        if let post = rows["posts"]?.first, !post.text("session_id").isEmpty {
            snapshot.media.removeAll {
                $0.text("session_id") == post.text("session_id") && $0.flag("session_photo")
                    && $0.text("owner") != post.text("author")
            }
        }
        snapshot.media = merged(snapshot.media,rows["media"] ?? [])
        snapshot.comments = merged(snapshot.comments,rows["comments"] ?? [])
        if let comments = rows["photo_comments"] {
            let mediaIDs = Set((rows["media"] ?? []).map(\.id))
            fullyLoadedPhotoComments.subtract(mediaIDs)
            snapshot.photo_comments = (snapshot.photo_comments ?? []).filter { !mediaIDs.contains($0.text("media_id")) } + comments
        }
        // Details are authoritative for this post, including an empty likes list.
        var latest = snapshot
        latest.likes = snapshot.likes.filter { $0.text("post_id") != id } + (rows["likes"] ?? [])
        reconcileLikes(in: &latest, readRevision: readRevision, postID: id)
        snapshot.likes = latest.likes
        snapshot.tags = merged(snapshot.tags,rows["participants"] ?? [])
    }

    /// A comment only changes one thread. Avoid waiting for a full snapshot (and
    /// fetching unrelated sessions, goals and notifications) after each send.
    func addComment(postID: String, body: String) async -> Bool {
        let generation = epoch
        guard await perform("add_comment", ["post_id": postID, "body": body],
                            blocking: false, refresh: false) != nil else { return false }
        guard generation == epoch else { return false }
        // A snapshot started before the save must not replace the updated thread.
        refreshRequest?.task.cancel(); refreshRequest = nil
        await hydratePost(postID)
        return generation == epoch
    }

    func loadPhotoComments(media: String, beforeTime: String, beforeID: String) async -> Int? {
        let generation = epoch
        do {
            let rows = try await backend.photoComments(media: media, beforeTime: beforeTime, beforeID: beforeID)
            guard generation == epoch else { return nil }
            let ids = Set((snapshot.photo_comments ?? []).map(\.id))
            snapshot.photo_comments = (snapshot.photo_comments ?? []) + rows.filter { !ids.contains($0.id) }
            if rows.count < 50 { fullyLoadedPhotoComments.insert(media) }
            return rows.count
        } catch { if generation == epoch { fail(error) }; return nil }
    }

    private var loadingPage = false
    private var feedRevision = UUID()
    private var privateHistoryRead: Task<Void, Never>?
    private var historyReadAt = Date.distantPast
    private var privateHistoryRevision = UUID()
    private var feedCursor: SocialRow?

    private func loadPrivateHistoryIfNeeded() {
        guard privateHistoryRead == nil, Date().timeIntervalSince(historyReadAt) > 60, let owner = userID else { return }
        let generation = epoch
        let revision = privateHistoryRevision
        privateHistoryRead = Task {
            defer { if revision == privateHistoryRevision { privateHistoryRead = nil } }
            guard let value = try? await backend.privateHistory(), !Task.isCancelled,
                  userID == owner, epoch == generation, revision == privateHistoryRevision else { return }
            snapshot.private_reflections_available = value.private_reflections_available
            snapshot.bad_habit_removal_available = value.bad_habit_removal_available
            snapshot.bad_habits = value.bad_habits
            snapshot.private_reflections = value.private_reflections
            snapshot.bad_habit_check_ins = value.bad_habit_check_ins
            snapshot.quick_log_habit_check_ins = value.quick_log_habit_check_ins
            historyReadAt = Date()
            persistCache()
        }
    }
    private func invalidatePrivateHistory() {
        privateHistoryRevision = UUID()
        privateHistoryRead?.cancel()
        privateHistoryRead = nil
        historyReadAt = .distantPast
    }
    func loadTrainingHistory() async {
        guard snapshot.training_history_deferred == true, let owner = userID else { return }
        let revision = feedRevision
        let writes = trainingRevision
        do {
            let history = try await backend.trainingHistory()
            guard userID == owner, revision == feedRevision, writes == trainingRevision, !Task.isCancelled else { return }
            snapshot.training_days = history.training_days
            snapshot.shared_session_ids = history.shared_session_ids
            snapshot.training_history_deferred = false
            persistCache()
        } catch { /* The visible week's schedule is still usable. */ }
    }
    func loadRhythm() async {
        guard let owner = userID else { return }
        let generation = epoch
        let revision = trainingRevision
        do {
            let rows = try await backend.rhythmSessions(owner: owner)
            guard generation == epoch, revision == trainingRevision, !Task.isCancelled else { return }
            snapshot.rhythm_sessions = rows
            persistCache()
        } catch { /* Keep the previous history until Stats is opened again. */ }
    }

    func readInbox() async {
        let ids = Set(snapshot.notifications.filter { $0.text("read_at").isEmpty }.map(\.id))
        guard !ids.isEmpty else { return }
        guard snapshot.mobile_latency_v1 == true else {
            _ = await perform("read_notifications", [:])
            return
        }
        let generation = epoch
        do {
            try await backend.markInboxRead(Array(ids))
            guard generation == epoch else { return }
            refreshRequest?.task.cancel()
            refreshRequest = nil
            let date = ISO8601DateFormatter().string(from: Date())
            for index in snapshot.notifications.indices where ids.contains(snapshot.notifications[index].id) {
                snapshot.notifications[index].values["read_at"] = .string(date)
            }
            persistCache()
        } catch { if generation == epoch { fail(error) } }
    }

    func loadMoreFeed() async {
        let interval = latency.beginInterval("Feed page", id: latency.makeSignpostID())
        defer { latency.endInterval("Feed page", interval) }
        guard moreFeed, !loadingPage,
              let last = feedCursor ?? snapshot.posts.sorted(by: SocialRow.newestPostFirst).last else { return }
        loadingPage = true
        defer { loadingPage = false }
        let generation = epoch
        let revision = feedRevision
        let likesAtStart = likeRevision
        do {
            if snapshot.mobile_latency_v1 == true {
                let page = try await backend.feedCards(before: last)
                guard generation == epoch, revision == feedRevision else { return }
                let posts = page["posts"] ?? []
                let ids = Set(posts.map(\.id))
                func merge(_ existing: [SocialRow], _ key: String) -> [SocialRow] {
                    let incoming = page[key] ?? []
                    let incomingIDs = Set(incoming.map(\.id))
                    return existing.filter { !incomingIDs.contains($0.id) } + incoming
                }
                var next = snapshot
                next.posts = merge(next.posts, "posts")
                next.profiles = merge(next.profiles, "profiles")
                next.media = merge(next.media, "media")
                next.comments = merge(next.comments.filter { !ids.contains($0.text("post_id")) }, "comments")
                next.tags = merge(next.tags.filter { !ids.contains($0.text("post_id")) }, "participants")
                next.likes = merge(next.likes.filter { !ids.contains($0.text("post_id")) }, "likes")
                for id in ids { reconcileLikes(in: &next, readRevision: likesAtStart, postID: id) }
                snapshot = next
                feedCursor = posts.last
                moreFeed = posts.count == 30
                persistCache()
            } else {
                let rows = try await backend.feed(before: last)
                for row in rows {
                    guard generation == epoch, revision == feedRevision else { return }
                    await hydratePost(row.id)
                }
                guard generation == epoch, revision == feedRevision else { return }
                feedCursor = rows.last
                moreFeed = rows.count == 30
            }
        } catch { if generation == epoch { fail(error) } }
    }
    func loadMoreComments(_ post: String) async {
        guard let last=snapshot.comments.filter({$0.text("post_id")==post}).sorted(by:{$0.text("created_at")<$1.text("created_at")}).first else{return}
        let generation=epoch
        do {
            let rows = try await backend.comments(post: post, before: last)
            guard generation == epoch else { return }
            let existing = Set(snapshot.comments.map(\.id))
            let added = rows.filter { !existing.contains($0.id) }
            snapshot.comments += added
            if let index = snapshot.posts.firstIndex(where: { $0.id == post }), snapshot.posts[index].values["extra_comments"] != nil {
                let remaining = max(0, snapshot.posts[index].number("extra_comments") - added.count)
                snapshot.posts[index].values["extra_comments"] = .number(Double(remaining))
            }
        }
        catch { if generation==epoch { fail(error) } }
    }
    func authenticate(_ provider: String) async {
        guard !busy else { return }; busy = true; error = nil; defer { busy = false }
        let authAttempt = UUID()
        if provider == "google" { await ProductTelemetry.shared.record("google_auth_clicked", screen: "welcome", properties: ["auth_attempt_id": authAttempt.uuidString.lowercased(), "auth_provider": provider]) }
        // Flush anonymous intent before entering the provider sheet.
        Task { await backend.flushTelemetry() }
        do {
            guard let config = BackendConfiguration.configured else { throw CloudError(message:"Cloud configuration missing.") }
            if provider == "apple" {
                try await backend.requireAppleSignIn()
                let (token,nonce) = try await signIn.apple()
                _ = try await backend.signIn(provider:"apple",idToken:token,nonce:nonce)
            } else {
                try await backend.requireGoogleSignIn()
                let (code,verifier) = try await signIn.google(configuration:config)
                try await backend.exchange(code:code,verifier:verifier)
            }
            userID = await backend.identity(); epoch = UUID()
            await ProductTelemetry.shared.identify(userID)
            await ProductTelemetry.shared.record("auth_succeeded", screen: "welcome", properties: ["auth_attempt_id": authAttempt.uuidString.lowercased(), "auth_provider": provider, "auth_mode": "interactive"])
            Task { await backend.flushTelemetry() }
            accountEmail = await backend.accountEmail()
            accountCreatedAt = await backend.accountCreatedAt()
            resetLikes()
            refreshRequest?.task.cancel(); refreshRequest = nil
            snapshot = SocialSnapshot(); snapshotOwner = nil
            if let userID { await restoreCache(userID) }
            await refresh()
        } catch {
            let code = ProductTelemetry.errorCode(error)
            await ProductTelemetry.shared.record("auth_failed", screen: "welcome", properties: ["auth_attempt_id": authAttempt.uuidString.lowercased(), "auth_provider": provider, "error_code": code])
            Task { await backend.flushTelemetry() }
            if code != "cancelled" { reportRequestFailure(error) }
        }
    }
    /// Update the heart/count in the same tap, then serialize each post's writes.
    /// Repeated taps replace the desired value while an earlier save is in flight.
    @discardableResult
    func setLike(_ postID: String, liked: Bool) -> Task<Void, Never>? {
        guard let owner = userID else { return nil }
        let confirmed = snapshot.likes.contains { $0.text("post_id") == postID && $0.text("user_id") == owner }
        if confirmed == liked { return likeTasks[postID] }
        likeRevision += 1
        localLikes[postID] = LocalLike(liked: liked, revision: likeRevision, pending: true)
        applyLike(liked, postID: postID, owner: owner, to: &snapshot)
        persistCache()
        if let task = likeTasks[postID] { return task }
        let generation = epoch
        let task = Task { [self] in
            var saved = confirmed
            while generation == epoch, let change = localLikes[postID] {
                let requested = change.liked
                let result = await perform("set_like", ["post_id": postID, "liked": requested], blocking: false, refresh: false)
                guard generation == epoch else { return }
                if result != nil { saved = requested }
                // A newer tap takes precedence even when this older request failed.
                if localLikes[postID]?.liked != requested { continue }
                likeRevision += 1
                localLikes[postID] = LocalLike(liked: saved, revision: likeRevision, pending: false)
                applyLike(saved, postID: postID, owner: owner, to: &snapshot)
                persistCache()
                likeTasks[postID] = nil
                return
            }
        }
        likeTasks[postID] = task
        return task
    }

    private func applyLike(_ liked: Bool, postID: String, owner: String, to value: inout SocialSnapshot) {
        let existing = value.likes.first { $0.text("post_id") == postID && $0.text("user_id") == owner }
        value.likes.removeAll { $0.text("post_id") == postID && $0.text("user_id") == owner }
        if liked {
            value.likes.append(existing ?? SocialRow(values: ["post_id": .string(postID), "user_id": .string(owner)]))
        }
    }

    /// Reads begun before a tap/save must not undo it. A later read can reconcile
    /// settled changes with the server; pending changes always keep the local value.
    private func reconcileLikes(in value: inout SocialSnapshot, readRevision: Int, postID: String? = nil) {
        guard let owner = userID else { return }
        for (id, change) in localLikes where postID == nil || postID == id {
            if change.pending || change.revision > readRevision {
                applyLike(change.liked, postID: id, owner: owner, to: &value)
            } else {
                // Keep the revision for older post-detail reads still in flight.
                localLikes[id]?.liked = value.likes.contains { $0.text("post_id") == id && $0.text("user_id") == owner }
            }
        }
    }

    private func resetLikes() {
        for task in likeTasks.values { task.cancel() }
        likeTasks = [:]; localLikes = [:]; likeRevision = 0
    }
    /// Make an acknowledged creation available to navigation without waiting for the much
    /// larger snapshot and rhythm-history reads. A background refresh remains authoritative.
    func applyConfirmedSession(_ session: SocialRow, participants: [SocialRow]) {
        guard userID != nil else { return }
        if let previous = snapshot.sessions.first(where: { $0.id == session.id }), previous.number("version") > session.number("version") { return }
        // A read started before the command cannot be allowed to erase the confirmed row.
        refreshRequest?.task.cancel()
        refreshRequest = nil
        snapshot.sessions.removeAll { $0.id == session.id }
        snapshot.sessions.append(session)
        snapshot.participants.removeAll { $0.text("session_id") == session.id }
        snapshot.participants.append(contentsOf: participants)
        if snapshot.rhythm_sessions != nil {
            snapshot.rhythm_sessions?.removeAll { $0.id == session.id }
            snapshot.rhythm_sessions?.append(RhythmSession(
                id: session.id,
                starts_at: session.text("starts_at"),
                status: session.text("status"),
                organizer: session.text("organizer"),
                session_participants: participants.map {
                    RhythmSession.Participation(user_id: $0.text("user_id"), rsvp: $0.text("rsvp"), attended: $0.flag("attended"))
                }
            ))
        }
    }
    /// Publish an acknowledged habit without waiting for the full account snapshot
    /// and rhythm-history reads. A background refresh still reconciles server metadata.
    func applyConfirmedBadHabit(id: String, title: String, now: Date = Date()) {
        guard userID != nil, !id.isEmpty, !title.isEmpty else { return }
        // A read started before the command cannot erase the just-confirmed habit.
        refreshRequest?.task.cancel()
        refreshRequest = nil
        var habits = snapshot.bad_habits ?? []
        let createdAt = habits.first(where: { $0.id == id })?.text("created_at")
            ?? ISO8601DateFormatter().string(from: now)
        habits.removeAll { $0.id == id }
        habits.append(SocialRow(values: [
            "id": .string(id), "title": .string(title), "created_at": .string(createdAt)
        ]))
        snapshot.bad_habits = habits
    }
    /// `busy` guards save controls and shows the spinner during the write itself;
    /// navigation stays available, and the follow-up refresh runs without disabling saves.
    /// `blocking: false` skips the save guard, for writes the UI has already applied optimistically.
    /// `refresh: false` skips the reload for writes already applied locally or with no visible change.
    @discardableResult func perform(_ operation: String, _ payload: [String:Any], key: UUID = UUID(), blocking: Bool = true, refresh reload: Bool = true) async -> [String:ArchiveValue]? {
        let interval = latency.beginInterval("Write acknowledgement", id: latency.makeSignpostID())
        defer { latency.endInterval("Write acknowledgement", interval) }
        if blocking { guard !busy else { return nil }; busy = true }
        error = nil
        let generation = epoch
        let result: [String:ArchiveValue]
        let revision = likeRevision
        let receipt = snapshot.mobile_latency_v1 == true && ["create_session", "create_recurring_session", "create_session_batch", "edit_session_focus", "edit_session_details", "create_past_session", "mark_training_done", "complete_and_publish", "save_session_media", "save_session_photo", "post_participant_photo", "remove_participant_photo"].contains(operation)
        do {
            defer { if blocking { busy = false } }
            result = try await backend.command(operation,payload:payload,key:key, trainingReceipt: receipt)
        } catch { if generation == epoch { fail(error) }; return nil }
        guard generation == epoch else { return nil }
        if receipt || operation == "delete_completed_session" { trainingRevision &+= 1 }
        if operation.contains("habit") || operation.contains("reflection") || operation == "delete_completed_session" {
            invalidatePrivateHistory()
        }
        if operation == "save_quick_log_habits", case .object(let log)? = result["log"],
           let id = log["id"]?.string, case .object(let outcomes)? = result["outcomes"] {
            // A newly tapped day may still exist only in the optimistic week card.
            // Install the acknowledged log and marks together before closing the sheet.
            refreshRequest?.task.cancel()
            refreshRequest = nil
            if let habit = payload["new_habit"] as? [String: String],
               let habitID = habit["id"], let title = habit["title"] {
                applyConfirmedBadHabit(id: habitID, title: title)
            }
            snapshot.quick_logs?.removeAll { $0.id == id }
            snapshot.quick_logs?.append(SocialRow(values: log))
            snapshot.quick_log_habit_check_ins?.removeAll { $0.text("quick_log_id") == id }
            snapshot.quick_log_habit_check_ins?.append(contentsOf: outcomes.map { habit, outcome in
                SocialRow(values: ["quick_log_id": .string(id), "habit_id": .string(habit), "outcome": outcome])
            })
            persistCache()
        }
        if operation == "delete_bad_habit", let id = payload["habit_id"] as? String {
            let checks = snapshot.bad_habit_check_ins ?? []
            let affected = Set(checks.filter { $0.text("habit_id") == id }.map { $0.text("session_id") })
            let remaining = checks.filter { $0.text("habit_id") != id }
            let emptied = affected.subtracting(remaining.map { $0.text("session_id") })
            snapshot.bad_habits?.removeAll { $0.id == id }
            snapshot.quick_log_habit_check_ins?.removeAll { $0.text("habit_id") == id }
            snapshot.bad_habit_check_ins = remaining
            snapshot.private_reflections?.removeAll { emptied.contains($0.text("session_id")) && $0.text("note").isEmpty }
            persistCache()
        }
        if operation == "delete_completed_session", let id = payload["session_id"] as? String {
            // Persist the removal even if the subsequent snapshot request fails.
            let posts = Set(snapshot.posts.filter { $0.text("session_id") == id }.map(\.id))
            let media = Set(snapshot.media.filter { $0.text("session_id") == id }.map(\.id))
            snapshot.sessions.removeAll { $0.id == id }
            snapshot.participants.removeAll { $0.text("session_id") == id }
            snapshot.posts.removeAll { posts.contains($0.id) }
            snapshot.tags.removeAll { posts.contains($0.text("post_id")) }
            snapshot.likes.removeAll { posts.contains($0.text("post_id")) }
            snapshot.comments.removeAll { posts.contains($0.text("post_id")) }
            snapshot.media.removeAll { media.contains($0.id) }
            snapshot.photo_comments?.removeAll { media.contains($0.text("media_id")) }
            snapshot.credits.removeAll { $0.text("session_id") == id }
            snapshot.log_matches?.removeAll { $0.text("session_id") == id }
            snapshot.shared_session_ids?.removeAll { $0 == id }
            snapshot.rhythm_sessions?.removeAll { $0.id == id }
            snapshot.training_days = snapshot.training_days?.map { day in
                var day = day
                if case .array(let sessions) = day.values["sessions"] {
                    day.values["sessions"] = .array(sessions.filter {
                        if case .object(let session) = $0 { return session["id"]?.string != id }
                        return true
                    })
                }
                return day
            }
            snapshot.notifications.removeAll { $0.text("entity_id") == id || posts.contains($0.text("entity_id")) }
            persistCache()
        }
        // A read begun before this write may contain the previous profile.
        func rows(_ value: ArchiveValue?) -> [SocialRow] {
            guard case .array(let items)? = value else { return [] }
            return items.compactMap { item in
                guard case .object(let fields) = item else { return nil }
                return SocialRow(values: fields)
            }
        }
        if receipt, operation == "create_session_batch" {
            for item in rows(result["items"]) {
                if case .object(let data)? = item.values["session"] {
                    applyConfirmedSession(SocialRow(values: data), participants: rows(item.values["participants"]))
                }
            }
            persistCache()
        } else if receipt, case .object(let data)? = result["session"] {
            applyConfirmedSession(SocialRow(values: data), participants: rows(result["participants"]))
            let guests = Dictionary(grouping: rows(result["occurrence_participants"])) { $0.text("session_id") }
            for occurrence in rows(result["occurrences"]) {
                applyConfirmedSession(occurrence, participants: guests[occurrence.id] ?? [])
            }
            if let media = result["media"], let id = data["id"]?.string {
                snapshot.media.removeAll { $0.text("session_id") == id }
                snapshot.media += rows(media)
            }
            if case .object(let details)? = result["post_details"], let id = result["id"]?.string {
                applyPostDetails(details.mapValues { rows($0) }, post: id, revision: revision)
                snapshot.credits.removeAll { $0.text("session_id") == data["id"]?.string }
                snapshot.credits += rows(result["credits"])
                if let sessionID = data["id"]?.string, snapshot.shared_session_ids != nil,
                   snapshot.shared_session_ids?.contains(sessionID) == false { snapshot.shared_session_ids?.append(sessionID) }
            }
            persistCache()
            if reload { Task { [weak self] in await self?.refresh(force: true) } }
        } else if operation == "save_private_reflection", let session = result["session_id"]?.string,
           let note = payload["note"] as? String, let habits = payload["new_habits"] as? [[String: String]],
           let checks = payload["check_ins"] as? [[String: String]] {
            refreshRequest?.task.cancel()
            refreshRequest = nil
            let now = Date()
            let timestamp = ArchiveValue.string(ISO8601DateFormatter().string(from: now))
            for habit in habits {
                if let id = habit["id"], let title = habit["title"] {
                    applyConfirmedBadHabit(id: id, title: title, now: now)
                }
            }
            snapshot.private_reflections = (snapshot.private_reflections ?? []).filter { $0.text("session_id") != session }
            if let id = result["id"]?.string {
                snapshot.private_reflections?.append(SocialRow(values: [
                    "id": .string(id), "session_id": .string(session), "note": .string(note), "updated_at": timestamp
                ]))
            }
            snapshot.bad_habit_check_ins = (snapshot.bad_habit_check_ins ?? []).filter { $0.text("session_id") != session }
            snapshot.bad_habit_check_ins?.append(contentsOf: checks.compactMap { check -> SocialRow? in
                guard let habit = check["habit_id"], let outcome = check["outcome"] else { return nil }
                return SocialRow(values: [
                    "id": .string("\(session):\(habit)"), "session_id": .string(session), "habit_id": .string(habit),
                    "outcome": .string(outcome), "created_at": timestamp
                ])
            })
            persistCache()
            if reload { Task { [weak self] in await self?.refresh(force: true) } }
        } else if reload { await refresh(force: true) }
        if receipt || operation.hasPrefix("delete_") { await finishCacheWrite() }
        guard generation == epoch else { return nil }
        message = "Saved."
        return result
    }
    static let offlineMessage = "No internet connection. Reconnect and try again."

    func reportRequestFailure(_ failure: Error, message: String? = nil) {
        let urlError = failure as? URLError
        if failure is CancellationError || urlError?.code == .cancelled { return }
        error = urlError?.code == .notConnectedToInternet
            ? Self.offlineMessage
            : (message ?? failure.localizedDescription)
    }

    /// Shows a failed request. A sign-in that can't be renewed ends the session, so the member
    /// lands on Welcome with one clear message instead of every save failing.
    private func fail(_ error: Error) {
        guard (error as? CloudError)?.sessionExpired == true else { reportRequestFailure(error); return }
        guard userID != nil else { return }
        Task {
            await logout()
            self.error = CloudError.expired.message
        }
    }

    func logout() async {
        await beforeSignOut?()
        error = nil; message = nil
        invalidatePrivateHistory()
        validatedOwner = nil
        feedCursor = nil; feedRevision = UUID(); moreFeed = true
        cacheWriter?.cancel(); cacheWriter = nil; cacheTicket = UUID()
        epoch = UUID(); let old = userID; userID = nil; accountEmail = nil; accountCreatedAt = nil; SocialPushCoordinator.pending = nil; snapshot = SocialSnapshot(); snapshotOwner = nil; pendingLink = nil
        resetLikes()
        refreshRequest?.task.cancel(); refreshRequest = nil
        if let cache, let old {
            do {
                try await cacheStore.clear(owner: old, container: cache)
            } catch { self.error = "Could not clear the local social cache: \(error.localizedDescription)" }
        }
        if let token = SocialPushCoordinator.token { _ = try? await backend.command("unregister_device", payload:["token":token]) }
        SocialPushCoordinator.forget()
        await backend.signOut()
        await ProductTelemetry.shared.identify(nil)
    }
    func deleteAccount() async {
        do { try await backend.deleteAccount(); await logout(); message = "Cloud account deleted. Local training archives remain on this device." }
        catch { self.error = error.localizedDescription }
    }
    func saveDraft<T: Encodable>(_ value: T, key: String) {
        guard let cache else { return }
        do {
            let context = ModelContext(cache); let scoped = (userID ?? "guest") + ":" + key
            let data = try JSONEncoder().encode(value)
            if let row = try context.fetch(FetchDescriptor<LocalSocialDraft>(predicate: #Predicate { $0.key == scoped })).first { row.payload = data }
            else { context.insert(LocalSocialDraft(key:scoped,payload:data)) }
            try context.save()
        } catch { self.error = "Could not save draft: \(error.localizedDescription)" }
    }
    func draft<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let cache else { return nil }
        do {
            let scoped = (userID ?? "guest") + ":" + key
            guard let row = try ModelContext(cache).fetch(FetchDescriptor<LocalSocialDraft>(predicate: #Predicate { $0.key == scoped })).first else { return nil }
            return try JSONDecoder().decode(type,from:row.payload)
        } catch { self.error = "Could not read saved draft: \(error.localizedDescription)"; return nil }
    }
    func clearDraft(key: String) {
        guard let cache else { return }
        do {
            let context = ModelContext(cache); let scoped = (userID ?? "guest") + ":" + key
            for row in try context.fetch(FetchDescriptor<LocalSocialDraft>(predicate: #Predicate { $0.key == scoped })) { context.delete(row) }
            try context.save()
        } catch { self.error = error.localizedDescription }
    }
    private func restoreCache(_ owner: String) async {
        guard let cache else { return }
        do {
            let generation = epoch
            if let value = try await cacheStore.read(owner: owner, container: cache), userID == owner, epoch == generation {
                snapshot = value
                snapshotOwner = owner
            }
        } catch { self.error = "Could not read cached social data: \(error.localizedDescription)" }
    }
    private func persistCache() {
        guard let cache, let owner = userID else { return }
        cacheWriter?.cancel()
        cacheTicket = UUID()
        let value = snapshot
        let generation = epoch
        let store = cacheStore
        cacheWriter = Task { [weak self] in
            do {
                await Task.yield()
                try await store.write(value, owner: owner, container: cache)
            } catch is CancellationError { }
            catch { if self?.epoch == generation { self?.error = "Could not cache social data: \(error.localizedDescription)" } }
        }
    }

    private func finishCacheWrite() async {
        var ticket: UUID
        repeat {
            ticket = cacheTicket
            await cacheWriter?.value
        } while ticket != cacheTicket
    }
    func handle(_ url: URL) {
        guard InvitationLinks.parse(url, host: Bundle.main.object(forInfoDictionaryKey: "AppLinkHost") as? String) != nil else { return }
        pendingLink = url
    }
    func redeemPendingLink() async {
        guard let url = pendingLink, userID != nil else { return }
        guard let destination = InvitationLinks.parse(url, host: Bundle.main.object(forInfoDictionaryKey: "AppLinkHost") as? String) else { error = "Invalid invitation link."; pendingLink = nil; return }
        let operation = destination.kind == "friend" ? "redeem_friend" : destination.kind == "goal" ? "redeem_goal_link" : "join_link"
        if await perform(operation,["token":destination.token]) != nil, pendingLink == url { pendingLink = nil }
    }
    func link(kind: String, token: String) -> URL {
        InvitationLinks.make(kind: kind, token: token,
            host: Bundle.main.object(forInfoDictionaryKey: "AppLinkHost") as? String,
            httpsEnabled: Bundle.main.object(forInfoDictionaryKey: "AppLinksEnabled") as? Bool ?? false)
    }
    func streak(_ friendship: SocialRow) -> (current:Int,best:Int,weeks:Int) {
        let credits = snapshot.credits.filter { $0.text("friendship_id") == friendship.id }
        let buckets = Set(credits.map { $0.text("week_start") })
        var calendar = Calendar(identifier:.gregorian); calendar.timeZone = TimeZone(identifier:friendship.text("timezone")) ?? TimeZone(secondsFromGMT:0)!; calendar.firstWeekday = 2; calendar.minimumDaysInFirstWeek = 4
        let formatter = DateFormatter(); formatter.calendar = calendar; formatter.timeZone = calendar.timeZone; formatter.locale = Locale(identifier:"en_US_POSIX"); formatter.dateFormat = "yyyy-MM-dd"
        let clock = ISO8601DateFormatter(); clock.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let serverNow = snapshot.server_time.flatMap { clock.date(from:$0) ?? ISO8601DateFormatter().date(from:$0) } ?? Date()
        let currentWeek = calendar.dateInterval(of:.weekOfYear,for:serverNow)!.start
        var end = currentWeek
        if !buckets.contains(formatter.string(from:end)) { end = calendar.date(byAdding:.weekOfYear,value:-1,to:end)! }
        var current = 0
        while buckets.contains(formatter.string(from:end)) { current += 1; end = calendar.date(byAdding:.weekOfYear,value:-1,to:end)! }
        var best = 0; var run = 0; var previous: Date?
        for date in buckets.compactMap({formatter.date(from:$0)}).sorted() {
            if let previous, calendar.date(byAdding:.weekOfYear,value:1,to:previous) == date { run += 1 } else { run = 1 }
            best = max(best,run); previous = date
        }
        return (current,best,buckets.count)
    }
}

private actor SocialCacheWriter {
    func read(owner: String, container: ModelContainer) throws -> SocialSnapshot? {
        let context = ModelContext(container)
        let query = FetchDescriptor<CachedSocialState>(predicate: #Predicate { $0.owner == owner })
        guard let row = try context.fetch(query).first else { return nil }
        return try JSONDecoder().decode(SocialSnapshot.self, from: row.payload)
    }

    func write(_ snapshot: SocialSnapshot, owner: String, container: ModelContainer) throws {
        try Task.checkCancellation()
        let data = try JSONEncoder().encode(snapshot)
        try Task.checkCancellation()
        let context = ModelContext(container)
        let query = FetchDescriptor<CachedSocialState>(predicate: #Predicate { $0.owner == owner })
        if let row = try context.fetch(query).first { row.payload = data }
        else { context.insert(CachedSocialState(owner: owner, payload: data)) }
        try context.save()
    }

    func clear(owner: String, container: ModelContainer) throws {
        let context = ModelContext(container)
        let query = FetchDescriptor<CachedSocialState>(predicate: #Predicate { $0.owner == owner })
        for row in try context.fetch(query) { context.delete(row) }
        try context.save()
    }
}
