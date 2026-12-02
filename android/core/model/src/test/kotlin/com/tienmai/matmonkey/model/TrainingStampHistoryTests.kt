package com.tienmai.matmonkey.model

import org.junit.Assert.*
import org.junit.Test
import java.time.*

class TrainingStampHistoryTests {
    private val now = Instant.parse("2026-12-02T20:00:00Z")
    private val zone = ZoneId.of("America/Los_Angeles")
    private fun log(id: String, day: String, owner: String = "me") = jsonObject("id" to id, "user_id" to owner, "logged_on" to day, "logged_at" to now.toString())

    @Test fun backdatedAndRepeatedLogsStampSelectedDayAndRemainPrivate() {
        val snapshot = SocialSnapshot(quick_logs = listOf(log("one", "2026-11-30"), log("two", "2026-11-30"), log("other", "2026-12-01", "other"), log("bad", "invalid"), log("future", "2026-12-03")))
        val history = snapshot.trainingStampHistory("me", zone, now)
        assertEquals(setOf("one", "two"), history.map { it.quickLogID }.toSet())
        assertEquals(setOf(LocalDate.parse("2026-11-30")), history.map { it.day }.toSet())
        assertEquals(2, ProfileCalendar(LocalDate.parse("2026-12-02"), history, YearMonth.of(2026, 11)).byDay.values.single().size)
        assertTrue(snapshot.profileHistory("other", zone).isEmpty())
        assertTrue(snapshot.copy(quick_logs = emptyList()).trainingStampHistory("me", zone, now).isEmpty())
    }

    @Test fun confirmedSessionUsesMemoryOnceAndUnsharedSessionOpensTraining() {
        fun session(id: String) = jsonObject("id" to id, "status" to "planned", "title" to "Roll", "starts_at" to "2026-12-01T18:00:00Z")
        fun participant(id: String, attended: Boolean) = jsonObject("session_id" to id, "user_id" to "me", "rsvp" to "going", "attended" to attended)
        val snapshot = SocialSnapshot(
            sessions = listOf(session("shared"), session("private"), session("unconfirmed")),
            rhythm_sessions = listOf(session("shared")),
            participants = listOf(participant("shared", true), participant("private", true), participant("unconfirmed", false)),
            posts = listOf(jsonObject("id" to "memory", "session_id" to "shared", "author" to "me", "occurred_at" to "2026-12-01T18:00:00Z")),
            quick_logs = listOf(log("separate", "2026-12-01")),
        )
        val history = snapshot.trainingStampHistory("me", zone, now)
        assertEquals(3, history.size)
        assertEquals(1, history.count { it.post.id == "memory" })
        assertEquals("private", history.single { it.unsharedSessionID != null }.unsharedSessionID)
        assertEquals("separate", history.single { it.quickLogID != null }.quickLogID)
    }
}
