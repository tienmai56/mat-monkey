package com.tienmai.matmonkey.model

import org.junit.Assert.*
import org.junit.Test
import java.time.*

class NovemberParityTests {
    private fun person(id: String, name: String = id) = jsonObject("id" to id, "name" to name, "username" to "${id}_user", "gym" to "Academy")
    @Test fun stampsPrecedeAllOlderAnnouncementsWithoutConsumingThem() {
        val profile = person("me")
        assertEquals("stamps", AnnouncementPolicy.next("me", "me", profile, emptySet(), true, false, false))
        assertEquals("monkey", AnnouncementPolicy.next("me", "me", profile, setOf("stamps"), true, false, false))
        assertNull(AnnouncementPolicy.next("me", "another-account", profile, emptySet(), true, false, false))
    }
    @Test fun suggestionsUseContactsThenMutualCountThenGymWithoutDuplicates() {
        val s = SocialSnapshot(profiles = listOf(person("me"), person("one"), person("two"), person("three")), circle = listOf(jsonObject("id" to "two", "mutual" to listOf("a", "b")), jsonObject("id" to "one", "mutual" to listOf("a"))))
        val result = s.followSuggestions("me", listOf(person("one")), listOf(person("one"), person("three")))
        assertEquals(listOf("one", "two", "three"), result.map { it.person.id })
        assertEquals("In your contacts", result.first().reason)
        assertEquals("2 shared partners", result[1].reason)
        assertEquals("At Academy", result[2].reason)
    }
    @Test fun oneMutualPartnerUsesTheSameReasonCopyAsIOS() {
        val s = SocialSnapshot(
            profiles = listOf(person("me"), person("candidate"), person("partner", "Sarah Lee")),
            circle = listOf(jsonObject("id" to "candidate", "mutual" to listOf("partner"))),
        )
        assertEquals("Trains with Sarah", s.followSuggestions("me", emptyList(), emptyList()).single().reason)
    }
    @Test fun suggestionsExcludeSelfExistingPartnersAndBlankUsernames() {
        val s = SocialSnapshot(profiles = listOf(person("me")), friendships = listOf(jsonObject("a" to "me", "b" to "partner", "active" to true)), follows = listOf(jsonObject("follower" to "me", "followee" to "followed")))
        assertTrue(s.followSuggestions("me", listOf(person("me"), person("partner"), person("followed"), jsonObject("id" to "blank")), emptyList()).isEmpty())
        assertEquals("partner", s.followSuggestions("me", listOf(person("partner")), emptyList(), setOf("partner")).single().person.id)
    }
    @Test fun blankHomeGymHidesStaleGymMates() {
        assertTrue(SocialSnapshot(profiles = listOf(jsonObject("id" to "me", "gym" to "  "))).followSuggestions("me", emptyList(), listOf(person("other"))).isEmpty())
    }
    @Test fun discussionCountsUnicodeScalarsInsteadOfUtf16Units() {
        assertTrue(PhotoDiscussion.valid("😀".repeat(2000)))
        assertFalse(PhotoDiscussion.valid("😀".repeat(2001)))
        assertFalse(PhotoDiscussion.valid(" \n\t"))
        assertTrue(PhotoDiscussion.valid("", optional = true))
    }
    @Test fun contributionRequiresCapabilityElapsedActiveSessionAndConfirmedAttendance() {
        val now = Instant.parse("2026-11-09T12:00:00Z")
        val session = jsonObject("id" to "s", "organizer" to "host", "status" to "planned", "starts_at" to now.minusSeconds(3600).toString())
        val participant = jsonObject("session_id" to "s", "user_id" to "me", "rsvp" to "going", "attended" to true)
        val s = SocialSnapshot(participant_photos_available = true, participants = listOf(participant))
        assertTrue(PhotoDiscussion.canContribute(s, session, "me", now))
        assertFalse(PhotoDiscussion.canContribute(s.copy(participant_photos_available = null), session, "me", now))
        assertFalse(PhotoDiscussion.canContribute(s.copy(participants = listOf(jsonObject("session_id" to "s", "user_id" to "me", "rsvp" to "going"))), session, "me", now))
        assertFalse(PhotoDiscussion.canContribute(s, jsonObject("id" to "s", "organizer" to "host", "status" to "cancelled", "starts_at" to now.minusSeconds(3600).toString()), "me", now))
        assertFalse(PhotoDiscussion.canContribute(s, jsonObject("id" to "s", "organizer" to "host", "status" to "planned", "starts_at" to now.plusSeconds(1).toString()), "me", now))
    }
    @Test fun onlyAuthorAndHostSeeModerationControl() {
        val comment = jsonObject("author" to "writer")
        assertTrue(PhotoDiscussion.canDelete(comment, "host", "writer"))
        assertTrue(PhotoDiscussion.canDelete(comment, "host", "host"))
        assertFalse(PhotoDiscussion.canDelete(comment, "host", "outsider"))
    }
    @Test fun legacySnapshotNeverEnablesNewWrites() {
        val s = wireJson.decodeFromString<SocialSnapshot>("""{"participant_photos_available":true,"future_key":42}""")
        assertNull(s.session_photo_comments_available)
        assertNull(s.participant_photo_comments_available)
        assertTrue(s.photo_comments.isEmpty())
    }
    @Test fun nextWidgetKeepsOngoingSessionsAndExcludesInvitationsAndExpiredPlans() {
        val now = Instant.parse("2026-11-09T12:00:00Z")
        fun session(id: String, start: Instant, host: String = "me") = jsonObject("id" to id, "organizer" to host, "status" to "planned", "starts_at" to start.toString())
        val s = SocialSnapshot(sessions = listOf(session("expired", now.minusSeconds(7200)), session("live", now.minusSeconds(3600)), session("invite", now.minusSeconds(1200), "other"), session("later", now.plusSeconds(600))), participants = listOf(jsonObject("session_id" to "invite", "user_id" to "me", "rsvp" to "invited")))
        assertEquals("live", WidgetPolicy.next(s, "me", now)?.id)
        assertEquals("later", WidgetPolicy.next(s, "me", now.plusSeconds(3600))?.id)
    }
    @Test fun monthlyWidgetCountsSessionsOnceAndUsesLocalMonthBoundary() {
        val now = Instant.parse("2026-11-01T01:00:00Z")
        val row = jsonObject("id" to "session", "organizer" to "me", "starts_at" to "2026-10-31T23:00:00Z", "status" to "completed")
        val s = SocialSnapshot(quick_logs = listOf(jsonObject("id" to "log", "logged_on" to "2026-10-31")), sessions = listOf(row), rhythm_sessions = listOf(row))
        assertEquals(2, WidgetPolicy.monthlySessions(s, "me", now, ZoneId.of("America/Los_Angeles")))
        assertEquals(0, WidgetPolicy.monthlySessions(s, "me", now, ZoneOffset.UTC))
    }
    @Test fun rhythmWidgetCountsDistinctQuickLogDaysAndIgnoresSessions() {
        val now = Instant.parse("2026-11-16T12:00:00Z")
        val snapshot = SocialSnapshot(
            quick_logs = listOf(
                jsonObject("id" to "a", "logged_on" to "2026-11-02"),
                jsonObject("id" to "b", "logged_on" to "2026-11-02"),
                jsonObject("id" to "c", "logged_on" to "2026-11-15"),
                jsonObject("id" to "old", "logged_on" to "2026-10-31"),
            ),
            sessions = listOf(jsonObject("id" to "session", "organizer" to "me", "starts_at" to "2026-11-10T12:00:00Z", "status" to "completed")),
        )
        assertEquals(2, WidgetPolicy.monthlyTrainingDays(snapshot, now, ZoneOffset.UTC))
    }
}
