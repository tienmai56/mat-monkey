package com.tienmai.matmonkey.model

import org.junit.Assert.*
import org.junit.Test
import java.time.Instant
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

class TrainingMemoryTests {
    private val now = Instant.parse("2026-12-04T12:00:00Z")
    private fun snapshot(host: String = "me", status: String = "completed", attended: Boolean = true, rsvp: String = "going", start: Instant = now.minusSeconds(60)) = SocialSnapshot(
        sessions = listOf(jsonObject("id" to "training", "organizer" to host, "status" to status, "starts_at" to start.toString())),
        participants = listOf(jsonObject("session_id" to "training", "user_id" to "me", "rsvp" to rsvp, "attended" to attended)),
        participant_photos_available = true,
    )
    private fun SocialSnapshot.action() = trainingMemoryAction("training", "me", now)

    @Test fun completedHostCanShareSavedButUnpublishedMedia() {
        val s = snapshot().copy(media = listOf(jsonObject("session_id" to "training", "owner" to "me", "session_photo" to true, "state" to "ready")))
        assertEquals(TrainingMemoryAction.Publish, s.action())
        assertEquals("completed", s.session("training")!!.text("status"))
    }
    @Test fun publicationSurvivesPhotoNoteOnlyAndPaginatedFeed() {
        val s = snapshot()
        for (caption in listOf("", "Great rounds")) {
            assertEquals(TrainingMemoryAction.View, s.copy(posts = listOf(jsonObject("session_id" to "training", "caption" to caption))).action())
        }
        assertEquals(TrainingMemoryAction.View, s.copy(shared_session_ids = listOf("training"), posts = emptyList()).action())
    }
    @Test fun guestCanViewPublishedMemoryAndReopenUnpublishedContribution() {
        val s = snapshot(host = "host")
        assertEquals(TrainingMemoryAction.ParticipantPhoto, s.action())
        assertEquals(TrainingMemoryAction.View, s.copy(shared_session_ids = listOf("training")).action())
        val photo = jsonObject("session_id" to "training", "owner" to "me", "session_photo" to true, "state" to "ready")
        assertEquals(TrainingMemoryAction.ParticipantPhoto, s.copy(media = listOf(photo)).action())
        assertEquals(TrainingMemoryAction.ParticipantPhoto, s.copy(media = listOf(JsonObject(photo + ("owner" to JsonPrimitive("other"))))).action())
    }
    @Test fun guestsNeedAttendanceAcceptanceAndBackendSupport() {
        assertNull(snapshot(host = "host", attended = false).action())
        for (rsvp in listOf("invited", "declined")) assertNull(snapshot(host = "host", rsvp = rsvp).action())
        assertNull(snapshot(host = "host").copy(participant_photos_available = false).action())
        assertNull(snapshot(host = "host").copy(participant_photos_available = null).action())
    }
    @Test fun futureOpenCancelledAndMissingSessionsHaveNoMemoryAction() {
        assertNull(snapshot(status = "planned", attended = false).action())
        assertNull(snapshot(status = "planned", start = now.plusSeconds(60)).action())
        assertNull(snapshot(status = "cancelled").action())
        assertNull(SocialSnapshot().action())
    }

    private fun SocialSnapshot.withHabitTracking() = copy(
        private_reflections_available = true, bad_habits = emptyList(), private_reflections = emptyList(), bad_habit_check_ins = emptyList(),
    )
    @Test fun sharingAndHabitCheckInResolveIndependently() {
        val s = snapshot().withHabitTracking()
        assertTrue(s.canCheckInTraining("training", "me", now))
        val shared = s.copy(shared_session_ids = listOf("training"))
        assertEquals(TrainingMemoryAction.View, shared.action())
        assertTrue(shared.canCheckInTraining("training", "me", now))
        val checked = s.copy(
            private_reflections = listOf(jsonObject("id" to "reflection", "session_id" to "training")),
            bad_habit_check_ins = listOf(jsonObject("id" to "check", "session_id" to "training", "habit_id" to "habit", "outcome" to "caught_myself")),
        )
        assertTrue(checked.canCheckInTraining("training", "me", now))
        assertTrue(checked.reflection("training")!!.checkIns.isNotEmpty())
        assertTrue(checked.copy(shared_session_ids = listOf("training")).canCheckInTraining("training", "me", now))
        assertEquals(TrainingMemoryAction.View, checked.copy(shared_session_ids = listOf("training")).action())
        assertEquals(TrainingMemoryAction.Publish, checked.action())
    }
    @Test fun noteOnlyAndLegacyUntrackedEntriesStillNeedHabitCheckIn() {
        val s = snapshot().withHabitTracking().copy(private_reflections = listOf(jsonObject("session_id" to "training", "note" to "Private note")))
        assertTrue(s.canCheckInTraining("training", "me", now))
        val untracked = s.copy(bad_habit_check_ins = listOf(jsonObject("session_id" to "training", "habit_id" to "habit", "outcome" to "didnt_come_up")))
        assertTrue(untracked.canCheckInTraining("training", "me", now))
    }
    @Test fun habitCheckInRequiresCurrentAttendanceAndFeatureSupport() {
        assertFalse(snapshot().canCheckInTraining("training", "me", now))
        assertFalse(snapshot(attended = false).withHabitTracking().canCheckInTraining("training", "me", now))
        assertFalse(snapshot(rsvp = "invited").withHabitTracking().canCheckInTraining("training", "me", now))
        assertFalse(snapshot(status = "planned", start = now.plusSeconds(60)).withHabitTracking().canCheckInTraining("training", "me", now))
    }
    @Test fun retirementAt72HoursOnlyHidesCardsAndPreservesRhythm() {
        val s = snapshot(start = now.minusSeconds(3 * 86_400L)).withHabitTracking()
        assertTrue(s.isRetiredTrainingCard("training", now))
        assertFalse(s.isRetiredTrainingCard("training", now.minusSeconds(1)))
        assertNotNull(s.session("training"))
        assertEquals(1, s.sessions.size)
        assertFalse(s.copy(shared_session_ids = listOf("training")).isRetiredTrainingCard("training", now))
        val tracked = s.copy(
            private_reflections = listOf(jsonObject("session_id" to "training")),
            bad_habit_check_ins = listOf(jsonObject("session_id" to "training", "habit_id" to "habit", "outcome" to "did_again")),
        )
        assertFalse(tracked.isRetiredTrainingCard("training", now))
        assertTrue(s.copy(private_reflections = listOf(jsonObject("session_id" to "training", "note" to "Note only"))).isRetiredTrainingCard("training", now))
        val rhythm = s.copy(rhythm_sessions = listOf(JsonObject(s.sessions.single() + ("session_participants" to kotlinx.serialization.json.JsonArray(s.participants)))))
        assertTrue(rhythm.isRetiredTrainingCard("training", now))
        assertTrue(rhythm.trainedDays("me", java.time.ZoneOffset.UTC, now).isNotEmpty())
    }
}
