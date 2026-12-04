package com.tienmai.matmonkey

import android.Manifest
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.CalendarContract.Calendars
import android.provider.CalendarContract.Events
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.foundation.background
import androidx.compose.foundation.shape.RoundedCornerShape
import com.tienmai.matmonkey.design.MMColor
import com.tienmai.matmonkey.design.MMRadius
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.core.content.edit
import androidx.core.net.toUri
import com.tienmai.matmonkey.model.*
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import java.time.Instant

private val calendarPermissions = arrayOf(Manifest.permission.READ_CALENDAR, Manifest.permission.WRITE_CALENDAR)
internal class AccountCalendar(private val context: Context) {
    private val prefs = context.getSharedPreferences("account-calendars", Context.MODE_PRIVATE)
    private val resolver = context.contentResolver
    private val lock = Mutex()
    val status = MutableStateFlow<Pair<String, String>?>(null)
    fun calendar(owner: String) = prefs.getLong("target:$owner", -1)
    fun hasAccess() = calendarPermissions.all { context.checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED }
    fun select(owner: String, id: Long) {
        prefs.edit { putLong("target:$owner", id); putBoolean("cleanup:$owner", true) }
    }

    suspend fun choices(): List<Pair<Long, String>> = withContext(Dispatchers.IO) {
        if (!hasAccess()) return@withContext emptyList()
        resolver.query(Calendars.CONTENT_URI, arrayOf(Calendars._ID, Calendars.CALENDAR_DISPLAY_NAME, Calendars.ACCOUNT_NAME),
            "${Calendars.CALENDAR_ACCESS_LEVEL} >= ? AND ${Calendars.VISIBLE} = 1", arrayOf(Calendars.CAL_ACCESS_CONTRIBUTOR.toString()), Calendars.CALENDAR_DISPLAY_NAME)?.use { c ->
            buildList { while (c.moveToNext()) add(c.getLong(0) to "${c.getString(1)} · ${c.getString(2)}") }
        }.orEmpty()
    }

    suspend fun sync(owner: String, snapshot: SocialSnapshot?, isCurrent: () -> Boolean) = withContext(Dispatchers.IO) {
        lock.withLock {
            // A missing/loading snapshot must never look like an empty training schedule.
            val target = calendar(owner)
            if ((target >= 0 && (snapshot?.server_time == null || !isCurrent())) ||
                (target < 0 && !prefs.getBoolean("cleanup:$owner", false))) return@withLock
            if (!hasAccess()) {
                status.value = owner to "Calendar access is off for Mat Monkey."
                return@withLock
            }
            try {
                val now = Instant.now()
                val desired = if (target >= 0) snapshot!!.accountCalendarEvents(owner, now).associateBy { it.session }.toMutableMap() else mutableMapOf()
                val count = desired.size
                val prefix = "matmonkey://calendar/${Uri.encode(owner)}/"
                val cols = arrayOf(Events._ID, Events.CUSTOM_APP_URI, Events.CALENDAR_ID, Events.DTSTART, Events.DTEND, Events.TITLE, Events.EVENT_LOCATION, Events.DESCRIPTION)
                val ops = mutableListOf<android.content.ContentProviderOperation>()
                resolver.query(Events.CONTENT_URI, cols, "${Events.CUSTOM_APP_PACKAGE} = ? AND ${Events.DELETED} = 0",
                    arrayOf(context.packageName), null)?.use { c ->
                    while (c.moveToNext()) {
                        val key = c.getString(1) ?: continue
                        if (!key.startsWith(prefix)) continue
                        val session = Uri.decode(key.removePrefix(prefix))
                        if (c.getLong(3) <= now.toEpochMilli() && session !in desired) continue
                        val uri = ContentUris.withAppendedId(Events.CONTENT_URI, c.getLong(0))
                        val event = if (c.getLong(2) == target) desired.remove(session) else null
                        if (event == null) ops += android.content.ContentProviderOperation.newDelete(uri).build()
                        else if (c.getLong(3) != event.start || c.getLong(4) != event.start + TWO_HOURS ||
                            c.getString(5) != event.title || c.getString(6).orEmpty() != event.venue || c.getString(7) != event.notes) {
                            ops += android.content.ContentProviderOperation.newUpdate(uri).withValues(values(event)).build()
                        }
                    }
                } ?: error("Calendar provider unavailable")
                for (event in desired.values) ops += android.content.ContentProviderOperation.newInsert(Events.CONTENT_URI)
                    .withValues(values(event).apply {
                        put(Events.CALENDAR_ID, target)
                        put(Events.CUSTOM_APP_PACKAGE, context.packageName)
                        put(Events.CUSTOM_APP_URI, prefix + Uri.encode(event.session))
                    }).build()
                if (calendar(owner) != target || (target >= 0 && !isCurrent())) return@withLock
                if (ops.isNotEmpty()) resolver.applyBatch(android.provider.CalendarContract.AUTHORITY, ArrayList(ops))
                if (target < 0) prefs.edit { remove("cleanup:$owner"); remove("target:$owner") }
                status.value = owner to when {
                    target < 0 -> ""
                    count == 0 -> "All set. New plans will show up on your calendar."
                    else -> "$count upcoming ${if (count == 1) "session" else "sessions"} on your calendar"
                }
            } catch (e: kotlinx.coroutines.CancellationException) { throw e }
            catch (_: Exception) { status.value = owner to "Calendar update failed. Try again." }
        }
    }

    suspend fun cleanupInactive(current: String?) {
        for (key in prefs.all.keys.filter { it.startsWith("cleanup:") }) {
            val owner = key.removePrefix("cleanup:")
            if (owner != current) {
                select(owner, -1)
                sync(owner, null) { false }
            }
        }
    }

    private fun values(event: AccountCalendarEvent) = ContentValues().apply {
        put(Events.TITLE, event.title)
        put(Events.EVENT_LOCATION, event.venue)
        put(Events.DESCRIPTION, event.notes)
        put(Events.DTSTART, event.start)
        put(Events.DTEND, event.start + TWO_HOURS)
        put(Events.EVENT_TIMEZONE, "UTC")
    }
    private companion object { const val TWO_HOURS = 7_200_000L }
}

@Composable internal fun AccountCalendarSetting(model: MatMonkeyViewModel, owner: String) {
    val calendar = model.accountCalendar
    var target by remember(owner) { mutableLongStateOf(calendar.calendar(owner)) }
    var choosing by rememberSaveable(owner) { mutableStateOf(target >= 0) }
    var revision by remember { mutableIntStateOf(0) }
    var calendars by remember(owner) { mutableStateOf(emptyList<Pair<Long, String>>()) }
    var access by remember { mutableStateOf(calendar.hasAccess()) }
    val status by calendar.status.collectAsStateWithLifecycle()
    val request = rememberLauncherForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) { revision++ }
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) { revision++ }
    LaunchedEffect(owner, choosing, revision) {
        access = calendar.hasAccess()
        if (access) {
            calendar.cleanupInactive(owner)
            if (choosing) calendars = try { calendar.choices() } catch (_: SecurityException) { emptyList() }
            model.syncAccountCalendar(owner)
        }
    }
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("Add to my calendar", Modifier.weight(1f), style = MaterialTheme.typography.titleSmall)
            AccountSwitch("Add to my calendar", choosing) { on ->
                choosing = on
                if (on && !access) request.launch(calendarPermissions)
                if (!on) { target = -1; calendar.select(owner, -1); model.syncAccountCalendar(owner) }
            }
        }
        AccountHint("Sessions you plan or join go on your calendar, and move when plans change.")
        val note = status?.takeIf { it.first == owner }?.second.orEmpty()
        if (choosing) {
            Column(Modifier.fillMaxWidth().background(MMColor.paper2, RoundedCornerShape(MMRadius.radiusLg)).padding(16.dp),
                verticalArrangement = Arrangement.spacedBy(14.dp)) {
                if (!access) {
                    AccountHint("Calendar access is off for Mat Monkey, so your sessions can't be added.")
                    AccountAction("Turn on in Settings", "calendar") {
                        model.app.startActivity(Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS, "package:${model.app.packageName}".toUri()).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                    }
                } else {
                    if (calendars.isEmpty()) AccountHint("Add a writable calendar to this device, then try again.")
                    for ((id, label) in calendars) {
                        AccountAction(label, if (target == id) "circle-check" else "circle") {
                            target = id; calendar.select(owner, id); model.syncAccountCalendar(owner)
                        }
                    }
                }
                if (access && target >= 0 && note.isNotBlank()) {
                    HorizontalDivider(color = MMColor.ink200)
                    AccountHint(note)
                    if (note.contains("failed")) AccountAction("Try again", "calendar") { revision++ }
                }
            }
        } else if (note.contains("failed") || !access && note.isNotBlank()) {
            AccountHint(note)
            if (note.contains("failed")) AccountAction("Try again", "calendar") { revision++ }
        }
    }
}
