package com.tienmai.matmonkey.data

import com.tienmai.matmonkey.model.*
import com.tienmai.matmonkey.network.*
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.*
import java.time.Instant
import java.util.UUID
import java.security.MessageDigest
import java.util.concurrent.atomic.AtomicLong
import java.util.concurrent.ConcurrentHashMap

/** A single account owns every observable result. Epoch changes invalidate work in flight. */
class SessionRepository(val backend: BackendClient, private val dao: LocalDao, private val secure: PendingLinkStore) {
    private val generation = AtomicLong()
    private val refreshLock = Mutex()
    private val commandLocks = ConcurrentHashMap<String, Mutex>()
    private val state = MutableStateFlow<SocialSnapshot?>(null)
    val snapshot = state.asStateFlow()
    val snapshotOwner = MutableStateFlow<String?>(null)
    /** Advances only when a full authenticated server snapshot succeeds, never for local overlays. */
    val refreshRevision = MutableStateFlow(0L)
    private val likeOverrides = mutableMapOf<String, Boolean>()
    private val focusOverrides = mutableMapOf<String, String>()
    private val localLogs = mutableMapOf<String, JsonObject>()
    private val deletedLogs = mutableSetOf<String>()
    private val localComments = mutableMapOf<String, JsonObject>()
    private fun reconcile(value: SocialSnapshot): SocialSnapshot {
        val uid = owner.value ?: return value
        var likes = value.likes
        synchronized(likeOverrides) { likeOverrides.forEach { (post, liked) ->
            likes = likes.filterNot { it.text("post_id") == post && it.text("user_id") == uid }
            if (liked) likes = likes + jsonObject("post_id" to post, "user_id" to uid)
        } }
        val logs = value.quick_logs?.let { rows -> synchronized(localLogs) { (rows + localLogs.values).distinctBy { it.id }.filterNot { it.id in deletedLogs } } }
        val days = value.training_days?.map { row ->
            val hidden = synchronized(localLogs) { value.quick_logs.orEmpty().count { it.id in deletedLogs && it.text("logged_on") == row.text("day") } }
            JsonObject(row + jsonObject("quick_log_count" to (row.number("quick_log_count") - hidden).coerceAtLeast(0)))
        }
        var comments = value.comments
        synchronized(localComments) {
            val acknowledged = mutableListOf<String>()
            localComments.forEach { (key, local) ->
                val clientID = local.text("client_id").ifBlank { local.id }
                val server = comments.firstOrNull { it.id == local.id && it.text("client_id").isBlank() }
                comments = comments.filterNot { it.id == local.id || it.id == clientID || it.text("client_id") == clientID }
                comments += server?.let {
                    if (!local.flag("pending")) acknowledged += key
                    JsonObject(local + it + jsonObject("client_id" to clientID))
                } ?: local
            }
            acknowledged.forEach(localComments::remove)
        }
        return value.copy(likes = likes, comments = comments, quick_logs = logs, training_days = days, sessions = value.sessions.map { row -> synchronized(focusOverrides) { focusOverrides[row.id]?.let { JsonObject(row + jsonObject("note" to it)) } ?: row } })
    }
    fun optimisticLike(post: String, liked: Boolean) { synchronized(likeOverrides) { likeOverrides[post] = liked }; state.value = state.value?.let(::reconcile) }
    fun finishLike(post: String) { synchronized(likeOverrides) { likeOverrides.remove(post) } }
    fun optimisticLog(row: JsonObject) { synchronized(localLogs) { localLogs[row.id] = row; deletedLogs.remove(row.id) }; state.value = state.value?.let(::reconcile) }
    fun hideLog(id: String) { synchronized(localLogs) { localLogs.remove(id); deletedLogs.add(id) }; state.value = state.value?.let(::reconcile) }
    fun finishLog(id: String, clearDeletion: Boolean = true) { synchronized(localLogs) { localLogs.remove(id); if (clearDeletion) deletedLogs.remove(id) } }
    fun optimisticFocus(id: String, note: String) { synchronized(focusOverrides) { focusOverrides[id] = note }; state.value = state.value?.let(::reconcile) }
    fun finishFocus(id: String) { synchronized(focusOverrides) { focusOverrides.remove(id) } }
    /** Install an acknowledged private habit when the follow-up snapshot is offline. */
    fun confirmBadHabit(row: JsonObject) {
        state.value = state.value?.let { old ->
            old.copy(bad_habits = (old.bad_habits.orEmpty().filterNot { it.id == row.id } + row))
        }
    }
    /** The command returns the authoritative log and its full outcome map. */
    fun confirmQuickLogHabits(logID: String, log: JsonObject?, outcomes: JsonObject) {
        state.value = state.value?.let { old ->
            val logs = old.quick_logs?.let { rows ->
                if (log == null) rows else rows.filterNot { it.id == logID } + log
            }
            val checks = old.quick_log_habit_check_ins.orEmpty().filterNot { it.text("quick_log_id") == logID } +
                outcomes.mapNotNull { (habitID, value) ->
                    value.jsonPrimitive.contentOrNull?.let { outcome ->
                        jsonObject("quick_log_id" to logID, "session_id" to "", "habit_id" to habitID, "outcome" to outcome)
                    }
                }
            old.copy(quick_logs = logs, quick_log_habit_check_ins = checks)
        }
    }
    fun confirmPrivateReflection(
        sessionID: String,
        reflectionID: String,
        note: String,
        outcomes: Map<String, String>,
        newHabits: List<JsonObject>,
    ) {
        state.value = state.value?.let { old ->
            val now = Instant.now().toString()
            val habits = (old.bad_habits.orEmpty().filterNot { row -> newHabits.any { it.id == row.id } } +
                newHabits.map { JsonObject(it + jsonObject("created_at" to now)) })
            val reflections = old.private_reflections.orEmpty().filterNot { it.text("session_id") == sessionID } +
                listOfNotNull(if (note.isNotBlank() || outcomes.isNotEmpty()) jsonObject(
                    "id" to reflectionID,
                    "session_id" to sessionID,
                    "note" to note,
                    "created_at" to now,
                    "updated_at" to now,
                ) else null)
            val checks = old.bad_habit_check_ins.orEmpty().filterNot { it.text("session_id") == sessionID } +
                outcomes.map { (habitID, outcome) -> jsonObject(
                    "id" to "$sessionID:$habitID",
                    "habit_id" to habitID,
                    "session_id" to sessionID,
                    "outcome" to outcome,
                    "created_at" to now,
                    "updated_at" to now,
                ) }
            old.copy(bad_habits = habits, private_reflections = reflections, bad_habit_check_ins = checks)
        }
    }
    fun confirmDeletedBadHabit(id: String) {
        state.value = state.value?.let { old ->
            val previousChecks = old.bad_habit_check_ins.orEmpty()
            val affected = previousChecks.filter { it.text("habit_id") == id }.map { it.text("session_id") }.toSet()
            val checks = previousChecks.filterNot { it.text("habit_id") == id }
            val sessionsWithChecks = checks.map { it.text("session_id") }.toSet()
            old.copy(
                bad_habits = old.bad_habits?.filterNot { it.id == id },
                bad_habit_check_ins = checks,
                quick_log_habit_check_ins = old.quick_log_habit_check_ins?.filterNot { it.text("habit_id") == id },
                private_reflections = old.private_reflections?.filterNot {
                    it.text("session_id") in affected && it.text("session_id") !in sessionsWithChecks && it.text("note").isBlank()
                },
            )
        }
    }
    fun confirmTrainingDone(sessionID: String, actor: String) {
        state.value = state.value?.let { old ->
            val session = old.session(sessionID)
            val organizer = session?.text("organizer")
            val changed = old.participants.map { row ->
                if (row.text("session_id") == sessionID && row.text("rsvp") == "going" && !row.flag("attended") &&
                    (organizer == actor || row.text("user_id") == actor)) JsonObject(row + jsonObject("attended" to true)) else row
            }
            val sessions = old.sessions.map { row ->
                if (row.id == sessionID && organizer == actor) JsonObject(row + jsonObject("status" to "completed")) else row
            }
            old.copy(sessions = sessions, participants = changed)
        }
    }
    fun optimisticComment(row: JsonObject) {
        val clientID = row.text("client_id").ifBlank { row.id }
        synchronized(localComments) { localComments[clientID] = row }
        state.value = state.value?.let(::reconcile)
    }
    fun commitComment(localID: String, savedID: String) {
        synchronized(localComments) {
            localComments[localID]?.let { row -> localComments[localID] = JsonObject(row + jsonObject("id" to savedID.ifBlank { localID }, "client_id" to localID, "pending" to false)) }
        }
        state.value = state.value?.let(::reconcile)
    }
    fun finishComment(id: String) { synchronized(localComments) { localComments.remove(id) } }
    fun removeComment(id: String) {
        synchronized(localComments) { localComments.remove(id) }
        state.value = state.value?.let { it.copy(comments = it.comments.filterNot { row -> row.id == id || row.text("client_id") == id }) }
    }
    private val ownerState = MutableStateFlow(backend.identity)
    val owner = ownerState.asStateFlow()
    private val accountCreatedAtState = MutableStateFlow(backend.accountCreatedAt)
    val accountCreatedAt = accountCreatedAtState.asStateFlow()
    private val offlineState = MutableStateFlow(false)
    val offline = offlineState.asStateFlow()
    suspend fun restore() {
        val epoch = generation.get(); val owner = backend.identity ?: return
        accountCreatedAtState.value = backend.accountCreatedAt
        val cached = dao.snapshot(owner)?.let { runCatching { wireJson.decodeFromString<SocialSnapshot>(it.json) }.getOrNull() }
        if (epoch == generation.get() && backend.identity == owner) { state.value = cached; snapshotOwner.value = if (cached == null) null else owner }
        refresh()
    }
    suspend fun signedIn() { generation.incrementAndGet(); state.value = null; snapshotOwner.value = null; refreshRevision.value = 0L; ownerState.value = backend.identity; accountCreatedAtState.value = backend.accountCreatedAt; refresh() }
    suspend fun refresh() = refreshLock.withLock {
        val epoch = generation.get(); val owner = backend.identity ?: return@withLock
        try {
            val latest = backend.snapshot()
            if (epoch != generation.get() || backend.identity != owner) return@withLock
            accountCreatedAtState.value = backend.accountCreatedAt
            dao.cache(SnapshotCache(owner, wireJson.encodeToString(SocialSnapshot.serializer(), latest), System.currentTimeMillis()))
            if (epoch == generation.get()) {
                refreshRevision.value = refreshRevision.value + 1L
                snapshotOwner.value = owner
                state.value = reconcile(latest)
                offlineState.value = false
            }
        } catch (error: Exception) {
            if (epoch == generation.get()) offlineState.value = true
            throw error
        }
    }
    /** Reuse a durable key only for identical payloads of the same logical action. */
    suspend fun command(operation: String, payload: JsonObject, intent: String = UUID.randomUUID().toString()): JsonObject {
        val lockOwner = backend.identity ?: throw CloudError.expired()
        return commandLocks.getOrPut("$lockOwner:$intent") { Mutex() }.withLock {
            val owner = backend.identity?.takeIf { it == lockOwner } ?: throw CloudError.expired()
            val epoch = generation.get()
            val canonical = canonical(payload)
            val hash = sha256("$operation:$canonical".toByteArray())
            val previous = dao.intent(owner, intent)
            val key = if (previous?.requestHash == hash) previous.key else UUID.randomUUID().toString()
            dao.saveIntent(CommandIntent(owner, intent, key, hash))
            if (epoch != generation.get() || backend.identity != owner) throw CloudError.expired()
            val result = backend.command(operation, payload, key, expectedOwner = owner)
            if (epoch != generation.get() || backend.identity != owner) throw CloudError.expired()
            result
        }
    }
    suspend fun moreFeed() = refreshLock.withLock {
        val epoch = generation.get(); val old = state.value ?: return@withLock
        val last = old.posts.minWithOrNull(compareBy<JsonObject> { it.text("published_at") }.thenBy { it.id }) ?: return@withLock
        var next = old
        for (post in backend.feed(last)) {
            val details = backend.postDetails(post.id)
            if (epoch != generation.get()) return@withLock
            next = merge(next, details)
        }
        if (epoch == generation.get()) state.value = reconcile(next)
    }
    suspend fun hydratePost(id: String) = refreshLock.withLock {
        val uid = backend.identity ?: return@withLock
        val epoch = generation.get(); val details = backend.postDetails(id)
        if (epoch == generation.get()) {
            val old = state.value ?: SocialSnapshot()
            if ((details["posts"] as? JsonArray).orEmpty().isEmpty()) {
                val sessions = old.posts.filter { it.id == id }.map { it.text("session_id") }.toSet()
                val media = old.media.filter { it.text("session_id") in sessions }.map { it.id }.toSet()
                state.value = reconcile(old.copy(posts = old.posts.filterNot { it.id == id }, media = old.media.filterNot { it.id in media }, photo_comments = old.photo_comments.filterNot { it.text("media_id") in media }, comments = old.comments.filterNot { it.text("post_id") == id }))
            } else state.value = reconcile(merge(old, details))
            // Do not restore an already-observed privacy change from the launch cache.
            state.value?.let { current ->
                dao.cache(SnapshotCache(uid, wireJson.encodeToString(SocialSnapshot.serializer(), current), System.currentTimeMillis()))
                if (epoch != generation.get() || backend.identity != uid) dao.clearCache(uid)
            }
        }
    }
    private fun merge(old: SocialSnapshot, details: JsonObject): SocialSnapshot {
        fun rows(name: String) = (details[name] as? JsonArray).orEmpty().map { it.jsonObject }
        fun merged(a: List<JsonObject>, b: List<JsonObject>) = (b + a).distinctBy { it.id }
        val sessions = rows("posts").map { it.text("session_id") }.filter(String::isNotBlank).toSet()
        val replacedMedia = old.media.filter { it.text("session_id") in sessions }.map { it.id }.toSet()
        val posts = rows("posts").map { it.id }.toSet()
        val comments = rows("comments").map { server ->
            old.comments.firstOrNull { it.id == server.id && it.text("client_id").isNotBlank() }
                ?.let { local -> JsonObject(server + jsonObject("client_id" to local.text("client_id"))) } ?: server
        }
        return old.copy(posts = merged(old.posts, rows("posts")), profiles = merged(old.profiles, rows("profiles")), media = merged(old.media.filterNot { it.id in replacedMedia }, rows("media")), comments = merged(old.comments.filterNot { it.text("post_id") in posts }, comments), likes = merged(old.likes.filterNot { it.text("post_id") in posts }, rows("likes")), tags = merged(old.tags.filterNot { it.text("post_id") in posts }, rows("participants")), photo_comments = merged(old.photo_comments.filterNot { it.text("media_id") in replacedMedia }, rows("photo_comments")))
    }
    suspend fun loadPhotoComments(media: String, before: JsonObject? = null): Int = refreshLock.withLock {
        val epoch = generation.get()
        val rows = backend.photoComments(media, before)
        if (epoch == generation.get()) state.value = state.value?.let { old ->
            old.copy(photo_comments = ((if (before == null) old.photo_comments.filterNot { it.text("media_id") == media } else old.photo_comments) + rows).distinctBy { it.id })
        }
        rows.size
    }
    suspend fun saveDraft(key: String, json: String) { val owner = backend.identity ?: return; dao.saveDraft(Draft(owner, key, json, System.currentTimeMillis())) }
    suspend fun draft(key: String): String? = backend.identity?.let { dao.draft(it, key)?.json }
    suspend fun clearDraft(key: String) { backend.identity?.let { dao.deleteDraft(it, key) } }
    @Serializable private data class Pending(val url: String, val receivedAt: Long)
    fun receiveLink(url: String, host: String) {
        requireNotNull(InvitationLinks.parse(url, host)) { "Invalid invitation link." }
        secure.put("pending-link", wireJson.encodeToString(Pending.serializer(), Pending(url, Instant.now().epochSecond)))
    }
    data class Redemption(val invitation: Invitation, val id: String)
    suspend fun redeemPending(host: String): Redemption? {
        val pending = secure.get("pending-link")?.let { runCatching { wireJson.decodeFromString<Pending>(it) }.getOrNull() } ?: return null
        if (Instant.now().epochSecond - pending.receivedAt !in 0..86400) { secure.remove("pending-link"); return null }
        val destination = InvitationLinks.parse(pending.url, host) ?: return null
        val operation = when (destination.kind) { "friend" -> "redeem_friend"; "goal" -> "redeem_goal_link"; else -> "join_link" }
        val result = command(operation, jsonObject("token" to destination.token), "link:${destination.token}")
        secure.remove("pending-link"); refresh(); return Redemption(destination, result.text("id"))
    }
    suspend fun clearSession(delete: Boolean = false, beforeSignOut: suspend () -> Unit = {}) {
        val previous = backend.identity
        generation.incrementAndGet(); state.value = null; snapshotOwner.value = null; refreshRevision.value = 0L; synchronized(likeOverrides) { likeOverrides.clear() }; synchronized(focusOverrides) { focusOverrides.clear() }; synchronized(localLogs) { localLogs.clear(); deletedLogs.clear() }; synchronized(localComments) { localComments.clear() }; ownerState.value = null; accountCreatedAtState.value = null; offlineState.value = false
        try { beforeSignOut(); if (delete) backend.deleteAccount() else backend.signOut() }
        catch (error: Exception) { if (delete) { ownerState.value = backend.identity; accountCreatedAtState.value = backend.accountCreatedAt; throw error } }
        finally { previous?.let { dao.clearAccount(it); if (delete && backend.identity == null) dao.clearPrivateData(it) } }
        secure.remove("pending-link")
    }
    companion object {
        fun canonical(element: JsonElement): String = when (element) {
            is JsonObject -> element.toSortedMap().entries.joinToString(",", "{", "}") { "${JsonPrimitive(it.key)}:${canonical(it.value)}" }
            is JsonArray -> element.joinToString(",", "[", "]") { canonical(it) }
            else -> element.toString()
        }
        fun sha256(bytes: ByteArray) = MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }
    }
}
