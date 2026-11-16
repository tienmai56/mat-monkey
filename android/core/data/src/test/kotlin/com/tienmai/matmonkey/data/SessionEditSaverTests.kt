package com.tienmai.matmonkey.data

import com.tienmai.matmonkey.model.*
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.JsonObject
import org.junit.Assert.*
import org.junit.Test
import java.time.ZoneId
import java.time.ZoneOffset

class SessionEditSaverTests {
    private val session = jsonObject("id" to "original", "version" to 3)
    private val fields = jsonObject("title" to "Roll", "starts_at" to "2026-11-09T18:00:00Z", "join_mode" to "link")
    private val draft = PlanDraft(date = "2026-11-09", invited = setOf("keep", "new"), additional = listOf(
        ExtraSessionTime("one", "2026-11-09", "19:00"), ExtraSessionTime("two", "2026-11-09", "20:00")))
    @Test fun partialFailureRetriesOnlyTheRemainingSession() = runTest {
        var saved = draft
        val calls = mutableListOf<String>()
        var fail = true
        val saver = SessionEditSaver({ operation, _, key ->
            calls += "$operation:$key"
            if (key.endsWith(":two") && fail) throw IllegalStateException("offline")
            jsonObject("id" to key)
        }, { saved = it })
        try { saver.save(saved, session, fields, setOf("keep", "remove"), ZoneOffset.UTC); fail("Expected offline failure") } catch (_: IllegalStateException) {}
        assertTrue(saved.originalSaved)
        assertEquals(setOf("one"), saved.created.keys)
        fail = false
        val restored = wireJson.decodeFromString<PlanDraft>(wireJson.encodeToString(PlanDraft.serializer(), saved))
        val done = saver.save(restored, session, fields, setOf("keep", "remove"), ZoneId.of("Asia/Tokyo"))
        assertEquals(setOf("one", "two"), done.created.keys)
        assertEquals(1, calls.count { it.startsWith("edit_session_details:") })
        assertEquals(1, calls.count { it.endsWith(":one") })
        assertEquals(2, calls.count { it.endsWith(":two") })
        assertEquals("2026-11-09T20:00:00Z", done.frozenStarts["two"])
    }
    @Test fun lostEditResponseReusesFrozenPayloadAndKeyAfterRefresh() = runTest {
        var saved = draft
        val payloads = mutableListOf<Pair<String, JsonObject>>()
        var fail = true
        val saver = SessionEditSaver({ operation, payload, key ->
            if (operation == "edit_session_details") {
                payloads += key to payload
                if (fail) throw IllegalStateException("lost response")
            }
            jsonObject("id" to key)
        }, { saved = it })
        try { saver.save(saved, session, fields, setOf("keep", "remove"), ZoneOffset.UTC); fail("Expected lost response") } catch (_: IllegalStateException) {}
        fail = false
        saver.save(saved, jsonObject("id" to "original", "version" to 4), fields, setOf("keep", "new"), ZoneOffset.UTC)
        assertEquals(payloads.first(), payloads.last())
        assertEquals(listOf("new"), payloads.first().second.strings("added_guests"))
        assertEquals(listOf("remove"), payloads.first().second.strings("removed_guests"))
        assertEquals("link", payloads.first().second.text("join_mode"))
    }
}
