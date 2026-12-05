package com.tienmai.matmonkey.model

import org.junit.Assert.*
import org.junit.Test
import java.time.*
import kotlinx.serialization.json.*

class RecentParityTests {
    @Test fun editingSessionFocusPreservesVersionNoteAndExistingGoalLinksAcrossRetry() {
        val linked = TrainingFocus(title = "Guard", goalID = "local-goal", children = listOf(TrainingFocus(title = "Frames")), isCompleted = true)
        val row = jsonObject("id" to "s", "version" to 4, "note" to SessionNoteCodec.encode("Bring a gi", listOf(linked)))
        val original = SessionFocusDraft.from(row)
        val draft = original.copy(items = original.items + TrainingFocus(title = "  Footwork ") + TrainingFocus())
        val restored = wireJson.decodeFromString<SessionFocusDraft>(wireJson.encodeToString(SessionFocusDraft.serializer(), draft))
        val payload = restored.payload("s")
        assertEquals(draft.intent, restored.intent)
        assertEquals(setOf("session_id", "version", "note"), payload.keys)
        assertEquals(4, payload.number("version"))
        val content = SessionNoteCodec.decode(payload.text("note"))
        assertEquals("Bring a gi", content.note)
        assertEquals(listOf(linked, draft.items[1].copy(title = "Footwork")), content.focus)
        assertEquals("Bring a gi", draft.copy(items = emptyList()).payload("s").text("note"))
        assertTrue(runCatching { draft.copy(items = listOf(TrainingFocus(children = listOf(linked)))).payload("s") }.isFailure)
    }

    @Test fun calendarExportsOnlyMyFutureUnattendedPlans() {
        val now = Instant.parse("2026-12-02T12:00:00Z")
        fun session(id: String, host: String, delta: Long) = jsonObject("id" to id, "organizer" to host,
            "title" to "Open mat", "venue" to "Academy", "starts_at" to now.plusSeconds(delta).toString(), "status" to "planned")
        fun participant(id: String, rsvp: String, attended: Boolean = false) =
            jsonObject("session_id" to id, "user_id" to "me", "rsvp" to rsvp, "attended" to attended)
        val plan = session("joined", "host", 100)
        val data = SocialSnapshot(sessions = listOf(plan, session("invited", "host", 200), session("done", "me", 300),
            session("elapsed", "me", -60), session("solo", "me", 400)), activity_sessions = listOf(plan),
            profiles = listOf(jsonObject("id" to "host", "name" to "Alex Lee")),
            participants = listOf(participant("joined", "going"), participant("invited", "invited"), participant("done", "going", true)))
        val events = data.accountCalendarEvents("me", now)
        assertEquals(listOf("joined", "solo"), events.map { it.session })
        assertEquals("BJJ · Open mat", events.first().title)
        assertEquals("Academy", events.first().venue)
        assertTrue(events.first().notes.contains("Training with Alex"))
        assertTrue(events.last().notes.contains("Solo training"))
    }
    @Test fun repeatedUndoWalksBackwardAndExpiresFromLastAddition() {
        val undo = QuickLogUndoWindow()
        undo.added("a", 0); undo.added("b", 2000)
        assertEquals("b", undo.latest(3001))
        assertEquals("a", undo.removed("b", 3002))
        assertEquals("a", undo.latest(4999))
        assertNull(undo.latest(5000))
        assertNull(undo.removed("a", 5001))
    }
    @Test fun dismissingUndoNeverRevivesEarlierLogs() {
        val undo = QuickLogUndoWindow(); undo.added("a", 0); undo.clear()
        assertNull(undo.latest(1)); undo.added("b", 2)
        assertNull(undo.removed("b", 3))
    }
    @Test fun recurringTrainingRestoresMultiSelectAndKeepsOnlyOneStart() {
        val dates = setOf("2026-11-12", "2026-11-14")
        val draft = PlanDraft(dates = dates).repeating(1)
        assertEquals(setOf("2026-11-12"), draft.dates)
        assertEquals(dates, draft.repeating(2).repeating(0).dates)
        assertEquals(1, draft.schedules(ZoneId.of("UTC")).size)
    }
    @Test fun staleCreationDraftRebasesBeforeTheCalendarCanRejectSubmission() {
        val today = LocalDate.of(2026, 11, 23)
        val upcoming = PlanDraft(date = "2026-11-19", dates = setOf("2026-11-19")).refreshed(today)
        assertTrue(upcoming.dates.isEmpty())
        assertEquals("2026-11-24", upcoming.date)
        assertTrue(upcoming.dates.all { CalendarWindow(today, false).contains(LocalDate.parse(it)) })
        val past = PlanDraft(date = "2026-11-25", dates = setOf("2026-11-25"), past = true).refreshed(today)
        assertEquals(setOf("2026-11-22"), past.dates)
        val retry = PlanDraft(date = "2026-11-19", dates = setOf("2026-11-19"), locked = true)
        assertEquals(retry, retry.refreshed(today))
    }
    @Test fun newPlansRequireAnExplicitUpcomingDayAndUseIosTimeDefaults() {
        val today = LocalDate.of(2026, 11, 23)
        val upcoming = PlanDraft().refreshed(today)
        assertTrue(upcoming.dates.isEmpty())
        assertEquals("10:00", upcoming.time)
        val past = PlanDraft(past = true, time = "18:00").refreshed(today)
        assertEquals(setOf("2026-11-22"), past.dates)
        assertEquals("18:00", past.time)
    }
    @Test fun switchingToPastAndBackKeepsUpcomingMultiSelect() {
        val today = LocalDate.of(2026, 11, 23)
        val dates = setOf("2026-11-25", "2026-12-02")
        val past = PlanDraft(dates = dates).switched(true, today)
        assertEquals(setOf("2026-11-22"), past.dates)
        assertEquals(dates, past.upcomingDates)
        assertEquals(dates, past.switched(false, today).dates)
    }
    @Test fun pastTodayTimeFitsToLatestPresetOrQuarterHour() {
        assertFalse(PlanTime.allowed("18:00", LocalTime.of(17, 45)))
        assertEquals("12:15", PlanTime.fit("18:00", LocalTime.of(17, 45)))
        assertEquals("06:15", PlanTime.fit("10:00", LocalTime.of(6, 20)))
    }
    @Test fun goalSaveNormalizesLinksDropsBlankDraftsAndPreservesOrdering() {
        val old = LocalGoal(id = "old", title = "Old")
        val edited = old.copy(title = "Edited")
        val normalized = LocalGoal(
            id = "new",
            title = "  Half guard  ",
            parts = listOf(
                GoalPart(title = "", noteItems = listOf(GoalNote())),
                GoalPart(title = "", noteItems = listOf(GoalNote(text = "  Underhook  ", links = listOf("youtube.com/watch?v=1")))),
            ),
        ).normalizedForSave()!!
        assertEquals("Half guard", normalized.title)
        assertEquals("Unnamed part", normalized.parts.single().title.ifBlank { "Unnamed part" })
        assertEquals("Underhook", normalized.parts.single().noteItems.single().text)
        assertEquals(listOf("https://youtube.com/watch?v=1"), normalized.parts.single().noteItems.single().links)
        assertEquals(listOf("new", "old"), upsertGoal(listOf(old), normalized).map { it.id })
        assertEquals(listOf("old"), upsertGoal(listOf(old), edited).map { it.id })
    }
    @Test fun goalStoreRoundTripsSessionLinksAndFindsTheNextPlannedSession() {
        val goal = LocalGoal(id = "guard", title = "Guard retention")
        val store = LocalGoalStore(listOf(goal), mapOf("later" to goal.id))
        assertEquals(store, wireJson.decodeFromString<LocalGoalStore>(wireJson.encodeToString(LocalGoalStore.serializer(), store)))
        val snapshot = SocialSnapshot(sessions = listOf(
            jsonObject("id" to "soon", "organizer" to "me", "status" to "planned", "starts_at" to "2026-12-01T10:00:00Z"),
            jsonObject("id" to "later", "organizer" to "me", "status" to "planned", "starts_at" to "2026-12-02T10:00:00Z"),
        ))
        assertEquals("later", snapshot.nextSessionForGoal("me", goal.id, store.sessionGoals, Instant.parse("2026-11-27T00:00:00Z"))?.id)
    }
    @Test fun recurringInvitationsRenderOnceAndKeepTheEarliestOccurrence() {
        val sessions = listOf(
            jsonObject("id" to "first", "organizer" to "host", "status" to "planned", "series_id" to "weekly", "starts_at" to "2099-01-01T18:00:00Z"),
            jsonObject("id" to "second", "organizer" to "host", "status" to "planned", "series_id" to "weekly", "starts_at" to "2099-01-08T18:00:00Z"),
            jsonObject("id" to "one-off", "organizer" to "host", "status" to "planned", "starts_at" to "2099-01-02T18:00:00Z"),
        )
        val snapshot = SocialSnapshot(sessions = sessions, training_invitations = listOf(
            jsonObject("id" to "second", "organizer" to "host"), jsonObject("id" to "first", "organizer" to "host"), jsonObject("id" to "one-off", "organizer" to "host")),
            participants = sessions.map { jsonObject("session_id" to it.id, "user_id" to "me", "rsvp" to "invited") })
        assertEquals(listOf("first", "one-off"), snapshot.pendingInvitations("me").map { it.id })
        assertEquals("weekly", snapshot.pendingInvitations("me").first().text("series_id"))
    }
    @Test fun acceptingAnyOccurrenceHidesStaleRecurringInvitationCards() {
        val sessions = listOf(
            jsonObject("id" to "first", "organizer" to "host", "status" to "planned", "series_id" to "weekly", "starts_at" to "2099-01-01T18:00:00Z"),
            jsonObject("id" to "second", "organizer" to "host", "status" to "planned", "series_id" to "weekly", "starts_at" to "2099-01-08T18:00:00Z"),
        )
        val snapshot = SocialSnapshot(sessions = sessions, training_invitations = listOf(jsonObject("id" to "first", "organizer" to "host")),
            participants = listOf(jsonObject("session_id" to "first", "user_id" to "me", "rsvp" to "going")))
        assertTrue(snapshot.pendingInvitations("me").isEmpty())
    }
    @Test fun serverQuickLogDetailsAreAuthoritativeIncludingEmptyValues() {
        val unavailable = SocialSnapshot(quick_log_techniques = emptyList())
        assertNull(unavailable.serverTechniques())
        val snapshot = SocialSnapshot(quick_log_details_available = true,
            quick_log_techniques = listOf(jsonObject("id" to "armbar", "name" to "Armbar"), jsonObject("id" to "", "name" to "Ignored")),
            quick_logs = listOf(
                jsonObject("id" to "LOG-A", "hits" to listOf(jsonObject("id" to "armbar", "name" to "Armbar", "count" to 2))),
                jsonObject("id" to "LOG-B", "hits" to emptyList<JsonObject>())))
        val details = snapshot.serverTechniques()!!
        assertEquals(listOf(QuickTechnique("armbar", "Armbar")), details.techniques)
        assertEquals(listOf(TechniqueHit("armbar", "Armbar", 2)), details.hitsByID["log-a"])
        assertNull(details.hitsByID["log-b"])
    }
    @Test fun repeatRejectsPastMultiStartAndEndBeforeStart() {
        assertTrue(runCatching { PlanDraft(past = true).repeating(1) }.isFailure)
        assertTrue(runCatching { PlanDraft(intervalWeeks = 1, dates = setOf("2026-11-12", "2026-11-13")).schedules(ZoneId.of("UTC")) }.isFailure)
        assertTrue(runCatching { PlanDraft(intervalWeeks = 2, dates = setOf("2026-11-12"), endsOn = "2026-11-11").schedules(ZoneId.of("UTC")) }.isFailure)
    }
    @Test fun recurringRetryRetainsRuleIntentZoneAndFirstInstant() {
        val draft = PlanDraft(dates = setOf("2027-03-07"), time = "18:00").repeating(1).frozen(ZoneId.of("America/Los_Angeles"))
        val restored = wireJson.decodeFromString<PlanDraft>(wireJson.encodeToString(PlanDraft.serializer(), draft))
        assertEquals(draft, restored)
        assertEquals(draft.frozenStarts, restored.schedules(ZoneId.of("Asia/Tokyo")))
    }
    @Test fun oneOffOpenMatChecksTimeInVenueZoneAndUsesTwoHourWindow() {
        val now = Instant.parse("2026-11-11T06:00:00Z")
        val draft = OpenMatDraft(venue = "Academy", city = "SF", repeats = false, date = "2026-11-10", time = "23:30", timezone = "America/Los_Angeles")
        assertNull(draft.problem(now)); assertEquals(1440, draft.payload().number("ends_minute"))
        assertEquals(2, draft.payload().number("weekday"))
        assertEquals("2026-11-10", draft.payload().text("occurs_on"))
        assertNotNull(draft.copy(time = "21:00").problem(now))
    }
    @Test fun openMatSubmissionValidatesCityAmenitiesAndUnicodeNotes() {
        val draft = OpenMatDraft(venue = " Academy ", city = " SF ", amenities = setOf("parking"), note = "😀".repeat(1000))
        assertNull(draft.problem()); assertEquals("Academy", draft.payload().text("title"))
        assertEquals("Add the gym.", OpenMatDraft().problem())
        assertEquals("Pick your gym from the suggestions so we can put it on the map.", draft.copy(city = "").problem())
        assertNotNull(draft.copy(amenities = setOf("sauna")).problem())
        assertNotNull(draft.copy(note = "😀".repeat(1001)).problem())
    }
    @Test fun newOpenMatStartsOnTheNextSaturdayLikeIOS() {
        assertEquals("2026-11-14", nextOpenMatSaturday(LocalDate.of(2026, 11, 10)))
        assertEquals("2026-11-14", nextOpenMatSaturday(LocalDate.of(2026, 11, 14)))
        assertEquals(6, LocalDate.parse(nextOpenMatSaturday(LocalDate.of(2026, 11, 15))).dayOfWeek.value)
    }
    @Test fun editOpenMatPreservesIdentityTimezoneAndOneOffDate() {
        val row = jsonObject("id" to "m", "venue" to "Academy", "city" to "SF", "weekday" to 2, "starts_minute" to 660,
            "occurs_on" to "2026-12-01", "timezone" to "America/Los_Angeles", "style" to "both", "amenities" to listOf("parking"))
        val draft = OpenMatDraft.from(row)
        assertFalse(draft.repeats); assertEquals("m", draft.payload().text("id")); assertEquals("11:00", draft.time)
        assertEquals(listOf("parking"), draft.payload().strings("amenities"))
    }
    @Test fun boardAllowsFutureFieldsAndMissingOptionalPeople() {
        val board = wireJson.decodeFromString<OpenMatBoard>("""{"admin":true,"mine":[],"live":[{"id":"m","venue":"Academy"}],"review":[],"alerts":true}""")
        assertEquals("Academy", board.mat("m")?.text("venue")); assertNull(board.mat("missing"))
        assertEquals(emptyList<String>(), board.live.single().strings("going_ids"))
    }
    @Test fun joinedOpenCrewSessionsMoveToComingUpAndDeduplicate() {
        val now = Instant.parse("2026-11-11T00:00:00Z")
        fun session(id: String, start: String = "2026-11-12T18:00:00Z") = jsonObject("id" to id, "organizer" to "friend", "join_mode" to "link", "status" to "planned", "starts_at" to start)
        val joined = session("joined"); val open = session("open")
        val snapshot = SocialSnapshot(sessions = listOf(joined), activity_sessions = listOf(open, joined, open, session("old", "2026-11-10T00:00:00Z")),
            participants = listOf(jsonObject("session_id" to "joined", "user_id" to "me", "rsvp" to "going")))
        assertEquals(listOf("joined"), snapshot.upcoming("me", now).map { it.id })
        assertEquals(listOf("open"), snapshot.openCrewSessions("me", now).map { it.id })
    }
    @Test fun monthlyTrendsUseCivilMonthLengthsAndExcludeFutureAndDeletedLogs() {
        val stored = PrivateTechniques(hitsByID = mapOf("a" to listOf(TechniqueHit("armbar", "Armbar", 2)), "b" to listOf(TechniqueHit("armbar", "Armbar", 3)), "future" to listOf(TechniqueHit("armbar", "Armbar", 99)), "deleted" to listOf(TechniqueHit("armbar", "Armbar", 100))))
        val logs = listOf(jsonObject("id" to "a", "logged_on" to "2024-02-29"), jsonObject("id" to "b", "logged_on" to "2024-03-01"), jsonObject("id" to "future", "logged_on" to "2024-03-03"))
        val trend = stored.periodTrends(logs, LocalDate.of(2024, 3, 2), true).single()
        assertEquals(31, trend.current.size); assertEquals(29, trend.previous.size)
        assertEquals(3, trend.current.sum()); assertEquals(2, trend.previous.sum())
    }
    @Test fun emptyProfileStillHasCurrentMonthAndNoSelection() {
        val calendar = ProfileCalendar(LocalDate.of(2026, 11, 11), emptyList())
        assertEquals(YearMonth.of(2026, 11), calendar.firstMonth); assertNull(calendar.selected)
        assertEquals(calendar.month, calendar.page(-1).month)
    }
    @Test fun weeklyAndMonthlyChartsMergeRenamedIDsBySavedTechniqueName() {
        val stored = PrivateTechniques(hitsByID = mapOf("a" to listOf(TechniqueHit("old", " Armbar ", 2)), "b" to listOf(TechniqueHit("new", "armbar", 3))))
        val logs = listOf(jsonObject("id" to "a", "logged_on" to "2026-11-09"), jsonObject("id" to "b", "logged_on" to "2026-11-10"))
        for (monthly in listOf(false, true)) assertEquals(5, stored.periodTrends(logs, LocalDate.of(2026, 11, 11), monthly).single().current.sum())
    }

    @Test fun mondayPastCalendarIncludesEarlierTodayWithoutPaging() {
        val today = LocalDate.of(2026, 11, 9)
        val window = CalendarWindow(today, true)
        assertTrue(today in window.days)
        assertTrue(window.contains(today))
        assertEquals(DayOfWeek.MONDAY, window.days.first().dayOfWeek)
    }
    @Test fun oneOffOpenMatRejectsDatesBeyondServerHorizon() {
        val draft = OpenMatDraft(venue = "Academy", city = "SF", repeats = false, date = "2028-01-01", timezone = "UTC")
        assertNotNull(draft.problem(Instant.parse("2026-11-11T06:00:00Z")))
    }

    @Test fun cityPushesStayQuietInForegroundAndUseTheSameChannelAsBackground() {
        assertTrue(NotificationPolicy.quiet("open_mat_nearby"))
        assertTrue(NotificationPolicy.quiet("session_today"))
        assertEquals("session_reminders", NotificationPolicy.channel("open_mat_nearby"))
        assertEquals("invites", NotificationPolicy.channel("invite"))
        assertFalse(NotificationPolicy.quiet("open_mat_live"))
    }
    @Test fun recurringCancellationNotificationsRouteToTraining() {
        assertTrue("session_cancelled" in NotificationPolicy.trainingKinds)
        assertTrue("A decline opens the session", "declined" in NotificationPolicy.trainingKinds)
        assertFalse("open_mat_cancelled" in NotificationPolicy.trainingKinds)
        assertFalse("goal_update" in NotificationPolicy.trainingKinds)
    }

    @Test fun cityLookupPreservesEditsMadeAfterTheRequestStarted() {
        val current = OpenMatDraft(venue = "Academy", time = "19:30", note = "Updated note", amenities = setOf("parking"), repeats = false, date = "2026-12-01")
        val enriched = current.withResolvedCity("Academy", "San Francisco")
        assertEquals(current.copy(city = "San Francisco"), enriched)
        assertEquals(current.intent, enriched.intent)
    }
    @Test fun staleCityLookupCannotReplaceManualCityOrDifferentGym() {
        val current = OpenMatDraft(venue = "New gym", city = "Austin", note = "Keep this")
        assertEquals(current, current.withResolvedCity("Old gym", "San Francisco"))
        assertEquals(current, current.withResolvedCity("New gym", "San Francisco"))
        assertEquals(current.copy(city = ""), current.copy(city = "").withResolvedCity("Old gym", "San Francisco"))
    }

}
