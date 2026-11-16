package com.tienmai.matmonkey.data

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import androidx.exifinterface.media.ExifInterface
import android.net.Uri
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.UUID

object PhotoPipeline {
    /** Decode bounded input; re-encoding removes GPS and other EXIF metadata. */
    suspend fun import(context: Context, uri: Uri, owner: String, square: Boolean = false): File = withContext(Dispatchers.IO) {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        context.contentResolver.openInputStream(uri).use { BitmapFactory.decodeStream(it, null, bounds) }
        require(bounds.outWidth > 0 && bounds.outHeight > 0) { "Choose a supported photo." }
        var sample = 1
        while (maxOf(bounds.outWidth, bounds.outHeight) / sample > 2560) sample *= 2
        val source = context.contentResolver.openInputStream(uri).use { BitmapFactory.decodeStream(it, null, BitmapFactory.Options().apply { inSampleSize = sample }) } ?: error("Could not read photo.")
        val orientation = context.contentResolver.openInputStream(uri).use { stream -> stream?.let { ExifInterface(it).getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL) } } ?: ExifInterface.ORIENTATION_NORMAL
        val matrix = Matrix().apply {
            when (orientation) {
                ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> setScale(-1f, 1f)
                ExifInterface.ORIENTATION_ROTATE_180 -> setRotate(180f)
                ExifInterface.ORIENTATION_FLIP_VERTICAL -> setScale(1f, -1f)
                ExifInterface.ORIENTATION_TRANSPOSE -> { setRotate(90f); postScale(-1f, 1f) }
                ExifInterface.ORIENTATION_ROTATE_90 -> setRotate(90f)
                ExifInterface.ORIENTATION_TRANSVERSE -> { setRotate(270f); postScale(-1f, 1f) }
                ExifInterface.ORIENTATION_ROTATE_270 -> setRotate(270f)
            }
        }
        val oriented = if (matrix.isIdentity) source else Bitmap.createBitmap(source, 0, 0, source.width, source.height, matrix, true)
        val image = if (square) { val edge = minOf(oriented.width, oriented.height); Bitmap.createBitmap(oriented, (oriented.width - edge)/2, (oriented.height-edge)/2, edge, edge) } else oriented
        val scale = minOf(1f, (if (square) 1024f else 2048f) / maxOf(image.width, image.height))
        val resized = Bitmap.createScaledBitmap(image, (image.width*scale).toInt().coerceAtLeast(1), (image.height*scale).toInt().coerceAtLeast(1), true)
        val bytes = ByteArrayOutputStream().apply { resized.compress(Bitmap.CompressFormat.JPEG, 80, this) }.toByteArray()
        if (resized !== image) resized.recycle()
        if (image !== oriented) image.recycle()
        if (oriented !== source) oriented.recycle()
        source.recycle()
        require(bytes.size <= if (square) 5_000_000 else 10_000_000) { "Photo is too large. Choose a smaller photo." }
        val root = File(context.noBackupFilesDir, "photos/$owner").apply { mkdirs() }
        File(root, "${UUID.randomUUID()}.jpg").apply { writeBytes(bytes) }
    }
}
