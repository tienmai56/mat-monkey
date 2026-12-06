package com.tienmai.matmonkey

import android.media.MediaMetadataRetriever
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.*
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.*
import com.tienmai.matmonkey.model.text

@Composable fun VideoThumbnail(path: String) {
    val bitmap by produceState<android.graphics.Bitmap?>(null, path) {
        value = withContext(Dispatchers.IO) {
            runCatching { MediaMetadataRetriever().use { retriever ->
                retriever.setDataSource(path)
                retriever.getScaledFrameAtTime(0, MediaMetadataRetriever.OPTION_CLOSEST_SYNC, 640, 360)
            } }.getOrNull()
        }
    }
    bitmap?.let { Image(it.asImageBitmap(), "Video preview", Modifier.fillMaxWidth().heightIn(max = 220.dp), contentScale = ContentScale.Fit) }
        ?: Text("Video preview unavailable")
}

@Composable fun LocalVideoAttachment(path: String) {
    val context = androidx.compose.ui.platform.LocalContext.current
    val scope = rememberCoroutineScope()
    Box {
        VideoThumbnail(path)
        androidx.compose.material3.IconButton({
            scope.launch {
                val source = java.io.File(path)
                val file = withContext(Dispatchers.IO) {
                    java.io.File(java.io.File(context.cacheDir, "camera").apply { mkdirs() }, "play-${com.tienmai.matmonkey.data.SessionRepository.sha256(path.toByteArray())}.mp4").also { source.copyTo(it, overwrite = true) }
                }
                val uri = androidx.core.content.FileProvider.getUriForFile(context, "${context.packageName}.files", file)
                runCatching { context.startActivity(android.content.Intent(android.content.Intent.ACTION_VIEW).setDataAndType(uri, "video/mp4").addFlags(android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION)) }
            }
        }) { com.tienmai.matmonkey.design.MMIcon("play", "Play video") }
    }
}

@Composable fun PrivateVideoAttachment(model: MatMonkeyViewModel, key: String, bucket: String, owner: String) {
    val context = androidx.compose.ui.platform.LocalContext.current
    var requested by remember(owner, bucket, key) { mutableStateOf(false) }
    if (!requested) {
        androidx.compose.material3.TextButton({ requested = true }) { Text("Load video") }
        return
    }
    var retry by remember(owner, key) { mutableIntStateOf(0) }
    var failed by remember(owner, key) { mutableStateOf(false) }
    val path by produceState<String?>(null, owner, key, retry) {
        failed = false
        try {
            val file = java.io.File(java.io.File(context.cacheDir, "private-videos/$owner").apply { mkdirs() }, "${com.tienmai.matmonkey.data.SessionRepository.sha256("$bucket/$key".toByteArray())}.mp4")
            val validated = model.repository.snapshotOwner.value == owner && model.repository.refreshRevision.value > 0 &&
                model.repository.snapshot.value?.media?.any { it.text("object_key") == key } == true
            if (!file.exists() || !validated) {
                val temp = java.io.File.createTempFile("play-", ".tmp", file.parentFile)
                try {
                    model.repository.backend.download(key, bucket, owner, temp)
                    if (model.owner.value != owner) return@produceState
                    withContext(Dispatchers.IO) { check(temp.renameTo(file)) }
                } finally { temp.delete() }
            }
            if (model.owner.value == owner) value = file.absolutePath
        } catch (e: CancellationException) { throw e } catch (_: Exception) { failed = true }
    }
    if (path != null) LocalVideoAttachment(path!!)
    else if (failed) androidx.compose.material3.TextButton({ retry++ }) { Text("Load video again") }
    else androidx.compose.material3.LinearProgressIndicator(Modifier.fillMaxWidth())
}
