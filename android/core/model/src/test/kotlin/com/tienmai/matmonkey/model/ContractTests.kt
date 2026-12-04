package com.tienmai.matmonkey.model

import kotlinx.serialization.json.*
import org.junit.Assert.*
import org.junit.Test
import java.io.File
import java.time.Instant

class ContractTests {
    private fun vectors(name: String) = wireJson.parseToJsonElement(File(System.getProperty("contractDir"), "$name.json").readText()).jsonArray.map { it.jsonObject }
    @Test fun invitationLinksMatchSharedVectors() { vectors("invitation-links").forEach { row ->
        val parsed = InvitationLinks.parse(row.text("url"), "matmonkey.lovable.app")
        if (row["kind"] == JsonNull) assertNull(row.text("url"), parsed)
        else { assertEquals(row.text("url"), row.text("kind"), parsed?.kind); assertEquals(row.text("token"), parsed?.token) }
    } }
    @Test fun sessionSharingUsesMatMonkeyWhenAppLinksAreDisabled() {
        val token = "ab".repeat(32)
        val session = Invitation("session", token)
        val host = "mymatmonkey.com"
        assertEquals("matmonkey://session/$token", InvitationLinks.make(session, host, false))
        assertEquals("https://$host/session/$token", InvitationLinks.make(session, host, true))
    }
    @Test fun focusCodecMatchesSwiftSortedJsonAndUtf8() { vectors("focus-codec").forEach { row ->
        val content = SessionNoteCodec.decode(row.text("encoded"))
        assertEquals(row.text("note"), content.note)
        assertEquals(wireJson.decodeFromJsonElement<List<TrainingFocus>>(row.getValue("focus")), content.focus)
        if (content.focus.isNotEmpty()) assertEquals(row.text("encoded"), SessionNoteCodec.encode(content.note, content.focus))
    } }
    @Test fun focusEditsPreserveStableIdsAndChildren() {
        val leaf = TrainingFocus(title = "Underhook"); val root = TrainingFocus(title = " Pass ", children = listOf(leaf))
        val changed = FocusTree.update(listOf(root), leaf.id) { it.copy(title = "Win the underhook") }
        assertEquals("Win the underhook", FocusTree.find(changed, leaf.id)?.title)
        assertEquals("Pass", FocusTree.normalized(changed).first().title)
        assertTrue(FocusTree.find(FocusTree.remove(changed, leaf.id), root.id)!!.children.isEmpty())
        assertFalse(FocusTree.valid(listOf(root.copy(children = listOf(TrainingFocus())))))
        assertTrue(FocusTree.optional(listOf(TrainingFocus())).isEmpty())
    }
    @Test fun friendshipWeeksMatchAcrossDstTimezonesAndIsoYear() { vectors("streaks").forEach { row ->
        val result = StreakCalculator.calculate(row.getValue("credits").jsonArray.map { it.jsonPrimitive.content }, row.text("timezone"), Instant.parse(row.text("server_time")))
        assertEquals(row.toString(), StreakCalculator.Result(row.number("current"), row.number("best"), row.number("weeks")), result)
    } }
    @Test fun mentionsUseUtf16AndWholeHandles() { vectors("mentions").forEach { row ->
        val text = row.text("text"); val matches = MentionParser.ranges(text)
        assertEquals(row.getValue("handles").jsonArray.map { it.jsonPrimitive.content }, matches.map { text.substring(it.start,it.end) })
        if (text.startsWith("😀")) assertEquals(4, matches.first().start)
    } }
    @Test fun mentionInsertionAfterEmojiMatchesIos() {
        assertEquals("hi", MentionParser.query("Great rolls 😀 @Hi"))
        assertEquals("Great rolls 😀 @hippo ", MentionParser.insert("Great rolls 😀 @Hi", "hippo"))
        assertEquals("", MentionParser.query("(@"))
        listOf("email@hippo", "@@hippo", "@hippo ", "@" + "a".repeat(41)).forEach { assertNull(MentionParser.query(it)) }
    }
    @Test fun invitationChoicesUseFollowingWithoutDiscardingFriendshipHistory() {
        val snapshot = SocialSnapshot(friendships = listOf(jsonObject("id" to "friendship", "a" to "me", "b" to "old-partner", "active" to true)), follows = listOf(jsonObject("follower" to "me", "followee" to "new-partner"), jsonObject("follower" to "someone", "followee" to "unrelated")), training_invitations = emptyList())
        assertEquals(listOf("new-partner"), snapshot.inviteeIDs("me"))
        assertEquals(listOf("old-partner", "new-partner"), snapshot.connectionIDs("me"))
        assertEquals(listOf("old-partner"), snapshot.copy(follows = null, training_invitations = null).inviteeIDs("me"))
    }
    @Test fun legacySnapshotUsesFriendsEvenWhenFollowsIsEmptyOrUnrelated() {
        val friend = jsonObject("id" to "friendship", "a" to "me", "b" to "partner", "active" to true)
        val old = SocialSnapshot(friendships = listOf(friend), follows = emptyList())
        assertEquals(listOf("partner"), old.inviteeIDs("me"))
        assertEquals(listOf("partner"), old.copy(follows = listOf(jsonObject("follower" to "me", "followee" to "stranger"))).inviteeIDs("me"))
    }
    @Test fun privateInvitationContractDoesNotOfferUnfollowedHistoricalPartners() {
        val snapshot = SocialSnapshot(friendships = listOf(jsonObject("id" to "history", "a" to "me", "b" to "partner", "active" to true)), training_invitations = emptyList())
        assertTrue(snapshot.inviteeIDs("me").isEmpty())
        assertEquals(listOf("partner"), snapshot.connectionIDs("me"))
    }
    @Test fun snapshotToleratesNewAndAbsentFields() {
        val snapshot = wireJson.decodeFromString<SocialSnapshot>(File(System.getProperty("contractDir"), "snapshot-sample.json").readText())
        assertEquals("Training partner", snapshot.name("me")); assertEquals(1, snapshot.person("me")!!.number("stripes"))
        assertNull(snapshot.shared_goals); assertTrue(snapshot.credits.isEmpty())
    }
}
