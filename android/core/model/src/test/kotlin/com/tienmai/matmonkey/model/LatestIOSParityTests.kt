package com.tienmai.matmonkey.model

import org.junit.Assert.*
import org.junit.Test
import java.time.*

class LatestIOSParityTests {
    private val today = LocalDate.of(2026, 11, 8)
    @Test fun editingRevealsSavedPastAndFarFutureDates() {
        listOf(today.minusYears(3), today.plusYears(3), today.plusMonths(8)).forEach { date ->
            val window = CalendarWindow(today, false, editingDate = date)
            assertTrue(date in window.days)
            assertTrue(window.contains(date))
            assertTrue(window.contains(today.minusDays(1)))
            assertTrue(window.contains(today.plusDays(1)))
        }
    }
    @Test fun midnightPreservesEditingCivilDateAndWindow() {
        val day = today.minusYears(2)
        val window = CalendarWindow(today, false, editingDate = day)
        assertTrue(day in window.copy(today = today.plusDays(1)).days)
        assertTrue(window.copy(today = today.plusDays(1)).contains(day))
    }
    @Test fun defaultTitleAndLegacyDraftRemainCompatible() {
        val legacy = wireJson.decodeFromString<PlanDraft>("""{"intent":"old","title":"","date":"2026-11-09","time":"18:00","created":{"2026-11-09":"saved"}}""")
        assertEquals("Jiu-Jitsu training", legacy.submittedTitle)
        assertEquals("saved", legacy.created["2026-11-09"])
        assertTrue(legacy.additional.isEmpty())
        assertFalse(legacy.originalSaved)
    }
    @Test fun additionalSessionsRejectDuplicateInstants() {
        val draft = PlanDraft(date = "2026-11-09", time = "18:00", additional = listOf(ExtraSessionTime("extra", "2026-11-09", "18:00")))
        assertThrows(IllegalArgumentException::class.java) { draft.schedules(ZoneOffset.UTC) }
    }
    @Test fun distinctTimesOnOneDateBecomeIndependentSessions() {
        val draft = PlanDraft(date = "2026-11-09", time = "18:00", additional = listOf(ExtraSessionTime("extra", "2026-11-09", "19:00")))
        assertEquals(setOf("2026-11-09T18:00:00Z", "2026-11-09T19:00:00Z"), draft.schedules(ZoneOffset.UTC).values.toSet())
    }
    @Test fun partialSaveRoundTripKeepsIntentReceiptsAndTimezone() {
        val draft = PlanDraft(date = "2026-11-09", time = "18:00", additional = listOf(ExtraSessionTime("extra", "2026-11-09", "19:00")))
            .frozen(ZoneId.of("America/Los_Angeles")).copy(originalSaved = true, created = mapOf("extra" to "session"))
        val restored = wireJson.decodeFromString<PlanDraft>(wireJson.encodeToString(PlanDraft.serializer(), draft))
        assertEquals(draft.schedules(ZoneOffset.UTC), restored.schedules(ZoneId.of("Asia/Tokyo")))
        assertEquals(draft.intent, restored.intent)
        assertTrue(restored.originalSaved)
        assertEquals("session", restored.created["extra"])
    }
    @Test fun profileHistoryExcludesOtherPeopleAndPrivateLogs() {
        val s = SocialSnapshot(posts = listOf(post("mine", "2026-11-03", "me"), post("other", "2026-11-04", "friend")), quick_logs = listOf(jsonObject("logged_on" to "2026-11-05")))
        assertEquals(listOf("mine"), s.profileHistory("me", ZoneOffset.UTC).map { it.post.id })
    }
    @Test fun taggedParticipantGetsPublishedSessionInLocalTimezone() {
        val s = SocialSnapshot(posts = listOf(post("p", "2026-11-03", "host")), tags = listOf(jsonObject("post_id" to "p", "user_id" to "me")))
        assertEquals(LocalDate.of(2026, 11, 2), s.profileHistory("me", ZoneId.of("America/Los_Angeles")).single().day)
    }
    @Test fun calendarDefaultsToLatestTrainedDayAndResetsAfterPaging() {
        val history = listOf("2026-11-02", "2026-11-05", "2026-10-15").mapIndexed { i, d -> ProfileSession(post("$i", d), LocalDate.parse(d), emptyList()) }
        val calendar = ProfileCalendar(today, history)
        assertEquals(LocalDate.of(2026, 11, 5), calendar.selected)
        assertEquals(LocalDate.of(2026, 10, 15), calendar.copy(picked = LocalDate.of(2026, 11, 2)).page(-1).selected)
        assertEquals(YearMonth.of(2026, 10), calendar.page(-10).month)
        assertEquals(YearMonth.of(2026, 11), calendar.page(10).month)
    }
    @Test fun emptyCalendarMonthHasSupportiveCopy() {
        assertEquals("Fresh month. The mat's ready when you are.", ProfileCalendar(today, emptyList()).quip { "Sam" })
        assertEquals("Nothing logged in October. Rest counts too.", ProfileCalendar(today, emptyList(), YearMonth.of(2026, 10)).quip { "Sam" })
    }
    @Test fun calendarMultipleSessionsAndReturnAfterGapUseDayCopy() {
        val day = today.minusDays(2)
        val items = (1..2).map { ProfileSession(post("$it", day.toString()), day, emptyList()) }
        assertEquals("Double session day. Your legs will remember this one.", ProfileCalendar(today, items).quip { "Sam" })
        val gap = listOf(items.first(), ProfileSession(post("old", day.minusDays(18).toString()), day.minusDays(18), emptyList()))
        assertEquals("Back after 18 days. Good to see you back on the mat.", ProfileCalendar(today, gap).quip { "Sam" })
    }
    @Test fun videoCompressionPreservesPortraitAspectAndNeverUpscales() {
        val portrait = GoalVideoPolicy.attempts(2160, 3840, 60.0)
        assertEquals(1080, portrait[0].width); assertEquals(1920, portrait[0].height)
        assertEquals(720, portrait[1].width); assertEquals(1280, portrait[1].height)
        assertEquals(320, GoalVideoPolicy.attempts(320, 240, 60.0).first().width)
    }
    @Test fun videoCompressionBudgetFitsTargetAndRejectsInvalidMetadata() {
        val seconds = 600.0
        GoalVideoPolicy.attempts(1920, 1080, seconds).forEach { assertTrue((it.bitrate + 192_000) * seconds / 8 < GoalVideoPolicy.targetBytes) }
        listOf(Double.NaN, Double.POSITIVE_INFINITY, 0.0, -1.0).forEach { duration -> assertThrows(IllegalArgumentException::class.java) { GoalVideoPolicy.attempts(1920, 1080, duration) } }
        assertThrows(IllegalArgumentException::class.java) { GoalVideoPolicy.attempts(0, 1080, 10.0) }
    }
    @Test fun oversizedEmptyAndTruncatedExportsAreNeverSuccess() {
        assertTrue(GoalVideoPolicy.accepts(1000, 5000, 4990))
        assertFalse(GoalVideoPolicy.accepts(0, 5000, 5000))
        assertFalse(GoalVideoPolicy.accepts(SessionMedia.maxVideoBytes + 1, 5000, 5000))
        assertFalse(GoalVideoPolicy.accepts(1000, 5000, 4500))
    }
    private fun post(id: String, day: String, author: String = "me") = jsonObject("id" to id, "author" to author, "occurred_at" to "${day}T00:00:00Z")
}
