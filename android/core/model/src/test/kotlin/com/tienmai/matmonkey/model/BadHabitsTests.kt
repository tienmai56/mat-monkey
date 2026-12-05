package com.tienmai.matmonkey.model

import kotlinx.serialization.json.JsonObject
import org.junit.Assert.*
import org.junit.Test
import java.time.Instant
import java.time.ZoneId

class BadHabitsTests {
    private val owner = "00000000-0000-0000-0000-000000000001"
    private val habitID = "00000000-0000-0000-0000-000000000002"
    private val sessionID = "00000000-0000-0000-0000-000000000003"
    private val logID = "00000000-0000-0000-0000-000000000004"

    private fun snapshot(
        habits: List<JsonObject>? = listOf(jsonObject("id" to habitID, "title" to "Drop my hands", "created_at" to "2026-12-01T00:00:00Z")),
        reflections: List<JsonObject>? = emptyList(),
        checks: List<JsonObject>? = emptyList(),
        quickChecks: List<JsonObject>? = emptyList(),
    ) = SocialSnapshot(
        private_reflections_available = true,
        bad_habit_removal_available = true,
        bad_habits = habits,
        private_reflections = reflections,
        bad_habit_check_ins = checks,
        quick_log_habit_check_ins = quickChecks,
        sessions = listOf(jsonObject("id" to sessionID, "title" to "Open mat", "starts_at" to "2026-12-02T18:00:00Z", "status" to "completed")),
        participants = listOf(jsonObject("session_id" to sessionID, "user_id" to owner, "rsvp" to "going", "attended" to true)),
        quick_logs = listOf(jsonObject("id" to logID, "user_id" to owner, "logged_on" to "2026-12-03", "logged_at" to "2026-12-03T20:00:00Z")),
    )

    @Test fun legacySnapshotKeepsFeatureDisabled() {
        assertFalse(SocialSnapshot(private_reflections_available = true).privateReflectionsAvailable)
        assertFalse(SocialSnapshot().quickLogHabitsAvailable)
    }

    @Test fun privateReflectionOmitsLegacyUntrackedOutcome() {
        val value = snapshot(
            reflections = listOf(jsonObject("id" to "r1", "session_id" to sessionID, "note" to "", "updated_at" to "2026-12-03T00:00:00Z")),
            checks = listOf(
                jsonObject("id" to "c1", "session_id" to sessionID, "habit_id" to habitID, "outcome" to "didnt_come_up", "created_at" to "2026-12-03T00:00:00Z"),
                jsonObject("id" to "c2", "session_id" to sessionID, "habit_id" to "other", "outcome" to "caught_myself", "created_at" to "2026-12-03T00:00:01Z"),
            ),
        )
        assertEquals(listOf(BadHabitOutcome.Corrected), value.reflection(sessionID)?.checkIns?.map { it.outcome })
    }

    @Test fun historyIncludesUntrackedSessionsAndExplicitQuickLogOutcome() {
        val value = snapshot(quickChecks = listOf(jsonObject(
            "quick_log_id" to logID, "session_id" to "", "habit_id" to habitID, "outcome" to "did_again",
        )))
        val habit = value.badHabits().single()
        val history = value.habitHistory(owner, habit, ZoneId.of("UTC"), Instant.parse("2026-12-04T00:00:00Z"))
        assertEquals(listOf(logID, sessionID), history.map { it.id })
        assertEquals(BadHabitOutcome.Repeated, history[0].outcome)
        assertEquals(BadHabitOutcome.Untracked, history[1].outcome)
    }

    @Test fun matchedQuickLogOutcomeMovesOntoSessionAndReflectionWins() {
        val value = snapshot(
            reflections = listOf(jsonObject("id" to "r1", "session_id" to sessionID, "note" to "", "updated_at" to "2026-12-03T00:00:00Z")),
            checks = listOf(jsonObject("id" to "c1", "session_id" to sessionID, "habit_id" to habitID, "outcome" to "caught_myself", "created_at" to "2026-12-03T00:00:00Z")),
            quickChecks = listOf(jsonObject("quick_log_id" to "", "session_id" to sessionID, "habit_id" to habitID, "outcome" to "did_again")),
        )
        val entry = value.habitHistory(owner, value.badHabits().single(), ZoneId.of("UTC"), Instant.parse("2026-12-04T00:00:00Z"))
            .first { it.id == sessionID }
        assertEquals(BadHabitOutcome.Corrected, entry.outcome)
        assertTrue(value.canReflect(owner, sessionID))
    }

    @Test fun embeddedAttendedParticipantCanUsePrivateReflection() {
        val value = snapshot().copy(
            participants = emptyList(),
            sessions = listOf(jsonObject(
                "id" to sessionID,
                "title" to "Open mat",
                "starts_at" to "2026-12-02T18:00:00Z",
                "status" to "completed",
                "session_participants" to listOf(jsonObject(
                    "user_id" to owner,
                    "rsvp" to "going",
                    "attended" to true,
                )),
            )),
        )
        assertTrue(value.canReflect(owner, sessionID))
        assertEquals(BadHabitOutcome.Untracked, value.habitHistory(
            owner,
            value.badHabits().single(),
            ZoneId.of("UTC"),
            Instant.parse("2026-12-04T00:00:00Z"),
        ).first { it.id == sessionID }.outcome)
    }
}
