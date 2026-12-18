package com.tienmai.matmonkey

import com.tienmai.matmonkey.data.uploadTrainingPreview
import android.content.Context
import androidx.credentials.CredentialManager
import androidx.credentials.CustomCredential
import androidx.credentials.GetCredentialRequest
import androidx.credentials.ClearCredentialStateRequest
import androidx.credentials.exceptions.GetCredentialCancellationException
import androidx.credentials.exceptions.NoCredentialException
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import androidx.work.WorkManager
import com.google.android.libraries.identity.googleid.GetSignInWithGoogleOption
import com.google.android.libraries.identity.googleid.GoogleIdTokenCredential
import com.tienmai.matmonkey.data.*
import com.tienmai.matmonkey.model.*
import com.tienmai.matmonkey.network.CloudError
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.*
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.*
import java.security.SecureRandom
import java.time.ZoneId
import java.util.Base64
import java.util.UUID
import java.time.LocalDate
import java.time.Instant
import kotlinx.coroutines.Job
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

@OptIn(kotlinx.coroutines.ExperimentalCoroutinesApi::class)
class MatMonkeyViewModel(val app: MatMonkeyApplication) : ViewModel() {
    val repository = app.sessions
    internal val trainingPhotos = TrainingPhotoCache(java.io.File(app.cacheDir, "training-photos"), repository)
    val snapshot = repository.snapshot
    val owner = repository.owner
    internal val accountCalendar = AccountCalendar(app)
    internal fun syncAccountCalendar(uid: String) {
        viewModelScope.launch {
            val data = snapshot.value?.takeIf { repository.snapshotOwner.value == uid }
            accountCalendar.sync(uid, data) { owner.value == uid && snapshot.value === data && repository.snapshotOwner.value == uid }
        }
    }
    val accountCreatedAt = repository.accountCreatedAt
    val offline = repository.offline
    val busy = MutableStateFlow(false)
    val message = MutableStateFlow<String?>(null)
    val error = MutableStateFlow<String?>(null)
    val ready = MutableStateFlow(false)
    val notificationTap = MutableStateFlow<Pair<String, String>?>(null)
    val widgetRequest = MutableStateFlow<Triple<String, String?, String?>?>(null)
    private val invitationLinks = SessionInvitationLinkCache()
    val contactDiscovery = MutableStateFlow<JsonObject?>(null)
    val contactDiscoveryLoaded = MutableStateFlow(false)
    val requestContactPermission = MutableStateFlow(false)
    private val contactSyncLock = Mutex()
    fun widget(intent: android.content.Intent) {
        val action = intent.action ?: return
        if (action in setOf("com.tienmai.matmonkey.WIDGET_LOG", "com.tienmai.matmonkey.WIDGET_OPEN", "com.tienmai.matmonkey.WIDGET_STATS", "com.tienmai.matmonkey.WIDGET_PLAN")) {
            widgetRequest.value = Triple(action, intent.getStringExtra("widget_session"), intent.getStringExtra("widget_owner"))
        }
    }
    val openMatBoard = MutableStateFlow<OpenMatBoard?>(null)
    val openMatError = MutableStateFlow<String?>(null)
    private var openMatRequest = 0L
    private var openMatGym: String? = null
    private var openMatCity: String? = null
    suspend fun loadOpenMats() {
        val uid = owner.value ?: return
        val request = ++openMatRequest
        val gym = snapshot.value?.person(uid)?.text("gym").orEmpty().trim()
        try {
            var city = if (gym == openMatGym) openMatCity else null
            if (gym.isNotBlank() && city == null) {
                @Suppress("DEPRECATION")
                city = withContext(Dispatchers.IO) { runCatching { android.location.Geocoder(app).getFromLocationName(gym, 3)?.firstOrNull { !it.locality.isNullOrBlank() }?.locality }.getOrNull() }
            }
            if (owner.value != uid || request != openMatRequest || snapshot.value?.person(uid)?.text("gym").orEmpty().trim() != gym) return
            val response = repository.backend.rpc("open_mat_board", jsonObject("city" to city.orEmpty()))
            if (owner.value != uid || request != openMatRequest || snapshot.value?.person(uid)?.text("gym").orEmpty().trim() != gym) return
            val board = wireJson.decodeFromJsonElement<OpenMatBoard>(response)
            openMatGym = gym; openMatCity = city
            openMatBoard.value = board; openMatError.value = null
            val desired = if (gym.isBlank()) "" else city
            if (desired != null && desired.trim().lowercase() != board.home_city.orEmpty().trim().lowercase()) {
                repository.command("set_home_city", jsonObject("city" to desired))
            }
        } catch (e: CancellationException) { throw e } catch (_: Exception) {
            if (owner.value == uid && request == openMatRequest) openMatError.value = "Open mats couldn't load. Check your connection and try again."
        }
    }
    private val waitlistPreferences get() = app.getSharedPreferences("open-mats", Context.MODE_PRIVATE)
    val gymMates = MutableStateFlow<List<JsonObject>>(emptyList())
    val contactSuggestions = MutableStateFlow<List<JsonObject>>(emptyList())
    private var suggestionsLoaded: Pair<String, Long>? = null
    suspend fun loadSuggestions() {
        val uid = owner.value ?: return
        val gym = snapshot.value?.person(uid)?.text("gym").orEmpty().trim()
        val savedContacts = repository.draft("contact-suggestions")?.let { runCatching { wireJson.parseToJsonElement(it).jsonArray.map { row -> row.jsonObject } }.getOrNull() }.orEmpty()
        if (owner.value != uid) return
        contactSuggestions.value = savedContacts
        if (gym.isBlank()) { gymMates.value = emptyList(); suggestionsLoaded = null; return }
        if (suggestionsLoaded?.let { it.first == gym && System.currentTimeMillis() - it.second < 600_000 } == true) return
        if (suggestionsLoaded?.first != gym) gymMates.value = emptyList()
        try {
            val rows = repository.backend.gymMates()
            if (owner.value == uid && snapshot.value?.person(uid)?.text("gym").orEmpty().trim() == gym) {
                gymMates.value = rows; suggestionsLoaded = gym to System.currentTimeMillis()
            }
        } catch (e: CancellationException) { throw e } catch (_: Exception) { /* Optional on legacy/offline backends. */ }
    }
    private var contactDiscoveryRevision = 0L
    fun publishContactDiscovery(status: JsonObject) {
        contactDiscoveryRevision++
        contactDiscovery.value = status
        contactDiscoveryLoaded.value = true
    }
    suspend fun loadContactDiscovery(force: Boolean = false) {
        val uid = owner.value ?: return
        if (contactDiscoveryLoaded.value && !force) return
        val revision = contactDiscoveryRevision
        try {
            val value = repository.backend.rpc("contact_discovery", jsonObject(), uid).jsonObject
            if (owner.value == uid && revision == contactDiscoveryRevision) { contactDiscovery.value = value; contactDiscoveryLoaded.value = true }
        } catch (e: CancellationException) { throw e } catch (_: Exception) {
            if (owner.value == uid) contactDiscoveryLoaded.value = true
        }
    }
    suspend fun syncContactSuggestions(context: Context, force: Boolean = false) {
        val uid = owner.value ?: return
        if (!contactSyncLock.tryLock()) return
        try {
            if (context.checkSelfPermission(android.Manifest.permission.READ_CONTACTS) != android.content.pm.PackageManager.PERMISSION_GRANTED) return
            val preferences = app.getSharedPreferences("contact-sync", Context.MODE_PRIVATE)
            val last = preferences.getLong("$uid:last", 0L)
            if (!force && System.currentTimeMillis() - last < 86_400_000L) return
            val local = readRollCallContacts(context)
            if (owner.value != uid) return
            require(local.size <= 5000) { "Mat Monkey can check up to 5,000 contact numbers per day." }
            val found = mutableListOf<JsonObject>()
            for (batch in local.map { it.phone }.distinct().chunked(1000)) {
                if (owner.value != uid) return
                found += repository.backend.rpc("match_contacts", jsonObject("phones" to batch), uid).jsonArray.map { it.jsonObject }
                if (owner.value != uid) return
            }
            saveContactSuggestions(found.distinctBy { it.id }, uid)
            if (owner.value == uid) preferences.edit().putLong("$uid:last", System.currentTimeMillis()).apply()
        } finally {
            contactSyncLock.unlock()
        }
    }
    suspend fun saveContactSuggestions(rows: List<JsonObject>, uid: String) {
        if (owner.value != uid) return
        repository.saveDraft("contact-suggestions", JsonArray(rows).toString())
        if (owner.value == uid) contactSuggestions.value = rows
    }
    fun dismissedSuggestions(uid: String): Set<String> = announcements.getStringSet("$uid:suggestions", emptySet()).orEmpty().toSet()
    fun dismissSuggestions(uid: String, ids: Set<String>) { if (owner.value == uid) announcements.edit().putStringSet("$uid:suggestions", ids).apply() }
    val undoLog = MutableStateFlow<String?>(null)
    val undoTraining = MutableStateFlow<String?>(null)
    val removingQuickLogDays = MutableStateFlow<Set<String>>(emptySet())
    private val logSaves = mutableMapOf<String, Job>()
    private val likeLocks = mutableMapOf<String, Mutex>()
    private val likeVersions = mutableMapOf<String, Int>()
    private val focusLocks = mutableMapOf<String, Mutex>()
    private val focusVersions = mutableMapOf<String, Int>()
    suspend fun saveDetailFocus(uid: String, id: String, draft: SessionFocusDraft) {
        focusLocks.getOrPut(id) { Mutex() }.withLock {
            if (owner.value != uid || repository.backend.identity != uid) throw CloudError.expired()
            if (snapshot.value?.session(id)?.text("organizer") != uid) throw CloudError("Only the organizer can edit the focus plan.")
            val receipt = try {
                repository.command("edit_session_focus", draft.payload(id), draft.intent)
            } catch (error: CloudError) {
                if (error.message.contains("Session changed", ignoreCase = true) && owner.value == uid) {
                    repository.refresh()
                    throw CloudError("The session changed. Reopen the focus plan to edit the latest version.")
                }
                throw error
            }
            if (owner.value == uid) {
                if (receipt["session"] is JsonObject) background { refreshConfirmed(uid) } else repository.refresh()
            }
        }
    }

    fun saveFocus(id: String, items: List<TrainingFocus>) {
        val uid = owner.value ?: return
        val content = snapshot.value?.session(id)?.let { SessionNoteCodec.decode(it.text("note")) } ?: return
        val note = SessionNoteCodec.encode(content.note, items)
        val revision = (focusVersions[id] ?: 0) + 1
        focusVersions[id] = revision
        repository.optimisticFocus(id, note)
        background {
            focusLocks.getOrPut(id) { Mutex() }.withLock {
                if (owner.value != uid || focusVersions[id] != revision) return@withLock
                val session = snapshot.value?.session(id) ?: return@withLock
                try { repository.command("edit_session_focus", jsonObject("session_id" to id, "version" to session.number("version"), "note" to note)) }
                finally {
                    if (owner.value == uid) {
                        if (focusVersions[id] == revision) repository.finishFocus(id)
                        repository.refresh()
                    }
                }
            }
        }
    }
    val techniques = MutableStateFlow(PrivateTechniques())
    val techniqueLog = MutableStateFlow<String?>(null)
    val habitLog = MutableStateFlow<String?>(null)
    private val techniqueListLock = Mutex()
    private val techniqueHitLocks = mutableMapOf<String, Mutex>()
    private var techniqueListVersion = 0
    private val techniqueHitVersions = mutableMapOf<String, Int>()
    private fun techniquePayload(values: List<QuickTechnique>) = JsonArray(values.map { jsonObject("id" to it.id, "name" to it.name) })
    private fun hitPayload(values: List<TechniqueHit>) = JsonArray(values.filter { it.count > 0 }.map { jsonObject("id" to it.id, "name" to it.name, "count" to it.count) })

    /**
     * Keep the private usual-technique list responsive and durable. Server writes are
     * serialized, but unlike the old sheet there is no separate Save button: iOS saves
     * additions and removals as they happen.
     */
    fun setQuickLogTechniques(values: List<QuickTechnique>) {
        val uid = owner.value ?: return
        val current = techniques.value
        val next = current.copy(techniques = values)
        techniques.value = next
        val version = ++techniqueListVersion
        background {
            if (owner.value != uid) return@background
            repository.saveDraft("private-techniques", wireJson.encodeToString(PrivateTechniques.serializer(), next))
            if (owner.value != uid || snapshot.value?.quick_log_details_available != true) return@background
            techniqueListLock.withLock {
                if (owner.value != uid || version != techniqueListVersion) return@withLock
                try {
                    repository.command("save_quick_log_techniques", jsonObject("techniques" to techniquePayload(techniques.value.techniques)), "quick-techniques")
                } catch (error: CancellationException) {
                    throw error
                } catch (_: Exception) {
                    // The account-scoped device draft is authoritative until a later edit retries.
                }
            }
        }
    }

    /** Counts on an existing Activity log save immediately, and rapid +/- taps coalesce. */
    fun setQuickLogHits(logID: String, counts: Map<String, Int>) {
        val uid = owner.value ?: return
        if (snapshot.value?.quick_logs.orEmpty().none { it.id == logID }) return
        val current = techniques.value
        val listed = current.techniques.map { it.id }.toSet()
        val preservedSnapshots = current.hitsByID[logID.lowercase()].orEmpty().filter { it.id !in listed }
        val hits = current.techniques.mapNotNull { technique ->
            counts[technique.id]?.takeIf { it > 0 }?.let { TechniqueHit(technique.id, technique.name, it) }
        } + preservedSnapshots
        val next = current.copy(hitsByID = current.hitsByID + (logID.lowercase() to hits))
        techniques.value = next
        val version = (techniqueHitVersions[logID] ?: 0) + 1
        techniqueHitVersions[logID] = version
        background {
            if (owner.value != uid) return@background
            repository.saveDraft("private-techniques", wireJson.encodeToString(PrivateTechniques.serializer(), next))
            if (owner.value != uid || snapshot.value?.quick_log_details_available != true) return@background
            techniqueHitLocks.getOrPut(logID) { Mutex() }.withLock {
                if (owner.value != uid || techniqueHitVersions[logID] != version) return@withLock
                val desired = techniques.value.hitsByID[logID.lowercase()].orEmpty()
                try {
                    repository.command("save_quick_log_hits", jsonObject("id" to logID, "hits" to hitPayload(desired)), "quick-hits:$logID")
                } catch (error: CancellationException) {
                    throw error
                } catch (_: Exception) {
                    // Keep the immediate local count. The next edit retries the latest value.
                }
            }
        }
    }

    /** Stats starts with a draft; Save log creates the record only after a positive count. */
    suspend fun saveNewQuickLog(counts: Map<String, Int>, day: LocalDate = LocalDate.now()): Boolean {
        val uid = owner.value ?: return false
        val hits = techniques.value.techniques.mapNotNull { technique ->
            counts[technique.id]?.takeIf { it > 0 }?.let { TechniqueHit(technique.id, technique.name, it) }
        }
        if (hits.isEmpty() || snapshot.value?.quick_logs == null || day > LocalDate.now()) return false
        val id = UUID.randomUUID().toString()
        val row = jsonObject(
            "id" to id, "user_id" to uid, "logged_on" to day.toString(),
            "logged_at" to Instant.now().toString(), "timezone" to timezone, "hits" to hitPayload(hits),
        )
        repository.optimisticLog(row)
        val previous = techniques.value
        val next = previous.copy(hitsByID = previous.hitsByID + (id.lowercase() to hits))
        techniques.value = next
        repository.saveDraft("private-techniques", wireJson.encodeToString(PrivateTechniques.serializer(), next))
        return try {
            try {
                snapshot.value?.let { syncQuickLogDetails(it, uid) }
            } catch (error: CancellationException) {
                throw error
            } catch (_: Exception) {
                // Saving this log is still safe; its idempotent payload carries the new hits.
            }
            val fields = mutableMapOf<String, JsonElement>(
                "id" to JsonPrimitive(id), "logged_on" to JsonPrimitive(day.toString()), "timezone" to JsonPrimitive(timezone),
            )
            if (snapshot.value?.quick_log_details_available == true) {
                fields["hits"] = hitPayload(hits)
                fields["techniques"] = techniquePayload(techniques.value.techniques)
            }
            repository.command("create_quick_log", JsonObject(fields), "quick:$id")
            true
        } catch (error: CancellationException) {
            repository.hideLog(id)
            techniques.value = previous
            repository.saveDraft("private-techniques", wireJson.encodeToString(PrivateTechniques.serializer(), previous))
            throw error
        } catch (error: Exception) {
            repository.hideLog(id)
            techniques.value = previous
            repository.saveDraft("private-techniques", wireJson.encodeToString(PrivateTechniques.serializer(), previous))
            false
        } finally {
            repository.finishLog(id, clearDeletion = false)
            TrainingWidgets.update(app)
        }
    }

    suspend fun saveTechniques(value: PrivateTechniques, logID: String) {
        val uid = owner.value ?: return
        snapshot.value?.let { syncQuickLogDetails(it, uid) }
        if (snapshot.value?.quick_log_details_available == true) {
            repository.command("save_quick_log_techniques", jsonObject("techniques" to techniquePayload(value.techniques)), "quick-techniques")
            repository.command("save_quick_log_hits", jsonObject("id" to logID, "hits" to hitPayload(value.hitsByID[logID.lowercase()].orEmpty())), "quick-hits:$logID")
            repository.refresh()
        }
        val resolved = repository.snapshot.value?.serverTechniques() ?: value
        repository.saveDraft("private-techniques", wireJson.encodeToString(PrivateTechniques.serializer(), resolved)); techniques.value = resolved
    }
    private var quickDetailsSync: Job? = null
    private val quickDetailsLock = Mutex()
    private var quickDetailsMigrationRevision: Long? = null
    private suspend fun syncQuickLogDetails(value: SocialSnapshot, uid: String) = quickDetailsLock.withLock {
        if (value.quick_log_details_available != true || owner.value != uid) return
        if (quickDetailsMigrationRevision?.let { repository.refreshRevision.value <= it } == true) return
        val local = repository.draft("private-techniques")?.let { runCatching { wireJson.decodeFromString<PrivateTechniques>(it) }.getOrNull() } ?: techniques.value
        if (repository.draft("quick-log-recovery-v1") == null) {
            val liveIDs = value.quick_logs.orEmpty().map { it.id.lowercase() }.toSet()
            val logs = JsonArray(local.hitsByID.mapNotNull { (id, hits) ->
                id.lowercase().takeIf { it in liveIDs && runCatching { UUID.fromString(it) }.isSuccess }
                    ?.let { jsonObject("id" to it, "hits" to hitPayload(hits)) }
            })
            repository.command("migrate_quick_log_details", jsonObject("techniques" to techniquePayload(local.techniques), "logs" to logs), "quick-log-recovery-v1")
            if (owner.value != uid) return
            repository.saveDraft("quick-log-recovery-v1", "done")
            // The pre-migration snapshot is stale by definition. Keep the device copy until
            // the next ordinary refresh returns the server echo instead of replacing it here.
            quickDetailsMigrationRevision = repository.refreshRevision.value
            return
        }
        val resolved = repository.snapshot.value?.serverTechniques() ?: return
        if (owner.value == uid) {
            quickDetailsMigrationRevision = null
            techniques.value = resolved
            repository.saveDraft("private-techniques", wireJson.encodeToString(PrivateTechniques.serializer(), resolved))
        }
    }
    val goals = MutableStateFlow<List<LocalGoal>>(emptyList())
    val sessionGoals = MutableStateFlow<Map<String, String>>(emptyMap())
    val monthReviewTopics = MutableStateFlow<Map<String, String>>(emptyMap())
    private val monthReviewTopicRequests = mutableSetOf<String>()
    val showOnboardingContacts = MutableStateFlow(false)
    val announcement = MutableStateFlow<String?>(null)
    private var announcementShown = false
    private val announcements get() = app.getSharedPreferences("announcements", Context.MODE_PRIVATE)
    private val backgroundJobs = mutableSetOf<Job>()
    internal fun background(action: suspend () -> Unit): Job {
        val job = viewModelScope.launch {
            try { action() } catch (e: CancellationException) { throw e } catch (e: Exception) { handle(e) }
        }
        backgroundJobs.add(job)
        job.invokeOnCompletion { backgroundJobs.remove(job) }
        return job
    }
    fun setLike(post: String, liked: Boolean) {
        val uid = owner.value ?: return
        val version = (likeVersions[post] ?: 0) + 1
        likeVersions[post] = version
        repository.optimisticLike(post, liked)
        background {
            likeLocks.getOrPut(post) { Mutex() }.withLock {
                if (owner.value != uid || likeVersions[post] != version) return@withLock
                try { repository.command("set_like", jsonObject("post_id" to post, "liked" to liked)) }
                finally {
                    if (owner.value == uid && likeVersions[post] == version) {
                        repository.finishLike(post)
                        repository.refresh()
                    }
                }
            }
        }
    }
    private val activityUndo = QuickLogUndoWindow()
    private var undoExpiry: Job? = null
    fun clearActivityUndo() { undoExpiry?.cancel(); activityUndo.clear(); undoLog.value = null; undoTraining.value = null }
    private fun expireActivityUndo(id: String) {
        undoExpiry?.cancel()
        undoExpiry = viewModelScope.launch {
            kotlinx.coroutines.delay(3000)
            undoLog.value = activityUndo.latest(android.os.SystemClock.elapsedRealtime())
            if (undoTraining.value == id) undoTraining.value = null
        }
    }
    fun quickLog(day: LocalDate = LocalDate.now()): String? {
        val uid = owner.value ?: return null
        if (snapshot.value?.quick_logs == null || day > LocalDate.now() || day < LocalDate.now().minusYears(1)) return null
        val id = UUID.randomUUID().toString()
        repository.optimisticLog(jsonObject("id" to id, "user_id" to uid, "logged_on" to day.toString(), "logged_at" to Instant.now().toString(), "timezone" to timezone))
        undoTraining.value = null; activityUndo.added(id, android.os.SystemClock.elapsedRealtime()); undoLog.value = id; expireActivityUndo(id)
        logSaves[id] = background {
            try {
                try {
                    snapshot.value?.let { syncQuickLogDetails(it, uid) }
                } catch (error: CancellationException) {
                    throw error
                } catch (_: Exception) {
                    // A details migration must not block the day-only private log.
                }
                if (owner.value != uid) return@background
                val fields = mutableMapOf<String, JsonElement>(
                    "id" to JsonPrimitive(id), "logged_on" to JsonPrimitive(day.toString()), "timezone" to JsonPrimitive(timezone)
                )
                if (snapshot.value?.quick_log_details_available == true) {
                    fields["hits"] = JsonArray(emptyList())
                    fields["techniques"] = techniquePayload(techniques.value.techniques)
                }
                repository.command("create_quick_log", JsonObject(fields), "quick:$id")
            } catch (error: CancellationException) {
                throw error
            } catch (error: Exception) {
                repository.hideLog(id); undoLog.value = activityUndo.removed(id, android.os.SystemClock.elapsedRealtime())
                if (owner.value == uid) {
                    if (error is CloudError && error.sessionExpired) repository.clearSession()
                    else message.value = "Couldn't save training. Try again."
                }
            } finally {
                logSaves.remove(id)
                repository.finishLog(id, clearDeletion = false)
                TrainingWidgets.update(app)
            }
        }
        return id
    }
    private val dayQueue = QuickLogDayQueue(app, repository, viewModelScope, { id -> logSaves[id]?.join() }) { id ->
        if (id != null) {
            undoLog.value = activityUndo.removed(id, android.os.SystemClock.elapsedRealtime())
            if (habitLog.value == id) habitLog.value = null
        }
        message.value = "Couldn't save the day. Tap to try again."
    }

    fun toggleQuickLogDay(day: LocalDate): String? {
        if (day.toString() in removingQuickLogDays.value) return null
        if (snapshot.value?.quick_logs == null || day > LocalDate.now() || day < LocalDate.now().minusYears(1)) return null
        val logs = snapshot.value?.quick_logs.orEmpty().filter { it.text("logged_on") == day.toString() }
        if (snapshot.value?.quick_log_day_available == true) {
            val uid = owner.value ?: return null
            val id = dayQueue.toggle(uid, day.toString(), logs)
            if (id != null) {
                undoTraining.value = null
                activityUndo.added(id, android.os.SystemClock.elapsedRealtime())
                undoLog.value = id
                expireActivityUndo(id)
            } else for (log in logs) {
                undoLog.value = activityUndo.removed(log.id, android.os.SystemClock.elapsedRealtime())
                if (habitLog.value == log.id) habitLog.value = null
            }
            return id
        }
        if (logs.isEmpty()) return quickLog(day)
        removeQuickLogs(logs)
        return null
    }

    fun undoQuickLog(id: String) {
        val log = snapshot.value?.quick_logs.orEmpty().firstOrNull { it.id == id } ?: return
        val day = log.text("logged_on")
        if (snapshot.value?.quick_log_day_available == true &&
            snapshot.value?.quick_logs.orEmpty().count { it.text("logged_on") == day } == 1) {
            val uid = owner.value ?: return
            dayQueue.toggle(uid, day, listOf(log), undo = true)
            undoLog.value = activityUndo.removed(id, android.os.SystemClock.elapsedRealtime())
            if (habitLog.value == id) habitLog.value = null
        } else removeQuickLogs(listOf(log))
    }

    /** Untracking clears legacy duplicates too, without touching plans or attendance. */
    private fun removeQuickLogs(logs: List<JsonObject>) {
        val uid = owner.value ?: return
        val day = logs.firstOrNull()?.text("logged_on")?.takeIf(String::isNotBlank) ?: return
        if (day in removingQuickLogDays.value) return
        removingQuickLogDays.value = removingQuickLogDays.value + day
        logs.forEach { log ->
            repository.hideLog(log.id)
            undoLog.value = activityUndo.removed(log.id, android.os.SystemClock.elapsedRealtime())
            if (techniqueLog.value == log.id) techniqueLog.value = null
            if (habitLog.value == log.id) habitLog.value = null
        }
        background {
            try {
                for (log in logs) {
                    try {
                        logSaves[log.id]?.join()
                        if (owner.value != uid) return@background
                        repository.command("delete_quick_log", jsonObject("id" to log.id), "delete-quick:${log.id}")
                    } catch (error: CancellationException) {
                        throw error
                    } catch (error: Exception) {
                        if (owner.value == uid) {
                            repository.optimisticLog(log)
                            if (error is CloudError && error.sessionExpired) { repository.clearSession(); return@background }
                            else message.value = "Couldn't untrack the day. Try again."
                        }
                    } finally {
                        // Keep successful deletions hidden from snapshots started before this tap.
                        repository.finishLog(log.id, clearDeletion = false)
                    }
                }
            } finally {
                if (owner.value == uid) removingQuickLogDays.value = removingQuickLogDays.value - day
                TrainingWidgets.update(app)
            }
        }
    }
    fun markTrainingDone(id: String) = run {
        val action = UUID.randomUUID().toString()
        command("mark_training_done", jsonObject("session_id" to id, "action_id" to action, "timezone" to timezone), "done:$action")
        undoLog.value = null; undoTraining.value = action; expireActivityUndo(action)
        TrainingWidgets.update(app)
    }

    suspend fun trainingMemoryPostID(sessionID: String): String? {
        val uid = owner.value ?: return null
        val value = snapshot.value ?: return null
        if (value.trainingMemoryAction(sessionID, uid) != TrainingMemoryAction.View) return null
        val id = value.posts.firstOrNull { it.text("session_id") == sessionID }?.id
            ?: repository.backend.trainingMemoryPostID(sessionID)
        return id?.takeIf { owner.value == uid }
    }

    /** Complete attendance before offering the private reflection or public share flow. */
    suspend fun completeTrainingSession(id: String): Boolean {
        val uid = owner.value ?: return false
        val current = snapshot.value ?: return false
        val session = current.session(id) ?: return false
        val embedded = (session["session_participants"] as? JsonArray).orEmpty().mapNotNull { it as? JsonObject }
        val eligible = (current.participants.filter { it.text("session_id") == id } + embedded).any {
            it.text("user_id") == uid && it.text("rsvp") == "going" && !it.flag("attended")
        }
        if (!eligible && session.text("status") == "completed") return true
        val action = UUID.randomUUID().toString()
        val receipt = repository.command(
            "mark_training_done",
            jsonObject("session_id" to id, "action_id" to action, "timezone" to timezone),
            "done:$action",
        )
        if (owner.value != uid) return false
        repository.confirmTrainingDone(id, uid)
        if (receipt["session"] is JsonObject) background { refreshConfirmed(uid) } else refreshConfirmed(uid)
        undoLog.value = null
        undoTraining.value = action
        expireActivityUndo(action)
        TrainingWidgets.update(app)
        return true
    }

    suspend fun addBadHabit(title: String): Boolean {
        val uid = owner.value ?: return false
        val clean = title.trim()
        if (clean.codePointCount(0, clean.length) !in 1..80) return false
        val value = snapshot.value ?: return false
        if (!value.privateReflectionsAvailable) return false
        if (value.badHabits().any { it.title.equals(clean, ignoreCase = true) }) return true
        val result = repository.command("add_bad_habit", jsonObject("title" to clean))
        if (owner.value != uid) return false
        val id = result.text("id")
        if (id.isBlank()) return false
        repository.confirmBadHabit(jsonObject("id" to id, "title" to clean, "created_at" to Instant.now().toString()))
        background { if (owner.value == uid) refreshConfirmed(uid) }
        return true
    }

    suspend fun deleteBadHabit(id: String): Boolean {
        val uid = owner.value ?: return false
        if (snapshot.value?.bad_habit_removal_available != true) return false
        repository.command("delete_bad_habit", jsonObject("habit_id" to id), "delete-bad-habit:$id")
        if (owner.value != uid) return false
        repository.confirmDeletedBadHabit(id)
        refreshConfirmed(uid)
        return true
    }

    suspend fun saveQuickLogHabits(
        logID: String,
        original: Map<String, BadHabitOutcome>,
        outcomes: Map<String, BadHabitOutcome>,
        newHabit: BadHabit?,
    ): Boolean {
        val uid = owner.value ?: return false
        if (snapshot.value?.quickLogHabitsAvailable != true || outcomes.values.any { it == BadHabitOutcome.Untracked }) return false
        snapshot.value?.quick_logs?.firstOrNull { it.id == logID }?.let { dayQueue.awaitDay(it.text("logged_on")) }
        logSaves[logID]?.join()
        if (owner.value != uid || snapshot.value?.quick_logs.orEmpty().none { it.id == logID }) return false
        val edited = (original.keys + outcomes.keys).filter { original[it] != outcomes[it] }
        val changes = JsonObject(edited.associateWith { id ->
            outcomes[id]?.let { JsonPrimitive(it.wireName) } ?: JsonNull
        })
        val payload = buildMap<String, JsonElement> {
            put("id", JsonPrimitive(logID))
            put("changes", changes)
            newHabit?.let { put("new_habit", jsonObject("id" to it.id, "title" to it.title)) }
        }
        val result = repository.command("save_quick_log_habits", JsonObject(payload))
        if (owner.value != uid) return false
        newHabit?.let {
            repository.confirmBadHabit(jsonObject("id" to it.id, "title" to it.title, "created_at" to it.createdAt.toString()))
        }
        repository.confirmQuickLogHabits(logID, result["log"] as? JsonObject, result["outcomes"] as? JsonObject ?: JsonObject(emptyMap()))
        background { if (owner.value == uid) refreshConfirmed(uid) }
        return true
    }

    suspend fun savePrivateReflection(
        sessionID: String,
        note: String,
        outcomes: Map<String, BadHabitOutcome>,
        newHabits: List<BadHabit>,
    ): Boolean {
        val uid = owner.value ?: return false
        val clean = note.trim()
        val value = snapshot.value ?: return false
        if (!value.canReflect(uid, sessionID) || clean.length > 4_000 || newHabits.size > 20 ||
            outcomes.values.any { it == BadHabitOutcome.Untracked }
        ) return false
        val payload = jsonObject(
            "session_id" to sessionID,
            "note" to clean,
            "new_habits" to JsonArray(newHabits.map { jsonObject("id" to it.id, "title" to it.title) }),
            "check_ins" to JsonArray(outcomes.map { (habitID, outcome) ->
                jsonObject("habit_id" to habitID, "outcome" to outcome.wireName)
            }),
        )
        val result = repository.command("save_private_reflection", payload)
        if (owner.value != uid) return false
        repository.confirmPrivateReflection(
            sessionID = sessionID,
            reflectionID = result.text("id").ifBlank { sessionID },
            note = clean,
            outcomes = outcomes.mapValues { it.value.wireName },
            newHabits = newHabits.map { jsonObject("id" to it.id, "title" to it.title) },
        )
        background { if (owner.value == uid) refreshConfirmed(uid) }
        return true
    }

    /** Accepted commands stay visible offline; a later normal refresh reconciles them. */
    private suspend fun refreshConfirmed(uid: String) {
        try {
            repository.refresh()
        } catch (error: CancellationException) {
            throw error
        } catch (error: CloudError) {
            if (error.sessionExpired) throw error
        } catch (_: Exception) {
            // The repository's confirmed overlay is the acknowledged state until reconnect.
        }
    }
    fun undoTrainingDone() {
        val id = undoTraining.value ?: return
        undoTraining.value = null
        background { command("undo_training_done", jsonObject("action_id" to id)); TrainingWidgets.update(app) }
    }
    fun checkAnnouncement(snapshot: SocialSnapshot, uid: String) {
        if (!contactDiscoveryLoaded.value) return
        val answered = listOf("stamps", "monkey", "widget").filter { announcements.getBoolean(AnnouncementPolicy.preferenceKey(uid, it), false) }.toSet()
        val hasWidget = runCatching { TrainingWidgets.hasRhythm(app) }.getOrNull()
        val needsPhone = contactDiscovery.value?.flag("phone_confirmed") == false && !announcements.getBoolean("$uid:phone", false)
        val next = if (needsPhone && !announcementShown) "phone" else AnnouncementPolicy.next(uid, repository.snapshotOwner.value, snapshot.person(uid), answered, snapshot.quick_logs != null, hasWidget, announcementShown)
        if (showOnboardingContacts.value || busy.value || techniqueLog.value != null || habitLog.value != null || announcement.value != null) return
        if (next != null) { announcementShown = true; announcement.value = next }
        else if (contactDiscovery.value?.flag("phone_confirmed") == true && !announcements.getBoolean("$uid:contacts-permission", false)) requestContactPermission.value = true
    }
    val showStatsProgress = MutableStateFlow(false)
    val showStatsActivity = MutableStateFlow(false)
    private var onboardingIntroductions = false
    val isOnboardingIntroduction get() = onboardingIntroductions
    fun answerAnnouncement(kind: String) {
        owner.value?.let { uid -> announcements.edit().putBoolean(if (kind == "phone") "$uid:phone" else AnnouncementPolicy.preferenceKey(uid, kind), true).apply() }
        announcement.value = if (onboardingIntroductions) AnnouncementPolicy.nextOnboardingStep(kind) else null
        if (kind == "stamps") { onboardingIntroductions = false; requestContactPermission.value = true }
    }
    fun completedProfileSetup() { showOnboardingContacts.value = false; announcementShown = true; answerAnnouncement("monkey"); onboardingIntroductions = true; announcement.value = "widget" }
    fun finishContactOnboarding() { showOnboardingContacts.value = false; onboardingIntroductions = true; announcement.value = "widget" }
    fun finishContactPermissionPrompt() {
        owner.value?.let { announcements.edit().putBoolean("$it:contacts-permission", true).apply() }
        requestContactPermission.value = false
    }
    suspend fun loadGoals() {
        val local = repository.draft("private-techniques")?.let { runCatching { wireJson.decodeFromString<PrivateTechniques>(it) }.getOrNull() } ?: PrivateTechniques()
        techniques.value = snapshot.value?.serverTechniques() ?: local
        val saved = repository.draft("local-goals")
        val store = saved?.let { raw ->
            runCatching { wireJson.decodeFromString<LocalGoalStore>(raw) }.getOrNull()
                ?: runCatching { LocalGoalStore(wireJson.decodeFromString<List<LocalGoal>>(raw)) }.getOrNull()
        } ?: LocalGoalStore()
        goals.value = store.goals
        sessionGoals.value = store.sessionGoals.filterValues { goalID -> store.goals.any { it.id == goalID } }
    }
    suspend fun saveGoals(value: List<LocalGoal>) {
        val uid = owner.value ?: return
        val transient = value.flatMapTo(linkedSetOf()) { it.mediaPaths() }
        val durable = withContext(Dispatchers.IO) {
            val root = java.io.File(app.noBackupFilesDir, "goals/$uid").apply { mkdirs() }.canonicalFile
            fun keep(path: String): String {
                val file = java.io.File(path).canonicalFile
                if (file.parentFile == root) return file.absolutePath
                require(file.isFile) { "One of this goal's attachments is no longer available." }
                val extension = file.extension.lowercase().ifBlank { if (SessionMedia.isVideo(path)) "mp4" else "jpg" }
                val digest = java.security.MessageDigest.getInstance("SHA-256")
                file.inputStream().buffered().use { input ->
                    val buffer = ByteArray(DEFAULT_BUFFER_SIZE)
                    while (true) {
                        val count = input.read(buffer)
                        if (count < 0) break
                        digest.update(buffer, 0, count)
                    }
                }
                val hash = digest.digest().joinToString("") { "%02x".format(it.toInt() and 0xff) }
                val target = java.io.File(root, "$hash.$extension")
                if (!target.exists()) file.copyTo(target)
                return target.absolutePath
            }
            value.map { goal -> goal.copy(parts = goal.parts.map { part -> part.copy(noteItems = part.noteItems.map { note -> note.copy(photos = note.photos.map(::keep), videos = note.videos.map(::keep)) }) }) }
        }
        require(owner.value == uid) { "Sign-in changed. Try again." }
        val ids = durable.mapTo(hashSetOf()) { it.id }
        val mapping = sessionGoals.value.filterValues(ids::contains)
        persistGoalStore(durable, mapping)
        goals.value = durable
        sessionGoals.value = mapping
        withContext(Dispatchers.IO) {
            val root = java.io.File(app.noBackupFilesDir, "goals/$uid").canonicalFile
            val kept = durable.flatMapTo(hashSetOf()) { it.mediaPaths() }.mapTo(hashSetOf()) { java.io.File(it).canonicalPath }
            root.listFiles().orEmpty().filter { it.canonicalPath !in kept }.forEach { it.delete() }
            val imports = java.io.File(app.noBackupFilesDir, "photos/$uid").canonicalFile
            transient.map { java.io.File(it) }.mapNotNull { runCatching { it.canonicalFile }.getOrNull() }
                .filter { it.parentFile == imports && it.canonicalPath !in kept }.forEach { it.delete() }
        }
    }
    private suspend fun persistGoalStore(value: List<LocalGoal>, mapping: Map<String, String>) {
        repository.saveDraft("local-goals", wireJson.encodeToString(LocalGoalStore.serializer(), LocalGoalStore(value, mapping)))
    }
    suspend fun attachGoalToSessions(goalID: String, sessionIDs: Collection<String>) {
        if (sessionIDs.isEmpty() || goals.value.none { it.id == goalID }) return
        val next = sessionGoals.value + sessionIDs.associateWith { goalID }
        persistGoalStore(goals.value, next)
        sessionGoals.value = next
    }
    fun discardGoalDraftMedia(uid: String, paths: Collection<String>) {
        viewModelScope.launch(Dispatchers.IO) {
            val root = java.io.File(app.noBackupFilesDir, "photos/$uid").canonicalFile
            paths.map { java.io.File(it) }.mapNotNull { runCatching { it.canonicalFile }.getOrNull() }
                .filter { it.parentFile == root }.forEach { it.delete() }
        }
    }
    fun monthReview(period: MonthReviewPeriod, value: SocialSnapshot, uid: String): MonthReview {
        val answer = when {
            !monthReviewTopics.value.containsKey(period.key) -> MonthReviewTopicAnswer.Unavailable
            monthReviewTopics.value[period.key].isNullOrEmpty() -> MonthReviewTopicAnswer.None
            else -> MonthReviewTopicAnswer.Topic(monthReviewTopics.value.getValue(period.key))
        }
        return MonthReview.make(period, value, uid, techniques.value, goals.value, answer)
    }
    /** Fetches at most one durable answer per account/month; failure keeps the local guess. */
    fun loadMonthReviewTopic(period: MonthReviewPeriod, value: SocialSnapshot, uid: String) {
        if (owner.value != uid || !monthReviewTopicRequests.add(period.key)) return
        viewModelScope.launch {
            val key = "month-review-topic:${period.key}"
            try {
                val saved = repository.draft(key)
                if (owner.value != uid) return@launch
                if (saved != null) {
                    monthReviewTopics.value = monthReviewTopics.value + (period.key to saved)
                    return@launch
                }
                val entries = monthReview(period, value, uid).topicEntries
                if (entries.isEmpty()) return@launch
                val topic = try { repository.backend.monthReviewTopic(entries) } catch (e: CancellationException) { throw e } catch (_: Exception) { return@launch }
                if (owner.value != uid) return@launch
                val result = topic.orEmpty()
                repository.saveDraft(key, result)
                if (owner.value == uid) monthReviewTopics.value = monthReviewTopics.value + (period.key to result)
            } finally {
                monthReviewTopicRequests.remove(period.key)
            }
        }
    }
    fun notification(intent: android.content.Intent) {
        val recipient = intent.getStringExtra("recipient") ?: return
        if (recipient != repository.backend.identity) { return }
        val kind = intent.getStringExtra("kind") ?: return
        if (kind == "month_review") {
            notificationTap.value = kind to ""
            return
        }
        val id = intent.getStringExtra("entity_id") ?: return
        if (runCatching { UUID.fromString(id) }.isSuccess) notificationTap.value = kind to id
    }
    val linkVersion = MutableStateFlow(0)
    suspend fun sessionInvitationURL(id: String, allowLegacy: Boolean = false): String? {
        val uid = owner.value ?: return null
        fun eligible(): Boolean = snapshot.value?.session(id)?.let { it.text("organizer") == uid && it.text("status") == "planned" } == true
        if (!eligible()) return null
        val url = invitationLinks.url(id, uid) {
            val result = try {
                repository.command("prepare_session_token", jsonObject("session_id" to id), "prepare-session:$id")
            } catch (error: CloudError) {
                if (!allowLegacy) return@url null
                if (!error.message.orEmpty().contains("unknown command", ignoreCase = true)) throw error
                repository.command("session_token", jsonObject("session_id" to id), "legacy-session-share:$id:${UUID.randomUUID()}")
            }
            if (owner.value != uid) return@url null
            val token = result.text("token")
            val expires = runCatching { Instant.parse(result.text("expires_at")) }.getOrNull() ?: Instant.now().plusSeconds(300)
            if (token.isBlank()) null else SessionInvitationLinkCache.Link(
                InvitationLinks.make(Invitation("session", token), BuildConfig.APP_LINK_HOST, BuildConfig.APP_LINKS_ENABLED), expires
            )
        }
        return url?.takeIf { owner.value == uid && eligible() }
    }
    fun prepareSessionInvitation(id: String) { viewModelScope.launch { runCatching { sessionInvitationURL(id) } } }
    fun addComment(post: String, body: String, intent: String, complete: (Result<String>) -> Unit) {
        val uid = owner.value ?: return complete(Result.failure(CloudError.expired()))
        val localID = "local-$intent"
        repository.optimisticComment(jsonObject("id" to localID, "client_id" to localID, "post_id" to post, "author" to uid,
            "body" to body, "created_at" to Instant.now().toString(), "pending" to true))
        viewModelScope.launch {
            val savedID = try {
                val saved = repository.command("add_comment", jsonObject("post_id" to post, "body" to body), "comment:$intent")
                if (owner.value != uid) throw CloudError.expired()
                saved.text("id").ifBlank { localID }
            } catch (e: CancellationException) { repository.removeComment(localID); throw e }
            catch (e: Exception) { repository.removeComment(localID); complete(Result.failure(e)); handle(e); return@launch }
            repository.commitComment(localID, savedID)
            complete(Result.success(savedID))
            var hydrated = false
            try { repository.hydratePost(post); hydrated = true }
            catch (e: CancellationException) { throw e }
            catch (_: Exception) { /* The accepted local row remains until a later refresh returns its server echo. */ }
            finally { if (hydrated) repository.finishComment(localID) }
        }
    }
    val jobs = owner.flatMapLatest { id -> if (id == null) flowOf(emptyList()) else app.database.dao().jobs(id) }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5000), emptyList())
    init {
        viewModelScope.launch {
            var previous = repository.owner.value
            repository.owner.collect { current ->
                val departed = previous
                previous = current
                if (departed != null && departed != current) withContext(Dispatchers.IO) {
                    java.io.File(app.cacheDir, "resumable/$departed").deleteRecursively()
                    trainingPhotos.clear(departed)
                    java.io.File(app.cacheDir, "private-videos/$departed").deleteRecursively()
                }
            }
        }
        viewModelScope.launch {
            repository.refreshRevision.collect { revision ->
                if (revision > 0) {
                    repository.owner.value?.let { trainingPhotos.retain(it) }
                    try { repository.refreshPrivateHistory() }
                    catch (e: CancellationException) { throw e }
                    catch (_: Exception) { /* Keep cached history and retry with the next refresh. */ }
                }
            }
        }
        viewModelScope.launch { owner.collect { uid ->
            if (uid == null) dayQueue.attach(null)
            openMatRequest++; openMatBoard.value = null; openMatError.value = null; openMatGym = null; openMatCity = null; clearActivityUndo(); removingQuickLogDays.value = emptySet()
            techniqueListVersion++; techniqueHitVersions.clear(); techniqueHitLocks.clear()
            onboardingIntroductions = false; gymMates.value = emptyList(); contactSuggestions.value = emptyList(); suggestionsLoaded = null
            announcementShown = false; announcement.value = null; habitLog.value = null; showStatsActivity.value = false; showStatsProgress.value = false
            contactDiscovery.value = null; contactDiscoveryLoaded.value = false; requestContactPermission.value = false
            monthReviewTopics.value = emptyMap(); monthReviewTopicRequests.clear()
            quickDetailsSync?.cancel(); quickDetailsMigrationRevision = null; invitationLinks.reset(uid)
            if (uid == null) { showOnboardingContacts.value = false; announcement.value = null }
            else viewModelScope.launch { loadContactDiscovery() }
        } }
        var detailsRevision: Pair<String, Long>? = null
        viewModelScope.launch { snapshot.collectLatest { value ->
            if (value != null && repository.snapshotOwner.value == owner.value) {
                ready.value = true
                val uid = owner.value
                if (uid != null && value.quick_log_day_available) dayQueue.attach(uid)
                kotlinx.coroutines.delay(120)
                if (uid != null) syncAccountCalendar(uid)
                val revision = uid?.let { it to repository.refreshRevision.value }
                if (uid != null && revision != detailsRevision && quickDetailsSync?.isActive != true) {
                    detailsRevision = revision
                    quickDetailsSync = viewModelScope.launch { try { syncQuickLogDetails(value, uid) } catch (e: CancellationException) { throw e } catch (_: Exception) { /* Keep the local recovery copy; a later snapshot or edit retries. */ } }
                }
            }
            TrainingWidgets.update(app)
        } }
        viewModelScope.launch {
            try { repository.restore() } catch (e: Exception) { handle(e) } finally { ready.value = true }
            accountCalendar.cleanupInactive(owner.value)
        }
    }
    fun run(action: suspend () -> Unit) {
        if (busy.value) return
        viewModelScope.launch {
            busy.value = true
            try { action() } catch (e: CancellationException) { throw e } catch (e: Exception) { handle(e) } finally { busy.value = false }
        }
    }
    /** Keep destructive confirmations open on failure and navigate only after the command succeeds. */
    fun run(onSuccess: () -> Unit, action: suspend () -> Unit) {
        if (busy.value) return
        viewModelScope.launch {
            busy.value = true
            try {
                action()
                onSuccess()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                handle(e)
            } finally {
                busy.value = false
            }
        }
    }
    private suspend fun handle(e: Exception) {
        if (e is CloudError && e.sessionExpired) repository.clearSession()
        error.value = (e as? CloudError)?.message ?: e.message?.takeIf { e is IllegalArgumentException } ?: "Could not connect. Check your connection and try again."
    }
    /** Cached Activity remains usable offline; the saved-training banner is the retry UI. */
    fun refresh() {
        if (busy.value) return
        viewModelScope.launch {
            busy.value = true
            try {
                repository.refresh()
                loadOpenMats()
            } catch (error: CancellationException) {
                throw error
            } catch (error: Exception) {
                if (error is CloudError && error.sessionExpired) repository.clearSession()
                // A normal connection failure is already represented by repository.offline.
            } finally {
                busy.value = false
            }
        }
    }
    fun receiveLink(url: String) {
        try { repository.receiveLink(url, BuildConfig.APP_LINK_HOST); linkVersion.value++ } catch (e: Exception) { error.value = e.message }
    }
    private val linkLock = kotlinx.coroutines.sync.Mutex()
    fun redeemPending() {
        viewModelScope.launch {
            if (!linkLock.tryLock()) return@launch
            try {
                repository.redeemPending(BuildConfig.APP_LINK_HOST)?.let {
                    val kind = when (it.invitation.kind) { "friend" -> "friend"; "goal" -> "goal_share"; else -> "invite" }
                    if (it.id.isNotBlank()) notificationTap.value = kind to it.id
                    message.value = "Invitation opened. See you on the mat."
                }
            } catch (e: CancellationException) { throw e } catch (e: Exception) { handle(e) } finally { linkLock.unlock() }
        }
    }
    fun signIn(context: Context) = run {
        require(BuildConfig.SUPABASE_URL.startsWith("https://") && BuildConfig.GOOGLE_WEB_CLIENT_ID.isNotBlank()) { "Google sign-in is not configured for this build yet." }
        repository.backend.requireGoogleSignIn()
        val nonce = Base64.getUrlEncoder().withoutPadding().encodeToString(ByteArray(32).also { SecureRandom().nextBytes(it) })
        val option = GetSignInWithGoogleOption.Builder(BuildConfig.GOOGLE_WEB_CLIENT_ID).setNonce(SessionRepository.sha256(nonce.toByteArray())).build()
        try {
            val result = CredentialManager.create(context).getCredential(context, GetCredentialRequest.Builder().addCredentialOption(option).build())
            val credential = result.credential
            require(credential is CustomCredential && credential.type == GoogleIdTokenCredential.TYPE_GOOGLE_ID_TOKEN_CREDENTIAL) { "Google could not complete sign-in." }
            val token = GoogleIdTokenCredential.createFrom(credential.data).idToken
            repository.backend.signIn(token, nonce)
            repository.signedIn()
        } catch (_: GetCredentialCancellationException) { /* Explicit cancellation returns to Welcome. */ }
        catch (_: NoCredentialException) { throw CloudError("Add a Google account to your device, then try signing in again.") }
    }
    fun finishGalleryPreviews(owner: String, keys: List<String>, paths: List<String>) {
        viewModelScope.launch(Dispatchers.IO) {
            paths.forEachIndexed { index, path ->
                val file = java.io.File(path)
                try { keys.getOrNull(index)?.let { repository.uploadTrainingPreview(file, it, owner, app.cacheDir) } }
                finally { file.delete() }
            }
        }
    }

    suspend fun command(operation: String, payload: JsonObject, intent: String = UUID.randomUUID().toString(), refresh: Boolean = true): JsonObject {
        val uid = owner.value
        val result = repository.command(operation, payload, intent)
        if (operation == "block_user" && uid != null && owner.value == uid) {
            val target = payload.text("user_id")
            gymMates.value = gymMates.value.filterNot { it.id == target }
            saveContactSuggestions(contactSuggestions.value.filterNot { it.id == target }, uid)
        }
        if (refresh && result["session"] is JsonObject) background { repository.refresh() }
        else if (refresh) repository.refresh()
        return result
    }
    fun signOut() = run { signOutSession() }
    suspend fun signOutSession() {
        backgroundJobs.toList().forEach { it.cancel() }; goals.value = emptyList(); sessionGoals.value = emptyMap(); techniques.value = PrivateTechniques(); techniqueLog.value = null; habitLog.value = null; undoLog.value = null; undoTraining.value = null; announcement.value = null
        val previous = owner.value
        if (previous != null) WorkManager.getInstance(app).cancelAllWorkByTag("account:$previous")
        repository.clearSession { PushCoordinator.unregister(app) }
        accountCalendar.cleanupInactive(null)
        TrainingWidgets.update(app)
        previous?.let { withContext(Dispatchers.IO) { java.io.File(app.noBackupFilesDir, "photos/$it").deleteRecursively(); trainingPhotos.clear(it); java.io.File(app.cacheDir, "resumable/$it").deleteRecursively(); java.io.File(app.cacheDir, "private-videos/$it").deleteRecursively(); java.io.File(app.cacheDir, "camera").deleteRecursively(); java.io.File(app.cacheDir, "stories/$previous").deleteRecursively(); java.io.File(app.cacheDir, "exports/$previous").deleteRecursively() } }
        runCatching { CredentialManager.create(app).clearCredentialState(ClearCredentialStateRequest()) }
    }
    fun deleteAccount(onSuccess: () -> Unit = {}) = run(onSuccess) {
        backgroundJobs.toList().forEach { it.cancel() }; goals.value = emptyList(); sessionGoals.value = emptyMap(); techniques.value = PrivateTechniques(); techniqueLog.value = null; habitLog.value = null; undoLog.value = null; undoTraining.value = null; announcement.value = null
        val previous = owner.value
        repository.clearSession(delete = true) { PushCoordinator.unregister(app) }
        accountCalendar.cleanupInactive(null)
        if (previous != null) {
            app.deleteSharedPreferences("quick-log-days-$previous")
            waitlistPreferences.edit().remove(previous).apply()
            announcements.edit().apply { announcements.all.keys.filter { it.startsWith("$previous:") }.forEach { remove(it) } }.apply()
            WorkManager.getInstance(app).cancelAllWorkByTag("account:$previous")
            withContext(Dispatchers.IO) { java.io.File(app.noBackupFilesDir, "photos/$previous").deleteRecursively(); java.io.File(app.noBackupFilesDir, "goals/$previous").deleteRecursively(); trainingPhotos.clear(previous); java.io.File(app.cacheDir, "private-videos/$previous").deleteRecursively(); java.io.File(app.cacheDir, "camera").deleteRecursively(); java.io.File(app.cacheDir, "stories/$previous").deleteRecursively(); java.io.File(app.cacheDir, "exports/$previous").deleteRecursively() }
        }
        runCatching { CredentialManager.create(app).clearCredentialState(ClearCredentialStateRequest()) }
    }
    suspend fun enqueuePublish(session: String, caption: String, attendees: Set<String>, photo: String?, jobID: String) {
        val owner = owner.value ?: throw CloudError.expired()
        val existing = app.database.dao().job(jobID)
        val job = existing ?: PublishJob(jobID, owner, session, caption, JsonArray(attendees.sorted().map { JsonPrimitive(it) }).toString(), photo)
        require(job.owner == owner) { "Sign-in changed. Please try again." }
        app.database.dao().saveJob(job.copy(state = "pending", error = null))
        PublishWorker.enqueue(app, job)
        message.value = "Your memory is uploading. You can keep browsing."
    }
    fun retryPublish(job: PublishJob) = run {
        require(job.owner == owner.value)
        app.database.dao().saveJob(job.copy(state = "pending", error = null))
        PublishWorker.enqueue(app, job)
    }
    val timezone get() = ZoneId.systemDefault().id
}
