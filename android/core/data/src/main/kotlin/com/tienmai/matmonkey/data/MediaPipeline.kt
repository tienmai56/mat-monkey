package com.tienmai.matmonkey.data

import android.content.Context
import android.net.Uri
import android.media.MediaExtractor
import android.media.MediaMuxer
import android.media.MediaCodec
import com.tienmai.matmonkey.model.SessionMedia
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File
import java.nio.ByteBuffer
import java.util.UUID

object MediaPipeline {
    /** Remux supported video tracks to MP4 without copying container location metadata. */
    suspend fun import(context: Context, uri: Uri, owner: String): File = withContext(Dispatchers.IO) {
        val mime = context.contentResolver.getType(uri) ?: if (uri.scheme == "file") SessionMedia.contentType(uri.path.orEmpty()) else ""
        if (!mime.startsWith("video/")) return@withContext PhotoPipeline.import(context, uri, owner)
        require(mime in setOf("video/mp4", "video/quicktime", "video/x-m4v")) { "Choose an MP4, MOV, or M4V video." }
        context.contentResolver.openAssetFileDescriptor(uri, "r")?.use {
            require(it.length <= SessionMedia.maxVideoBytes) { "Choose a video up to 50 MB." }
        }
        val root = File(context.noBackupFilesDir, "photos/$owner").apply { mkdirs() }
        val file = File(root, "${UUID.randomUUID()}.mp4")
        val extractor = MediaExtractor()
        var muxer: MediaMuxer? = null
        try {
            extractor.setDataSource(context, uri, null)
            muxer = MediaMuxer(file.absolutePath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
            // Rotation is presentation metadata; retain it while dropping GPS/container tags.
            val metadata = android.media.MediaMetadataRetriever()
            try {
                metadata.setDataSource(context, uri)
                metadata.extractMetadata(android.media.MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull()?.let { muxer.setOrientationHint(it) }
            } finally { metadata.release() }
            val tracks = mutableMapOf<Int, Int>()
            for (i in 0 until extractor.trackCount) {
                val format = extractor.getTrackFormat(i)
                if (format.getString("mime").orEmpty().let { it.startsWith("video/") || it.startsWith("audio/") }) {
                    tracks[i] = muxer.addTrack(format); extractor.selectTrack(i)
                }
            }
            require(tracks.isNotEmpty()) { "This video couldn't be read." }
            muxer.start()
            val buffer = ByteBuffer.allocate(4 * 1024 * 1024)
            val info = MediaCodec.BufferInfo()
            var total = 0L
            while (true) {
                buffer.clear()
                val size = extractor.readSampleData(buffer, 0)
                if (size < 0) break
                total += size
                require(total <= SessionMedia.maxVideoBytes) { "Choose a video up to 50 MB." }
                require(size <= buffer.capacity()) { "This video needs a smaller resolution." }
                info.set(0, size, extractor.sampleTime, if (extractor.sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC != 0) MediaCodec.BUFFER_FLAG_KEY_FRAME else 0)
                muxer.writeSampleData(tracks.getValue(extractor.sampleTrackIndex), buffer, info)
                extractor.advance()
            }
            muxer.stop(); muxer.release(); muxer = null
            require(file.length() in 1..SessionMedia.maxVideoBytes) { "Choose a video up to 50 MB." }
            file
        } catch (error: Exception) { file.delete(); throw error }
        finally { extractor.release(); runCatching { muxer?.release() } }
    }
}
