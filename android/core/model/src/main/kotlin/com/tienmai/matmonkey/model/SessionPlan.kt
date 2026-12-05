package com.tienmai.matmonkey.model

import kotlinx.serialization.Serializable
import java.time.*
import java.util.UUID

@Serializable data class ExtraSessionTime(val id: String = UUID.randomUUID().toString(), val date: String, val time: String)
@Serializable data class PlanDraft(
    val intent: String = UUID.randomUUID().toString(), val title: String = "Jiu-Jitsu training", val gym: String = "", val note: String = "",
    val date: String = LocalDate.now().plusDays(1).toString(), val time: String = "10:00", val privacy: String = "friends",
    val invited: Set<String> = emptySet(), val focus: List<TrainingFocus> = emptyList(),
    val dates: Set<String> = emptySet(), val past: Boolean = false, val locked: Boolean = false, val created: Map<String, String> = emptyMap(),
    val additional: List<ExtraSessionTime> = emptyList(), val originalSaved: Boolean = false,
    val intervalWeeks: Int = 0, val endsOn: String? = null, val oneOffDates: Set<String> = emptySet(),
    val upcomingDates: Set<String> = emptySet(),
    val frozenStarts: Map<String, String> = emptyMap(), val frozenZone: String? = null, val editPayload: kotlinx.serialization.json.JsonObject? = null,
) {
    val submittedTitle get() = title.trim().ifBlank { "Jiu-Jitsu training" }
    /** Legacy edit drafts may contain extra times. Editing now changes only the original. */
    fun singleSessionEdit(): PlanDraft = copy(
        additional = emptyList(),
        frozenStarts = frozenStarts.filterKeys { it in dates.ifEmpty { setOf(date) } },
    )
    /**
     * Rebase an unfinished creation draft when the civil day changed while it was
     * saved or open. Editing/locked retries keep their original dates; a new plan
     * drops only out-of-range picks. Upcoming plans intentionally keep an empty
     * selection until the member chooses a day; past logs fall back to yesterday.
     */
    fun refreshed(today: LocalDate = LocalDate.now()): PlanDraft {
        if (locked) return this
        fun valid(values: Set<String>, forPast: Boolean = past): Set<String> {
            val window = CalendarWindow(today, forPast)
            return values.mapNotNull { runCatching { LocalDate.parse(it) }.getOrNull() }
            .filter(window::contains).mapTo(linkedSetOf()) { it.toString() }
        }
        val fallback = if (past) today.minusDays(1) else today.plusDays(1)
        val kept = valid(dates)
        val normalized = when {
            kept.isEmpty() && past -> setOf(fallback.toString())
            intervalWeeks > 0 && kept.isNotEmpty() -> setOf(kept.min())
            else -> kept
        }
        val restoredOneOff = valid(oneOffDates)
        val restoredUpcoming = valid(upcomingDates, forPast = false)
        val start = normalized.minOrNull() ?: fallback.toString()
        return copy(
            date = start,
            dates = normalized,
            oneOffDates = restoredOneOff,
            upcomingDates = restoredUpcoming,
            endsOn = endsOn?.takeIf { runCatching { LocalDate.parse(it) >= LocalDate.parse(start) }.getOrDefault(false) },
        )
    }
    /** Keep upcoming picks while the past calendar temporarily owns `dates`. */
    fun switched(toPast: Boolean, today: LocalDate = LocalDate.now()): PlanDraft {
        if (past == toPast) return refreshed(today)
        return if (toPast) {
            val remembered = if (intervalWeeks > 0) oneOffDates.ifEmpty { dates } else dates
            copy(
                past = true,
                date = today.minusDays(1).toString(),
                dates = setOf(today.minusDays(1).toString()),
                upcomingDates = remembered,
                intervalWeeks = 0,
                endsOn = null,
                oneOffDates = emptySet(),
            ).refreshed(today)
        } else {
            val restored = upcomingDates
            copy(
                past = false,
                date = restored.minOrNull() ?: today.plusDays(1).toString(),
                dates = restored,
                upcomingDates = emptySet(),
            ).refreshed(today)
        }
    }
    fun repeating(weeks: Int): PlanDraft {
        require(weeks in setOf(0, 1, 2))
        require(!past || weeks == 0) { "Past training cannot repeat." }
        val selected = dates
        return if (weeks == 0) copy(intervalWeeks = 0, endsOn = null, dates = oneOffDates.ifEmpty { selected }, oneOffDates = emptySet())
        else copy(intervalWeeks = weeks, dates = selected.minOrNull()?.let(::setOf).orEmpty(), oneOffDates = if (intervalWeeks == 0) selected else oneOffDates)
    }
    fun schedules(zone: ZoneId): Map<String, String> {
        if (frozenStarts.isNotEmpty()) return frozenStarts
        require(intervalWeeks in setOf(0, 1, 2) && (!past || intervalWeeks == 0)) { "Choose a valid repeat schedule." }
        if (intervalWeeks > 0) {
            require(dates.ifEmpty { setOf(date) }.size == 1) { "Pick one starting day for repeating training." }
            require(endsOn == null || LocalDate.parse(endsOn) >= LocalDate.parse(dates.firstOrNull() ?: date)) { "End date must follow the first training." }
        }
        val entries = dates.ifEmpty { setOf(date) }.sorted().map { it to LocalDateTime.of(LocalDate.parse(it), LocalTime.parse(time)) } +
            additional.map { it.id to LocalDateTime.of(LocalDate.parse(it.date), LocalTime.parse(it.time)) }
        val starts = entries.map { it.first to it.second.atZone(zone).toInstant().toString() }
        require(starts.map { it.second }.distinct().size == starts.size) { "Choose a different date or time for each session." }
        return starts.toMap()
    }
    fun frozen(zone: ZoneId) = copy(locked = true, frozenStarts = schedules(zone), frozenZone = zone.id)
}

object PlanTime {
    private val presets = listOf(LocalTime.of(6, 30), LocalTime.of(12, 15), LocalTime.of(18, 0), LocalTime.of(19, 30))
    fun allowed(value: String, latest: LocalTime?): Boolean = latest == null || runCatching { LocalTime.parse(value) <= latest }.getOrDefault(false)
    fun fit(value: String, latest: LocalTime): String {
        if (allowed(value, latest)) return value
        return presets.lastOrNull { it <= latest }?.toString()
            ?: latest.withMinute(latest.minute / 15 * 15).withSecond(0).withNano(0).toString()
    }
}
