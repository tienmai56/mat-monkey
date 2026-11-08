package com.tienmai.matmonkey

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
    val snapshot = repository.snapshot
    val owner = repository.owner
    val offline = repository.offline
    val busy = MutableStateFlow(false)
    val message = MutableStateFlow<String?>(null)
    val error = MutableStateFlow<String?>(null)
    val ready = MutableStateFlow(false)
    val notificationTap = MutableStateFlow<Pair<String, String>?>(null)
    val widgetRequest = MutableStateFlow<Triple<String, String?, String?>?>(null)
    fun widget(intent: android.content.Intent) {
        val action = intent.action ?: return
        if (action in setOf("com.tienmai.matmonkey.WIDGET_LOG", "com.tienmai.matmonkey.WIDGET_OPEN")) {
            widgetRequest.value = Triple(action, intent.getStringExtra("widget_session"), intent.getStringExtra("widget_owner"))
        }
    }
    data class OpenMatsVisit(val owner: String, val joined: Boolean = false, val saving: Boolean = false,
        val confirmation: Boolean = false, val requestNotifications: Boolean = false)
    val openMats = MutableStateFlow<OpenMatsVisit?>(null)
    private val waitlistPreferences get() = app.getSharedPreferences("open-mats", Context.MODE_PRIVATE)
    fun settleOpenMats() { openMats.value = openMats.value?.copy(confirmation = false, requestNotifications = false) }
    fun notificationsRequested() { openMats.value = openMats.value?.copy(requestNotifications = false) }
    fun joinOpenMats() {
        val uid = owner.value ?: return
        val state = openMats.value?.takeIf { it.owner == uid && !it.joined && !it.saving } ?: return
        openMats.value = state.copy(saving = true)
        background {
            try {
                val result = repository.command("set_open_mat_waitlist", jsonObject("joined" to true), "open-mats:$uid")
                require(result.flag("joined")) { "Couldn't join the list. Try again." }
                if (owner.value == uid) {
                    waitlistPreferences.edit().putBoolean(uid, true).apply()
                    openMats.value = state.copy(joined = true, confirmation = true, requestNotifications = true)
                }
            } finally { if (owner.value == uid) openMats.value = openMats.value?.copy(saving = false) }
        }
    }
    val undoLog = MutableStateFlow<String?>(null)
    val undoTraining = MutableStateFlow<String?>(null)
    private val logSaves = mutableMapOf<String, Job>()
    private val likeLocks = mutableMapOf<String, Mutex>()
    private val likeVersions = mutableMapOf<String, Int>()
    private val focusLocks = mutableMapOf<String, Mutex>()
    private val focusVersions = mutableMapOf<String, Int>()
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
    suspend fun saveTechniques(value: PrivateTechniques) {
        repository.saveDraft("private-techniques", wireJson.encodeToString(PrivateTechniques.serializer(), value)); techniques.value = value
    }
    val goals = MutableStateFlow<List<LocalGoal>>(emptyList())
    val showOnboardingContacts = MutableStateFlow(false)
    val announcement = MutableStateFlow<String?>(null)
    private var announcementShown = false
    private val announcements get() = app.getSharedPreferences("announcements", Context.MODE_PRIVATE)
    private val backgroundJobs = mutableSetOf<Job>()
    private fun background(action: suspend () -> Unit): Job {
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
    fun quickLog(day: LocalDate = LocalDate.now()) {
        val uid = owner.value ?: return
        if (snapshot.value?.quick_logs == null) return
        val id = UUID.randomUUID().toString()
        repository.optimisticLog(jsonObject("id" to id, "user_id" to uid, "logged_on" to day.toString(), "logged_at" to Instant.now().toString(), "timezone" to timezone))
        undoLog.value = id
        logSaves[id] = background {
            try {
                repository.command("create_quick_log", jsonObject("id" to id, "logged_on" to day.toString(), "timezone" to timezone), "quick:$id")
                repository.refresh()
            } catch (e: Exception) {
                repository.hideLog(id); if (undoLog.value == id) undoLog.value = null
                throw e
            } finally { repository.finishLog(id, clearDeletion = false); TrainingWidgets.update(app) }
        }
    }
    fun undoQuickLog(id: String) {
        val uid = owner.value ?: return
        val old = snapshot.value?.quick_logs.orEmpty().firstOrNull { it.id == id }
        repository.hideLog(id); if (undoLog.value == id) undoLog.value = null
        background {
            logSaves[id]?.join()
            if (owner.value != uid) return@background
            try { repository.command("delete_quick_log", jsonObject("id" to id), "delete-quick:$id"); repository.refresh() }
            catch (e: Exception) { old?.let(repository::optimisticLog); throw e }
            finally { repository.finishLog(id); TrainingWidgets.update(app) }
        }
    }
    fun markTrainingDone(id: String) = run {
        val action = UUID.randomUUID().toString()
        command("mark_training_done", jsonObject("session_id" to id, "action_id" to action, "timezone" to timezone), "done:$action")
        undoTraining.value = action
        TrainingWidgets.update(app)
    }
    fun undoTrainingDone() {
        val id = undoTraining.value ?: return
        undoTraining.value = null
        background { command("undo_training_done", jsonObject("action_id" to id)); TrainingWidgets.update(app) }
    }
    fun checkAnnouncement(snapshot: SocialSnapshot, uid: String) {
        val answered = listOf("monkey", "extras", "widget").filter { announcements.getBoolean(AnnouncementPolicy.preferenceKey(uid, it), false) }.toSet()
        val hasWidget = runCatching { TrainingWidgets.hasRhythm(app) }.getOrNull()
        val next = AnnouncementPolicy.next(uid, repository.snapshotOwner.value, snapshot.person(uid), answered, snapshot.quick_logs != null, hasWidget, announcementShown)
        if (showOnboardingContacts.value) return
        if (next != null) { announcementShown = true; announcement.value = next }
    }
    fun answerAnnouncement(kind: String) {
        owner.value?.let { announcements.edit().putBoolean(AnnouncementPolicy.preferenceKey(it, kind), true).apply() }
        announcement.value = null
    }
    fun completedProfileSetup() { showOnboardingContacts.value = true; announcementShown = true; answerAnnouncement("monkey"); answerAnnouncement("extras") }
    fun finishContactOnboarding() { showOnboardingContacts.value = false; announcement.value = "widget" }
    suspend fun loadGoals() { techniques.value = repository.draft("private-techniques")?.let { runCatching { wireJson.decodeFromString<PrivateTechniques>(it) }.getOrNull() } ?: PrivateTechniques(); goals.value = repository.draft("local-goals")?.let { runCatching { wireJson.decodeFromString<List<LocalGoal>>(it) }.getOrNull() }.orEmpty() }
    suspend fun saveGoals(value: List<LocalGoal>) {
        val uid = owner.value ?: return
        val durable = withContext(Dispatchers.IO) {
            val root = java.io.File(app.noBackupFilesDir, "goals/$uid").apply { mkdirs() }
            fun keep(path: String): String {
                val file = java.io.File(path)
                if (file.parentFile == root) return path
                return java.io.File(root, file.name).also { target -> if (!target.exists()) file.copyTo(target) }.absolutePath
            }
            value.map { goal -> goal.copy(parts = goal.parts.map { part -> part.copy(noteItems = part.noteItems.map { note -> note.copy(photos = note.photos.map(::keep), videos = note.videos.map(::keep)) }) }) }
        }
        require(owner.value == uid) { "Sign-in changed. Try again." }
        repository.saveDraft("local-goals", wireJson.encodeToString(kotlinx.serialization.builtins.ListSerializer(LocalGoal.serializer()), durable))
        goals.value = durable
    }
    fun notification(intent: android.content.Intent) {
        val recipient = intent.getStringExtra("recipient") ?: return
        if (recipient != repository.backend.identity) { return }
        val kind = intent.getStringExtra("kind") ?: return
        val id = intent.getStringExtra("entity_id") ?: return
        if (runCatching { UUID.fromString(id) }.isSuccess) notificationTap.value = kind to id
    }
    val linkVersion = MutableStateFlow(0)
    val jobs = owner.flatMapLatest { id -> if (id == null) flowOf(emptyList()) else app.database.dao().jobs(id) }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5000), emptyList())
    init { viewModelScope.launch { owner.collect { uid ->
        openMats.value = uid?.let { OpenMatsVisit(it, waitlistPreferences.getBoolean(it, false)) }
        if (uid == null) { showOnboardingContacts.value = false; announcement.value = null }
    } }; viewModelScope.launch { snapshot.collect { if (it != null && repository.snapshotOwner.value == owner.value) ready.value = true; TrainingWidgets.update(app) } }; viewModelScope.launch { try { repository.restore() } catch (e: Exception) { handle(e) } finally { ready.value = true } } }
    fun run(action: suspend () -> Unit) {
        if (busy.value) return
        viewModelScope.launch {
            busy.value = true
            try { action() } catch (e: CancellationException) { throw e } catch (e: Exception) { handle(e) } finally { busy.value = false }
        }
    }
    private suspend fun handle(e: Exception) {
        if (e is CloudError && e.sessionExpired) repository.clearSession()
        error.value = (e as? CloudError)?.message ?: e.message?.takeIf { e is IllegalArgumentException } ?: "Could not connect. Check your connection and try again."
    }
    fun refresh() = run { repository.refresh() }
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
    suspend fun command(operation: String, payload: JsonObject, intent: String = UUID.randomUUID().toString(), refresh: Boolean = true): JsonObject {
        val result = repository.command(operation, payload, intent)
        if (refresh) repository.refresh()
        return result
    }
    fun signOut() = run {
        backgroundJobs.toList().forEach { it.cancel() }; goals.value = emptyList(); techniques.value = PrivateTechniques(); techniqueLog.value = null; undoLog.value = null; undoTraining.value = null; announcement.value = null
        val previous = owner.value
        if (previous != null) WorkManager.getInstance(app).cancelAllWorkByTag("account:$previous")
        repository.clearSession { PushCoordinator.unregister(app) }
        TrainingWidgets.update(app)
        previous?.let { withContext(Dispatchers.IO) { java.io.File(app.noBackupFilesDir, "photos/$it").deleteRecursively() } }
        runCatching { CredentialManager.create(app).clearCredentialState(ClearCredentialStateRequest()) }
    }
    fun deleteAccount() = run {
        backgroundJobs.toList().forEach { it.cancel() }; goals.value = emptyList(); techniques.value = PrivateTechniques(); techniqueLog.value = null; undoLog.value = null; undoTraining.value = null; announcement.value = null
        val previous = owner.value
        repository.clearSession(delete = true) { PushCoordinator.unregister(app) }
        if (previous != null) {
            waitlistPreferences.edit().remove(previous).apply()
            WorkManager.getInstance(app).cancelAllWorkByTag("account:$previous")
            withContext(Dispatchers.IO) { java.io.File(app.noBackupFilesDir, "photos/$previous").deleteRecursively(); java.io.File(app.noBackupFilesDir, "goals/$previous").deleteRecursively() }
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
