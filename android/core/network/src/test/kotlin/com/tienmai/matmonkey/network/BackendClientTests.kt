package com.tienmai.matmonkey.network

import com.tienmai.matmonkey.model.*
import kotlinx.coroutines.*
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.After
import org.junit.Before
import org.junit.Test
import org.junit.Assert.*
import java.time.Instant
import java.util.Base64
import okhttp3.HttpUrl.Companion.toHttpUrl
import java.util.concurrent.TimeUnit

class BackendClientTests {
    @Test fun bootstrapOptsIntoCardsAndReturnsBeforeHistoricalResources() = runBlocking {
        val api = client(MemoryCredentialStore(credential()))
        server.enqueue(response("""{"mobile_latency_v1":true,"training_history_deferred":true,"profiles":[{"id":"owner"}]}"""))
        val snapshot = api.snapshot()
        assertEquals(true, snapshot.training_history_deferred)
        assertEquals("cards-v1", server.takeRequest().getHeader("x-matmonkey-feed"))
        assertEquals(1, server.requestCount)
    }

    @Test fun incrementalRefreshReplacesRemovedPostsAndRetainsUnchangedProfiles() = runBlocking {
        val api = client(MemoryCredentialStore(credential()))
        server.enqueue(response("""{"mobile_versions":{"posts":"v1","profiles":"a"},"posts":[{"id":"p"}],"profiles":[{"id":"me"}]}"""))
        api.snapshot()
        server.takeRequest()
        server.enqueue(response("""{"changed":{"posts":[]},"dropped":[],"removed":{"posts":["p"]},"versions":{"posts":"v2","profiles":"a"}}"""))
        val refreshed = api.snapshot()
        val request = server.takeRequest()
        assertEquals("/rest/v1/rpc/mobile_sync", request.path)
        assertTrue(request.body.readUtf8().contains("v1"))
        assertEquals("me", refreshed.profiles.single().id)
        assertTrue(refreshed.posts.isEmpty())
    }

    @Test fun streamDownloadPreservesBytesAndOwner() = runBlocking {
        val api = client(MemoryCredentialStore(credential()))
        val file = java.io.File.createTempFile("memory", ".mp4")
        try {
            server.enqueue(response("video-fixture"))
            api.download("owner/clip.mp4", "session-photos", api.identity!!, file)
            assertEquals("video-fixture", file.readText())
            assertEquals("Bearer valid", server.takeRequest().getHeader("Authorization"))
        } finally { file.delete() }
        Unit
    }

    @Test fun interruptedVideoUploadResumesFromAcknowledgedOffset() = runBlocking {
        val api = client(MemoryCredentialStore(credential()))
        val folder = java.nio.file.Files.createTempDirectory("upload-test").toFile()
        val chunk = 6 * 1024 * 1024
        val clip = java.io.File(folder, "clip.mp4")
        java.io.RandomAccessFile(clip, "rw").use { it.setLength(chunk + 5L) }
        val path = "/storage/v1/upload/resumable/fixture"
        try {
            server.enqueue(response("", 201).setHeader("Location", path))
            server.enqueue(response("", 204).setHeader("Upload-Offset", chunk))
            server.enqueue(response("temporarily unavailable", 503))
            try {
                api.uploadVerified(clip, "me/clip.mp4", "video/mp4", "me", folder)
                fail("Expected interrupted transfer")
            } catch (failure: CloudError) { assertEquals(503, failure.status) }
            assertEquals("POST", server.takeRequest().method)
            assertEquals(chunk.toLong(), server.takeRequest().bodySize)
            assertEquals(chunk.toString(), server.takeRequest().getHeader("Upload-Offset"))
            server.enqueue(response("").setHeader("Upload-Offset", chunk).setHeader("Upload-Length", clip.length()))
            server.enqueue(response("", 204).setHeader("Upload-Offset", clip.length()))
            api.uploadVerified(clip, "me/clip.mp4", "video/mp4", "me", folder)
            val head = server.takeRequest()
            assertEquals("HEAD", head.method)
            assertEquals(path, head.path)
            val patch = server.takeRequest()
            assertEquals("PATCH", patch.method)
            assertEquals(chunk.toString(), patch.getHeader("Upload-Offset"))
            assertEquals(5L, patch.bodySize)
            assertTrue(java.io.File(folder, "resumable/me").listFiles()!!.isEmpty())
        } finally { folder.deleteRecursively() }
        Unit
    }

    @Test fun publishedMemoryLookupUsesAuthenticatedSessionFilterWithoutFeedPagination() = runBlocking {
        val api = client(MemoryCredentialStore(credential()))
        val sessionID = "79995a80-d518-47ed-b2fc-af78f13ee5db"
        server.enqueue(response("[{\"id\":\"published-post\"}]"))
        assertEquals("published-post", api.trainingMemoryPostID(sessionID))
        val request = server.takeRequest()
        assertEquals("GET", request.method)
        assertEquals("/rest/v1/posts?session_id=eq.$sessionID&select=id&limit=1", request.path)
        assertEquals("Bearer valid", request.getHeader("Authorization"))
        server.enqueue(response("[]"))
        assertNull(api.trainingMemoryPostID(sessionID))
    }

    @Test fun gymSuggestionRpcDoesNotSendGymOrSearchBroaderProfiles() = runBlocking {
        val api = client(MemoryCredentialStore(credential()))
        server.enqueue(response("[{\"id\":\"partner\",\"username\":\"partner_user\"}]"))
        assertEquals("partner", api.gymMates().single().id)
        val request = server.takeRequest()
        assertEquals("/rest/v1/rpc/gym_mates", request.path)
        assertEquals("{}", request.body.readUtf8())
        assertEquals("Bearer valid", request.getHeader("Authorization"))
    }
    @Test fun monthReviewTopicUsesAuthenticatedFunctionAndAcceptsNull() = runBlocking {
        val api = client(MemoryCredentialStore(credential()))
        server.enqueue(response("{\"topic\":\"Half guard sweeps\"}"))
        val entries = listOf(MonthReviewTopicEntry(MonthReviewTopicKind.SessionGoal, "Half guard sweeps"))
        assertEquals("Half guard sweeps", api.monthReviewTopic(entries))
        val request = server.takeRequest()
        assertEquals("/functions/v1/month-review-topic", request.path)
        assertEquals("Bearer valid", request.getHeader("Authorization"))
        assertTrue(request.body.readUtf8().contains("session_goal"))

        server.enqueue(response("{\"topic\":null}"))
        assertNull(api.monthReviewTopic(entries))
    }
    @Test fun photoCommentCursorUsesServerOrderedIdAndNoClientTimestamp() = runBlocking {
        val api = client(MemoryCredentialStore(credential()))
        server.enqueue(response("[]"))
        api.photoComments("media", jsonObject("id" to "cursor", "created_at" to "untrusted-client-time"))
        val request = server.takeRequest()
        assertEquals("/rest/v1/rpc/session_photo_comment_page", request.path)
        val body = request.body.readUtf8()
        assertTrue(body.contains("cursor")); assertFalse(body.contains("untrusted-client-time"))
    }
    private lateinit var server: MockWebServer
    @Before fun start() { server = MockWebServer(); server.start() }
    @After fun stop() { server.shutdown() }
    private fun credential(owner: String = "me", expired: Boolean = false) = CloudCredential(if (expired) "old" else "valid", "refresh", CloudUser(owner), if (expired) 1.0 else Instant.now().epochSecond + 3600.0)
    private fun client(store: CredentialStore) = BackendClient(BackendConfiguration(server.url("/").toString(), "test-publishable-key"), store)
    private fun response(body: String, status: Int = 200) = MockResponse().setBody(body).setResponseCode(status).setHeader("Content-Type", "application/json")
    @Test fun verifiesIdentityBeforeSavingGoogleCredential() = runBlocking {
        val store = MemoryCredentialStore(); val candidate = credential()
        server.enqueue(response(wireJson.encodeToString(CloudCredential.serializer(), candidate))); server.enqueue(response("{\"id\":\"me\"}"))
        val api = client(store); api.signIn("google-id-token", "raw-nonce")
        assertEquals("me", api.identity); assertEquals(candidate, store.load())
        val token = server.takeRequest(); assertEquals("/auth/v1/token?grant_type=id_token", token.path)
        assertTrue(token.body.readUtf8().contains("raw-nonce"))
        assertEquals("Bearer valid", server.takeRequest().getHeader("Authorization"))
    }
    @Test fun refusesGoogleIdentityMismatchWithoutSaving() = runBlocking {
        val store = MemoryCredentialStore(); val api = client(store)
        server.enqueue(response(wireJson.encodeToString(CloudCredential.serializer(), credential()))); server.enqueue(response("{\"id\":\"other\"}"))
        try { api.signIn("token", "nonce"); fail("Must reject mismatch") } catch (_: CloudError) { }
        assertNull(store.load()); assertNull(api.identity)
    }
    @Test fun concurrentExpiredRequestsRefreshOnlyOnce() = runBlocking {
        val store = MemoryCredentialStore(credential(expired = true)); val api = client(store)
        server.enqueue(response(wireJson.encodeToString(CloudCredential.serializer(), credential())).setBodyDelay(50, TimeUnit.MILLISECONDS))
        repeat(8) { server.enqueue(response("{}")) }
        coroutineScope { List(8) { async(Dispatchers.Default) { api.snapshot() } }.awaitAll() }
        val paths = List(9) { server.takeRequest().path }
        assertEquals(1, paths.count { it!!.contains("grant_type=refresh_token") })
    }
    @Test fun retries401WithSameCommandIdempotencyKey() = runBlocking {
        val api = client(MemoryCredentialStore(credential()))
        server.enqueue(response("{}",401)); server.enqueue(response(wireJson.encodeToString(CloudCredential.serializer(), credential().copy(access_token="renewed")))); server.enqueue(response("{\"id\":\"session\"}"))
        api.command("create_session", jsonObject("title" to "Open mat"), "stable-key")
        val first = server.takeRequest(); server.takeRequest(); val second = server.takeRequest()
        assertEquals(first.body.readUtf8(), second.body.readUtf8()); assertEquals("Bearer renewed", second.getHeader("Authorization"))
    }
    @Test fun retriesTransientCommandFailureWithTheSameIdempotencyPayload() = runBlocking {
        val api = client(MemoryCredentialStore(credential()))
        server.enqueue(response("{\"message\":\"temporarily unavailable\"}", 503))
        server.enqueue(response("{\"id\":\"log\"}"))
        assertEquals("log", api.command("create_quick_log", jsonObject("id" to "log"), "quick:log").text("id"))
        val first = server.takeRequest()
        val second = server.takeRequest()
        assertEquals(first.body.readUtf8(), second.body.readUtf8())
        assertEquals(2, server.requestCount)
    }
    @Test fun doesNotRetryARejectedCommand() = runBlocking {
        val api = client(MemoryCredentialStore(credential()))
        server.enqueue(response("{\"message\":\"invalid log\"}", 400))
        try { api.command("create_quick_log", jsonObject("id" to "bad"), "quick:bad"); fail("Expected rejection") }
        catch (error: CloudError) { assertEquals(400, error.status) }
        assertEquals(1, server.requestCount)
    }
    @Test fun refreshReturningDifferentAccountForcesSignOut() = runBlocking {
        val store = MemoryCredentialStore(credential(expired = true)); val api = client(store)
        server.enqueue(response(wireJson.encodeToString(CloudCredential.serializer(), credential("other"))))
        try { api.snapshot(); fail("Expected expired session") } catch (e: CloudError) { assertTrue(e.sessionExpired) }
        assertNull(api.identity); assertNull(store.load()); assertEquals(1,server.requestCount)
    }
    @Test fun revokedRefreshCannotLoop() = runBlocking {
        val store = MemoryCredentialStore(credential(expired = true)); val api = client(store)
        server.enqueue(response("{\"error_code\":\"refresh_token_not_found\",\"msg\":\"gone\"}",400))
        repeat(2) { try { api.snapshot(); fail("Expected sign-out") } catch (e: CloudError) { assertTrue(e.sessionExpired) } }
        assertEquals(1, server.requestCount); assertNull(store.load())
    }
    @Test fun ordinaryStorageDenialDoesNotRefresh() = runBlocking {
        val api = client(MemoryCredentialStore(credential()))
        server.enqueue(response("{\"message\":\"row level security\"}",403))
        try { api.image("me/test.jpg"); fail("Expected RLS error") } catch (e: CloudError) { assertEquals("row level security",e.message) }
        assertEquals(1, server.requestCount)
    }
    @Test fun storageLegacyJwtFailureRefreshesOnce() = runBlocking {
        val api = client(MemoryCredentialStore(credential()))
        server.enqueue(response("{\"code\":\"InvalidJWT\"}",400)); server.enqueue(response(wireJson.encodeToString(CloudCredential.serializer(), credential()))); server.enqueue(response("image"))
        assertEquals("image",api.image("me/test.jpg").decodeToString()); assertEquals(3,server.requestCount)
    }
    @Test fun mapsAuthAndPostgrestErrors() = runBlocking {
        val api = client(MemoryCredentialStore(credential()))
        for ((body, expected) in listOf("{\"message\":\"Post changed. Refresh before editing\"}" to "Post changed. Refresh before editing", "{\"error_description\":\"Provider disabled\"}" to "Provider disabled", "{\"msg\":\"Invalid grant\"}" to "Invalid grant")) {
            server.enqueue(response(body,400)); try { api.snapshot(); fail("Expected error") } catch (e: CloudError) { assertEquals(expected,e.message) }
        }
    }
    @Test fun jwtExpirySchedulesRefreshForOldCredentials() {
        val claims = Base64.getUrlEncoder().withoutPadding().encodeToString("{\"exp\":50}".toByteArray())
        assertTrue(credential().copy(access_token="header.$claims.sig",expires_at=null).needsRefresh(Instant.ofEpochSecond(1)))
        assertFalse(credential().copy(access_token="invalid",expires_at=null).needsRefresh())
    }
    @Test fun providerDisabledFailsBeforeOpeningGoogle() = runBlocking {
        val api = client(MemoryCredentialStore()); server.enqueue(response("{\"external\":{\"google\":false}}"))
        try { api.requireGoogleSignIn(); fail("Expected unavailable") } catch (e: CloudError) { assertTrue(e.message.contains("unavailable")) }
    }
    @Test fun commandCannotStartForAnotherAccount() = runBlocking {
        val api = client(MemoryCredentialStore(credential()))
        try { api.command("set_like", jsonObject(), expectedOwner = "other"); fail("Expected account guard") } catch (e: CloudError) { assertTrue(e.sessionExpired) }
        assertEquals(0, server.requestCount)
    }
    @Test fun second401DoesNotLoopRefresh() = runBlocking {
        val api = client(MemoryCredentialStore(credential()))
        server.enqueue(response("{}",401)); server.enqueue(response(wireJson.encodeToString(CloudCredential.serializer(),credential()))); server.enqueue(response("{}",401))
        try { api.snapshot(); fail("Expected rejection") } catch (e: CloudError) { assertEquals(401,e.status) }
        assertEquals(3,server.requestCount)
    }
    @Test fun lateSnapshotCannotReviveSignedOutAccount() = runBlocking {
        val store = MemoryCredentialStore(credential()); val api = client(store)
        server.enqueue(response("{}").setBodyDelay(100,TimeUnit.MILLISECONDS)); server.enqueue(response("{}"))
        val pending = async(Dispatchers.Default) { runCatching { api.snapshot() } }
        withContext(Dispatchers.IO) { server.takeRequest() }
        api.signOut()
        assertTrue(pending.await().isFailure); assertNull(store.load()); assertNull(api.identity)
    }
    @Test fun accountEmailUsesAuthUserAndMigratesOldCredentialsWithoutAuthorizingFromJwt() {
        val claims = Base64.getUrlEncoder().withoutPadding().encodeToString("{\"email\":\"mina@example.com\"}".toByteArray())
        val old = credential().copy(access_token = "header.$claims.sig")
        assertEquals("mina@example.com", old.accountEmail)
        assertEquals("current@example.com", old.copy(user = CloudUser("me", "current@example.com")).accountEmail)
        assertNull(credential().copy(access_token = "invalid").accountEmail)
    }
    @Test fun phoneChangeUsesAuthenticatedPutAndAdoptsSameAccountSession() = runBlocking {
        val store = MemoryCredentialStore(credential()); val api = client(store)
        server.enqueue(response("{}"))
        api.sendPhoneCode("+14155552671")
        val request = server.takeRequest()
        assertEquals("PUT", request.method); assertEquals("/auth/v1/user", request.path)
        assertTrue(request.getHeader("Authorization")!!.startsWith("Bearer "))
        val next = credential().copy(access_token = "updated")
        server.enqueue(response(wireJson.encodeToString(CloudCredential.serializer(), next)))
        api.confirmPhoneCode("+14155552671", "123456")
        assertEquals(next, store.load())
        assertTrue(server.takeRequest().body.readUtf8().contains("phone_change"))
    }
    @Test fun phoneChangeCannotSwitchAccounts() = runBlocking {
        val store = MemoryCredentialStore(credential()); val api = client(store)
        server.enqueue(response(wireJson.encodeToString(CloudCredential.serializer(), credential().copy(user = CloudUser("other")))))
        try { api.confirmPhoneCode("+14155552671", "123456"); fail("Expected account guard") } catch (e: CloudError) { assertTrue(e.sessionExpired) }
        assertEquals("me", api.identity)
    }
    @Test fun confirmedPhoneComesFromTheCurrentAuthenticatedUser() = runBlocking {
        assertNull(CloudUser("me", phone = "+14155552671").confirmedPhone)
        val api = client(MemoryCredentialStore(credential()))
        server.enqueue(response("""{"id":"me","phone":"+1 (415) 555-2671","phone_confirmed_at":"2026-11-15T00:00:00Z"}"""))
        assertEquals("+14155552671", api.confirmedPhone())
        val request = server.takeRequest()
        assertEquals("/auth/v1/user", request.path); assertEquals("Bearer valid", request.getHeader("Authorization"))
    }
    @Test fun discoveryRetryDoesNotReuseAnAlreadyConsumedPhoneCode() = runBlocking {
        val api = client(MemoryCredentialStore(credential()))
        server.enqueue(response("""{"id":"me"}"""))
        server.enqueue(response("{}")) // SMS accepted, then discovery fails.
        server.enqueue(response("""{"message":"Temporary error"}""", 503))
        assertTrue(runCatching { api.confirmPhoneDiscovery("+14155552671", "123456", "me") }.isFailure)
        assertEquals("/auth/v1/user", server.takeRequest().path)
        assertEquals("/auth/v1/verify", server.takeRequest().path)
        assertEquals("/rest/v1/rpc/set_contact_discovery", server.takeRequest().path)

        server.enqueue(response("""{"id":"me","phone":"+14155552671","phone_confirmed_at":"2026-12-01T00:00:00Z"}"""))
        server.enqueue(response("""{"phone_confirmed":true,"discoverable":true}"""))
        assertTrue(api.confirmPhoneDiscovery("+14155552671", "123456", "me").flag("discoverable"))
        assertEquals("/auth/v1/user", server.takeRequest().path)
        assertEquals("/rest/v1/rpc/set_contact_discovery", server.takeRequest().path)
        assertEquals(5, server.requestCount)
    }

    @Test fun discoveryCannotCompleteForAnOldAccountOrAnUnenabledResponse() = runBlocking {
        val api = client(MemoryCredentialStore(credential()))
        assertTrue(runCatching { api.confirmPhoneDiscovery("+14155552671", "123456", "other") }.exceptionOrNull() is CloudError)
        assertEquals(0, server.requestCount)
        server.enqueue(response("""{"id":"me","phone":"+14155552671","phone_confirmed_at":"2026-12-01T00:00:00Z"}"""))
        server.enqueue(response("""{"phone_confirmed":true,"discoverable":false}"""))
        assertTrue(runCatching { api.confirmPhoneDiscovery("+14155552671", "123456", "me") }.isFailure)
    }

    @Test fun signingOutDuringPhoneLookupCannotEnableDiscovery() = runBlocking {
        val api = client(MemoryCredentialStore(credential()))
        server.enqueue(response("""{"id":"me","phone":"+14155552671","phone_confirmed_at":"2026-12-01T00:00:00Z"}""").setBodyDelay(200, TimeUnit.MILLISECONDS))
        server.enqueue(response("{}"))
        val pending = async(Dispatchers.Default) { runCatching { api.confirmPhoneDiscovery("+14155552671", "123456", "me") } }
        withContext(Dispatchers.IO) { server.takeRequest() }
        api.signOut()
        assertTrue(pending.await().isFailure)
        assertEquals("/auth/v1/logout", server.takeRequest().path)
        assertEquals(2, server.requestCount)
    }

    @Test fun authUserDecodesAccountCreationTime() {
        assertEquals(Instant.parse("2026-12-01T08:00:00Z"), CloudUser("me", created_at = "2026-12-01T08:00:00Z").createdAt)
        assertNull(CloudUser("me", created_at = "not-a-date").createdAt)
    }
    @Test fun rhythmQueryUsesAcceptedParticipationAndStablePagination() {
        val path = BackendClient.rhythmPath("me", Instant.parse("2026-08-01T00:00:00Z"), Instant.parse("2026-11-08T00:00:00Z"), 200)
        val url = ("https://local/" + path).toHttpUrl()
        assertEquals("eq.me", url.queryParameter("session_participants.user_id"))
        assertEquals("eq.going", url.queryParameter("session_participants.rsvp"))
        assertEquals(2, url.queryParameterValues("starts_at").size)
        assertEquals("200", url.queryParameter("offset")); assertEquals("starts_at.asc,id.asc", url.queryParameter("order"))
    }
    @Test fun videoUploadPreservesMimeType() = runBlocking {
        val api = client(MemoryCredentialStore(credential())); server.enqueue(response("{}"))
        api.upload(byteArrayOf(1, 2, 3), "me/clip.mp4", contentType = "video/mp4")
        val request = server.takeRequest(); assertEquals("video/mp4", request.getHeader("Content-Type"))
        assertEquals("/storage/v1/object/session-photos/me/clip.mp4", request.path)
    }

}
