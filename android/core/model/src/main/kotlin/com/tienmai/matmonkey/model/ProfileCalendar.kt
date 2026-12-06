package com.tienmai.matmonkey.model

import kotlinx.serialization.json.*
import java.time.*
import java.time.format.DateTimeFormatter
import java.time.temporal.ChronoUnit

/** Published memories only. Private quick logs never appear on a partner's profile. */
data class ProfileSession(val post: JsonObject, val day: LocalDate, val partners: List<String>, val quickLogID: String? = null, val unsharedSessionID: String? = null)
fun SocialSnapshot.profileHistory(owner: String, zone: ZoneId = ZoneId.systemDefault()): List<ProfileSession> = posts.mapNotNull { post ->
    val people = (tags.filter { it.text("post_id") == post.id }.map { it.text("user_id") } + post.strings("participants") + post.text("author")).distinct()
    if (owner !in people) return@mapNotNull null
    val day = post.instant("occurred_at")?.atZone(zone)?.toLocalDate() ?: return@mapNotNull null
    ProfileSession(post, day, people.filter { it != owner && it.isNotBlank() })
}.sortedByDescending { it.post.text("occurred_at") }

/** Personal stamps use confirmed training plus private logs; public profiles still use profileHistory. */
fun SocialSnapshot.trainingStampHistory(owner: String, zone: ZoneId = ZoneId.systemDefault(), now: Instant = Instant.now(), includeQuickLogs: Boolean = true): List<ProfileSession> {
    val memories = profileHistory(owner, zone)
    val participantsBySession = participants.groupBy { it.text("session_id") }
    val memoriesBySession = memories.groupBy { it.post.text("session_id") }
    val confirmed = (sessions + rhythm_sessions.orEmpty() + activity_sessions.orEmpty()).distinctBy { it.id }.mapNotNull { session ->
        val start = session.instant("starts_at") ?: return@mapNotNull null
        val people = participantsBySession[session.id].orEmpty() +
            (session["session_participants"] as? JsonArray).orEmpty().mapNotNull { it as? JsonObject }
        if (start > now || session.text("status") !in setOf("planned", "completed") ||
            people.none { it.text("user_id") == owner && it.flag("attended") }) return@mapNotNull null
        val memory = memoriesBySession[session.id]?.firstOrNull()
        memory ?: ProfileSession(
            jsonObject("id" to "session-${session.id}", "title" to session.text("title"), "venue" to session.text("venue"), "occurred_at" to start.toString()),
            start.atZone(zone).toLocalDate(), people.filter { it.flag("attended") }.map { it.text("user_id") }.filter { it != owner },
            unsharedSessionID = session.id,
        )
    }
    val logs = (if (includeQuickLogs) quick_logs.orEmpty() else emptyList()).filter { it.text("user_id").let { id -> id.isBlank() || id == owner } }.distinctBy { it.id }.mapNotNull { log ->
        val day = runCatching { LocalDate.parse(log.text("logged_on")) }.getOrNull() ?: return@mapNotNull null
        if (log.id.isBlank() || day > now.atZone(zone).toLocalDate()) return@mapNotNull null
        ProfileSession(jsonObject("id" to "quick-log-${log.id}", "title" to "Quick training log", "occurred_at" to day.atStartOfDay(zone).toInstant().toString()), day, emptyList(), quickLogID = log.id)
    }
    val represented = confirmed.map { it.post.text("session_id").ifBlank { it.unsharedSessionID.orEmpty() } }.toSet()
    val remainingMemories = memories.filter { it.post.text("session_id") !in represented }
    return (confirmed + logs + remainingMemories).sortedByDescending { it.post.text("occurred_at") }
}

data class ProfileCalendar(val today: LocalDate, val history: List<ProfileSession>, val month: YearMonth = YearMonth.from(today), val picked: LocalDate? = null) {
    val firstMonth get() = minOf(YearMonth.from(today), history.minOfOrNull { YearMonth.from(it.day) } ?: YearMonth.from(today))
    val byDay = history.filter { YearMonth.from(it.day) == month }.groupBy { it.day }
    val selected get() = picked?.takeIf { it in byDay } ?: byDay.keys.maxOrNull()
    fun page(delta: Long) = copy(month = month.plusMonths(delta).coerceIn(firstMonth, YearMonth.from(today)), picked = null)
    fun quip(name: (String) -> String): String {
        val day = selected
        val monthItems = byDay.values.flatten()
        val sessions = byDay[day].orEmpty()
        if (day != null) {
            if (sessions.size >= 3) return "${word(sessions.size)} sessions in one day. Ice bath earned."
            if (sessions.size == 2) return "Double session day. Your legs will remember this one."
            val previous = history.map { it.day }.filter { it < day }.maxOrNull()
            val gap = previous?.until(day, ChronoUnit.DAYS) ?: 0
            if (gap >= 14) return "Back after $gap days. Good to see you back on the mat."
            val days = history.map { it.day }.toSet()
            var run = 1L
            while (day.minusDays(run) in days) run++
            if (run >= 3) return "${word(run.toInt())} days in a row. Your rash guard has filed a complaint."
            sessions.flatMap { it.partners }.firstOrNull { partner -> monthItems.count { partner in it.partners } >= 3 }?.let {
                return "${name(it).substringBefore(' ')} again? You two make a good team."
            }
            if (day.dayOfWeek == DayOfWeek.SUNDAY) return "A Sunday session. Love the commitment."
            if (day.dayOfWeek == DayOfWeek.MONDAY) return "Starting the week on the mat. Nice."
        }
        val label = month.format(DateTimeFormatter.ofPattern("MMMM"))
        val count = monthItems.size
        return when (count) {
            0 -> if (month == YearMonth.from(today)) "Fresh month. The mat's ready when you are." else "Nothing logged in $label. Rest counts too."
            1 -> "One session in $label. Every one counts."
            in 2..5 -> "${word(count)} sessions in $label. Every one counts."
            in 6..11 -> "${word(count)} sessions in $label. Your washing machine has been busy."
            else -> "${word(count)} sessions in $label. The mat's basically your second home."
        }
    }
    companion object {
        private fun word(n: Int) = listOf("Zero", "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine", "Ten", "Eleven", "Twelve", "Thirteen", "Fourteen", "Fifteen", "Sixteen", "Seventeen", "Eighteen", "Nineteen", "Twenty").getOrNull(n) ?: n.toString()
    }
}
