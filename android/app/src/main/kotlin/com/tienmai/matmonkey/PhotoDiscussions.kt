package com.tienmai.matmonkey

import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.tienmai.matmonkey.design.*
import com.tienmai.matmonkey.model.*
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import java.io.File
import java.util.UUID

@Composable fun PostAudience(model: MatMonkeyViewModel, snapshot: SocialSnapshot, session: kotlinx.serialization.json.JsonObject, owner: String) {
    if (snapshot.session_photo_comments_available != true || session.text("organizer") != owner) return
    val current = session.text("post_audience").ifBlank { "friends" }
    val busy by model.busy.collectAsStateWithLifecycle()
    var expanded by rememberSaveable(session.id) { mutableStateOf(false) }
    var saving by remember(session.id) { mutableStateOf(false) }
    val everyone = current == "everyone"
    val label = if (everyone) "Everyone" else "Friends"
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = androidx.compose.ui.Alignment.CenterVertically) {
            Text("Post audience", Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium.copy(fontWeight = androidx.compose.ui.text.font.FontWeight.Bold))
            Box {
                TextButton(onClick = { expanded = true }, enabled = !busy && !saving,
                    modifier = Modifier.semantics { contentDescription = "Post audience: $label" },
                    colors = ButtonDefaults.textButtonColors(contentColor = MMColor.accent)) {
                    MMIcon(if (everyone) "globe" else "users", null, Modifier.size(16.dp), MMColor.accent)
                    Spacer(Modifier.width(6.dp))
                    Text(if (saving) "Saving…" else label)
                    Spacer(Modifier.width(6.dp))
                    MMIcon("chevron-down", null, Modifier.size(14.dp), MMColor.accent)
                }
                MMDropdownMenu(expanded, { expanded = false }) {
                    for (audience in listOf("friends", "everyone")) {
                        MMMenuItem(audience.replaceFirstChar { it.uppercase() }, {
                            expanded = false
                            if (audience != current) model.run {
                                saving = true
                                try {
                                    model.command("set_session_post_audience", jsonObject("session_id" to session.id, "audience" to audience, "expected_audience" to current))
                                    snapshot.posts.firstOrNull { it.text("session_id") == session.id }?.let { model.repository.hydratePost(it.id) }
                                } finally { saving = false }
                            }
                        })
                    }
                }
            }
        }
        Text(if (everyone) "Everyone on Mat Monkey can see the photos and comments."
            else "Session participants and their friends can see the published photos and comments.",
            style = MaterialTheme.typography.bodySmall, color = MMColor.textSecondary)
    }
}

@Serializable private data class ParticipantPhotoDraft(val intent: String = UUID.randomUUID().toString(), val path: String? = null, val comment: String = "", val expected: String? = null)

@Composable fun ParticipantMemoryScreen(model: MatMonkeyViewModel, snapshot: SocialSnapshot, owner: String, sessionID: String, back: () -> Unit) {
    val busy by model.busy.collectAsStateWithLifecycle()
    ScreenContent("Share a memory", { if (!busy) back() }) {
        val session = snapshot.session(sessionID)
        if (session == null || !PhotoDiscussion.canContribute(snapshot, session, owner)) {
            Text("Photo sharing isn't available for this training.", style = MaterialTheme.typography.bodyMedium)
            return@ScreenContent
        }
        Text(session.text("title"), style = MaterialTheme.typography.titleLarge)
        Text(listOf(session.text("venue"), displayDate(session.text("starts_at"))).filter(String::isNotBlank).joinToString(" · "), style = MaterialTheme.typography.bodySmall)
        ParticipantPhotos(model, snapshot, session, owner, composerOnly = true, onClose = back)
    }
}

@Composable fun ParticipantPhotos(
    model: MatMonkeyViewModel,
    snapshot: SocialSnapshot,
    session: kotlinx.serialization.json.JsonObject,
    owner: String,
    publishedPost: String? = null,
    composerOnly: Boolean = false,
    onClose: () -> Unit = {},
) {
    val contributions = snapshot.media.filter { it.text("session_id") == session.id && it.flag("session_photo") && it.text("owner") != session.text("organizer") && it.text("state") == "ready" }
    val mine = contributions.firstOrNull { it.text("owner") == owner }
    var editing by rememberSaveable(owner, session.id) { mutableStateOf(composerOnly) }
    val draftKey = "participant-photo:${session.id}"
    var stored by rememberSaveable(owner, session.id) { mutableStateOf<String?>(null) }
    var loaded by remember(owner, session.id) { mutableStateOf(false) }
    val draft = stored?.let { runCatching { wireJson.decodeFromString<ParticipantPhotoDraft>(it) }.getOrNull() }
    LaunchedEffect(owner, session.id) {
        if (stored == null) stored = model.repository.draft(draftKey)
        if (composerOnly && stored == null && PhotoDiscussion.canContribute(snapshot, session, owner)) {
            stored = wireJson.encodeToString(ParticipantPhotoDraft.serializer(), ParticipantPhotoDraft(expected = mine?.id))
        }
        loaded = true
    }
    LaunchedEffect(stored, loaded) { if (loaded && stored != null && model.owner.value == owner) model.repository.saveDraft(draftKey, stored!!) }
    fun update(value: ParticipantPhotoDraft) { stored = wireJson.encodeToString(ParticipantPhotoDraft.serializer(), value) }
    val busy by model.busy.collectAsStateWithLifecycle()
    val commentsAvailable = snapshot.session_photo_comments_available == true
    val captionAvailable = commentsAvailable || snapshot.participant_photo_comments_available == true
    if (!composerOnly) contributions.forEach { photo -> key(photo.id) {
        PhotoContribution(
            author = { snapshot.person(photo.text("owner"))?.let { MemberName(it) } ?: Text(snapshot.name(photo.text("owner"))) },
            discussion = {
                if (commentsAvailable) PhotoThread(model, snapshot, photo, session.text("organizer"), owner, publishedPost)
                else if (photo.text("comment").isNotBlank()) Text(photo.text("comment"))
            },
            photo = { PrivatePhoto(model, photo.text("object_key"), owner = owner) }
        )
    } }
    if (!PhotoDiscussion.canContribute(snapshot, session, owner)) return
    if (!composerOnly) TextButton({
        if (draft == null) update(ParticipantPhotoDraft(expected = mine?.id))
        editing = !editing
    }, enabled = loaded && !busy) { Text(if (draft?.path != null) "Continue your photo" else if (mine == null) "Add your session photo" else "Replace your session photo") }
    if (editing && draft != null) {
        MediaPicker(model, owner, listOfNotNull(draft.path), { update(draft.copy(path = it.singleOrNull())) }, singlePhoto = true)
        if (captionAvailable) {
            MMInput(draft.comment, { update(draft.copy(comment = it)) }, "Add a comment (optional)", Modifier.heightIn(min = 120.dp), singleLine = false)
            Text("${draft.comment.codePointCount(0, draft.comment.length)} / 2000", style = MaterialTheme.typography.bodySmall)
        }
        MMButton("Post your photo", { model.run(onSuccess = { if (composerOnly) onClose() }) {
            require(captionAvailable || draft.comment.isBlank()) { "Comments aren't available yet. Keep your draft and try again later." }
            val path = requireNotNull(draft.path)
            val prepared = model.command("prepare_participant_photo", jsonObject("session_id" to session.id, "content_type" to "image/jpeg"), "photo-prepare:${draft.intent}:$path", refresh = false)
            model.repository.backend.uploadVerified(File(path), prepared.text("object_key"), "image/jpeg", owner, model.app.cacheDir)
            model.command("post_participant_photo", jsonObject("session_id" to session.id, "media_id" to prepared.text("id"), "expected_media_id" to draft.expected, "comment" to draft.comment.trim()), "photo-post:${draft.intent}", refresh = false)
            model.repository.clearDraft(draftKey); stored = null; editing = false
            model.finishGalleryPreviews(owner, if (snapshot.mobile_latency_v1 == true) listOf(prepared.text("object_key")) else emptyList(), listOf(path))
            if (snapshot.mobile_latency_v1 == true) model.background {
                if (model.owner.value == owner) {
                    if (publishedPost != null) model.repository.hydratePost(publishedPost) else model.repository.refresh()
                }
            } else {
                model.repository.refresh()
                publishedPost?.let { model.repository.hydratePost(it) }
            }
        } }, enabled = !busy && draft.path != null && PhotoDiscussion.valid(draft.comment, optional = true))
        TextButton({ if (composerOnly) onClose() else editing = false }, enabled = !busy) { Text("Keep draft for later") }
        TextButton({ model.run(onSuccess = { if (composerOnly) onClose() }) {
            model.repository.clearDraft(draftKey)
            stored = null; editing = false
            draft.path?.let { path -> withContext(Dispatchers.IO) { File(path).delete() } }
            // Reopening uses the latest replacement guard after another device changed the photo.
            model.repository.refresh()
        } }, enabled = !busy) { Text("Discard draft") }
    }
    if (!composerOnly && mine != null) TextButton({ model.run {
        model.command("remove_participant_photo", jsonObject("session_id" to session.id, "expected_media_id" to mine.id))
        publishedPost?.let { model.repository.hydratePost(it) }
    } }, enabled = !busy) { Text("Remove your session photo") }
}

@Composable fun PhotoThread(model: MatMonkeyViewModel, snapshot: SocialSnapshot, photo: kotlinx.serialization.json.JsonObject, host: String, owner: String, post: String?) {
    val comments = snapshot.photo_comments.filter { it.text("media_id") == photo.id }.sortedWith(compareBy({ it.text("created_at") }, { it.id }))
    var more by remember(photo.id) { mutableStateOf(false) }
    var loadedEarlier by remember(photo.id) { mutableStateOf(false) }
    val busy by model.busy.collectAsStateWithLifecycle()
    if (more || (!loadedEarlier && comments.size >= 50)) TextButton({ model.run { loadedEarlier = true; more = model.repository.loadPhotoComments(photo.id, comments.firstOrNull()) >= 50 } }, enabled = !busy) { Text("Load earlier photo comments") }
    comments.forEachIndexed { index, comment ->
        Column {
            if (index > 0 || comment.text("author") != photo.text("owner")) Text(snapshot.name(comment.text("author")), style = MaterialTheme.typography.titleSmall)
            Text(comment.text("body"))
            if (PhotoDiscussion.canDelete(comment, host, owner)) TextButton({ model.run {
                model.command("delete_session_photo_comment", jsonObject("comment_id" to comment.id))
                post?.let { model.repository.hydratePost(it) }
                loadedEarlier = false; more = false
            } }, enabled = !busy) { Text("Delete photo comment") }
        }
    }

}

@Composable fun PhotoContribution(author: @Composable () -> Unit, discussion: @Composable () -> Unit, photo: @Composable () -> Unit) {
    Column(Modifier.fillMaxWidth().padding(bottom = 24.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        author(); discussion(); photo()
    }
}
