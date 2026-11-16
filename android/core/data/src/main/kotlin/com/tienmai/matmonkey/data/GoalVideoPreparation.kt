package com.tienmai.matmonkey.data

import android.content.Context
import android.net.Uri
import android.media.MediaMetadataRetriever
import android.os.Handler
import android.os.Looper
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.Presentation
import androidx.media3.effect.FrameDropEffect
import androidx.media3.transformer.*
import com.tienmai.matmonkey.model.GoalVideoPolicy
import com.tienmai.matmonkey.model.SessionMedia
import kotlinx.coroutines.*
import java.io.File
import java.util.UUID
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

/** A private copy; Photos and the selected original are never modified. */
@androidx.annotation.OptIn(UnstableApi::class)
object GoalVideoPreparation {
    suspend fun prepare(context: Context, uri: Uri, owner: String, progress: (Int) -> Unit): File = withContext(Dispatchers.IO) {
        val root = File(context.noBackupFilesDir, "photos/$owner").apply { mkdirs() }
        val source = File(root, "goal-source-${UUID.randomUUID()}.mp4")
        try {
            context.contentResolver.openInputStream(uri)?.use { input -> source.outputStream().use { output ->
                val buffer = ByteArray(64 * 1024)
                var copied = 0L
                while (true) {
                    ensureActive()
                    val size = input.read(buffer)
                    if (size < 0) break
                    copied += size
                    require(copied <= 2L * 1024 * 1024 * 1024) { "Choose a video smaller than 2 GB." }
                    output.write(buffer, 0, size)
                }
            } } ?: throw IllegalArgumentException("That video couldn't be read.")
            require(source.length() > 0) { "That video couldn't be read." }
            if (source.length() <= SessionMedia.maxVideoBytes) return@withContext MediaPipeline.import(context, Uri.fromFile(source), owner)
            val metadata = metadata(source)
            for ((index, attempt) in GoalVideoPolicy.attempts(metadata.width, metadata.height, metadata.duration / 1000.0).withIndex()) {
                ensureActive()
                val output = File(root, "goal-prepared-${UUID.randomUUID()}.mp4")
                var keep = false
                try {
                    withContext(Dispatchers.Main.immediate) { export(context, source, output, attempt) { value -> progress(index * 50 + value / 2) } }
                    ensureActive()
                    if (GoalVideoPolicy.accepts(output.length(), metadata.duration, metadata(output).duration)) {
                        keep = true; progress(100); return@withContext output
                    }
                } catch (e: CancellationException) { throw e }
                catch (_: Exception) { /* Retry at 720p; unsupported/corrupt files get an inline error. */ }
                finally { if (!keep) output.delete() }
            }
            throw IllegalArgumentException("This video is still too large or couldn't be prepared. Trim it and try again.")
        } finally { source.delete() }
    }
    private data class Metadata(val width: Int, val height: Int, val duration: Long)
    private fun metadata(file: File): Metadata {
        val reader = MediaMetadataRetriever()
        try {
            reader.setDataSource(file.absolutePath)
            fun number(key: Int) = reader.extractMetadata(key)?.toIntOrNull() ?: 0
            val rotation = number(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)
            val w = number(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)
            val h = number(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)
            return Metadata(if (rotation % 180 == 0) w else h, if (rotation % 180 == 0) h else w,
                reader.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0)
        } finally { reader.release() }
    }
    private suspend fun export(context: Context, source: File, output: File, attempt: GoalVideoPolicy.Attempt, progress: (Int) -> Unit) {
        val handler = Handler(Looper.getMainLooper())
        var active: Transformer? = null
        var monitor: Runnable? = null
        try { suspendCancellableCoroutine<Unit> { continuation ->
        val transformer = Transformer.Builder(context)
            .setVideoMimeType(MimeTypes.VIDEO_H264).setAudioMimeType(MimeTypes.AUDIO_AAC)
            .setEncoderFactory(DefaultEncoderFactory.Builder(context).setRequestedVideoEncoderSettings(VideoEncoderSettings.Builder().setBitrate(attempt.bitrate).build()).build())
            .addListener(object : Transformer.Listener {
                override fun onCompleted(composition: Composition, exportResult: ExportResult) { if (continuation.isActive) continuation.resume(Unit) }
                override fun onError(composition: Composition, exportResult: ExportResult, exportException: ExportException) { if (continuation.isActive) continuation.resumeWithException(exportException) }
            }).build()
        active = transformer
        val poll = object : Runnable {
            override fun run() {
                if (!continuation.isActive) return
                val holder = ProgressHolder()
                if (transformer.getProgress(holder) == Transformer.PROGRESS_STATE_AVAILABLE) progress(holder.progress)
                handler.postDelayed(this, 150)
            }
        }
        monitor = poll
        continuation.invokeOnCancellation { handler.post { transformer.cancel(); handler.removeCallbacks(poll) } }
        val item = EditedMediaItem.Builder(MediaItem.fromUri(Uri.fromFile(source)))
            .setEffects(Effects(emptyList(), listOf(FrameDropEffect.createDefaultFrameDropEffect(30f), Presentation.createForWidthAndHeight(attempt.width, attempt.height, Presentation.LAYOUT_SCALE_TO_FIT)))).build()
        val composition = Composition.Builder(EditedMediaItemSequence.Builder(item).build()).setHdrMode(Composition.HDR_MODE_TONE_MAP_HDR_TO_SDR_USING_OPEN_GL).build()
        try { transformer.start(composition, output.absolutePath); handler.post(poll) }
        catch (e: Exception) { transformer.cancel(); if (continuation.isActive) continuation.resumeWithException(e) }
        } } finally {
            // Stop the writer before the caller removes partial output on cancellation.
            withContext(NonCancellable + Dispatchers.Main.immediate) { active?.cancel(); monitor?.let(handler::removeCallbacks) }
        }
    }
}
