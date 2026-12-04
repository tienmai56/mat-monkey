package com.tienmai.matmonkey.model

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId

enum class BadHabitOutcome(val wireName: String, val title: String) {
    Repeated("did_again", "Repeated it"),
    Corrected("caught_myself", "Corrected it"),
    Untracked("didnt_come_up", "Not tracked");

    companion object {
        val checkInChoices = listOf(Repeated, Corrected)
        fun fromWire(value: String): BadHabitOutcome? = entries.firstOrNull { it.wireName == value }
    }
}

data class BadHabit(val id: String, val title: String, val createdAt: Instant)
data class BadHabitCheckIn(
    val id: String,
    val habitID: String,
    val sessionID: String,
    val outcome: BadHabitOutcome,
    val createdAt: Instant,
)
data class PrivateReflection(
    val id: String,
    val sessionID: String,
    val note: String,
    val updatedAt: Instant,
    val checkIns: List<BadHabitCheckIn>,
)
data class HabitSessionEntry(
    val id: String,
    val title: String,
    val date: Instant,
    val outcome: BadHabitOutcome,
)

val SocialSnapshot.privateReflectionsAvailable: Boolean
    get() = private_reflections_available == true && bad_habits != null &&
        private_reflections != null && bad_habit_check_ins != null

val SocialSnapshot.quickLogHabitsAvailable: Boolean
    get() = quick_log_habit_check_ins != null

fun SocialSnapshot.badHabits(): List<BadHabit> = if (!privateReflectionsAvailable) emptyList() else
    bad_habits.orEmpty().mapNotNull { row ->
        val id = row.id
        val title = row.text("title").trim()
        if (id.isBlank() || title.isBlank()) null else BadHabit(
            id = id,
            title = title,
            createdAt = row.instant("created_at") ?: Instant.EPOCH,
        )
    }.sortedBy(BadHabit::createdAt)

fun SocialSnapshot.reflection(sessionID: String): PrivateReflection? {
    if (!privateReflectionsAvailable) return null
    val row = private_reflections.orEmpty().firstOrNull { it.text("session_id") == sessionID } ?: return null
    val checks = bad_habit_check_ins.orEmpty().mapNotNull { check ->
        if (check.text("session_id") != sessionID) return@mapNotNull null
        val outcome = BadHabitOutcome.fromWire(check.text("outcome"))
            ?.takeUnless { it == BadHabitOutcome.Untracked } ?: return@mapNotNull null
        BadHabitCheckIn(
            id = check.id,
            habitID = check.text("habit_id"),
            sessionID = sessionID,
            outcome = outcome,
            createdAt = check.instant("created_at") ?: Instant.EPOCH,
        )
    }.sortedBy(BadHabitCheckIn::createdAt)
    val note = row.text("note")
    if (note.isBlank() && checks.isEmpty()) return null
    return PrivateReflection(
        id = row.id,
        sessionID = sessionID,
        note = note,
        updatedAt = row.instant("updated_at") ?: Instant.EPOCH,
        checkIns = checks,
    )
}

fun SocialSnapshot.quickLogHabitOutcomes(logID: String): Map<String, BadHabitOutcome> =
    quick_log_habit_check_ins.orEmpty().mapNotNull { row ->
        if (row.text("quick_log_id") != logID) return@mapNotNull null
        BadHabitOutcome.fromWire(row.text("outcome"))?.takeUnless { it == BadHabitOutcome.Untracked }
            ?.let { row.text("habit_id") to it }
    }.toMap()

fun SocialSnapshot.canReflect(owner: String, sessionID: String): Boolean {
    if (!privateReflectionsAvailable) return false
    val session = session(sessionID) ?: return false
    val embedded = (session["session_participants"] as? JsonArray).orEmpty().mapNotNull { it as? JsonObject }
    return (participants.filter { it.text("session_id") == sessionID } + embedded).any {
        it.text("user_id") == owner && it.text("rsvp") == "going" && it.flag("attended")
    }
}

/** Chronological private history only: no score, percentage, ranking, or comparison. */
fun SocialSnapshot.habitHistory(
    owner: String,
    habit: BadHabit,
    zone: ZoneId = ZoneId.systemDefault(),
    now: Instant = Instant.now(),
): List<HabitSessionEntry> {
    val entries = linkedMapOf<String, HabitSessionEntry>()
    val firstDay = habit.createdAt.atZone(zone).toLocalDate()
    val matched = quick_log_habit_check_ins.orEmpty().mapNotNull { row ->
        if (row.text("habit_id") != habit.id || row.text("quick_log_id").isNotBlank()) return@mapNotNull null
        val outcome = BadHabitOutcome.fromWire(row.text("outcome")) ?: return@mapNotNull null
        row.text("session_id") to outcome
    }.toMap()

    (sessions + rhythm_sessions.orEmpty()).distinctBy { it.id }.forEach { session ->
        val start = session.instant("starts_at") ?: return@forEach
        val embedded = (session["session_participants"] as? JsonArray).orEmpty().mapNotNull { it as? JsonObject }
        val attended = (participants.filter { it.text("session_id") == session.id } + embedded).any {
            it.text("user_id") == owner && it.text("rsvp") == "going" && it.flag("attended")
        }
        val outcome = matched[session.id]
        if (!attended || start > now || (outcome == null && start.atZone(zone).toLocalDate() < firstDay)) return@forEach
        entries[session.id] = HabitSessionEntry(
            id = session.id,
            title = session.text("title").ifBlank { "Training" },
            date = start,
            outcome = outcome ?: BadHabitOutcome.Untracked,
        )
    }

    if (quickLogHabitsAvailable) quick_logs.orEmpty().forEach { log ->
        val day = runCatching { LocalDate.parse(log.text("logged_on")) }.getOrNull() ?: return@forEach
        val outcome = quickLogHabitOutcomes(log.id)[habit.id]
        if (outcome == null && day < firstDay) return@forEach
        entries[log.id] = HabitSessionEntry(
            id = log.id,
            title = "Quick training log",
            date = day.atStartOfDay(zone).toInstant(),
            outcome = outcome ?: BadHabitOutcome.Untracked,
        )
    }

    bad_habit_check_ins.orEmpty().forEach { row ->
        if (row.text("habit_id") != habit.id) return@forEach
        val outcome = BadHabitOutcome.fromWire(row.text("outcome")) ?: return@forEach
        val sessionID = row.text("session_id")
        val session = session(sessionID)
        entries[sessionID] = HabitSessionEntry(
            id = sessionID,
            title = session?.text("title")?.ifBlank { null } ?: "Training",
            date = session?.instant("starts_at") ?: row.instant("created_at") ?: Instant.EPOCH,
            outcome = outcome,
        )
    }
    return entries.values.sortedWith(compareByDescending<HabitSessionEntry> { it.date }.thenByDescending { it.id })
}
