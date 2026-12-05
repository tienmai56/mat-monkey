package com.tienmai.matmonkey

import android.content.ContentUris
import android.content.ContentValues
import android.provider.CalendarContract
import android.provider.CalendarContract.Calendars
import android.provider.CalendarContract.Events
import android.test.InstrumentationTestCase
import com.tienmai.matmonkey.model.SocialSnapshot
import com.tienmai.matmonkey.model.jsonObject
import java.time.Instant
import java.util.UUID
import kotlinx.coroutines.runBlocking

@Suppress("DEPRECATION")
class AccountCalendarTests : InstrumentationTestCase() {
    fun testCalendarReconcilesOnlyOwnedEvents() = runBlocking {
        val context = instrumentation.targetContext
        val resolver = context.contentResolver
        val owner = UUID.randomUUID().toString()
        val account = "fixture-$owner"
        val calendarUri = Calendars.CONTENT_URI.buildUpon()
            .appendQueryParameter(CalendarContract.CALLER_IS_SYNCADAPTER, "true")
            .appendQueryParameter(Calendars.ACCOUNT_NAME, account)
            .appendQueryParameter(Calendars.ACCOUNT_TYPE, CalendarContract.ACCOUNT_TYPE_LOCAL).build()
        instrumentation.uiAutomation.adoptShellPermissionIdentity(android.Manifest.permission.READ_CALENDAR, android.Manifest.permission.WRITE_CALENDAR)
        try {
            val id = ContentUris.parseId(requireNotNull(resolver.insert(calendarUri, ContentValues().apply {
                put(Calendars.NAME, account)
                put(Calendars.CALENDAR_DISPLAY_NAME, account)
                put(Calendars.ACCOUNT_NAME, account)
                put(Calendars.ACCOUNT_TYPE, CalendarContract.ACCOUNT_TYPE_LOCAL)
                put(Calendars.OWNER_ACCOUNT, account)
                put(Calendars.CALENDAR_ACCESS_LEVEL, Calendars.CAL_ACCESS_OWNER)
                put(Calendars.VISIBLE, 1)
                put(Calendars.SYNC_EVENTS, 1)
            })))
            val calendar = AccountCalendar(context)
            val start = Instant.now().plusSeconds(86400)
            fun plan(title: String) = SocialSnapshot(server_time = Instant.now().toString(), sessions = listOf(
                jsonObject("id" to "training", "organizer" to owner, "title" to title, "starts_at" to start.toString(), "status" to "planned")))
            fun titles() = resolver.query(Events.CONTENT_URI, arrayOf(Events.TITLE), "${Events.CALENDAR_ID} = ? AND ${Events.DELETED} = 0",
                arrayOf(id.toString()), null)!!.use { c -> buildList { while (c.moveToNext()) add(c.getString(0)) }.sorted() }
            try {
                resolver.insert(Events.CONTENT_URI, ContentValues().apply {
                    put(Events.CALENDAR_ID, id)
                    put(Events.TITLE, "Personal")
                    put(Events.DTSTART, start.toEpochMilli())
                    put(Events.DTEND, start.plusSeconds(3600).toEpochMilli())
                    put(Events.EVENT_TIMEZONE, "UTC")
                })
                calendar.select(owner, id)
                calendar.sync(owner, plan("Rounds")) { true }
                calendar.sync(owner, plan("Rounds")) { true }
                assertEquals(listOf("BJJ · Rounds", "Personal"), titles())
                calendar.sync(owner, plan("Drills")) { true }
                calendar.sync(owner, SocialSnapshot()) { true }
                assertEquals(listOf("BJJ · Drills", "Personal"), titles())
                calendar.select(owner, -1)
                calendar.sync(owner, null) { false }
                assertEquals(listOf("Personal"), titles())
            } finally {
                calendar.select(owner, -1)
                calendar.sync(owner, null) { false }
                resolver.delete(ContentUris.withAppendedId(calendarUri, id), null, null)
            }
        } finally {
            instrumentation.uiAutomation.dropShellPermissionIdentity()
        }
    }
}
