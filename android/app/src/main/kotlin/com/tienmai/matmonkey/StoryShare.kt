package com.tienmai.matmonkey

import android.content.Context
import android.content.Intent
import android.graphics.*
import androidx.core.content.FileProvider
import com.tienmai.matmonkey.model.*
import com.tienmai.matmonkey.design.MMColor
import androidx.compose.ui.graphics.toArgb
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonObject
import java.io.File

/** Native story poster handed to the Android share sheet; only confirmed attendees may export. */
suspend fun shareStory(context: Context, model: MatMonkeyViewModel, snapshot: SocialSnapshot, post: JsonObject, owner: String) {
    val attendees = snapshot.tags.filter { it.text("post_id") == post.id }.map { it.text("user_id") } + post.strings("participants") + post.text("author")
    require(owner in attendees) { "Only people who trained can share this story." }
    val media = snapshot.gallery(post, post = true).firstOrNull { !SessionMedia.isVideo(it.text("object_key")) }
    val bytes = media?.let { model.repository.backend.image(it.text("object_key")) }
    val file = withContext(Dispatchers.IO) {
        val bitmap = Bitmap.createBitmap(1080, 1920, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val ink = MMColor.ink900.toArgb()
        canvas.drawColor(MMColor.paper.toArgb())
        val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        bytes?.let { BitmapFactory.decodeByteArray(it, 0, it.size) }?.let { photo ->
            val scale = maxOf(952f / photo.width, 980f / photo.height)
            val left = (1080 - photo.width * scale) / 2f
            val top = 300 + (980 - photo.height * scale) / 2f
            canvas.save(); canvas.clipRect(64f, 300f, 1016f, 1280f)
            canvas.drawBitmap(photo, null, RectF(left, top, left + photo.width * scale, top + photo.height * scale), paint)
            canvas.restore(); photo.recycle()
        }
        androidx.core.content.ContextCompat.getDrawable(context, R.drawable.logo_mark)?.let { logo -> logo.setBounds(64, 80, 184, 200); logo.draw(canvas) }
        paint.typeface = context.resources.getFont(com.tienmai.matmonkey.core.designsystem.R.font.bricolage_extra_bold)
        paint.color = ink; paint.textSize = 64f
        canvas.drawText("Good rolls. Better company.", 64f, 1400f, paint)
        paint.typeface = context.resources.getFont(com.tienmai.matmonkey.core.designsystem.R.font.archivo_regular)
        paint.textSize = 38f
        canvas.drawText(post.text("venue").take(42), 64f, 1490f, paint)
        canvas.drawText(displayDate(post.text("occurred_at")), 64f, 1550f, paint)
        paint.textSize = 48f; paint.color = MMColor.accent.toArgb()
        canvas.drawText("mat monkey.", 64f, 1790f, paint)
        val destination = File(File(context.cacheDir, "stories/$owner").apply { mkdirs() }, "${java.util.UUID.randomUUID()}.png")
        try { destination.outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) } } finally { bitmap.recycle() }
        destination
    }
    require(model.owner.value == owner) { "Sign-in changed. Try again." }
    val uri = FileProvider.getUriForFile(context, "${context.packageName}.files", file)
    context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("image/png").putExtra(Intent.EXTRA_STREAM, uri).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION), "Share to your story"))
}
