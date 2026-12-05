package com.tienmai.matmonkey.model

import kotlinx.serialization.json.JsonObject
import java.time.Instant
import java.time.LocalDate
import java.time.YearMonth
import java.time.ZoneId
import java.time.format.TextStyle
import java.util.Locale

/** The completed calendar month shown on Activity during the first two local days. */
data class MonthReviewPeriod(
    val month: YearMonth,
    val zone: ZoneId,
    val start: Instant,
    val end: Instant,
    val closes: Instant,
) {
    val key: String = month.toString()
    val monthName: String = month.month.getDisplayName(TextStyle.FULL, Locale.US)
    val dayCount: Int = month.lengthOfMonth()
    val leadingBlanks: Int = month.atDay(1).dayOfWeek.value - 1
    val ordinal: Int = month.year * 12 + month.monthValue
    val lastDayName: String = closes.atZone(zone).toLocalDate().minusDays(1).dayOfWeek.getDisplayName(TextStyle.FULL, Locale.US)

    fun contains(value: Instant): Boolean = value >= start && value < end

    /** A member must have joined before the reviewed month ended. */
    fun isAvailableTo(joinedAt: Instant): Boolean = joinedAt < end

    companion object {
        const val visibleDays = 2L

        fun current(now: Instant = Instant.now(), zone: ZoneId = ZoneId.systemDefault()): MonthReviewPeriod? {
            val local = now.atZone(zone).toLocalDate()
            if (local.dayOfMonth !in 1..visibleDays.toInt()) return null
            return month(YearMonth.from(local).minusMonths(1), zone)
        }

        fun parse(key: String, zone: ZoneId = ZoneId.systemDefault()): MonthReviewPeriod? =
            runCatching { month(YearMonth.parse(key), zone) }.getOrNull()

        fun month(value: YearMonth, zone: ZoneId = ZoneId.systemDefault()): MonthReviewPeriod {
            val first = value.atDay(1).atStartOfDay(zone).toInstant()
            val next = value.plusMonths(1).atDay(1).atStartOfDay(zone)
            return MonthReviewPeriod(value, zone, first, next.toInstant(), next.plusDays(visibleDays).toInstant())
        }
    }
}

enum class MonthReviewTopicKind(val wireName: String) { Goal("goal"), Note("note"), SessionGoal("session_goal") }

data class MonthReviewTopicEntry(val kind: MonthReviewTopicKind, val text: String, val earlier: Boolean = false) {
    fun payload(): JsonObject = jsonObject("kind" to kind.wireName, "text" to text, "earlier" to earlier)

    companion object {
        const val maxLength = 400
        const val maxEntries = 40
        private const val maxEarlier = 12

        fun make(kind: MonthReviewTopicKind, text: String, earlier: Boolean = false): MonthReviewTopicEntry? =
            text.trim().takeIf(String::isNotEmpty)?.take(maxLength)?.let { MonthReviewTopicEntry(kind, it, earlier) }

        fun limited(entries: List<MonthReviewTopicEntry>): List<MonthReviewTopicEntry> =
            entries.filterNot { it.earlier }.take(maxEntries - maxEarlier) + entries.filter { it.earlier }.take(maxEarlier)
    }
}

sealed interface MonthReviewTopicAnswer {
    data class Topic(val value: String) : MonthReviewTopicAnswer
    data object None : MonthReviewTopicAnswer
    data object Unavailable : MonthReviewTopicAnswer
}

data class MonthReviewPartner(val id: String, val name: String, val sessions: Int)
data class MonthReviewTechnique(val name: String, val count: Int)
data class MonthReviewSnippet(val kind: MonthReviewTopicKind, val text: String)

data class MonthReview(
    val period: MonthReviewPeriod,
    val firstName: String,
    val sessions: List<JsonObject>,
    val hostedCount: Int,
    val loggedDays: Set<Int>,
    val plannedDays: Set<Int>,
    val partner: MonthReviewPartner?,
    val techniques: List<MonthReviewTechnique>,
    val photos: List<String>,
    val photoSessionCount: Int,
    val topic: String?,
    val topicSnippets: List<MonthReviewSnippet>,
    val topicEntries: List<MonthReviewTopicEntry>,
) {
    val sessionCount get() = sessions.size
    val joinedCount get() = sessionCount - hostedCount
    val dayCount get() = loggedDays.size
    val restDays get() = (period.dayCount - dayCount).coerceAtLeast(0)
    val topTechnique get() = techniques.firstOrNull()
    val sessionsWithoutPhoto get() = (sessionCount - photoSessionCount).coerceAtLeast(0)

    companion object {
        fun make(
            period: MonthReviewPeriod,
            snapshot: SocialSnapshot,
            owner: String,
            techniques: PrivateTechniques,
            goals: List<LocalGoal>,
            topicAnswer: MonthReviewTopicAnswer = MonthReviewTopicAnswer.Unavailable,
        ): MonthReview {
            val profileName = snapshot.person(owner)?.text("name").orEmpty().trim()
            val allSessions = (snapshot.sessions + snapshot.activity_sessions.orEmpty()).distinctBy { it.id }
            val dated = allSessions.mapNotNull { row -> row.instant("starts_at")?.let { row to it } }
                .filter { (row, _) -> row.text("organizer") == owner || snapshot.participants.any { it.text("session_id") == row.id && it.text("user_id") == owner && it.text("rsvp") == "going" } }
            val month = dated.filter { period.contains(it.second) }.sortedBy { it.second }
            val monthSessions = month.map { it.first }
            val plannedDays = month.map { it.second.atZone(period.zone).dayOfMonth }.toSet()

            val monthLogs = snapshot.quick_logs.orEmpty().filter { it.text("logged_on").startsWith("${period.key}-") }
            val loggedDays = monthLogs.mapNotNull { runCatching { LocalDate.parse(it.text("logged_on")).dayOfMonth }.getOrNull() }.toSet()

            data class PartnerStats(val count: Int, val last: Instant)
            val together = mutableMapOf<String, PartnerStats>()
            for ((session, at) in month) {
                val people = (snapshot.participants.filter { it.text("session_id") == session.id && it.text("rsvp") == "going" }.map { it.text("user_id") } + session.text("organizer")).toSet() - owner
                for (id in people.filter(String::isNotBlank)) {
                    val old = together[id]
                    together[id] = PartnerStats((old?.count ?: 0) + 1, maxOf(old?.last ?: at, at))
                }
            }
            val bestPartner = together.entries.sortedWith(compareByDescending<Map.Entry<String, PartnerStats>> { it.value.count }
                .thenByDescending { it.value.last }.thenBy { it.key }).firstOrNull()?.let { (id, value) ->
                MonthReviewPartner(id, snapshot.name(id).substringBefore(' '), value.count)
            }

            val totals = linkedMapOf<String, MonthReviewTechnique>()
            val seenLogs = mutableSetOf<String>()
            for (log in monthLogs.sortedByDescending { it.text("logged_at") }) {
                if (!seenLogs.add(log.id.lowercase())) continue
                for (hit in techniques.hitsByID[log.id.lowercase()].orEmpty().filter { it.count > 0 }) {
                    val name = hit.name.trim()
                    if (name.isEmpty()) continue
                    val key = name.lowercase()
                    val previous = totals[key]
                    totals[key] = MonthReviewTechnique(previous?.name ?: name, (previous?.count ?: 0) + hit.count)
                }
            }
            val techniqueTotals = totals.values.sortedWith(compareByDescending<MonthReviewTechnique> { it.count }.thenBy { it.name })

            var photoSessions = 0
            val photoKeys = mutableListOf<String>()
            for ((session, _) in month.asReversed()) {
                val keys = snapshot.gallery(session).map { it.text("object_key") }.filter { it.isNotBlank() && !SessionMedia.isVideo(it) }
                if (keys.isNotEmpty()) photoSessions++
                keys.forEach { if (it !in photoKeys) photoKeys += it }
            }

            val entries = mutableListOf<MonthReviewTopicEntry>()
            val guesses = mutableListOf<String>()
            val newGoals = goals.mapNotNull { goal -> goal.createdAt()?.let { goal to it } }
                .filter { period.contains(it.second) }.sortedByDescending { it.second }
            for ((goal, _) in newGoals) {
                MonthReviewTopicEntry.make(MonthReviewTopicKind.Goal, goal.title)?.let(entries::add)
                goal.title.trim().takeIf(String::isNotEmpty)?.let(guesses::add)
                for (part in goal.parts) {
                    MonthReviewTopicEntry.make(MonthReviewTopicKind.Note, part.title)?.let(entries::add)
                    part.noteItems.forEach { note -> MonthReviewTopicEntry.make(MonthReviewTopicKind.Note, note.text)?.let(entries::add) }
                }
            }

            fun focusTitles(session: JsonObject): List<String> = FocusTree.rows(SessionNoteCodec.decode(session.text("note")).focus).map { it.first.title.trim() }.filter(String::isNotEmpty)
            val earlierFocus = dated.filter { it.second < period.start }.flatMap { focusTitles(it.first) }.map { it.lowercase() }.toSet()
            val focusCounts = mutableMapOf<String, Pair<String, Int>>()
            for ((session, _) in month) for (title in focusTitles(session)) {
                val key = title.lowercase()
                val known = key in earlierFocus
                MonthReviewTopicEntry.make(MonthReviewTopicKind.SessionGoal, title, known)?.let(entries::add)
                if (!known) focusCounts[key] = title to ((focusCounts[key]?.second ?: 0) + 1)
            }
            guesses += focusCounts.values.sortedWith(compareByDescending<Pair<String, Int>> { it.second }.thenBy { it.first }).map { it.first }

            val earlierGoals = goals.mapNotNull { goal -> goal.createdAt()?.let { goal to it } }
                .filter { it.second < period.start }
                .mapNotNull { MonthReviewTopicEntry.make(MonthReviewTopicKind.Goal, it.first.title, earlier = true) }
            val written = entries.any { !it.earlier }
            val topicEntries = if (written) MonthReviewTopicEntry.limited(entries + earlierGoals) else emptyList()
            val topic = when (topicAnswer) {
                is MonthReviewTopicAnswer.Topic -> topicAnswer.value
                MonthReviewTopicAnswer.None -> null
                MonthReviewTopicAnswer.Unavailable -> guesses.firstOrNull()?.trim()?.takeIf(String::isNotEmpty)
            }
            val snippets = if (topic == null) emptyList() else listOfNotNull(
                entries.firstOrNull { !it.earlier && it.kind == MonthReviewTopicKind.Note },
                entries.firstOrNull { !it.earlier && it.kind == MonthReviewTopicKind.SessionGoal },
            ).map { MonthReviewSnippet(it.kind, it.text) }

            return MonthReview(period, profileName.substringBefore(' '), monthSessions, monthSessions.count { it.text("organizer") == owner }, loggedDays,
                plannedDays, bestPartner, techniqueTotals, photoKeys, photoSessions, topic, snippets, topicEntries)
        }
    }
}

fun newLocalGoalID(nowMillis: Long = System.currentTimeMillis()): String = "g$nowMillis"

fun LocalGoal.createdAt(): Instant? {
    if (!id.startsWith('g')) return null
    val milliseconds = id.drop(1).takeWhile(Char::isDigit).toLongOrNull() ?: return null
    return milliseconds.takeIf { id.drop(1).takeWhile(Char::isDigit).length >= 13 }?.let(Instant::ofEpochMilli)
}

enum class MonthReviewCard { Cover, Sessions, Days, Partner, Technique, Photos, Topic, Share }

object MonthReviewCopy {
    fun line(card: MonthReviewCard, review: MonthReview): String = when (card) {
        MonthReviewCard.Cover -> "${review.period.monthName} is in the books, ${review.firstName.ifBlank { "friend" }}. I kept notes all month."
        MonthReviewCard.Sessions -> if (review.sessionCount == 0) "No sessions on the calendar. The mat didn't go anywhere." else "${count(review.sessionCount, "session")} on the calendar. Showing up counts every time."
        MonthReviewCard.Days -> if (review.dayCount == 0) "No private logs this month. One tap next time is enough." else "${count(review.dayCount, "day")} trained. That's a rhythm worth keeping."
        MonthReviewCard.Partner -> review.partner?.let { "${it.name}, ${count(it.sessions, "time")}. Good rounds have a way of finding the same people." } ?: "A quieter month with the crew. One invitation changes the next one."
        MonthReviewCard.Technique -> review.topTechnique?.let { "${it.name} ×${it.count}. Looks like that one followed you home." } ?: "No technique counts this time. Your notes can stay as private as your rolls."
        MonthReviewCard.Photos -> if (review.photos.isEmpty()) "No photos this month. The rolls still count." else "${count(review.photos.size, "photo")}. Proof you remembered something besides the laundry."
        MonthReviewCard.Topic -> review.topic?.let { "$it kept showing up. That sounds like a theme." } ?: "Nothing new took over the notes this month. Ongoing work still counts."
        MonthReviewCard.Share -> "Good month. Keep the parts that help and roll into the next one."
    }

    fun sentence(review: MonthReview): String = buildList {
        if (review.sessionCount > 0) add("showed up for ${count(review.sessionCount, "Jiu-jitsu session")}")
        if (review.dayCount > 0) add("trained ${count(review.dayCount, "day")}")
        review.partner?.let { add("mostly with ${it.name}") }
        review.topTechnique?.let { add("landed ${it.name} ×${it.count}") }
        review.topic?.let { add("fell for $it") }
    }.let { facts ->
        if (facts.isEmpty()) "I took ${review.period.monthName} off the mat. The next one's wide open."
        else "I ${facts.dropLast(1).joinToString(", ")}${if (facts.size > 1) " and " else ""}${facts.last()}."
    }

    private fun count(value: Int, noun: String) = "$value $noun${if (value == 1) "" else "s"}"
}
