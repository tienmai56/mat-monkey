package com.tienmai.matmonkey.data

import android.content.Context
import androidx.work.*
import com.tienmai.matmonkey.model.*
import com.tienmai.matmonkey.network.CloudError
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonPrimitive
import java.io.File
import java.util.concurrent.TimeUnit

interface DataOwner { val sessions: SessionRepository; val database: LocalDatabase }
class PublishWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result {
        val graph = applicationContext as DataOwner
        val job = graph.database.dao().job(inputData.getString("id") ?: return Result.failure()) ?: return Result.failure()
        if (graph.sessions.backend.identity != job.owner || job.state == "complete") return Result.failure()
        try {
            val paths = SessionMedia.paths(job.photo)
            require(SessionMedia.valid(paths)) { "Choose up to 5 different photos or videos." }
            val latest = graph.sessions.backend.snapshot()
            val gallery = latest.session_media_available == true
            require(gallery || (paths.size <= 1 && paths.none(SessionMedia::isVideo))) { "Update the staging backend to share photo and video galleries." }
            val ids = (if (paths.isEmpty()) latest.session(job.session)?.let { latest.gallery(it).map { media -> media.id } }.orEmpty() else emptyList()).toMutableList()
            for ((index, path) in paths.withIndex()) {
                if (graph.sessions.backend.identity != job.owner) return Result.failure()
                val file = File(path)
                require(file.length() <= if (SessionMedia.isVideo(path)) SessionMedia.maxVideoBytes else 10L * 1024 * 1024) { "Choose a smaller file." }
                val bytes = file.readBytes()
                val prepared = graph.sessions.command(if (gallery) "prepare_session_media" else "prepare_media", jsonObject("session_id" to job.session, "content_type" to SessionMedia.contentType(path)), "prepare:${job.id}:$index")
                ids += prepared.text("id")
                val key = prepared.text("object_key")
                try { graph.sessions.backend.upload(bytes, key, contentType = SessionMedia.contentType(path)) }
                catch (error: Exception) { if (!graph.sessions.backend.image(key).contentEquals(bytes)) throw error }
            }
            if (graph.sessions.backend.identity != job.owner) return Result.failure()
            val attendees = wireJson.parseToJsonElement(job.attendees).jsonArray.map { it.jsonPrimitive.content }
            val fields = jsonObject("session_id" to job.session, "caption" to job.caption, "attendees" to attendees)
            val mediaFields = if (gallery) jsonObject("media_ids" to ids) else jsonObject("media_id" to ids.firstOrNull())
            graph.sessions.command("complete_and_publish", kotlinx.serialization.json.JsonObject(fields + mediaFields), "publish:${job.id}")
            if (graph.sessions.backend.identity != job.owner) return Result.failure()
            graph.database.dao().saveJob(job.copy(state = "complete"))
            paths.forEach { File(it).delete() }
            graph.sessions.clearDraft("complete:${job.session}")
            runCatching { graph.sessions.refresh() }
            return Result.success()
        } catch (error: Exception) {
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
