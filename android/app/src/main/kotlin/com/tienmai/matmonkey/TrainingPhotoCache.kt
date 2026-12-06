package com.tienmai.matmonkey

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.util.LruCache
import com.tienmai.matmonkey.data.SessionRepository
import com.tienmai.matmonkey.model.text
import com.tienmai.matmonkey.model.flag
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import java.io.File
import java.io.IOException

/** Immutable session media may be reused only after its current audience has been validated. */
internal class TrainingPhotoCache(private val root: File, private val repository: SessionRepository) {
    private val locks = Array(16) { Mutex() }
    private val decoded = object : LruCache<String, Bitmap>(24 * 1024 * 1024) {
        override fun sizeOf(key: String, value: Bitmap) = value.allocationByteCount
    }

    suspend fun photo(owner: String, bucket: String, key: String): Bitmap? = withContext(Dispatchers.IO) {
        val digest = SessionRepository.sha256("$bucket/$key".toByteArray())
        val memoryKey = "$owner/$digest"
        fun authorized() = repository.owner.value == owner && repository.snapshotOwner.value == owner &&
            repository.refreshRevision.value > 0 && when (bucket) {
                "session-photos" -> repository.snapshot.value?.media?.any { it.text("object_key") == key || (it.flag("preview_ready") && it.text("object_key") + ".preview.jpg" == key) } == true
                "avatars" -> repository.snapshot.value?.profiles?.any { it.text("avatar_key") == key } == true
                else -> false
            }
        locks[(digest.hashCode() and Int.MAX_VALUE) % locks.size].withLock {
            val file = File(File(root, owner), digest)
            val authorizedAtStart = authorized()
            if (authorizedAtStart) decoded.get(memoryKey)?.let { return@withLock it }
            val stored = if (authorized() && file.exists()) runCatching { file.readBytes() }.getOrNull() else null
            if (repository.owner.value != owner) throw IOException("Account changed")
            val bytes = stored ?: repository.backend.image(key, bucket)
            if (repository.owner.value != owner) throw IOException("Account changed")
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
            var sample = 1
            val target = if (bucket == "avatars") 160 else 1024
            while (maxOf(bounds.outWidth, bounds.outHeight) / sample > target) sample *= 2
            val bitmap = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, BitmapFactory.Options().apply { inSampleSize = sample })
            if ((stored != null || authorizedAtStart) && !authorized()) throw IOException("Photo unavailable")
            if (bitmap != null && authorized()) {
                decoded.put(memoryKey, bitmap)
                if (stored == null) runCatching {
                    file.parentFile!!.mkdirs()
                    val temp = File.createTempFile("incoming-", null, file.parentFile)
                    try { temp.writeBytes(bytes); temp.renameTo(file) } finally { temp.delete() }
                }
                file.setLastModified(System.currentTimeMillis())
                val files = file.parentFile?.listFiles().orEmpty().filterNot { it.name.startsWith("incoming-") }
                var size = files.sumOf { it.length() }
                for (old in files.sortedBy { it.lastModified() }) {
                    if (size <= 64L * 1024 * 1024) break
                    val length = old.length()
                    if (old.delete()) size -= length
                }
            }
            bitmap
        }
    }
    suspend fun retain(owner: String) = withContext(Dispatchers.IO) {
        val snapshot = repository.snapshot.value ?: return@withContext
        if (repository.snapshotOwner.value != owner || repository.owner.value != owner) return@withContext
        val names = snapshot.media.flatMap { row ->
            val key = row.text("object_key")
            if (row.flag("preview_ready")) listOf(key, "$key.preview.jpg") else listOf(key)
        }.mapTo(hashSetOf()) { SessionRepository.sha256("session-photos/$it".toByteArray()) }
        snapshot.profiles.map { it.text("avatar_key") }.filter { it.isNotBlank() }.forEach {
            names.add(SessionRepository.sha256("avatars/$it".toByteArray()))
        }
        for (file in File(root, owner).listFiles().orEmpty()) {
            if (!file.name.startsWith("incoming-") && file.name !in names) {
                decoded.remove("$owner/${file.name}")
                file.delete()
            }
        }
    }
    fun clear(owner: String) { decoded.evictAll(); File(root, owner).deleteRecursively() }
}
