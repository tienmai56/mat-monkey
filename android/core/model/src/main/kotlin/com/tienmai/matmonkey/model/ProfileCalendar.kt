package com.tienmai.matmonkey.model

import kotlinx.serialization.json.*
import java.time.*
import java.time.format.DateTimeFormatter
import java.time.temporal.ChronoUnit

/** Activity combines visible memories, attended sessions, and owner-scoped quick logs. */
data class ProfileSession(val post: JsonObject, val day: LocalDate, val partners: List<String>)
fun SocialSnapshot.profileHistory(owner: String, zone: ZoneId = ZoneId.systemDefault()): List<ProfileSession> = buildList<ProfileSession> {
addAll(posts.mapNotNull { post ->
    val people = (tags.filter { it.text("post_id") == post.id }.map { it.text("user_id") } + post.strings("participants") + post.text("author")).distinct()
    if (owner !in people) return@mapNotNull null
    val day = post.instant("occurred_at")?.atZone(zone)?.toLocalDate() ?: return@mapNotNull null
    ProfileSession(post, day, people.filter { it != owner && it.isNotBlank() })
})
val represented = map { it.post.text("session_id") }.toSet()
(sessions + activity_sessions.orEmpty()).distinctBy { it.id }.forEach { session ->
    if (session.id in represented || session.text("status") == "cancelled") return@forEach
    val people = participants.filter { it.text("session_id") == session.id && it.flag("attended") }.map { it.text("user_id") }
    if (owner !in people) return@forEach
    val day = session.instant("starts_at")?.atZone(zone)?.toLocalDate() ?: return@forEach
    val ticket = JsonObject(session + mapOf("occurred_at" to JsonPrimitive(session.text("starts_at")), "activity_session_id" to JsonPrimitive(session.id)))
    add(ProfileSession(ticket, day, people.filter { it != owner }))
}
quick_logs.orEmpty().filter { it.text("user_id") == owner }.forEach { log ->
    val day = runCatching { LocalDate.parse(log.text("logged_on")) }.getOrNull() ?: return@forEach
    add(ProfileSession(JsonObject(log + mapOf("title" to JsonPrimitive("Quick training log"), "quick_log_id" to JsonPrimitive(log.id))), day, emptyList()))
}
}.sortedByDescending { it.day }

data class ProfileCalendar(val today: LocalDate, val history: List<ProfileSession>, val month: YearMonth = YearMonth.from(today), val picked: LocalDate? = null) {
    val firstMonth get() = minOf(YearMonth.from(today), history.minOfOrNull { YearMonth.from(it.day) } ?: YearMonth.from(today))
    val byDay get() = history.filter { YearMonth.from(it.day) == month }.groupBy { it.day }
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
