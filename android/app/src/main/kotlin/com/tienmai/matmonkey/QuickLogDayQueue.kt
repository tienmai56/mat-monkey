package com.tienmai.matmonkey

import android.content.Context
import android.os.SystemClock
import android.util.Log
import com.tienmai.matmonkey.data.SessionRepository
import com.tienmai.matmonkey.model.*
import com.tienmai.matmonkey.network.BackendClient
import com.tienmai.matmonkey.network.CloudError
import kotlinx.coroutines.*
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.*
import java.time.Instant
import java.time.ZoneId
import java.util.UUID

@Serializable
private data class DayWrite(
    val key: String, val row: JsonObject?, val zone: String, val removed: Set<String>, val onlyRemoved: Boolean = false,
    val tappedAtMillis: Long = System.currentTimeMillis(),
)

@Serializable
private data class PendingDay(
    val confirmed: List<JsonObject>, val first: DayWrite, val latest: DayWrite = first,
)

internal class QuickLogDayQueue(
    private val context: Context,
    private val repository: SessionRepository,
    private val scope: CoroutineScope,
    private val awaitLegacySave: suspend (String) -> Unit,
    private val rejected: (String?) -> Unit,
) {
    // Keep the in-flight request immutable across retries and process restarts. Intermediate
    // taps can be folded into latest because it carries every log the user explicitly cleared.
    private var account: String? = null
    private val days = mutableMapOf<String, PendingDay>()
    private val workers = mutableMapOf<String, Job>()
    private fun store(uid: String) = context.getSharedPreferences("quick-log-days-$uid", Context.MODE_PRIVATE)

    fun attach(uid: String?) {
        if (uid == account) return
        workers.values.forEach { it.cancel() }
        workers.clear()
        days.clear()
        account = uid
        if (uid == null) return
        for ((day, data) in store(uid).all) {
            val pending = wireJson.decodeFromString(PendingDay.serializer(), data as String)
            days[day] = pending
            project(day, pending)
            start(uid, day)
        }
    }

    private fun persist(uid: String, day: String, value: PendingDay?) {
        val edit = store(uid).edit()
        if (value == null) {
            days.remove(day)
            edit.remove(day)
        } else {
            days[day] = value
            edit.putString(day, wireJson.encodeToString(PendingDay.serializer(), value))
        }
        edit.apply()
    }

    private fun project(day: String, pending: PendingDay) {
        repository.projectQuickLogDay(day, listOfNotNull(pending.latest.row), pending.latest.removed, pending = true)
    }

    fun toggle(uid: String, day: String, visible: List<JsonObject>, undo: Boolean = false): String? {
        attach(uid)
        val previous = days[day]
        val current = if (previous == null) visible else listOfNotNull(previous.latest.row)
        val zone = ZoneId.systemDefault().id
        val row = if (current.isEmpty()) jsonObject("id" to UUID.randomUUID().toString(), "logged_on" to day,
            "logged_at" to Instant.now().toString(), "timezone" to zone, "user_id" to uid) else null
        val write = DayWrite(UUID.randomUUID().toString(), row, zone, previous?.latest?.removed.orEmpty() + current.map { it.id }, onlyRemoved = undo)
        val pending = previous?.copy(latest = write) ?: PendingDay(current, write)
        persist(uid, day, pending)
        project(day, pending)
        start(uid, day)
        return row?.id
    }

    suspend fun awaitDay(day: String) { workers[day]?.join() }

    private fun start(uid: String, day: String) {
        if (day in workers) return
        workers[day] = scope.launch(start = CoroutineStart.LAZY) {
            var backoff = 1000L
            while (account == uid && repository.owner.value == uid) {
                val pending = days[day] ?: break
                val write = pending.first
                val payload = buildJsonObject {
                    put("logged_on", day)
                    put("timezone", write.zone)
                    put("tracked", write.row != null)
                    if (write.onlyRemoved) put("only_removed", true)
                    write.row?.let { put("id", it.id) }
                    put("removed", JsonArray(write.removed.sorted().map(::JsonPrimitive)))
                }
                val start = SystemClock.elapsedRealtime()
                val result = try {
                    for (id in write.removed) awaitLegacySave(id)
                    repository.backend.command("set_quick_log_day", payload, write.key, expectedOwner = uid)
                } catch (e: CancellationException) { throw e }
                catch (e: Exception) {
                    if (account != uid || repository.owner.value != uid) break
                    if (BackendClient.transientCommandFailure(e) || (e is CloudError && (e.status == 429 || (e.status ?: 0) >= 500 || e.message == "Too many requests. Try again shortly"))) {
                        delay(backoff)
                        backoff = (backoff * 2).coerceAtMost(60000L)
                        continue
                    }
                    if (e is CloudError && e.sessionExpired) {
                        repository.clearSession()
                        break
                    }
                    null
                }
                if (account != uid || repository.owner.value != uid) break
                if (BuildConfig.DEBUG) Log.d("QuickLog", "sync attempt ms=" + (SystemClock.elapsedRealtime() - start))
                val current = days.getValue(day)
                val confirmed = if (result == null) pending.confirmed else listOfNotNull(result["log"] as? JsonObject)
                val retired = result?.get("removed")?.jsonArray.orEmpty().map { it.jsonPrimitive.content }.toSet()
                if (current.latest.key != write.key) {
                    val next = current.latest.copy(removed = current.latest.removed + retired +
                        confirmed.map { it.id }.filter { it != current.latest.row?.id })
                    persist(uid, day, PendingDay(confirmed, next))
                    project(day, days.getValue(day))
                } else {
                    repository.projectQuickLogDay(day, confirmed, retired + write.removed)
                    persist(uid, day, null)
                    if (result == null) rejected(write.row?.id)
                    else if (BuildConfig.DEBUG) Log.d("QuickLog", "tap to confirmation ms=" + (System.currentTimeMillis() - write.tappedAtMillis))
                }
                backoff = 1000L
            }
            if (account == uid) workers.remove(day)
        }
        workers.getValue(day).start()
    }
}
