package com.tienmai.matmonkey.model

import kotlinx.serialization.json.*
import java.time.*

object WidgetPolicy {
    fun next(snapshot: SocialSnapshot, owner: String, now: Instant): JsonObject? =
        (snapshot.sessions + snapshot.activity_sessions.orEmpty()).distinctBy { it.id }.filter { row ->
            row.text("status") == "planned" && row.instant("starts_at")?.plusSeconds(7200)?.isAfter(now) == true &&
                (row.text("organizer") == owner || snapshot.participants.any { it.text("session_id") == row.id && it.text("user_id") == owner && it.text("rsvp") == "going" })
        }.minByOrNull { it.text("starts_at") }

    fun monthlySessions(snapshot: SocialSnapshot, owner: String, now: Instant, zone: ZoneId): Int {
        val today = now.atZone(zone).toLocalDate()
        val first = today.withDayOfMonth(1)
        val logs = snapshot.quick_logs.orEmpty().filter { runCatching { LocalDate.parse(it.text("logged_on")) in first..today }.getOrDefault(false) }.distinctBy { it.id }.size
        val sessions = (snapshot.rhythm_sessions.orEmpty() + snapshot.sessions).filter { row ->
            val date = row.instant("starts_at")?.atZone(zone)?.toLocalDate()
            val participants = (row["session_participants"] as? JsonArray).orEmpty().mapNotNull { it as? JsonObject } + snapshot.participants.filter { it.text("session_id") == row.id }
            date != null && date in first..today && row.instant("starts_at")?.isAfter(now) == false && row.text("status") in setOf("planned", "completed") &&
                (row.text("organizer") == owner || participants.any { it.text("user_id") == owner && it.text("rsvp") == "going" && (row.text("status") != "completed" || it.flag("attended")) })
        }.distinctBy { it.id }.size
        return logs + sessions
    }

    /** Your rhythm mirrors iOS: distinct private quick-log days, not total logs or sessions. */
    fun monthlyTrainingDays(snapshot: SocialSnapshot, now: Instant, zone: ZoneId): Int {
        val today = now.atZone(zone).toLocalDate()
        val first = today.withDayOfMonth(1)
        return snapshot.quick_logs.orEmpty().mapNotNull { row ->
            runCatching { LocalDate.parse(row.text("logged_on")) }.getOrNull()?.takeIf { it in first..today }
        }.toSet().size
    }
}
