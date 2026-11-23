package com.tienmai.matmonkey.model

import kotlinx.serialization.Serializable
import java.time.*
import java.util.UUID

@Serializable data class ExtraSessionTime(val id: String = UUID.randomUUID().toString(), val date: String, val time: String)
@Serializable data class PlanDraft(
    val intent: String = UUID.randomUUID().toString(), val title: String = "Jiu-Jitsu training", val gym: String = "", val note: String = "",
    val date: String = LocalDate.now().plusDays(1).toString(), val time: String = "18:00", val privacy: String = "friends",
    val invited: Set<String> = emptySet(), val focus: List<TrainingFocus> = emptyList(),
    val dates: Set<String> = emptySet(), val past: Boolean = false, val locked: Boolean = false, val created: Map<String, String> = emptyMap(),
    val additional: List<ExtraSessionTime> = emptyList(), val originalSaved: Boolean = false,
    val intervalWeeks: Int = 0, val endsOn: String? = null, val oneOffDates: Set<String> = emptySet(),
    val frozenStarts: Map<String, String> = emptyMap(), val frozenZone: String? = null, val editPayload: kotlinx.serialization.json.JsonObject? = null,
) {
    val submittedTitle get() = title.trim().ifBlank { "Jiu-Jitsu training" }
    /**
     * Rebase an unfinished creation draft when the civil day changed while it was
     * saved or open. Editing/locked retries keep their original dates; a new plan
     * drops only out-of-range picks and falls back to tomorrow (or yesterday).
     */
    fun refreshed(today: LocalDate = LocalDate.now()): PlanDraft {
        if (locked) return this
        val window = CalendarWindow(today, past)
        fun valid(values: Set<String>): Set<String> = values.mapNotNull { runCatching { LocalDate.parse(it) }.getOrNull() }
            .filter(window::contains).mapTo(linkedSetOf()) { it.toString() }
        val fallback = if (past) today.minusDays(1) else today.plusDays(1)
        val kept = valid(dates.ifEmpty { setOf(date) }).ifEmpty { setOf(fallback.toString()) }
        val normalized = if (intervalWeeks > 0) setOf(kept.min()) else kept
        val restoredOneOff = valid(oneOffDates)
        val start = normalized.min()
        return copy(
            date = start,
            dates = normalized,
            oneOffDates = restoredOneOff,
            endsOn = endsOn?.takeIf { runCatching { LocalDate.parse(it) >= LocalDate.parse(start) }.getOrDefault(false) },
        )
    }
    fun repeating(weeks: Int): PlanDraft {
        require(weeks in setOf(0, 1, 2))
        require(!past || weeks == 0) { "Past training cannot repeat." }
        val selected = dates.ifEmpty { setOf(date) }
        return if (weeks == 0) copy(intervalWeeks = 0, endsOn = null, dates = oneOffDates.ifEmpty { selected }, oneOffDates = emptySet())
        else copy(intervalWeeks = weeks, dates = setOf(selected.min()), oneOffDates = if (intervalWeeks == 0) selected else oneOffDates)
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
