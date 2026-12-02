package com.tienmai.matmonkey.model

import org.junit.Assert.*
import org.junit.Test
import java.time.Instant
import java.time.YearMonth
import java.time.ZoneId

class MonthReviewTests {
    private val zone = ZoneId.of("America/Los_Angeles")

    @Test fun reviewAppearsForFirstTwoLocalDaysAndHandlesYearBoundary() {
        val first = MonthReviewPeriod.current(Instant.parse("2027-01-02T07:59:59Z"), zone)!!
        assertEquals("2026-12", first.key)
        assertEquals("December", first.monthName)
        assertNull(MonthReviewPeriod.current(Instant.parse("2027-01-03T08:00:00Z"), zone))
        assertNull(MonthReviewPeriod.current(Instant.parse("2027-01-01T07:59:59Z"), zone))
    }

    @Test fun reviewIsUnavailableWhenTheMemberJoinedInTheNewMonth() {
        val period = MonthReviewPeriod.month(YearMonth.of(2026, 12), zone)
        assertTrue(period.isAvailableTo(Instant.parse("2027-01-01T07:59:59Z")))
        assertFalse(period.isAvailableTo(Instant.parse("2027-01-01T08:00:00Z")))
        assertFalse(period.isAvailableTo(Instant.parse("2027-01-02T18:00:00Z")))
    }

    @Test fun reviewBuildsCountsPartnerTechniquesPhotosAndNewTopicInputs() {
        val period = MonthReviewPeriod.month(YearMonth.of(2026, 10), ZoneId.of("UTC"))
        val focus = SessionNoteCodec.encode("", listOf(TrainingFocus(title = "Half guard sweeps")))
        val hosted = jsonObject("id" to "hosted", "organizer" to "me", "starts_at" to "2026-10-05T18:00:00Z", "status" to "completed", "note" to focus, "media_ids" to listOf("photo"))
        val joined = jsonObject("id" to "joined", "organizer" to "partner", "starts_at" to "2026-10-20T18:00:00Z", "status" to "completed")
        val older = jsonObject("id" to "older", "organizer" to "me", "starts_at" to "2026-09-20T18:00:00Z", "status" to "completed")
        val logs = listOf(
            jsonObject("id" to "a", "logged_on" to "2026-10-05", "logged_at" to "2026-10-05T19:00:00Z"),
            jsonObject("id" to "b", "logged_on" to "2026-10-05", "logged_at" to "2026-10-05T20:00:00Z"),
            jsonObject("id" to "c", "logged_on" to "2026-10-20", "logged_at" to "2026-10-20T19:00:00Z"),
        )
        val snapshot = SocialSnapshot(
            profiles = listOf(jsonObject("id" to "me", "name" to "Tien Mai"), jsonObject("id" to "partner", "name" to "Lena Ortiz")),
            sessions = listOf(hosted, joined, older),
            participants = listOf(
                jsonObject("session_id" to "hosted", "user_id" to "partner", "rsvp" to "going"),
                jsonObject("session_id" to "joined", "user_id" to "me", "rsvp" to "going"),
            ),
            quick_logs = logs,
            media = listOf(jsonObject("id" to "photo", "object_key" to "me/photo.jpg")),
        )
        val techniques = PrivateTechniques(hitsByID = mapOf(
            "a" to listOf(TechniqueHit("armbar", "Armbar", 2)),
            "b" to listOf(TechniqueHit("armbar-new", "armbar", 3)),
            "c" to listOf(TechniqueHit("sweep", "Hip sweep", 1)),
        ))
        val created = period.start.plusSeconds(60).toEpochMilli()
        val goal = LocalGoal(id = "g$created", title = "Half guard", parts = listOf(GoalPart(title = "Underhook", noteItems = listOf(GoalNote(text = "Come up on the elbow")))))

        val review = MonthReview.make(period, snapshot, "me", techniques, listOf(goal))
        assertEquals(2, review.sessionCount)
        assertEquals(1, review.hostedCount)
        assertEquals(setOf(5, 20), review.loggedDays)
        assertEquals("Lena", review.partner?.name)
        assertEquals(2, review.partner?.sessions)
        assertEquals(MonthReviewTechnique("armbar", 5), review.topTechnique)
        assertEquals(listOf("me/photo.jpg"), review.photos)
        assertEquals("Half guard", review.topic)
        assertTrue(review.topicEntries.any { it.kind == MonthReviewTopicKind.Note && it.text == "Come up on the elbow" })
        assertTrue(review.topicEntries.any { it.kind == MonthReviewTopicKind.SessionGoal && it.text == "Half guard sweeps" })
    }

    @Test fun serviceNoneSuppressesLocalTopicGuessAndEntriesStayBounded() {
        val period = MonthReviewPeriod.month(YearMonth.of(2026, 10), ZoneId.of("UTC"))
        val goals = (0 until 50).map { index -> LocalGoal(id = "g${period.start.toEpochMilli() + index}", title = "Goal $index") }
        val snapshot = SocialSnapshot(profiles = listOf(jsonObject("id" to "me", "name" to "Tien")), quick_logs = emptyList())
        val review = MonthReview.make(period, snapshot, "me", PrivateTechniques(), goals, MonthReviewTopicAnswer.None)
        assertNull(review.topic)
        assertTrue(review.topicEntries.size <= MonthReviewTopicEntry.maxEntries)
    }

    @Test fun newGoalsCarryCreationTimeWhileLegacyIdsDoNot() {
        assertEquals(1_700_000_000_000L, LocalGoal(id = "g1700000000000").createdAt()?.toEpochMilli())
        assertNull(LocalGoal(id = "legacy-id").createdAt())
    }
}
