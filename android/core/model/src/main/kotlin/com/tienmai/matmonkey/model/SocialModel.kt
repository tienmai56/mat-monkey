package com.tienmai.matmonkey.model

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.*
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.DayOfWeek
import java.time.temporal.TemporalAdjusters
import java.net.URI
import java.util.Base64
import java.util.UUID

val wireJson = Json { ignoreUnknownKeys = true; encodeDefaults = true; explicitNulls = false }
fun jsonObject(vararg values: Pair<String, Any?>): JsonObject = JsonObject(values.associate { it.first to element(it.second) })
private fun element(value: Any?): JsonElement = when (value) {
    null -> JsonNull
    is JsonElement -> value
    is Boolean -> JsonPrimitive(value)
    is Number -> JsonPrimitive(value)
    is Iterable<*> -> JsonArray(value.map(::element))
    else -> JsonPrimitive(value.toString())
}
fun JsonObject.text(key: String): String = (get(key) as? JsonPrimitive)?.contentOrNull.orEmpty()
fun JsonObject.number(key: String): Int = (get(key) as? JsonPrimitive)?.intOrNull ?: 0
fun JsonObject.flag(key: String): Boolean = (get(key) as? JsonPrimitive)?.booleanOrNull == true
val JsonObject.id: String get() = text("id").ifEmpty { listOf("session_id", "post_id", "user_id", "friendship_id").joinToString(":") { text(it) } }
fun JsonObject.instant(key: String): Instant? = runCatching { Instant.parse(text(key)) }.getOrNull()

@Serializable
data class SocialSnapshot(
    val training_history_deferred: Boolean? = null,
    val private_history_deferred: Boolean? = null,
    val mobile_latency_v1: Boolean? = null,
    val server_time: String? = null,
    val session_media_available: Boolean? = null,
    val participant_photos_available: Boolean? = null,
    val participant_photo_comments_available: Boolean? = null,
    val session_photo_comments_available: Boolean? = null,
    val photo_comments: List<JsonObject> = emptyList(),
    val quick_logs: List<JsonObject>? = null,
    val quick_log_day_available: Boolean = false,
    val quick_log_details_available: Boolean? = null,
    val quick_log_techniques: List<JsonObject>? = null,
    val private_reflections_available: Boolean? = null,
    val bad_habit_removal_available: Boolean? = null,
    val bad_habits: List<JsonObject>? = null,
    val private_reflections: List<JsonObject>? = null,
    val bad_habit_check_ins: List<JsonObject>? = null,
    val quick_log_habit_check_ins: List<JsonObject>? = null,
    val log_matches: List<JsonObject>? = null,
    val training_days: List<JsonObject>? = null,
    val shared_session_ids: List<String>? = null,
    val rhythm_sessions: List<JsonObject>? = null,
    val invitation_previews: List<JsonObject>? = null,
    val profiles: List<JsonObject> = emptyList(),
    val friendships: List<JsonObject> = emptyList(),
    val sessions: List<JsonObject> = emptyList(),
    val activity_sessions: List<JsonObject>? = null,
    val training_invitations: List<JsonObject>? = null,
    val participants: List<JsonObject> = emptyList(),
    val decline_notes: List<JsonObject> = emptyList(),
    val posts: List<JsonObject> = emptyList(),
    val tags: List<JsonObject> = emptyList(),
    val likes: List<JsonObject> = emptyList(),
    val comments: List<JsonObject> = emptyList(),
    val credits: List<JsonObject> = emptyList(),
    val media: List<JsonObject> = emptyList(),
    val notifications: List<JsonObject> = emptyList(),
    val shared_goals: List<JsonObject>? = null,
    val goal_shares: List<JsonObject>? = null,
    val circle: List<JsonObject>? = null,
    val follows: List<JsonObject>? = null,
) {
    fun person(id: String): JsonObject? = profiles.firstOrNull { it.id == id }
    fun session(id: String): JsonObject? = (sessions + activity_sessions.orEmpty()).firstOrNull { it.id == id }
    fun name(id: String): String = person(id)?.text("name")?.ifBlank { null } ?: "Training partner"
    // Private invitation cards arrived with the follow-based invitation contract.
    // Earlier snapshots can include follows, but their commands still require friends.
    fun inviteeIDs(owner: String): List<String> = if (training_invitations == null) friendIDs(owner)
        else follows.orEmpty().filter { it.text("follower") == owner }.map { it.text("followee") }.distinct()
    fun connectionIDs(owner: String): List<String> = (friendIDs(owner) + inviteeIDs(owner)).distinct()
    fun friendIDs(owner: String): List<String> = friendships.filter { it.flag("active") }.map { if (it.text("a") == owner) it.text("b") else it.text("a") }
}

/** A shared memory needs media or actual words; an @mention by itself is not a caption. */
object ShareRule {
    fun hasWords(caption: String): Boolean = caption.split(Regex("\\s+")).any { word ->
        word.isNotBlank() && !word.startsWith('@')
    }

    fun canPublish(hasMedia: Boolean, caption: String): Boolean = hasMedia || hasWords(caption)
}

fun JsonObject.techniqueHits(): List<TechniqueHit> = (get("hits") as? JsonArray).orEmpty().mapNotNull { value ->
    val row = value as? JsonObject ?: return@mapNotNull null
    val id = row.text("id").trim()
    val name = row.text("name").trim()
    val count = row.number("count")
    if (id.isEmpty() || name.isEmpty() || count <= 0) null else TechniqueHit(id, name, count)
}

/** Server values are authoritative once the capability flag is present. */
fun SocialSnapshot.serverTechniques(): PrivateTechniques? {
    if (quick_log_details_available != true || quick_log_techniques == null) return null
    val list = quick_log_techniques.mapNotNull { row ->
        val id = row.text("id").trim()
        val name = row.text("name").trim()
        if (id.isEmpty() || name.isEmpty()) null else QuickTechnique(id, name)
    }
    val hits = quick_logs.orEmpty().associateNotNull { row ->
        val id = row.id.lowercase()
        val value = row.techniqueHits()
        if (id.isEmpty() || value.isEmpty()) null else id to value
    }
    return PrivateTechniques(list, hits)
}

private inline fun <T, K, V> Iterable<T>.associateNotNull(transform: (T) -> Pair<K, V>?) =
    buildMap { for (value in this@associateNotNull) transform(value)?.let { put(it.first, it.second) } }

@Serializable
data class TrainingFocus(val id: String = UUID.randomUUID().toString().uppercase(), val title: String = "", val children: List<TrainingFocus> = emptyList(), val goalID: String? = null, val isCompleted: Boolean = false)
object FocusTree {
    fun normalized(items: List<TrainingFocus>): List<TrainingFocus> = items.map { it.copy(title = it.title.trim(), children = normalized(it.children)) }
    fun optional(items: List<TrainingFocus>) = normalized(items).filter { it.title.isNotEmpty() || it.children.isNotEmpty() }
    fun valid(items: List<TrainingFocus>): Boolean = items.all { it.title.isNotBlank() && valid(it.children) }
    fun rows(items: List<TrainingFocus>, depth: Int = 0): List<Pair<TrainingFocus, Int>> = items.flatMap { listOf(it to depth) + rows(it.children, depth + 1) }
    fun find(items: List<TrainingFocus>, id: String): TrainingFocus? = rows(items).firstOrNull { it.first.id == id }?.first
    fun update(items: List<TrainingFocus>, id: String, change: (TrainingFocus) -> TrainingFocus): List<TrainingFocus> = items.map { if (it.id == id) change(it) else it.copy(children = update(it.children, id, change)) }
    fun remove(items: List<TrainingFocus>, id: String): List<TrainingFocus> = items.filterNot { it.id == id }.map { it.copy(children = remove(it.children, id)) }
}
@Serializable
data class SessionFocusDraft(
    val version: Int,
    val note: String,
    val items: List<TrainingFocus>,
    val intent: String = UUID.randomUUID().toString(),
) {
    companion object {
        fun from(session: JsonObject): SessionFocusDraft {
            val content = SessionNoteCodec.decode(session.text("note"))
            return SessionFocusDraft(session.number("version"), content.note, content.focus)
        }
    }

    fun payload(sessionID: String): JsonObject {
        val plan = FocusTree.optional(items)
        require(FocusTree.valid(plan)) { "Name each focus, or remove the blank one." }
        return jsonObject("session_id" to sessionID, "version" to version, "note" to SessionNoteCodec.encode(note, plan))
    }
}

object SessionNoteCodec {
    private const val prefix = "matmind-focus-v1:"
    @Serializable data class Content(val note: String, val focus: List<TrainingFocus>)
    fun encode(note: String, focus: List<TrainingFocus>): String {
        if (focus.isEmpty()) return note
        // Swift JSONEncoder(sortedKeys) sorts object keys recursively and omits nil optionals.
        fun sorted(e: JsonElement): JsonElement = when (e) {
            is JsonObject -> JsonObject(e.toSortedMap().mapValues { sorted(it.value) })
            is JsonArray -> JsonArray(e.map(::sorted))
            else -> e
        }
        val json = sorted(wireJson.encodeToJsonElement(Content(note, FocusTree.normalized(focus)))).toString()
        return prefix + Base64.getEncoder().encodeToString(json.toByteArray(Charsets.UTF_8))
    }
    fun decode(value: String): Content = if (!value.startsWith(prefix)) Content(value, emptyList()) else runCatching {
        wireJson.decodeFromString<Content>(String(Base64.getDecoder().decode(value.removePrefix(prefix)), Charsets.UTF_8))
    }.getOrElse { Content(value, emptyList()) }
}
@Serializable data class Invitation(val kind: String, val token: String)
object InvitationLinks {
    private val matMonkeyRoutes = setOf("goal", "session")

    fun parse(value: String, host: String?): Invitation? = runCatching {
        val uri = URI(value)
        if (uri.rawUserInfo != null || uri.port != -1) return null
        val parts = uri.rawPath.orEmpty().split('/').filter { it.isNotEmpty() }
        val kind: String; val token: String
        when (uri.scheme?.lowercase()) {
            "https" -> {
                if (host == null || (uri.host?.lowercase() !in (setOf(host.lowercase()) + if (host.lowercase() in setOf("mymatmonkey.com", "matmonkey.lovable.app")) setOf("mymatmonkey.com", "matmonkey.lovable.app") else emptySet())) || parts.size != 2) return null
                kind = parts[0]; token = parts[1]
                if (uri.rawPath != "/$kind/$token") return null
            }
            "matmind", "matmonkey" -> {
                if (uri.scheme.equals("matmonkey", ignoreCase = true) && uri.host !in matMonkeyRoutes) return null
                if (parts.size != 1) return null
                kind = uri.host ?: return null; token = parts[0]
                if (uri.rawPath != "/$token") return null
            }
            else -> return null
        }
        if (kind !in setOf("friend", "session", "goal") || !Regex("[A-Fa-f0-9]{64}").matches(token)) null else Invitation(kind, token.lowercase())
    }.getOrNull()
    fun make(invitation: Invitation, host: String, httpsEnabled: Boolean): String {
        if (httpsEnabled) return "https://$host/${invitation.kind}/${invitation.token}"
        val scheme = if (invitation.kind in matMonkeyRoutes) "matmonkey" else "matmind"
        return "$scheme://${invitation.kind}/${invitation.token}"
    }
}
object StreakCalculator {
    data class Result(val current: Int, val best: Int, val weeks: Int)
    fun calculate(weekStarts: List<String>, timezone: String, serverTime: Instant): Result {
        val zone = runCatching { ZoneId.of(timezone) }.getOrDefault(ZoneId.of("UTC"))
        val buckets = weekStarts.toSet()
        val currentWeek = serverTime.atZone(zone).toLocalDate().with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY))
        var end = if (currentWeek.toString() in buckets) currentWeek else currentWeek.minusWeeks(1)
        var current = 0
        while (end.toString() in buckets) { current++; end = end.minusWeeks(1) }
        var best = 0; var run = 0; var previous: LocalDate? = null
        buckets.mapNotNull { runCatching { LocalDate.parse(it) }.getOrNull() }.sorted().forEach {
            run = if (previous?.plusWeeks(1) == it) run + 1 else 1
            best = maxOf(best, run); previous = it
        }
        return Result(current, best, buckets.size)
    }
}
object MentionParser {
    // JVM String offsets are UTF-16, matching NSRange and Compose TextFieldValue.
    private val pattern = Regex("(?<![A-Za-z0-9_@.+-])@[A-Za-z0-9_]{3,40}(?![A-Za-z0-9_@])")
    private val pending = Regex("(?<![A-Za-z0-9_@.+-])@[A-Za-z0-9_]{0,40}$")
    fun query(text: String): String? = pending.find(text)?.value?.drop(1)?.lowercase()
    fun insert(text: String, username: String): String = pending.find(text)?.let { text.replaceRange(it.range, "@$username ") } ?: text
    data class Mention(val start: Int, val end: Int, val handle: String)
    fun ranges(text: String) = pattern.findAll(text).map { Mention(it.range.first, it.range.last + 1, it.value) }.toList()
}
