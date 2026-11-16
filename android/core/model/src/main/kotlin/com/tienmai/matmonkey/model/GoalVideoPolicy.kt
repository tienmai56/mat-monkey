package com.tienmai.matmonkey.model

import kotlin.math.floor
import kotlin.math.min

object GoalVideoPolicy {
    const val targetBytes = 45L * 1024 * 1024
    data class Attempt(val width: Int, val height: Int, val bitrate: Int)
    fun attempts(width: Int, height: Int, seconds: Double): List<Attempt> {
        require(width > 0 && height > 0 && seconds.isFinite() && seconds > 0) { "That video couldn't be prepared. Try another video." }
        val budget = (targetBytes * 8 / seconds * 0.9 - 192_000).toInt()
        require(budget >= 128_000) { "This video is still too large. Trim it and try again." }
        return listOf(1080, 720).map { short ->
            val scale = min(1.0, min(short.toDouble() / minOf(width, height), short * 16.0 / 9 / maxOf(width, height)))
            Attempt(maxOf(2, floor(width * scale / 2).toInt() * 2), maxOf(2, floor(height * scale / 2).toInt() * 2), minOf(budget, if (short == 1080) 8_000_000 else 4_000_000))
        }
    }
    fun accepts(bytes: Long, sourceDurationMs: Long, outputDurationMs: Long) =
        bytes in 1..SessionMedia.maxVideoBytes && sourceDurationMs > 0 && kotlin.math.abs(sourceDurationMs - outputDurationMs) <= 100
}
