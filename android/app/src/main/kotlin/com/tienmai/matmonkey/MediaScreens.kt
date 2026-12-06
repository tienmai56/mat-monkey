package com.tienmai.matmonkey

import android.content.Intent
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import com.tienmai.matmonkey.data.*
import com.tienmai.matmonkey.design.*
import com.tienmai.matmonkey.model.*
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.*
import java.io.File
import java.util.UUID

@Composable fun MediaPicker(model: MatMonkeyViewModel, owner: String, paths: List<String>, onChange: (List<String>) -> Unit, singlePhoto: Boolean = false, maxItems: Int = SessionMedia.maxItems, onMediaError: ((String?) -> Unit)? = null, prepareGoalVideo: Boolean = false, compactAction: Boolean = false, onImported: (List<String>) -> Unit = {},
    pickerContent: (@Composable (takePhoto: () -> Unit, upload: () -> Unit) -> Unit)? = null,
) {
    val context = LocalContext.current
    var importJob by remember { mutableStateOf<kotlinx.coroutines.Job?>(null) }
    DisposableEffect(owner) { onDispose { importJob?.cancel() } }
    var preparing by remember { mutableStateOf<Int?>(null) }
    var cameraPath by rememberSaveable { mutableStateOf<String?>(null) }
    val currentPaths by rememberUpdatedState(paths)
    val currentChange by rememberUpdatedState(onChange)
    val currentImported by rememberUpdatedState(onImported)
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
                    if (model.owner.value == owner) { currentImported(listOf(imported)); currentChange(if (singlePhoto) listOf(imported) else currentPaths + imported) }
                    else File(imported).delete()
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
                if (model.owner.value == owner) { currentImported(listOf(path)); currentChange(listOf(path)) }
                else File(path).delete()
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
            if (model.owner.value == owner) { currentImported(imported); currentChange(currentPaths + imported) }
            else imported.forEach { File(it).delete() }
            if (errors.isNotEmpty()) {
                if (errorHandler != null) errorHandler?.invoke(errors.sorted().joinToString("\n"))
                else model.error.value = errors.sorted().joinToString("\n")
            }
            } finally { preparing = null; importJob = null }
        }
    }
    fun takePhoto() {
        val file = File(File(context.cacheDir, "camera").apply { mkdirs() }, "${UUID.randomUUID()}.jpg")
        cameraPath = file.absolutePath
        runCatching { camera.launch(androidx.core.content.FileProvider.getUriForFile(context, "${context.packageName}.files", file)) }
            .onFailure { file.delete(); cameraPath = null; model.error.value = "The camera couldn't open. Choose a photo from your library instead." }
    }
    fun upload() {
        if (singlePhoto) single.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly))
        else multiple.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageAndVideo))
    }
    if (pickerContent != null) {
        pickerContent(::takePhoto, ::upload)
        return
    }
    preparing?.let { Text("Preparing video… $it%", style = MaterialTheme.typography.bodySmall) }
    if (compactAction && !singlePhoto) {
        Column(verticalArrangement = Arrangement.spacedBy(MMSpacing.space2)) {
            TextButton(
                { multiple.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageAndVideo)) },
                enabled = paths.size < maxItems,
                modifier = Modifier.heightIn(min = MMSpacing.tapTarget),
                colors = ButtonDefaults.textButtonColors(contentColor = MMColor.textTertiary),
            ) {
                MMIcon("image-plus", null, Modifier.size(16.dp), tint = MMColor.textTertiary)
                Spacer(Modifier.width(MMSpacing.space3))
                Text("Photo/video", style = MaterialTheme.typography.bodySmall)
            }
            if (paths.isNotEmpty()) Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(MMSpacing.space4)) {
                paths.forEachIndexed { index, path ->
                    Box(Modifier.size(56.dp).clip(androidx.compose.foundation.shape.RoundedCornerShape(MMRadius.radiusSm)).background(MMColor.surfaceSunken)) {
                        if (SessionMedia.isVideo(path)) VideoThumbnail(path)
                        else android.graphics.BitmapFactory.decodeFile(path)?.let { bitmap ->
                            androidx.compose.foundation.Image(bitmap.asImageBitmap(), "Photo ${index + 1}", Modifier.fillMaxSize(), contentScale = androidx.compose.ui.layout.ContentScale.Crop)
                        }
                        IconButton(
                            { currentChange(paths - path) },
                            modifier = Modifier.align(androidx.compose.ui.Alignment.TopEnd).size(32.dp),
                        ) { MMIcon("x", "Remove attachment ${index + 1}", Modifier.size(14.dp), MMColor.white) }
                    }
                }
            }
        }
        return
    } else Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        MMButton(if (singlePhoto) "Choose photo" else "Add photos or videos", ::upload, Modifier.weight(1f), enabled = singlePhoto || paths.size < maxItems, primary = false)
        IconButton(::takePhoto, enabled = singlePhoto || paths.size < maxItems) { MMIcon("camera", "Take a photo") }
    }
    paths.forEachIndexed { index, path -> key(path) {
        MMCard {
            if (SessionMedia.isVideo(path)) { LocalVideoAttachment(path); Text("Video ${index + 1}", style = MaterialTheme.typography.titleSmall) } else LocalPhoto(path)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                if (index > 0) TextButton({ currentChange(paths.toMutableList().apply { add(index - 1, removeAt(index)) }) }) { Text("Move earlier") }
                TextButton({ currentChange(paths - path) }) { Text("Remove") }
            }
        }
    } }
    if (!singlePhoto && !compactAction) Text("${paths.size} of $maxItems · videos up to 50 MB", style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
}

@Composable fun PrivateMedia(model: MatMonkeyViewModel, row: JsonObject, owner: String, bucket: String = "session-photos") {
    val context = LocalContext.current
    val key = row.text("object_key")
    if (!SessionMedia.isVideo(key)) PrivatePhoto(model, key, bucket, owner)
    else PrivateVideoAttachment(model, key, bucket, owner)
}

@Composable fun SessionPhotos(model: MatMonkeyViewModel, snapshot: SocialSnapshot, session: JsonObject, owner: String, allowEditing: Boolean = true) {
    val organizer = session.text("organizer") == owner
    val gallery = snapshot.gallery(session)
    var editing by remember(session.id) { mutableStateOf(false) }
    var selection by rememberSaveable(session.id) { mutableStateOf(emptyList<String>()) }
    val contributionCount = snapshot.media.count { it.text("session_id") == session.id && it.flag("session_photo") && it.text("owner") != session.text("organizer") && it.text("state") == "ready" }
    SessionPhotoSectionHeading(gallery.size + contributionCount)
    if (gallery.isNotEmpty()) {
        gallery.forEach { photo ->
            if (snapshot.session_photo_comments_available == true) PhotoThread(model, snapshot, photo, session.text("organizer"), owner, null)
            PrivateMedia(model, photo, owner)
        }
    }
    ParticipantPhotos(model, snapshot, session, owner)
    if (allowEditing && organizer && snapshot.session_media_available == true) {
        TextButton({ selection = emptyList(); editing = !editing }) { Text("Edit session photos & videos") }
        if (editing) {
            Text("This replaces the session gallery. Published memories keep their original media.", style = MaterialTheme.typography.bodySmall)
            MediaPicker(model, owner, selection, { selection = it })
            MMButton("Save to session", { model.run {
                val paths = selection.toList()
                val requests = paths.mapIndexed { index, path ->
                    "session-media:${session.id}:$path:$index" to jsonObject("session_id" to session.id, "content_type" to SessionMedia.contentType(path))
                }
                val prepared = if (requests.size > 1 && snapshot.mobile_latency_v1 == true) model.repository.reserveGallery(owner, requests)
                    else requests.map { (intent, fields) -> model.command("prepare_session_media", fields, intent, refresh = false) }
                val ids = coroutineScope {
                    paths.indices.chunked(2).flatMap { indices -> indices.map { index -> async {
                        val path = paths[index]
                        model.repository.backend.uploadVerified(File(path), prepared[index].text("object_key"), SessionMedia.contentType(path), owner, model.app.cacheDir)
                        prepared[index].id
                    } }.awaitAll() }
                }
                model.command("save_session_media", jsonObject("session_id" to session.id, "media_ids" to ids))
                selection = emptyList()
                editing = false
                model.finishGalleryPreviews(owner, if (snapshot.mobile_latency_v1 == true) prepared.map { it.text("object_key") } else emptyList(), paths)
            } })
        }
    }
}

@Composable internal fun SessionPhotoSectionHeading(itemCount: Int, animate: Boolean = true) {
    Row(Modifier.fillMaxWidth(), verticalAlignment = androidx.compose.ui.Alignment.CenterVertically) {
        Text("Photos & videos", Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
        Text(if (itemCount == 0) "None yet" else if (itemCount == 1) "1 item" else "$itemCount items", style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
    }
    if (itemCount == 0) MMSessionPhotoReminder(animate = animate)
}
