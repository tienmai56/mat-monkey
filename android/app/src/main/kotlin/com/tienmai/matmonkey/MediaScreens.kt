package com.tienmai.matmonkey

import android.content.Intent
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import com.tienmai.matmonkey.data.*
import com.tienmai.matmonkey.design.*
import com.tienmai.matmonkey.model.*
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.*
import java.io.File
import java.util.UUID

@Composable fun MediaPicker(model: MatMonkeyViewModel, owner: String, paths: List<String>, onChange: (List<String>) -> Unit, singlePhoto: Boolean = false, maxItems: Int = SessionMedia.maxItems, onMediaError: ((String?) -> Unit)? = null, prepareGoalVideo: Boolean = false) {
    val context = LocalContext.current
    var importJob by remember { mutableStateOf<kotlinx.coroutines.Job?>(null) }
    DisposableEffect(owner) { onDispose { importJob?.cancel() } }
    var preparing by remember { mutableStateOf<Int?>(null) }
    var cameraPath by rememberSaveable { mutableStateOf<String?>(null) }
    val currentPaths by rememberUpdatedState(paths)
    val currentChange by rememberUpdatedState(onChange)
    val errorHandler by rememberUpdatedState(onMediaError)
    fun report(error: Exception) {
        if (error is kotlinx.coroutines.CancellationException) throw error
        val message = if (error is IllegalArgumentException) error.message ?: "That media couldn't be read." else "That photo or video couldn't be read."
        if (errorHandler != null) errorHandler?.invoke(message) else model.error.value = message
    }
    val camera = rememberLauncherForActivityResult(ActivityResultContracts.TakePicture()) { success ->
        val path = cameraPath
        cameraPath = null
        if (path != null) {
            if (success) model.run {
                try {
                    errorHandler?.invoke(null)
                    val imported = PhotoPipeline.import(context, Uri.fromFile(File(path)), owner).absolutePath
                    if (model.owner.value == owner) currentChange(if (singlePhoto) listOf(imported) else currentPaths + imported)
                } catch (e: Exception) { report(e) }
                finally { withContext(Dispatchers.IO) { File(path).delete() } }
            } else File(path).delete()
        }
    }
    val single = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
        if (uri != null) model.run {
            try {
                errorHandler?.invoke(null)
                val path = PhotoPipeline.import(context, uri, owner).absolutePath
                if (model.owner.value == owner) currentChange(listOf(path))
            } catch (e: Exception) { report(e) }
        }
    }
    val multiple = rememberLauncherForActivityResult(ActivityResultContracts.PickMultipleVisualMedia(maxItems)) { uris ->
        if (uris.isNotEmpty()) model.run {
            importJob = kotlinx.coroutines.currentCoroutineContext()[kotlinx.coroutines.Job]
            try {
            errorHandler?.invoke(null)
            if (currentPaths.size + uris.size > maxItems) {
                report(IllegalArgumentException("Choose up to $maxItems photos or videos in total."))
                return@run
            }
            val imported = mutableListOf<String>()
            val errors = mutableSetOf<String>()
            for (uri in uris) {
                try {
                    val video = context.contentResolver.getType(uri)?.startsWith("video/") == true
                    val file = if (prepareGoalVideo && video) com.tienmai.matmonkey.data.GoalVideoPreparation.prepare(context, uri, owner) { value -> preparing = value }
                        else MediaPipeline.import(context, uri, owner)
                    imported += file.absolutePath
                }
                catch (e: kotlinx.coroutines.CancellationException) { imported.forEach { File(it).delete() }; throw e }
                catch (e: Exception) { errors += if (e is IllegalArgumentException) e.message ?: "That media couldn't be read." else "That photo or video couldn't be read." }
            }
            preparing = null
            if (model.owner.value == owner) currentChange(currentPaths + imported)
            else imported.forEach { File(it).delete() }
            if (errors.isNotEmpty()) {
                if (errorHandler != null) errorHandler?.invoke(errors.sorted().joinToString("\n"))
                else model.error.value = errors.sorted().joinToString("\n")
            }
            } finally { preparing = null; importJob = null }
        }
    }
    preparing?.let { Text("Preparing video… $it%", style = MaterialTheme.typography.bodySmall) }
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        MMButton(if (singlePhoto) "Choose photo" else "Add photos or videos", {
            if (singlePhoto) single.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly))
            else multiple.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageAndVideo))
        }, Modifier.weight(1f), enabled = singlePhoto || paths.size < maxItems, primary = false)
        IconButton({
            val file = File(File(context.cacheDir, "camera").apply { mkdirs() }, "${UUID.randomUUID()}.jpg")
            cameraPath = file.absolutePath
            runCatching { camera.launch(androidx.core.content.FileProvider.getUriForFile(context, "${context.packageName}.files", file)) }
                .onFailure { file.delete(); cameraPath = null; model.error.value = "The camera couldn't open. Choose a photo from your library instead." }
        }, enabled = singlePhoto || paths.size < maxItems) { MMIcon("camera", "Take a photo") }
    }
    paths.forEachIndexed { index, path -> key(path) {
        MMCard {
            if (SessionMedia.isVideo(path)) Text("Video ${index + 1}", style = MaterialTheme.typography.titleSmall) else LocalPhoto(path)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                if (index > 0) TextButton({ currentChange(paths.toMutableList().apply { add(index - 1, removeAt(index)) }) }) { Text("Move earlier") }
                TextButton({ currentChange(paths - path) }) { Text("Remove") }
            }
        }
    } }
    if (!singlePhoto) Text("${paths.size} of $maxItems · videos up to 50 MB", style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
}

@Composable fun PrivateMedia(model: MatMonkeyViewModel, row: JsonObject, owner: String, bucket: String = "session-photos") {
    val context = LocalContext.current
    val key = row.text("object_key")
    if (!SessionMedia.isVideo(key)) PrivatePhoto(model, key, bucket, owner)
    else MMButton("Play video", { model.run {
        val bytes = model.repository.backend.image(key, bucket)
        require(model.owner.value == owner) { "Sign-in changed. Try again." }
        val file = withContext(Dispatchers.IO) {
            File(File(context.cacheDir, "camera").apply { mkdirs() }, "${UUID.randomUUID()}.mp4").apply { writeBytes(bytes) }
        }
        val uri = androidx.core.content.FileProvider.getUriForFile(context, "${context.packageName}.files", file)
        context.startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(uri, "video/mp4").addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
    } }, primary = false)
}

@Composable fun SessionPhotos(model: MatMonkeyViewModel, snapshot: SocialSnapshot, session: JsonObject, owner: String) {
    val organizer = session.text("organizer") == owner
    val participant = snapshot.participants.firstOrNull { it.text("session_id") == session.id && it.text("user_id") == owner }
    val confirmed = participant?.text("rsvp") == "going" && participant.flag("attended")
    val gallery = snapshot.gallery(session)
    var editing by remember(session.id) { mutableStateOf(false) }
    var selection by rememberSaveable(session.id) { mutableStateOf(emptyList<String>()) }
    val mine = snapshot.media.firstOrNull { it.text("session_id") == session.id && it.text("owner") == owner && it.flag("session_photo") }
    if (gallery.isNotEmpty()) {
        Text("Session memories", style = MaterialTheme.typography.titleLarge)
        gallery.forEach { PrivateMedia(model, it, owner) }
    }
    snapshot.media.filter { it.text("session_id") == session.id && it.flag("session_photo") && it.text("owner") != session.text("organizer") }.forEach {
        MMCard { Text("${snapshot.name(it.text("owner"))}'s photo", style = MaterialTheme.typography.titleMedium); PrivatePhoto(model, it.text("object_key"), owner = owner) }
    }
    if ((organizer && snapshot.session_media_available == true) || (!organizer && confirmed && snapshot.participant_photos_available == true)) {
        TextButton({ selection = emptyList(); editing = !editing }) { Text(if (organizer) "Edit session photos & videos" else if (mine == null) "Add your session photo" else "Replace your session photo") }
        if (editing) {
            if (organizer) Text("This replaces the session gallery. Published memories keep their original media.", style = MaterialTheme.typography.bodySmall)
            MediaPicker(model, owner, selection, { selection = it }, singlePhoto = !organizer)
            MMButton("Save to session", { model.run {
                val ids = mutableListOf<String>()
                for ((index, path) in selection.withIndex()) {
                    val prepared = model.command(if (organizer) "prepare_session_media" else "prepare_participant_photo", jsonObject("session_id" to session.id, "content_type" to SessionMedia.contentType(path)), "session-media:${session.id}:$path:$index", refresh = false)
                    val bytes = withContext(Dispatchers.IO) { File(path).readBytes() }
                    try { model.repository.backend.upload(bytes, prepared.text("object_key"), contentType = SessionMedia.contentType(path)) }
                    catch (e: Exception) { if (!model.repository.backend.image(prepared.text("object_key")).contentEquals(bytes)) throw e }
                    ids += prepared.text("id")
                }
                if (organizer) model.command("save_session_media", jsonObject("session_id" to session.id, "media_ids" to ids))
                else model.command("post_participant_photo", jsonObject("session_id" to session.id, "media_id" to ids.single(), "expected_media_id" to mine?.id))
                withContext(Dispatchers.IO) { selection.forEach { File(it).delete() } }; selection = emptyList(); editing = false
            } }, enabled = organizer || selection.size == 1)
        }
        if (!organizer && mine != null) TextButton({ model.run { model.command("remove_participant_photo", jsonObject("session_id" to session.id, "expected_media_id" to mine.id)) } }) { Text("Remove your session photo") }
    }
}
