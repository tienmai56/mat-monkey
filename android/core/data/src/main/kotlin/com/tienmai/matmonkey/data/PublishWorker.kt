package com.tienmai.matmonkey.data

import android.content.Context
import androidx.work.*
import com.tienmai.matmonkey.model.*
import com.tienmai.matmonkey.network.CloudError
import kotlinx.coroutines.*
import kotlinx.serialization.json.*
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonPrimitive
import java.io.File
import java.util.concurrent.TimeUnit

interface DataOwner { val sessions: SessionRepository; val database: LocalDatabase }
class PublishWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result {
        val graph = applicationContext as DataOwner
        val job = graph.database.dao().job(inputData.getString("id") ?: return Result.failure()) ?: return Result.failure()
        if (job.state == "complete") return Result.success()
        if (graph.sessions.backend.identity != job.owner) return Result.failure()
        try {
            val paths = SessionMedia.paths(job.photo)
            require(SessionMedia.valid(paths)) { "Choose up to 5 different photos or videos." }
            val cached = graph.sessions.snapshot.value?.takeIf { graph.sessions.snapshotOwner.value == job.owner }
            val latest = when {
                cached?.mobile_latency_v1 == true && paths.isEmpty() -> {
                    val detail = graph.sessions.backend.rpc("training_destination", jsonObject("target" to job.session), job.owner).jsonObject
                    cached.copy(sessions = detail.getValue("sessions").jsonArray.map { it.jsonObject }, media = detail.getValue("media").jsonArray.map { it.jsonObject })
                }
                cached != null && paths.isNotEmpty() -> cached
                else -> graph.sessions.backend.snapshot()
            }
            val gallery = latest.session_media_available == true
            require(gallery || (paths.size <= 1 && paths.none(SessionMedia::isVideo))) { "Update the staging backend to share photo and video galleries." }
            val reservations = if (gallery && latest.mobile_latency_v1 == true && paths.size > 1) {
                val missing = paths.indices.filter { graph.database.dao().draft(job.owner, "publish-upload:${job.id}:$it") == null }
                if (missing.size > 1) {
                    val requests = missing.map { index -> "prepare:${job.id}:$index" to jsonObject("session_id" to job.session, "content_type" to SessionMedia.contentType(paths[index])) }
                    missing.zip(graph.sessions.reserveGallery(job.owner, requests)).toMap()
                } else emptyMap()
            } else emptyMap()
            val previews = java.util.concurrent.ConcurrentHashMap<Int, String>()
            val ids = if (paths.isEmpty()) latest.session(job.session)?.let { latest.gallery(it).map { asset -> asset.id } }.orEmpty()
            else coroutineScope {
                paths.withIndex().chunked(2).flatMap { group ->
                    group.map { (index, path) -> async(Dispatchers.IO) {
                        if (graph.sessions.backend.identity != job.owner) throw CancellationException()
                        val file = File(path)
                        require(file.length() in 1..(if (SessionMedia.isVideo(path)) SessionMedia.maxVideoBytes else 10L * 1024 * 1024)) { "Choose a smaller file." }
                        val receipt = "publish-upload:${job.id}:$index"
                        val saved = graph.database.dao().draft(job.owner, receipt)?.json
                        if (saved != null) {
                            if ('|' in saved) previews[index] = saved.substringAfter('|')
                            return@async saved.substringBefore('|')
                        }
                        val prepared = reservations[index] ?: graph.sessions.command(if (gallery) "prepare_session_media" else "prepare_media", jsonObject("session_id" to job.session, "content_type" to SessionMedia.contentType(path)), "prepare:${job.id}:$index")
                        val key = prepared.text("object_key")
                        graph.sessions.backend.uploadVerified(file, key, SessionMedia.contentType(path), job.owner, applicationContext.cacheDir)
                        if (latest.mobile_latency_v1 == true) previews[index] = key
                        val id = prepared.text("id")
                        graph.database.dao().saveDraft(Draft(job.owner, receipt, "$id|$key", System.currentTimeMillis()))
                        id
                    } }.awaitAll()
                }
            }
            if (graph.sessions.backend.identity != job.owner) return Result.failure()
            val attendees = wireJson.parseToJsonElement(job.attendees).jsonArray.map { it.jsonPrimitive.content }
            val fields = jsonObject("session_id" to job.session, "caption" to job.caption, "attendees" to attendees)
            val mediaFields = if (gallery) jsonObject("media_ids" to ids) else jsonObject("media_id" to ids.firstOrNull())
            graph.sessions.command("complete_and_publish", kotlinx.serialization.json.JsonObject(fields + mediaFields), "publish:${job.id}")
            if (graph.sessions.backend.identity != job.owner) return Result.failure()
            graph.database.dao().saveJob(job.copy(state = "complete"))
            paths.forEachIndexed { index, path ->
                previews[index]?.let { graph.sessions.uploadTrainingPreview(File(path), it, job.owner, applicationContext.cacheDir) }
                graph.database.dao().deleteDraft(job.owner, "publish-upload:${job.id}:$index")
                File(path).delete()
            }
            graph.sessions.clearDraft("complete:${job.session}")
            runCatching { graph.sessions.refresh() }
            return Result.success()
        } catch (cancelled: kotlinx.coroutines.CancellationException) { throw cancelled }
        catch (error: Exception) {
            if (graph.sessions.backend.identity != job.owner) return Result.failure()
            val retry = runAttemptCount < 9 && (error !is CloudError || error.status == 429 || (error.status ?: 0) >= 500)
            graph.database.dao().saveJob(job.copy(state = if (retry) "retrying" else "failed", error = (error as? CloudError)?.message ?: "Photo could not upload. Check your connection and try again."))
            return if (retry) Result.retry() else Result.failure()
        }
    }
    companion object {
        fun enqueue(context: Context, job: PublishJob) {
            val request = OneTimeWorkRequestBuilder<PublishWorker>().setInputData(workDataOf("id" to job.id))
                .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
                .setBackoffCriteria(BackoffPolicy.EXPONENTIAL, 30, TimeUnit.SECONDS).addTag("account:${job.owner}").build()
            WorkManager.getInstance(context).enqueueUniqueWork("publish:${job.id}", ExistingWorkPolicy.KEEP, request)
        }
    }
}

suspend fun SessionRepository.uploadTrainingPreview(source: File, key: String, owner: String, scratch: File) = withContext(Dispatchers.IO) {
    val temp = File.createTempFile("memory-preview-", ".jpg", scratch)
    try {
        val metadata = mutableMapOf<String, JsonElement>("bytes" to JsonPrimitive(source.length()))
        val bitmap = if (SessionMedia.isVideo(source.path)) android.media.MediaMetadataRetriever().use {
            it.setDataSource(source.path)
            val rotation = it.extractMetadata(android.media.MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull()
            val rotate = rotation == 90 || rotation == 270
            val width = it.extractMetadata(android.media.MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull()
            val height = it.extractMetadata(android.media.MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull()
            (if (rotate) height else width)?.let { w -> metadata["width"] = JsonPrimitive(w) }
            (if (rotate) width else height)?.let { h -> metadata["height"] = JsonPrimitive(h) }
            it.extractMetadata(android.media.MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull()?.let { ms -> metadata["duration_ms"] = JsonPrimitive(ms) }
            it.getScaledFrameAtTime(0, android.media.MediaMetadataRetriever.OPTION_CLOSEST_SYNC, 640, 360)
        } else {
            val bounds = android.graphics.BitmapFactory.Options().apply { inJustDecodeBounds = true }
            android.graphics.BitmapFactory.decodeFile(source.path, bounds)
            metadata["width"] = JsonPrimitive(bounds.outWidth)
            metadata["height"] = JsonPrimitive(bounds.outHeight)
            var sample = 1
            while (maxOf(bounds.outWidth, bounds.outHeight) / sample > 768) sample *= 2
            android.graphics.BitmapFactory.decodeFile(source.path, android.graphics.BitmapFactory.Options().apply { inSampleSize = sample })
        } ?: return@withContext
        try { temp.outputStream().use { bitmap.compress(android.graphics.Bitmap.CompressFormat.JPEG, 75, it) } }
        finally { bitmap.recycle() }
        backend.upload(temp, "$key.preview.jpg", "image/jpeg", owner, JsonObject(metadata))
    } catch (e: CancellationException) { throw e }
    catch (_: Exception) { /* A missing optional preview never prevents publishing. */ }
    finally { temp.delete() }
}
