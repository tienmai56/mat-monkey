package com.tienmai.matmonkey.data

import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.yield
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.time.Instant

class SessionInvitationLinkCacheTests {
    @Test fun concurrentRequestsShareOneFetchAndReuseTheResult() = runBlocking {
        val now = Instant.parse("2026-11-15T00:00:00Z")
        val cache = SessionInvitationLinkCache { now }
        cache.reset("me")
        val started = CompletableDeferred<Unit>()
        val release = CompletableDeferred<Unit>()
        var fetches = 0
        coroutineScope {
            val first = async { cache.url("session", "me") {
                fetches++; started.complete(Unit); release.await()
                SessionInvitationLinkCache.Link("https://example/session/token", now.plusSeconds(600))
            } }
            started.await()
            val second = async { cache.url("session", "me") { error("must use in-flight request") } }
            yield()
            release.complete(Unit)
            assertEquals(first.await(), second.await())
            assertEquals("https://example/session/token", first.await())
        }
        assertEquals("https://example/session/token", cache.url("session", "me") { error("must use cache") })
        assertEquals(1, fetches)
    }

    @Test fun accountSwitchCannotLetAnOldFetchEvictTheNewOwnersLink() = runBlocking {
        val now = Instant.parse("2026-11-15T00:00:00Z")
        val cache = SessionInvitationLinkCache { now }
        cache.reset("old")
        val started = CompletableDeferred<Unit>()
        val release = CompletableDeferred<Unit>()
        coroutineScope {
            val old = async { cache.url("session", "old") {
                started.complete(Unit); release.await()
                SessionInvitationLinkCache.Link("https://example/old", now.plusSeconds(600))
            } }
            started.await()
            cache.reset("new")
            assertEquals("https://example/new", cache.url("session", "new") {
                SessionInvitationLinkCache.Link("https://example/new", now.plusSeconds(600))
            })
            release.complete(Unit)
            assertNull(old.await())
        }
        assertEquals("https://example/new", cache.url("session", "new") { error("must keep new cache") })
    }

    @Test fun cacheNeverExtendsTheServerExpiryAndRevalidatesWithinFiveMinutes() = runBlocking {
        var clock = Instant.parse("2026-11-15T00:00:00Z")
        val cache = SessionInvitationLinkCache { clock }
        var fetches = 0
        suspend fun fetch(): SessionInvitationLinkCache.Link {
            fetches++
            return SessionInvitationLinkCache.Link("https://example/$fetches", clock.plusSeconds(3600))
        }
        assertEquals("https://example/1", cache.url("session", "me") { fetch() })
        clock = clock.plusSeconds(239)
        assertEquals("https://example/1", cache.url("session", "me") { fetch() })
        clock = clock.plusSeconds(2)
        assertEquals("https://example/2", cache.url("session", "me") { fetch() })
        assertEquals(2, fetches)
    }
}
