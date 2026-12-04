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
            assertNull(s.copy(posts = listOf(jsonObject("session_id" to "training", "caption" to caption))).action())
        }
        assertNull(s.copy(shared_session_ids = listOf("training"), posts = emptyList()).action())
    }
    @Test fun checkedInGuestSharesTheirOwnPhotoEvenAfterHostPublishes() {
        val s = snapshot(host = "host").copy(shared_session_ids = listOf("training"))
        assertEquals(TrainingMemoryAction.ParticipantPhoto, s.action())
        val photo = jsonObject("session_id" to "training", "owner" to "me", "session_photo" to true, "state" to "ready")
        assertNull(s.copy(media = listOf(photo)).action())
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
}
