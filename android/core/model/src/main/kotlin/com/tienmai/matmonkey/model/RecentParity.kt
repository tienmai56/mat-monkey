package com.tienmai.matmonkey.model

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.*
import java.time.*
import java.time.format.DateTimeFormatter

/** The server filters these rows to followed hosts; joining happens in details. */
fun SocialSnapshot.openCrewSessions(owner: String, now: Instant): List<JsonObject> {
    val joined = upcoming(owner, now).map { it.id }.toSet()
    return activity_sessions.orEmpty().distinctBy { it.id }.filter {
        it.id !in joined && it.text("organizer") != owner && it.text("join_mode") == "link" &&
            it.text("status") == "planned" && it.instant("starts_at")?.isAfter(now) == true
    }.sortedBy { it.text("starts_at") }
}

@Serializable data class OpenMatBoard(val admin: Boolean = false, val mine: List<JsonObject> = emptyList(),
    val live: List<JsonObject> = emptyList(), val review: List<JsonObject> = emptyList(), val home_city: String? = null) {
    fun mat(id: String) = (mine + live + review).firstOrNull { it.id == id }
}

val openMatAmenities = linkedMapOf("showers" to ("Showers" to "shower-head"), "gi_loan" to ("Gi loan" to "shirt"),
    "nogi_loan" to ("No-gi loan" to "shirt"), "sandals" to ("In-house sandals" to "footprints"),
    "nail_clippers" to ("Nail clippers" to "scissors"), "towels" to ("Towels" to "towel-rack"), "parking" to ("Parking" to "square-parking"))

/** iOS starts a new listing on the next Saturday, including today when it is Saturday. */
fun nextOpenMatSaturday(today: LocalDate = LocalDate.now()): String =
    today.plusDays(((DayOfWeek.SATURDAY.value - today.dayOfWeek.value + 7) % 7).toLong()).toString()

@Serializable data class OpenMatDraft(val id: String? = null, val venue: String = "", val city: String = "", val weekday: Int = 6,
    val repeats: Boolean = true, val date: String = nextOpenMatSaturday(), val time: String = "11:00", val style: String = "both",
    val amenities: Set<String> = emptySet(), val note: String = "", val timezone: String = ZoneId.systemDefault().id,
    val intent: String = java.util.UUID.randomUUID().toString(), val submitted: Boolean = false) {
    fun problem(now: Instant = Instant.now()): String? {
        if (venue.isBlank()) return "Add the gym."
        if (venue.trim().length > 160) return "Keep the gym name under 160 characters."
        if (city.isBlank()) return "Pick your gym from the suggestions so we can put it on the map."
        if (city.trim().length > 120) return "Keep the city under 120 characters."
        val start = runCatching { LocalTime.parse(time) }.getOrNull() ?: return "Pick a start time."
        val zone = runCatching { ZoneId.of(timezone) }.getOrNull() ?: return "Pick a valid timezone."
        if (!repeats && runCatching { LocalDate.parse(date).atTime(start).atZone(zone).toInstant() > now }.getOrDefault(false).not()) return "Pick a date and time that hasn't happened yet."
        if (!repeats && runCatching { LocalDate.parse(date) > now.atZone(zone).toLocalDate().plusYears(1) }.getOrDefault(true)) return "Pick a date within the next year."
        if (weekday !in 1..7 || style !in setOf("gi", "nogi", "both") || !openMatAmenities.keys.containsAll(amenities)) return "Check the open mat details."
        if (note.codePointCount(0, note.length) > 1000) return "Keep the note under 1,000 characters."
        return null
    }
    fun payload(): JsonObject {
        val start = LocalTime.parse(time).toSecondOfDay() / 60
        return jsonObject("id" to id, "title" to venue.trim(), "venue" to venue.trim(), "city" to city.trim(),
            "weekday" to if (repeats) weekday else LocalDate.parse(date).dayOfWeek.value,
            "occurs_on" to if (repeats) null else date, "starts_minute" to start, "ends_minute" to minOf(start + 120, 1440),
            "timezone" to timezone, "style" to style, "amenities" to openMatAmenities.keys.filter { it in amenities }, "note" to note.trim())
    }
    companion object {
        fun from(mat: JsonObject) = OpenMatDraft(id = mat.id, venue = mat.text("venue"), city = mat.text("city"), weekday = mat.number("weekday"),
            repeats = mat.text("occurs_on").isBlank(), date = mat.text("occurs_on").ifBlank { LocalDate.now().toString() },
            time = LocalTime.ofSecondOfDay(mat.number("starts_minute").toLong() * 60).toString(), style = mat.text("style"),
            amenities = mat.strings("amenities").toSet(), note = mat.text("note"), timezone = mat.text("timezone"))
    }
}
fun JsonObject.openMatSchedule(): String {
    val clock = runCatching { LocalTime.ofSecondOfDay(number("starts_minute").toLong() * 60).format(DateTimeFormatter.ofPattern("h:mm a")) }.getOrDefault("")
    val day = text("occurs_on").takeIf(String::isNotBlank)?.let { runCatching { LocalDate.parse(it).format(DateTimeFormatter.ofPattern("EEE, MMM d")) }.getOrNull() }
        ?: "Every ${DayOfWeek.of(number("weekday").coerceIn(1, 7)).name.lowercase().replaceFirstChar { it.uppercase() }}"
    return "$day · $clock"
}

data class TechniquePeriod(val id: String, val name: String, val current: List<Int>, val previous: List<Int>)
fun PrivateTechniques.periodTrends(logs: List<JsonObject>, today: LocalDate, monthly: Boolean): List<TechniquePeriod> {
    if (!monthly) return trends(logs, today).map { TechniquePeriod(it.id, it.name, it.thisWeek, it.lastWeek) }
    val month = YearMonth.from(today)
    val hits = logs.mapNotNull { log -> runCatching { LocalDate.parse(log.text("logged_on")) }.getOrNull()?.takeIf { it <= today }?.let { it to hitsByID[log.id.lowercase()].orEmpty() } }
    return hits.flatMap { it.second }.filter { it.count > 0 && it.name.isNotBlank() }.distinctBy { it.name.trim().lowercase() }.map { item ->
        fun values(period: YearMonth) = (1..period.lengthOfMonth()).map { day -> hits.filter { it.first == period.atDay(day) }.sumOf { pair -> pair.second.filter { it.name.trim().equals(item.name.trim(), true) }.sumOf { it.count } } }
        TechniquePeriod(item.id, item.name, values(month), values(month.minusMonths(1)))
    }.filter { it.current.sum() + it.previous.sum() > 0 }
}

/** A fresh three-second window covers all recent additions, so repeated Undo walks backward. */
class QuickLogUndoWindow {
    private val history = mutableListOf<String>()
    private var deadline = 0L
    fun added(id: String, now: Long) { history += id; deadline = now + 3000 }
    fun latest(now: Long): String? { if (now >= deadline) clear(); return history.lastOrNull() }
    fun removed(id: String, now: Long): String? { history.remove(id); return latest(now) }
    fun clear() { history.clear(); deadline = 0 }
}

object NotificationPolicy {
    val trainingKinds = setOf("invite", "joined", "declined", "session_today", "session_photo", "session_cancelled")
    fun quiet(kind: String) = kind in setOf("session_today", "open_mat_nearby")
    fun channel(kind: String) = if (quiet(kind)) "session_reminders" else if (kind in setOf("invite", "joined", "friend", "goal_share")) "invites" else "social"
}

/** Optional lookup enriches the current draft without replacing edits made while it ran. */
fun OpenMatDraft.withResolvedCity(queriedVenue: String, resolvedCity: String): OpenMatDraft =
    if (venue == queriedVenue && city.isBlank() && resolvedCity.isNotBlank()) copy(city = resolvedCity) else this
