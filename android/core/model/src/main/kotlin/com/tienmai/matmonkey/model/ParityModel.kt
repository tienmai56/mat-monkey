package com.tienmai.matmonkey.model

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.*
import java.time.*
import java.time.temporal.TemporalAdjusters
import java.util.UUID

fun JsonObject.strings(key: String): List<String> = (get(key) as? JsonArray).orEmpty().mapNotNull { (it as? JsonPrimitive)?.contentOrNull }

/** Session selection, rather than every uploaded asset, determines gallery order. */
fun SocialSnapshot.gallery(row: JsonObject, post: Boolean = false): List<JsonObject> {
    val selected = if (row["media_ids"] is JsonArray) row.strings("media_ids") else {
        if (post) listOf(row.text("media_id")).filter(String::isNotEmpty)
        else media.filter { it.text("session_id") == row.id && it.flag("session_photo") && it.text("owner") == row.text("organizer") }.map { it.id }
    }
    return selected.mapNotNull { id -> media.firstOrNull { it.id == id } }
}
fun SocialSnapshot.upcoming(owner: String, now: Instant): List<JsonObject> =
    (sessions + activity_sessions.orEmpty()).distinctBy { it.id }.filter { s ->
        s.text("status") == "planned" && s.instant("starts_at")?.isBefore(now) == false &&
            (s.text("organizer") == owner || participants.any { it.text("session_id") == s.id && it.text("user_id") == owner && it.text("rsvp") == "going" })
    }.sortedBy { it.text("starts_at") }

/** Monday-first, two-week window shared by upcoming multi-select and past single-select. */
data class CalendarWindow(val today: LocalDate, val past: Boolean, val expanded: Boolean = false,
    val editingDate: LocalDate? = null, val anchor: LocalDate = editingDate ?: home(today, past)) {
    val first: LocalDate get() = if (editingDate != null) minOf(today.minusYears(1), editingDate) else if (past) today.minusYears(1) else today
    val last: LocalDate get() = if (editingDate != null) maxOf(today.plusYears(1), editingDate) else if (past) today else today.plusYears(1)
    private val minWeek get() = monday(first)
    private val maxWeek get() = maxOf(minWeek, monday(last).minusWeeks(if (past) 1 else 0))
    val days: List<LocalDate> get() {
        val start = if (expanded) monday(anchor.withDayOfMonth(1)) else monday(anchor)
        val count = if (expanded) ((start.until(anchor.withDayOfMonth(anchor.lengthOfMonth()), java.time.temporal.ChronoUnit.DAYS).toInt() + 7) / 7) * 7 else 14
        return (0 until count).map { start.plusDays(it.toLong()) }
    }
    fun contains(day: LocalDate) = day >= first && day <= last
    fun page(delta: Long): CalendarWindow = copy(anchor = if (expanded)
        anchor.withDayOfMonth(1).plusMonths(delta).coerceIn(first.withDayOfMonth(1), last.withDayOfMonth(1))
        else monday(anchor).plusWeeks(delta * 2).coerceIn(minWeek, maxWeek))
    fun expand(): CalendarWindow = copy(expanded = !expanded, anchor = if (expanded) {
        val month = anchor.withDayOfMonth(1)
        if (month == home(today, past).withDayOfMonth(1)) home(today, past)
        else if (past) monday(month.withDayOfMonth(month.lengthOfMonth())).minusWeeks(1).coerceIn(minWeek, maxWeek)
        else monday(month).coerceIn(minWeek, maxWeek)
    } else anchor)
    companion object {
        fun monday(day: LocalDate): LocalDate = day.with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY))
        fun home(today: LocalDate, past: Boolean): LocalDate = if (past) monday(today).minusWeeks(1) else monday(today)
    }
}

object SessionMedia {
    const val maxItems = 5
    const val maxVideoBytes = 50L * 1024 * 1024
    fun contentType(path: String): String = when (path.substringAfterLast('.').lowercase()) {
        "mp4" -> "video/mp4"; "mov" -> "video/quicktime"; "m4v" -> "video/x-m4v"; else -> "image/jpeg"
    }
    fun isVideo(path: String) = contentType(path).startsWith("video/")
    fun paths(stored: String?): List<String> = when {
        stored == null -> emptyList()
        stored.startsWith("[") -> runCatching { wireJson.parseToJsonElement(stored).jsonArray.map { it.jsonPrimitive.content } }.getOrDefault(emptyList())
        else -> listOf(stored)
    }
    fun store(paths: List<String>): String? = paths.takeIf { it.isNotEmpty() }?.let { JsonArray(it.map(::JsonPrimitive)).toString() }
    fun valid(paths: List<String>) = paths.size <= maxItems && paths.size == paths.distinct().size
}

/** No prompt is read against an empty launch placeholder (main #140). */
object AnnouncementPolicy {
    fun preferenceKey(owner: String, kind: String): String = if (kind == "extras") "$owner:extras:v2" else "$owner:$kind"
    fun next(owner: String?, snapshotOwner: String?, profile: JsonObject?, answered: Set<String>, quickLog: Boolean, hasWidget: Boolean?, shown: Boolean): String? {
        if (owner == null || owner != snapshotOwner || profile == null || profile.text("name").isBlank() || shown) return null
        if ("stamps" !in answered) return "stamps"
        if (profile.text("monkey").isBlank() && "monkey" !in answered) return "monkey"
        if (profile.text("monkey").isNotBlank() && profile.text("monkey_extras").let { it.isBlank() || it == "none.none.none" } && "extras" !in answered) return "extras"
        if (quickLog && hasWidget == false && "widget" !in answered) return "widget"
        return null
    }
}

@Serializable data class GoalNote(val id: String = UUID.randomUUID().toString(), val text: String = "", val links: List<String> = emptyList(), val photos: List<String> = emptyList(), val videos: List<String> = emptyList())
@Serializable data class GoalPart(val id: String = UUID.randomUUID().toString(), val title: String = "", val noteItems: List<GoalNote> = emptyList())
@Serializable data class LocalGoal(val id: String = newLocalGoalID(), val title: String = "", val parts: List<GoalPart> = emptyList(), val sharedID: String? = null)
@Serializable data class LocalGoalStore(val goals: List<LocalGoal> = emptyList(), val sessionGoals: Map<String, String> = emptyMap())

fun GoalNote.hasContent() = text.isNotBlank() || links.any(String::isNotBlank) || photos.isNotEmpty() || videos.isNotEmpty()
fun LocalGoal.mediaPaths(): Set<String> = parts.flatMap { it.noteItems }.flatMap { it.photos + it.videos }.toSet()
fun normalizeGoalLink(raw: String): String? {
    val trimmed = raw.trim()
    if (trimmed.isEmpty()) return null
    val candidate = if ("://" in trimmed) trimmed else "https://$trimmed"
    val uri = runCatching { java.net.URI(candidate) }.getOrNull() ?: return null
    return candidate.takeIf { uri.scheme in setOf("http", "https") && !uri.host.isNullOrBlank() }
}
fun LocalGoal.normalizedForSave(): LocalGoal? {
    val cleanTitle = title.trim()
    if (cleanTitle.isEmpty()) return null
    val cleanParts = parts.mapNotNull { part ->
        val notes = part.noteItems.mapNotNull { note ->
            val normalizedLinks = note.links.mapNotNull(::normalizeGoalLink).distinct()
            note.copy(text = note.text.trim(), links = normalizedLinks).takeIf(GoalNote::hasContent)
        }
        part.copy(title = part.title.trim(), noteItems = notes).takeIf { it.title.isNotEmpty() || it.noteItems.isNotEmpty() }
    }
    return copy(title = cleanTitle, parts = cleanParts)
}
fun upsertGoal(goals: List<LocalGoal>, goal: LocalGoal): List<LocalGoal> {
    val index = goals.indexOfFirst { it.id == goal.id }
    return if (index < 0) listOf(goal) + goals else goals.toMutableList().apply { set(index, goal) }
}
fun SocialSnapshot.nextSessionForGoal(owner: String, goalID: String, sessionGoals: Map<String, String>, now: Instant = Instant.now()): JsonObject? =
    upcoming(owner, now).firstOrNull { sessionGoals[it.id] == goalID }
@Serializable data class QuickTechnique(val id: String = UUID.randomUUID().toString(), val name: String)
@Serializable data class TechniqueHit(val id: String, val name: String, val count: Int)
@Serializable data class PrivateTechniques(
    val techniques: List<QuickTechnique> = listOf(QuickTechnique("heel-hook", "Heel hook"), QuickTechnique("back-take", "Back take"), QuickTechnique("armbar", "Armbar")),
    val hitsByID: Map<String, List<TechniqueHit>> = emptyMap(),
)
data class TechniqueTrend(val id: String, val name: String, val thisWeek: List<Int>, val lastWeek: List<Int>)
fun PrivateTechniques.trends(logs: List<JsonObject>, today: LocalDate): List<TechniqueTrend> {
    val monday = CalendarWindow.monday(today)
    val hits = logs.flatMap { log ->
        val date = runCatching { LocalDate.parse(log.text("logged_on")) }.getOrNull()
        if (date == null || date > today) emptyList() else hitsByID[log.id.lowercase()].orEmpty().map { Triple(date, it, log.id) }
    }
    return hits.map { it.second }.filter { it.count > 0 && it.name.isNotBlank() }.distinctBy { it.name.trim().lowercase() }.map { hit ->
        fun week(start: LocalDate) = (0L..6L).map { offset -> hits.filter { it.first == start.plusDays(offset) && it.second.name.trim().equals(hit.name.trim(), true) }.sumOf { it.second.count } }
        TechniqueTrend(hit.id, hit.name, week(monday), week(monday.minusWeeks(1)))
    }.filter { it.thisWeek.sum() + it.lastWeek.sum() > 0 }
}

object MonkeyExtras {
    val heads = listOf("none", "earguards", "headband")
    val eyes = listOf("none", "specs", "shades", "goggles", "bandit", "luchador", "sleep")
    val mouths = listOf("none", "mouthguard")
    fun valid(code: String): Boolean = code.split('.').let { it.size == 3 && it[0] in heads && it[1] in eyes && it[2] in mouths }
}

fun SocialSnapshot.trainedDays(owner: String? = null, zone: ZoneId = ZoneId.systemDefault(), now: Instant = Instant.now()): Set<String> {
    val days = training_days.orEmpty().filter { it.number("quick_log_count") > 0 || (it["sessions"] as? JsonArray).orEmpty().isNotEmpty() }.map { it.text("day") }
    val history = rhythm_sessions.orEmpty().filter { row ->
        row.text("status") in setOf("planned", "completed") && row.instant("starts_at")?.isAfter(now) == false &&
            (row["session_participants"] as? JsonArray).orEmpty().any { it.jsonObject.text("rsvp") == "going" && (owner == null || it.jsonObject.text("user_id") == owner) && (row.text("status") != "completed" || it.jsonObject.flag("attended")) }
    }.mapNotNull { it.instant("starts_at")?.atZone(zone)?.toLocalDate()?.toString() }
    return (days + quick_logs.orEmpty().map { it.text("logged_on") } + history).filter(String::isNotBlank).toSet()
}

fun SocialSnapshot.pendingInvitations(owner: String): List<JsonObject> {
    val existing = training_invitations.orEmpty().map { invitation ->
        invitationPreview(invitation.id)?.let { JsonObject(invitation + it) } ?: invitation
    }
    val known = existing.map { it.id }.toSet()
    val cached = sessions.filter { session ->
        session.id !in known && session.text("organizer") != owner && session.text("status") == "planned" &&
            participants.any { it.text("session_id") == session.id && it.text("user_id") == owner && it.text("rsvp") == "invited" }
    }.map { session ->
        jsonObject("id" to session.id, "organizer" to session.text("organizer"), "organizer_name" to name(session.text("organizer")),
            "series_id" to session.text("series_id"), "starts_at" to session.text("starts_at"))
    }
    val acceptedSeries = sessions.filter { session ->
        session.text("series_id").isNotBlank() && participants.any {
            it.text("session_id") == session.id && it.text("user_id") == owner && it.text("rsvp") == "going"
        }
    }.map { it.text("series_id") }.toSet()
    return (existing + cached).filter { invitation ->
        invitation.text("series_id").let { it.isBlank() || it !in acceptedSeries }
    }.groupBy { invitation -> invitation.text("series_id").ifBlank { invitation.id } }
        .values.mapNotNull { invitations ->
            invitations.minWithOrNull(compareBy<JsonObject> { it.instant("starts_at") ?: Instant.MAX }.thenBy { it.id })
        }
}
fun SocialSnapshot.invitationPreview(id: String): JsonObject? = invitation_previews.orEmpty().firstOrNull { it.id == id } ?: sessions.firstOrNull { it.id == id }
