package com.tienmai.matmonkey.data

import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import java.time.Instant

/** Memory-only, account-bound invitation links with one in-flight request per session. */
class SessionInvitationLinkCache(private val now: () -> Instant = Instant::now) {
    data class Link(val url: String, val expiresAt: Instant)

    private val mutex = Mutex()
    private var owner: String? = null
    private var generation = 0L
    private val links = mutableMapOf<String, Link>()
    private val pending = mutableMapOf<String, CompletableDeferred<Link?>>()

    suspend fun reset(nextOwner: String?) = mutex.withLock {
        if (owner == nextOwner) return@withLock
        owner = nextOwner
        generation++
        links.clear()
        pending.values.forEach { it.complete(null) }
        pending.clear()
    }

    suspend fun url(session: String, expectedOwner: String, fetch: suspend () -> Link?): String? {
        var leader = false
        var requestGeneration = 0L
        val request = mutex.withLock {
            if (owner != expectedOwner) {
                owner = expectedOwner
                generation++
                links.clear()
                pending.values.forEach { it.complete(null) }
                pending.clear()
            }
            links[session]?.takeIf { it.expiresAt.isAfter(now().plusSeconds(60)) }?.let { return it.url }
            requestGeneration = generation
            pending[session] ?: CompletableDeferred<Link?>().also { pending[session] = it; leader = true }
        }
        if (leader) {
            val result = try { fetch() } catch (error: Throwable) {
                mutex.withLock {
                    pending[session]?.takeIf { it === request }?.let {
                        pending.remove(session)
                        it.completeExceptionally(error)
                    }
                }
                throw error
            }
            mutex.withLock {
                pending[session]?.takeIf { it === request }?.let {
                    if (generation == requestGeneration && owner == expectedOwner) {
                        result?.let { link -> links[session] = link.copy(expiresAt = minOf(link.expiresAt, now().plusSeconds(300))) }
                        pending.remove(session)
                        it.complete(result)
                    } else {
                        pending.remove(session)
                        it.complete(null)
                    }
                }
            }
        }
        return request.await()?.url
    }
}
