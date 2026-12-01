package com.tienmai.matmonkey

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import androidx.core.graphics.createBitmap
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavHostController
import com.tienmai.matmonkey.design.*
import com.tienmai.matmonkey.model.*
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File
import java.time.ZoneId
import java.util.UUID

@Composable fun MonthReviewEntryCard(
    model: MatMonkeyViewModel,
    snapshot: SocialSnapshot,
    owner: String,
    period: MonthReviewPeriod,
    open: () -> Unit,
) {
    val goals by model.goals.collectAsStateWithLifecycle()
    val techniques by model.techniques.collectAsStateWithLifecycle()
    val topics by model.monthReviewTopics.collectAsStateWithLifecycle()
    val review = remember(period, snapshot, goals, techniques, topics) { model.monthReview(period, snapshot, owner) }
    LaunchedEffect(period.key, goals, techniques) { model.loadMonthReviewTopic(period, snapshot, owner) }
    MMCard(color = MMColor.sun400) {
        Text("A month in review", style = MaterialTheme.typography.labelMedium, color = MMColor.ink800)
        Text("Your ${period.monthName}, rolled up.", style = MaterialTheme.typography.headlineLarge, color = MMColor.ink900)
        if (review.photos.isNotEmpty()) Text("${review.photos.size} memories · ${review.dayCount} trained days", color = MMColor.ink700)
        Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            MMButton("See it before it's gone", open, Modifier.weight(1f))
            val monkey = snapshot.person(owner)?.text("monkey").orEmpty()
            if (monkey.isNotBlank()) MMMonkey(monkey, 68.dp, snapshot.person(owner)?.text("monkey_extras").orEmpty())
            else MMLogo(Modifier.size(68.dp))
        }
    }
}

@Composable fun MonthReviewStoryScreen(
    model: MatMonkeyViewModel,
    snapshot: SocialSnapshot,
    owner: String,
    period: MonthReviewPeriod,
    nav: NavHostController,
) {
    val goals by model.goals.collectAsStateWithLifecycle()
    val techniques by model.techniques.collectAsStateWithLifecycle()
    val topics by model.monthReviewTopics.collectAsStateWithLifecycle()
    val review = remember(period, snapshot, goals, techniques, topics) { model.monthReview(period, snapshot, owner) }
    val cards = remember { MonthReviewCard.entries }
    var index by rememberSaveable(period.key) { mutableIntStateOf(0) }
    val card = cards[index]
    val style = monthReviewStyle(card)
    LaunchedEffect(period.key, goals, techniques) { model.loadMonthReviewTopic(period, snapshot, owner) }

    Surface(Modifier.fillMaxSize(), color = style.background) {
        Column(Modifier.fillMaxSize().statusBarsPadding().padding(horizontal = 16.dp)) {
            Row(Modifier.fillMaxWidth().padding(top = 10.dp), horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                cards.indices.forEach { item -> Box(Modifier.weight(1f).height(3.dp).clip(CircleShape).background(style.text.copy(alpha = if (item <= index) 1f else .2f))) }
            }
            Row(Modifier.fillMaxWidth().heightIn(min = 52.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(if (card == MonthReviewCard.Share) "Your card to share" else "${period.monthName} ${period.month.year}", Modifier.weight(1f), color = style.secondary, style = MaterialTheme.typography.labelMedium)
                if (card != MonthReviewCard.Share) IconButton({ index = cards.lastIndex }) { MMIcon("share-2", "Share your month", tint = style.text) }
                IconButton({ nav.popBackStack() }) { MMIcon("x", "Close month review", tint = style.text) }
            }
            Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(vertical = 16.dp), verticalArrangement = Arrangement.spacedBy(20.dp)) {
                MonthReviewCardContent(model, review, owner, card, style)
                if (card != MonthReviewCard.Share) MMCard(color = if (card == MonthReviewCard.Days) MMColor.ink700 else MMColor.white) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        MMLogo(Modifier.size(52.dp))
                        Column {
                            Text(
                                "The Silverback",
                                style = MaterialTheme.typography.labelMedium,
                                color = if (card == MonthReviewCard.Days) MMColor.ink200 else MMColor.textTertiary,
                            )
                            Text(MonthReviewCopy.line(card, review), style = MaterialTheme.typography.titleMedium, color = if (card == MonthReviewCard.Days) MMColor.paper else MMColor.ink900)
                        }
                    }
                }
            }
            if (card == MonthReviewCard.Share) {
                val context = androidx.compose.ui.platform.LocalContext.current
                MMButton("Share my ${period.monthName}", { model.run { shareMonthReview(context, model, review, owner) } }, Modifier.fillMaxWidth())
            }
            Row(Modifier.fillMaxWidth().navigationBarsPadding().padding(vertical = 12.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                MMButton(
                    "Back",
                    { if (index > 0) index-- },
                    Modifier.weight(1f),
                    enabled = index > 0,
                    primary = false,
                    foreground = style.text,
                )
                MMButton(if (index == cards.lastIndex) "Done" else "Next", { if (index < cards.lastIndex) index++ else nav.popBackStack() }, Modifier.weight(1f))
            }
        }
    }
}

private data class MonthReviewStyle(val background: Color, val text: Color, val secondary: Color)
private fun monthReviewStyle(card: MonthReviewCard): MonthReviewStyle = when (card) {
    MonthReviewCard.Cover -> MonthReviewStyle(MMColor.sun400, MMColor.ink900, MMColor.ink800)
    MonthReviewCard.Days -> MonthReviewStyle(MMColor.ink900, MMColor.paper, MMColor.ink200)
    MonthReviewCard.Partner -> MonthReviewStyle(MMColor.mint100, MMColor.ink900, MMColor.ink800)
    MonthReviewCard.Technique -> MonthReviewStyle(MMColor.coral100, MMColor.ink900, MMColor.ink800)
    MonthReviewCard.Topic -> MonthReviewStyle(MMColor.sun100, MMColor.ink900, MMColor.ink800)
    MonthReviewCard.Photos -> MonthReviewStyle(MMColor.paper2, MMColor.ink900, MMColor.ink700)
    MonthReviewCard.Sessions, MonthReviewCard.Share -> MonthReviewStyle(MMColor.paper, MMColor.ink900, MMColor.ink700)
}

@Composable private fun MonthReviewCardContent(model: MatMonkeyViewModel, review: MonthReview, owner: String, card: MonthReviewCard, style: MonthReviewStyle) {
    fun count(value: Int, noun: String) = "$value $noun${if (value == 1) "" else "s"}"
    when (card) {
        MonthReviewCard.Cover -> {
            Text("YOUR MONTH\nON THE MAT", color = style.secondary, style = MaterialTheme.typography.labelLarge)
            Text(review.period.monthName, color = style.text, style = MaterialTheme.typography.displayLarge)
            Text(review.period.month.year.toString(), color = style.secondary, style = MaterialTheme.typography.headlineLarge)
        }
        MonthReviewCard.Sessions -> {
            Text("SHOWING UP", color = style.secondary, style = MaterialTheme.typography.labelLarge)
            Text(review.sessionCount.toString(), color = style.text, style = MaterialTheme.typography.displayLarge)
            Text(if (review.sessionCount == 1) "session" else "sessions", color = style.text, style = MaterialTheme.typography.headlineLarge)
            Text("${count(review.hostedCount, "hosted")} · ${count(review.joinedCount, "joined")}", color = style.secondary)
        }
        MonthReviewCard.Days -> {
            Text("YOUR RHYTHM", color = style.secondary, style = MaterialTheme.typography.labelLarge)
            Text("${review.dayCount} of ${review.period.dayCount} days", color = style.text, style = MaterialTheme.typography.headlineLarge)
            val cells = List(review.period.leadingBlanks) { null } + (1..review.period.dayCount).map { it }
            cells.chunked(7).forEach { week -> Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                (week + List(7 - week.size) { null }).forEach { day ->
                    Box(Modifier.weight(1f).aspectRatio(1f).clip(CircleShape).background(if (day in review.loggedDays) MMColor.accent else if (day == null) Color.Transparent else MMColor.ink700), contentAlignment = Alignment.Center) {
                        if (day != null) Text(day.toString(), color = if (day in review.loggedDays) MMColor.ink900 else MMColor.ink200, style = MaterialTheme.typography.bodySmall)
                    }
                }
            } }
            Text("${count(review.restDays, "rest day")}. Rest is part of training.", color = style.secondary)
        }
        MonthReviewCard.Partner -> {
            Text("MOST ROLLS WITH", color = style.secondary, style = MaterialTheme.typography.labelLarge)
            review.partner?.let { partner ->
                MMAvatar(partner.name, Modifier.size(92.dp))
                Text(partner.name, color = style.text, style = MaterialTheme.typography.displayLarge)
                Text(count(partner.sessions, "session"), color = style.secondary, style = MaterialTheme.typography.titleLarge)
            } ?: Text("Your crew is waiting", color = style.text, style = MaterialTheme.typography.headlineLarge)
        }
        MonthReviewCard.Technique -> {
            Text("WHAT LANDED", color = style.secondary, style = MaterialTheme.typography.labelLarge)
            review.topTechnique?.let { top ->
                Text(top.name, color = style.text, style = MaterialTheme.typography.displayLarge)
                Text("×${top.count}", color = MMColor.coral700, style = MaterialTheme.typography.displayLarge)
                review.techniques.drop(1).take(3).forEach { Text("${it.name} ×${it.count}", color = style.secondary, style = MaterialTheme.typography.titleMedium) }
            } ?: Text("No technique counts yet", color = style.text, style = MaterialTheme.typography.headlineLarge)
        }
        MonthReviewCard.Photos -> {
            Text("MEMORIES KEPT", color = style.secondary, style = MaterialTheme.typography.labelLarge)
            Text(review.photos.size.toString(), color = style.text, style = MaterialTheme.typography.displayLarge)
            Text(if (review.photos.size == 1) "photo" else "photos", color = style.text, style = MaterialTheme.typography.headlineLarge)
            review.photos.firstOrNull()?.let { PrivatePhoto(model, it, owner = owner, modifier = Modifier.clip(RoundedCornerShape(16.dp))) }
            if (review.photos.isEmpty()) Text("Past sessions still take photos.", color = style.secondary)
        }
        MonthReviewCard.Topic -> {
            Text("NEW TERRITORY", color = style.secondary, style = MaterialTheme.typography.labelLarge)
            Text(review.topic ?: "Keep exploring", color = style.text, style = MaterialTheme.typography.displayLarge)
            review.topicSnippets.forEach { snippet -> Text("“${snippet.text}”", color = style.secondary, style = MaterialTheme.typography.titleMedium) }
        }
        MonthReviewCard.Share -> {
            MMCard(color = MMColor.sun400) {
                Text("${review.firstName.ifBlank { "My" }}${if (review.firstName.isBlank()) "" else "'s"} ${review.period.monthName}, in one sentence", color = MMColor.ink800, style = MaterialTheme.typography.labelMedium)
                Spacer(Modifier.height(32.dp))
                Text(MonthReviewCopy.sentence(review), color = MMColor.ink900, style = MaterialTheme.typography.headlineLarge)
                Spacer(Modifier.height(32.dp))
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) { MMLogo(Modifier.size(44.dp)) }
            }
        }
    }
}

/** Renders the share card at 1080×1920 and opens Android's native share sheet. */
private suspend fun shareMonthReview(context: Context, model: MatMonkeyViewModel, review: MonthReview, owner: String) {
    val photos = review.photos.take(3).mapNotNull { key -> runCatching { model.repository.backend.image(key) }.getOrNull() }
    val file = withContext(Dispatchers.IO) {
        val bitmap = createBitmap(1080, 1920)
        val canvas = Canvas(bitmap)
        canvas.drawColor(MMColor.sun400.toArgb())
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = MMColor.ink900.toArgb() }
        paint.typeface = context.resources.getFont(com.tienmai.matmonkey.core.designsystem.R.font.archivo_semibold)
        paint.textSize = 38f
        canvas.drawText("${review.firstName.ifBlank { "My" }}${if (review.firstName.isBlank()) "" else "'s"} ${review.period.monthName}, in one sentence", 72f, 130f, paint)
        paint.typeface = context.resources.getFont(com.tienmai.matmonkey.core.designsystem.R.font.bricolage_extra_bold)
        paint.textSize = 78f
        drawWrapped(canvas, MonthReviewCopy.sentence(review), 72f, 280f, 936f, 94f, paint)
        photos.forEachIndexed { index, bytes -> BitmapFactory.decodeByteArray(bytes, 0, bytes.size)?.let { photo ->
            val side = 250f
            val left = 72f + index * 285f
            canvas.drawBitmap(photo, null, RectF(left, 1230f, left + side, 1510f), paint)
            photo.recycle()
        } }
        paint.textSize = 56f; paint.color = MMColor.accent.toArgb()
        canvas.drawText("mat monkey.", 72f, 1780f, paint)
        val destination = File(File(context.cacheDir, "month-review/$owner").apply { mkdirs() }, "${UUID.randomUUID()}.png")
        try { destination.outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) } } finally { bitmap.recycle() }
        destination
    }
    require(model.owner.value == owner) { "Sign-in changed. Try again." }
    val uri = FileProvider.getUriForFile(context, "${context.packageName}.files", file)
    context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("image/png").putExtra(Intent.EXTRA_STREAM, uri).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION), "Share your month"))
}

private fun drawWrapped(canvas: Canvas, text: String, left: Float, top: Float, width: Float, lineHeight: Float, paint: Paint) {
    var y = top
    var line = ""
    for (word in text.split(' ')) {
        val candidate = if (line.isEmpty()) word else "$line $word"
        if (paint.measureText(candidate) <= width) line = candidate
        else { canvas.drawText(line, left, y, paint); y += lineHeight; line = word }
    }
    if (line.isNotEmpty()) canvas.drawText(line, left, y, paint)
}
