package com.tienmai.matmonkey.model

import org.junit.Assert.*
import org.junit.Test
import kotlinx.serialization.json.*
import java.time.*

class MainParityTests {
    @Test fun sharingRequiresMediaOrWordsBeyondMentions() {
        assertFalse(ShareRule.canPublish(false, ""))
        assertFalse(ShareRule.canPublish(false, "  @tien   @sarah "))
        assertTrue(ShareRule.canPublish(false, "@tien great rounds"))
        assertTrue(ShareRule.canPublish(true, "@tien"))
    }
    private val me = jsonObject("id" to "me", "name" to "Mina", "monkey" to "happy.ink-900.clean")
    @Test fun retiringExtrasDoesNotDependOnOldDismissalPreferencesOrAccessoryChoices() {
        for (extras in listOf(null, "", "none.none.none", "earguards.none.none")) {
            val profile = if (extras == null) me else JsonObject(me + ("monkey_extras" to JsonPrimitive(extras)))
            for (oldAnswer in listOf(emptySet(), setOf("extras"), setOf("extras:v2"))) {
                assertEquals("widget", AnnouncementPolicy.next("me", "me", profile, oldAnswer + "stamps", true, false, false))
                assertNull(AnnouncementPolicy.next("me", "me", profile, oldAnswer + setOf("stamps", "widget"), true, false, false))
                assertNull(AnnouncementPolicy.next("me", "me", profile, oldAnswer + "stamps", false, false, false))
            }
        }
    }
    @Test fun newMembersMeetHabitsAfterWidgetsAndStillFinishWithStamps() {
        assertEquals("habits", AnnouncementPolicy.nextOnboardingStep("widget"))
        assertEquals("stamps", AnnouncementPolicy.nextOnboardingStep("habits"))
        assertNull(AnnouncementPolicy.nextOnboardingStep("stamps"))
    }
    @Test fun launchPlaceholderCannotReadOrConsumeAnnouncements() {
        assertNull(AnnouncementPolicy.next("me", null, me, emptySet(), true, false, false))
        assertNull(AnnouncementPolicy.next("me", "other", me, emptySet(), true, false, false))
        assertNull(AnnouncementPolicy.next("me", "me", null, emptySet(), true, false, false))
        assertNull(AnnouncementPolicy.next("me", "me", me, emptySet(), true, false, true))
    }
    @Test fun monkeyPrecedesWidgetAndUnknownWidgetMeansNoSheet() {
        val noMonkey = jsonObject("id" to "me", "name" to "Mina")
        assertEquals("monkey", AnnouncementPolicy.next("me", "me", noMonkey, setOf("stamps"), true, false, false))
        assertEquals("widget", AnnouncementPolicy.next("me", "me", me, setOf("stamps"), true, false, false))
        assertNull(AnnouncementPolicy.next("me", "me", me, setOf("stamps"), true, null, false))
        assertNull(AnnouncementPolicy.next("me", "me", me, setOf("stamps"), true, true, false))
        assertNull(AnnouncementPolicy.next("me", "me", me, setOf("stamps", "widget"), true, false, false))
    }
    @Test fun pastCalendarIncludesEarlierTodayAndOpensOnLastTwoWeeks() {
        val window = CalendarWindow(LocalDate.of(2026, 11, 8), true)
        assertEquals(LocalDate.of(2026, 10, 26), window.days.first())
        assertEquals(14, window.days.size)
        assertTrue(window.contains(LocalDate.of(2026, 11, 7)))
        assertTrue(window.contains(LocalDate.of(2026, 11, 8)))
        assertEquals(window, window.page(1000))
        assertEquals(DayOfWeek.MONDAY, window.days.first().dayOfWeek)
    }
    @Test fun planningBoundsSurviveLeapDayAndPagingAtBothEnds() {
        val window = CalendarWindow(LocalDate.of(2024, 2, 29), false)
        assertTrue(window.contains(LocalDate.of(2025, 2, 28)))
        assertFalse(window.contains(LocalDate.of(2025, 3, 1)))
        assertFalse(window.contains(LocalDate.of(2024, 2, 28)))
        assertEquals(window, window.page(-1000))
        val last = window.page(1000)
        assertEquals(last, last.page(1))
        assertEquals(DayOfWeek.MONDAY, last.days.first().dayOfWeek)
    }
    @Test fun monthExpansionAndCollapseKeepWindowInRange() {
        for (past in listOf(true, false)) {
            val home = CalendarWindow(LocalDate.of(2026, 1, 1), past)
            val month = home.expand()
            assertTrue(month.days.size in setOf(28, 35, 42))
            assertEquals(DayOfWeek.MONDAY, month.days.first().dayOfWeek)
            assertEquals(home.days, month.expand().days)
            val atEnd = month.page(if (past) -1000 else 1000)
            assertEquals(atEnd, atEnd.page(if (past) -1 else 1))
        }
    }
    @Test fun onlyConfirmedFuturePlansAppearInComingUp() {
        val now = Instant.parse("2026-11-08T10:00:00Z")
        fun session(id: String, start: String, host: String = "other", status: String = "planned") = jsonObject("id" to id, "starts_at" to start, "organizer" to host, "status" to status)
        val own = session("own", "2026-11-09T10:00:00Z", "me")
        val joined = session("joined", "2026-11-09T09:00:00Z")
        val invited = session("invited", "2026-11-09T08:00:00Z")
        val past = session("past", "2026-11-08T09:00:00Z", "me")
        val s = SocialSnapshot(sessions = listOf(own, joined, invited, past), activity_sessions = listOf(own), participants = listOf(jsonObject("session_id" to "joined", "user_id" to "me", "rsvp" to "going"), jsonObject("session_id" to "invited", "user_id" to "me", "rsvp" to "invited")))
        assertEquals(listOf("joined", "own"), s.upcoming("me", now).map { it.id })
    }
    @Test fun galleryPreservesSelectionOrderAndDoesNotShowOrphanUploads() {
        val s = SocialSnapshot(media = listOf(jsonObject("id" to "a"), jsonObject("id" to "b"), jsonObject("id" to "orphan")))
        assertEquals(listOf("b", "a"), s.gallery(jsonObject("media_ids" to listOf("b", "a", "missing")), true).map { it.id })
        assertEquals(listOf("a"), s.gallery(jsonObject("media_id" to "a"), true).map { it.id })
    }
    @Test fun emptyModernGalleryDoesNotFallBackToLegacyHostSlot() {
        val s = SocialSnapshot(media = listOf(jsonObject("id" to "old", "session_id" to "s", "owner" to "me", "session_photo" to true)))
        assertTrue(s.gallery(jsonObject("id" to "s", "organizer" to "me", "media_ids" to emptyList<String>())).isEmpty())
    }
    @Test fun emptyDaysReturnedByRpcNeverCountAsTraining() {
        val s = SocialSnapshot(training_days = listOf(jsonObject("day" to "2026-11-02", "quick_log_count" to 0, "sessions" to emptyList<String>()), jsonObject("day" to "2026-11-03", "quick_log_count" to 1)), quick_logs = listOf(jsonObject("id" to "log", "logged_on" to "2026-11-03")))
        assertEquals(setOf("2026-11-03"), s.trainedDays())
    }
    @Test fun completedFocusAndPrivateGoalReferenceSurviveEditingAndEncoding() {
        val focus = TrainingFocus(title = "Pass", goalID = "private-goal", isCompleted = true, children = listOf(TrainingFocus(title = "Underhook")))
        val encoded = SessionNoteCodec.encode("Keep it light", listOf(focus))
        val read = SessionNoteCodec.decode(encoded)
        assertEquals(focus, read.focus.single())
        assertTrue(FocusTree.update(read.focus, focus.id) { it.copy(title = "Pass slowly") }.single().isCompleted)
        assertFalse(wireJson.decodeFromString<TrainingFocus>("{\"id\":\"legacy\",\"title\":\"Pass\",\"children\":[]}").isCompleted)
    }
    @Test fun newSnapshotsDecodeCapabilitiesAndInvitationDetailsWithoutAccepting() {
        val s = wireJson.decodeFromString<SocialSnapshot>("""{"quick_logs":[],"session_media_available":true,"participant_photos_available":true,"invitation_previews":[{"id":"pending","note":"hello","participants":[]}],"decline_notes":[{"session_id":"pending","user_id":"guest","note":"Next one for sure."}],"sessions":[]} """)
        assertNotNull(s.quick_logs); assertTrue(s.session_media_available == true)
        assertTrue(s.sessions.isEmpty()); assertEquals("pending", s.invitation_previews!!.single().id)
        assertEquals("Next one for sure.", s.decline_notes.single().text("note"))
    }
    @Test fun mediaLimitCombinesPhotosAndMoviesAndRetainsLegacyJobs() {
        val paths = listOf("a.jpg", "b.mp4", "c.mov", "d.m4v", "e.jpg")
        assertTrue(SessionMedia.valid(paths)); assertFalse(SessionMedia.valid(paths + "f.jpg"))
        assertFalse(SessionMedia.valid(listOf("a.jpg", "a.jpg")))
        assertEquals(paths, SessionMedia.paths(SessionMedia.store(paths)))
        assertEquals(listOf("old.jpg"), SessionMedia.paths("old.jpg"))
        assertTrue(SessionMedia.paths(null).isEmpty()); assertEquals("video/quicktime", SessionMedia.contentType("C.MOV"))
    }
    @Test fun extrasRequireOneKnownAccessoryInEachSpot() {
        assertTrue(MonkeyExtras.valid("earguards.shades.mouthguard"))
        assertTrue(MonkeyExtras.valid("none.none.none"))
        assertFalse(MonkeyExtras.valid("headband.shades.goggles")); assertFalse(MonkeyExtras.valid("shades"))
    }
    @Test fun noteReferencesRemainBoundToTheirOwnNote() {
        val goal = LocalGoal(title = "Single leg", parts = listOf(GoalPart(title = "Setup", noteItems = listOf(GoalNote(text = "Head inside", links = listOf("https://example.com/setup")), GoalNote(text = "Finish", videos = listOf("finish.mp4"))))))
        val roundTrip = wireJson.decodeFromString<LocalGoal>(wireJson.encodeToString(LocalGoal.serializer(), goal))
        assertEquals(goal, roundTrip)
        assertTrue(roundTrip.parts.single().noteItems.first().videos.isEmpty())
        assertTrue(roundTrip.parts.single().noteItems.last().links.isEmpty())
    }
    @Test fun techniqueCountsUseLogOwnerDateAndRetainSavedNamesAfterListEdits() {
        val today = LocalDate.of(2026, 11, 8)
        val stored = PrivateTechniques(techniques = emptyList(), hitsByID = mapOf("a" to listOf(TechniqueHit("armbar", "Armbar", 3)), "b" to listOf(TechniqueHit("armbar", "Armbar", 2)), "future" to listOf(TechniqueHit("armbar", "Armbar", 99))))
        val logs = listOf(jsonObject("id" to "a", "logged_on" to "2026-11-03"), jsonObject("id" to "b", "logged_on" to "2026-10-30"), jsonObject("id" to "future", "logged_on" to "2026-11-09"))
        val trend = stored.trends(logs, today).single()
        assertEquals("Armbar", trend.name); assertEquals(3, trend.thisWeek.sum()); assertEquals(2, trend.lastWeek.sum())
        assertTrue(stored.trends(emptyList(), today).isEmpty())
    }
    @Test fun rhythmCountsStartedPlansButCompletedSessionsRequireAttendanceForThisOwner() {
        fun row(status: String, uid: String, attended: Boolean) = jsonObject("id" to status + uid, "status" to status, "starts_at" to "2026-11-03T12:00:00Z", "session_participants" to listOf(jsonObject("user_id" to uid, "rsvp" to "going", "attended" to attended)))
        val now = Instant.parse("2026-11-08T00:00:00Z")
        assertEquals(setOf("2026-11-03"), SocialSnapshot(rhythm_sessions = listOf(row("planned", "me", false))).trainedDays("me", ZoneId.of("UTC"), now))
        assertTrue(SocialSnapshot(rhythm_sessions = listOf(row("completed", "me", false), row("completed", "other", true))).trainedDays("me", ZoneId.of("UTC"), now).isEmpty())
    }

}
