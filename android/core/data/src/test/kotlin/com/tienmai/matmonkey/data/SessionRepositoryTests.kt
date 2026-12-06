package com.tienmai.matmonkey.data

import com.tienmai.matmonkey.model.*
import com.tienmai.matmonkey.network.*
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.*
import kotlinx.serialization.json.*
import okhttp3.mockwebserver.*
import org.junit.Assert.*
import org.junit.Test
import java.util.concurrent.TimeUnit

class SessionRepositoryTests {
    @Test fun postHydrationReplacesRemovedPhotosAndTheirThreads() = runBlocking {
        MockWebServer().use { server ->
            server.start()
            val old = SocialSnapshot(posts = listOf(jsonObject("id" to "p", "session_id" to "s")), media = listOf(jsonObject("id" to "old", "session_id" to "s")), photo_comments = listOf(jsonObject("id" to "comment", "media_id" to "old")))
            val dao = Dao()
            val repo = SessionRepository(BackendClient(BackendConfiguration(server.url("/").toString(), "public"), MemoryCredentialStore(credential())), dao, Links())
            server.enqueue(response(old)); repo.restore()
            server.enqueue(MockResponse().setBody("""{"posts":[{"id":"p","session_id":"s"}],"media":[{"id":"new","session_id":"s"}],"photo_comments":[]}"""))
            repo.hydratePost("p")
            assertEquals(listOf("new"), repo.snapshot.value!!.media.map { it.id })
            assertTrue(repo.snapshot.value!!.photo_comments.isEmpty())
            val persisted = wireJson.decodeFromString<SocialSnapshot>(dao.snapshots.getValue("me").json)
            assertEquals(listOf("new"), persisted.media.map { it.id }); assertTrue(persisted.photo_comments.isEmpty())
        }
    }
    @Test fun audienceRevocationRemovesPreviouslyHydratedPhotoData() = runBlocking {
        MockWebServer().use { server ->
            server.start()
            val old = SocialSnapshot(posts = listOf(jsonObject("id" to "p", "session_id" to "s")), media = listOf(jsonObject("id" to "media", "session_id" to "s")), photo_comments = listOf(jsonObject("id" to "comment", "media_id" to "media")))
            val dao = Dao()
            val repo = SessionRepository(BackendClient(BackendConfiguration(server.url("/").toString(), "public"), MemoryCredentialStore(credential())), dao, Links())
            server.enqueue(response(old)); repo.restore()
            server.enqueue(MockResponse().setBody("""{"posts":[],"media":[],"photo_comments":[]}""")); repo.hydratePost("p")
            assertTrue(repo.snapshot.value!!.posts.isEmpty()); assertTrue(repo.snapshot.value!!.media.isEmpty()); assertTrue(repo.snapshot.value!!.photo_comments.isEmpty())
            val persisted = wireJson.decodeFromString<SocialSnapshot>(dao.snapshots.getValue("me").json)
            assertTrue(persisted.posts.isEmpty()); assertTrue(persisted.media.isEmpty()); assertTrue(persisted.photo_comments.isEmpty())
        }
    }
    @Test fun optimisticCommentKeepsItsComposeIdentityThroughHydration() = runBlocking {
        MockWebServer().use { server ->
            server.start()
            val base = SocialSnapshot(posts = listOf(jsonObject("id" to "post", "session_id" to "session")))
            val repo = SessionRepository(BackendClient(BackendConfiguration(server.url("/").toString(), "public"), MemoryCredentialStore(credential())), Dao(), Links())
            server.enqueue(response(base)); repo.restore()
            val local = jsonObject("id" to "local-intent", "client_id" to "local-intent", "post_id" to "post", "author" to "me", "body" to "Fast", "pending" to true)
            repo.optimisticComment(local)
            assertTrue(repo.snapshot.value!!.comments.single().flag("pending"))
            server.enqueue(response(base)); repo.refresh()
            assertEquals("local-intent", repo.snapshot.value!!.comments.single().text("client_id"))
            repo.commitComment("local-intent", "server-comment")
            assertEquals("local-intent", repo.snapshot.value!!.comments.single().text("client_id"))
            server.enqueue(MockResponse().setBody("""{"posts":[{"id":"post","session_id":"session"}],"comments":[{"id":"server-comment","post_id":"post","author":"me","body":"Fast"}]}"""))
            repo.hydratePost("post")
            val hydrated = repo.snapshot.value!!.comments.single()
            assertEquals("server-comment", hydrated.id); assertEquals("local-intent", hydrated.text("client_id"))
            repo.removeComment("local-intent")
            assertTrue(repo.snapshot.value!!.comments.isEmpty())
        }
    }
    private class Dao : LocalDao {
        var privateDataCleared = false
        val snapshots = mutableMapOf<String, SnapshotCache>()
        val intents = mutableMapOf<Pair<String, String>, CommandIntent>()
        override suspend fun snapshot(owner: String) = snapshots[owner]
        override suspend fun cache(value: SnapshotCache) { snapshots[value.owner] = value }
        override suspend fun draft(owner: String, key: String): Draft? = null
        override suspend fun saveDraft(value: Draft) {}
        override suspend fun deleteDraft(owner: String, key: String) {}
        override suspend fun intent(owner: String, intent: String) = intents[owner to intent]
        override suspend fun saveIntent(value: CommandIntent) { intents[value.owner to value.intent] = value }
        override suspend fun saveJob(value: PublishJob) {}
        override suspend fun job(id: String): PublishJob? = null
        override fun jobs(owner: String): Flow<List<PublishJob>> = flowOf(emptyList())
        override suspend fun clearCache(owner: String) { snapshots.remove(owner) }
        override suspend fun clearDrafts(owner: String) {}
        override suspend fun clearPrivateData(owner: String) { privateDataCleared = true }
        override suspend fun clearIntents(owner: String) { intents.keys.removeAll { it.first == owner } }
        override suspend fun clearJobs(owner: String) {}
    }
    private class Links : PendingLinkStore {
        private val values = mutableMapOf<String, String>()
        override fun put(name: String, value: String) { values[name] = value }
        override fun get(name: String) = values[name]
        override fun remove(name: String) { values.remove(name) }
    }
    private fun credential() = CloudCredential("opaque", "refresh", CloudUser("me"))
    private fun json(s: SocialSnapshot) = wireJson.encodeToString(SocialSnapshot.serializer(), s)
    private fun response(s: SocialSnapshot) = MockResponse().setBody(json(s)).setHeader("Content-Type", "application/json")

    @Test fun placeholderNeverBelongsToAnAccountBeforeCacheOrFetch() = runBlocking {
        MockWebServer().use { server ->
            server.start()
            val repo = SessionRepository(BackendClient(BackendConfiguration(server.url("/").toString(), "public"), MemoryCredentialStore(credential())), Dao(), Links())
            assertNull(repo.snapshot.value); assertNull(repo.snapshotOwner.value)
            server.enqueue(response(SocialSnapshot()))
            repo.restore()
            assertEquals("me", repo.snapshotOwner.value)
        }
    }
    @Test fun newerDayIntentSurvivesAStaleSnapshotAndCanRestoreConfirmedDetails() = runBlocking {
        MockWebServer().use { server ->
            server.start()
            val day = "2026-12-01"
            val original = jsonObject("id" to "first", "logged_on" to day, "note" to "private details")
            val next = jsonObject("id" to "next", "logged_on" to day)
            val base = SocialSnapshot(quick_logs = listOf(original))
            val repo = SessionRepository(BackendClient(BackendConfiguration(server.url("/").toString(), "public"), MemoryCredentialStore(credential())), Dao(), Links())
            server.enqueue(response(base))
            repo.restore()
            repo.projectQuickLogDay(day, emptyList(), setOf(original.id), pending = true)
            repo.projectQuickLogDay(day, listOf(next), setOf(original.id), pending = true)
            server.enqueue(response(base))
            repo.refresh()
            assertEquals(listOf(next), repo.snapshot.value!!.quick_logs)
            repo.projectQuickLogDay(day, listOf(original), setOf(next.id))
            assertEquals(listOf(original), repo.snapshot.value!!.quick_logs)
        }
    }

    @Test fun staleRefreshCannotUndoPendingLikeOrPrivateLogDeletion() = runBlocking {
        MockWebServer().use { server ->
            server.start()
            val base = SocialSnapshot(quick_logs = listOf(jsonObject("id" to "log", "logged_on" to "2026-11-07")), training_days = listOf(jsonObject("day" to "2026-11-07", "quick_log_count" to 1)))
            val repo = SessionRepository(BackendClient(BackendConfiguration(server.url("/").toString(), "public"), MemoryCredentialStore(credential())), Dao(), Links())
            server.enqueue(response(base)); repo.restore()
            repo.optimisticLike("post", true); repo.hideLog("log")
            server.enqueue(response(base)); repo.refresh()
            assertTrue(repo.snapshot.value!!.likes.any { it.text("post_id") == "post" && it.text("user_id") == "me" })
            assertTrue(repo.snapshot.value!!.quick_logs!!.isEmpty()); assertTrue(repo.snapshot.value!!.trainedDays().isEmpty())
            repo.finishLike("post"); repo.finishLog("log")
            server.enqueue(response(base)); repo.refresh()
            assertTrue(repo.snapshot.value!!.likes.isEmpty()); assertEquals(1, repo.snapshot.value!!.quick_logs!!.size)
        }
    }
    @Test fun localQuickLogDoesNotDuplicateItsServerEcho() = runBlocking {
        MockWebServer().use { server ->
            server.start()
            val row = jsonObject("id" to "log", "user_id" to "me", "logged_on" to "2026-11-07")
            val base = SocialSnapshot(quick_logs = emptyList())
            val repo = SessionRepository(BackendClient(BackendConfiguration(server.url("/").toString(), "public"), MemoryCredentialStore(credential())), Dao(), Links())
            server.enqueue(response(base)); repo.restore(); repo.optimisticLog(row)
            server.enqueue(response(base.copy(quick_logs = listOf(row)))); repo.refresh()
            assertEquals(1, repo.snapshot.value!!.quick_logs!!.size)
        }
    }
    @Test fun rapidQuickLogsOnTheSameDayRemainSeparateThroughRefresh() = runBlocking {
        MockWebServer().use { server ->
            server.start()
            val first = jsonObject("id" to "first", "user_id" to "me", "logged_on" to "2026-11-23", "logged_at" to "2026-11-23T18:00:00Z")
            val second = jsonObject("id" to "second", "user_id" to "me", "logged_on" to "2026-11-23", "logged_at" to "2026-11-23T18:00:01Z")
            val repo = SessionRepository(BackendClient(BackendConfiguration(server.url("/").toString(), "public"), MemoryCredentialStore(credential())), Dao(), Links())
            server.enqueue(response(SocialSnapshot(quick_logs = emptyList()))); repo.restore()
            repo.optimisticLog(first); repo.optimisticLog(second)
            assertEquals(listOf("first", "second"), repo.snapshot.value!!.quick_logs!!.map { it.id })
            server.enqueue(response(SocialSnapshot(quick_logs = listOf(first)))); repo.refresh()
            assertEquals(setOf("first", "second"), repo.snapshot.value!!.quick_logs!!.map { it.id }.toSet())
            repo.finishLog("first"); repo.finishLog("second")
            server.enqueue(response(SocialSnapshot(quick_logs = listOf(first, second)))); repo.refresh()
            assertEquals(2, repo.snapshot.value!!.quick_logs!!.count { it.text("logged_on") == "2026-11-23" })
        }
    }
    @Test fun refreshRevisionIgnoresOptimisticQuickLogRecompositions() = runBlocking {
        MockWebServer().use { server ->
            server.start()
            val base = SocialSnapshot(quick_logs = emptyList())
            val repo = SessionRepository(BackendClient(BackendConfiguration(server.url("/").toString(), "public"), MemoryCredentialStore(credential())), Dao(), Links())
            server.enqueue(response(base)); repo.restore()
            assertEquals(1L, repo.refreshRevision.value)
            repo.optimisticLog(jsonObject("id" to "local", "user_id" to "me", "logged_on" to "2026-11-23"))
            assertEquals(1L, repo.refreshRevision.value)
            server.enqueue(response(base)); repo.refresh()
            assertEquals(2L, repo.refreshRevision.value)
        }
    }
    @Test fun refreshKeepsNewerOptimisticFocusUntilAcknowledged() = runBlocking {
        MockWebServer().use { server ->
            server.start()
            val base = SocialSnapshot(sessions = listOf(jsonObject("id" to "session", "note" to "old", "version" to 1)))
            val repo = SessionRepository(BackendClient(BackendConfiguration(server.url("/").toString(), "public"), MemoryCredentialStore(credential())), Dao(), Links())
            server.enqueue(response(base)); repo.restore(); repo.optimisticFocus("session", "checked")
            server.enqueue(response(base)); repo.refresh()
            assertEquals("checked", repo.snapshot.value!!.session("session")!!.text("note"))
            repo.finishFocus("session"); server.enqueue(response(base)); repo.refresh()
            assertEquals("old", repo.snapshot.value!!.session("session")!!.text("note"))
        }
    }
    @Test fun repeatedIntentKeepsKeyButChangedPayloadGetsNewKey() = runBlocking {
        MockWebServer().use { server ->
            server.start()
            val repo = SessionRepository(BackendClient(BackendConfiguration(server.url("/").toString(), "public"), MemoryCredentialStore(credential())), Dao(), Links())
            repeat(3) { server.enqueue(MockResponse().setBody("{}")) }
            repo.command("create_session", jsonObject("title" to "A"), "plan:day1")
            repo.command("create_session", jsonObject("title" to "A"), "plan:day1")
            repo.command("create_session", jsonObject("title" to "B"), "plan:day1")
            val keys = (0..2).map { wireJson.parseToJsonElement(server.takeRequest().body.readUtf8()).jsonObject.text("idempotency_key") }
            assertEquals(keys[0], keys[1]); assertNotEquals(keys[1], keys[2])
        }
    }
    @Test fun signOutClearsSnapshotOwnershipAndCannotBeRevivedByAnInFlightFetch() = runBlocking {
        MockWebServer().use { server ->
            server.start()
            val repo = SessionRepository(BackendClient(BackendConfiguration(server.url("/").toString(), "public"), MemoryCredentialStore(credential())), Dao(), Links())
            server.enqueue(response(SocialSnapshot()).setBodyDelay(150, TimeUnit.MILLISECONDS)); server.enqueue(MockResponse().setBody("{}"))
            val fetch = async(Dispatchers.Default) { runCatching { repo.restore() } }
            withContext(Dispatchers.IO) { server.takeRequest() }
            repo.clearSession(); fetch.await()
            assertNull(repo.snapshot.value); assertNull(repo.snapshotOwner.value); assertNull(repo.owner.value)
        }
    }
    @Test fun durablePrivateNotesAreClearedForDeletionButNotSignOut() = runBlocking {
        for (delete in listOf(false, true)) MockWebServer().use { server ->
            server.start(); val dao = Dao()
            val repo = SessionRepository(BackendClient(BackendConfiguration(server.url("/").toString(), "public"), MemoryCredentialStore(credential())), dao, Links())
            server.enqueue(MockResponse().setBody("{}"))
            repo.clearSession(delete)
            assertEquals(delete, dao.privateDataCleared)
        }
    }

    @Test fun acceptedCompletionAndHabitCommandsRemainVisibleUntilRefresh() = runBlocking {
        MockWebServer().use { server ->
            server.start()
            val session = jsonObject("id" to "session", "organizer" to "me", "status" to "planned", "title" to "Rounds", "starts_at" to "2026-12-03T18:00:00Z")
            val participant = jsonObject("session_id" to "session", "user_id" to "me", "rsvp" to "going", "attended" to false)
            val log = jsonObject("id" to "log", "user_id" to "me", "logged_on" to "2026-12-03")
            val base = SocialSnapshot(
                sessions = listOf(session), participants = listOf(participant), quick_logs = listOf(log),
                private_reflections_available = true, bad_habit_removal_available = true,
                bad_habits = emptyList(), private_reflections = emptyList(), bad_habit_check_ins = emptyList(),
                quick_log_habit_check_ins = emptyList(),
            )
            val repo = SessionRepository(BackendClient(BackendConfiguration(server.url("/").toString(), "public"), MemoryCredentialStore(credential())), Dao(), Links())
            server.enqueue(response(base)); repo.restore()

            repo.confirmTrainingDone("session", "me")
            assertEquals("completed", repo.snapshot.value!!.session("session")!!.text("status"))
            assertTrue(repo.snapshot.value!!.participants.single().flag("attended"))

            val habit = jsonObject("id" to "habit", "title" to "Looking away", "created_at" to "2026-12-03T18:01:00Z")
            repo.confirmBadHabit(habit)
            repo.confirmPrivateReflection("session", "reflection", "", mapOf("habit" to "did_again"), emptyList())
            repo.confirmQuickLogHabits("log", log, jsonObject("habit" to "caught_myself"))
            assertEquals(BadHabitOutcome.Repeated, repo.snapshot.value!!.reflection("session")!!.checkIns.single().outcome)
            assertEquals(BadHabitOutcome.Corrected, repo.snapshot.value!!.quickLogHabitOutcomes("log")["habit"])

            repo.confirmDeletedBadHabit("habit")
            assertTrue(repo.snapshot.value!!.badHabits().isEmpty())
            assertNull(repo.snapshot.value!!.reflection("session"))
            assertTrue(repo.snapshot.value!!.quickLogHabitOutcomes("log").isEmpty())
        }
    }

}
