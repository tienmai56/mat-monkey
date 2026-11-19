package com.tienmai.matmonkey

import android.provider.Settings
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.tienmai.matmonkey.design.*
import kotlin.random.Random

private data class TapeStrip(val x: Float, val phase: Float, val width: Float, val height: Float, val angle: Float, val hue: Int)
private val tapeColors = listOf(MMColor.coral500, MMColor.sun400, MMColor.mint500, MMColor.sky500, MMColor.plum500)
private val fallingTape = Random(7).let { random -> List(16) { index -> TapeStrip(random.nextFloat(), random.nextFloat(), 6f + random.nextFloat() * 3f, 14f + random.nextFloat() * 8f, random.nextFloat() * 180f, index % tapeColors.size) } }
private val piledTape = Random(21).let { random -> List(26) { index -> TapeStrip(random.nextFloat(), 0.25f + random.nextFloat() * 0.75f, 6f + random.nextFloat() * 3f, 14f + random.nextFloat() * 8f, -90f + random.nextFloat() * 180f, (index * 2) % tapeColors.size) } }

/** Android keeps native Google Credential Manager while matching iOS's current welcome art and copy. */
@Composable fun WelcomeScreen(model: MatMonkeyViewModel) {
    val context = LocalContext.current
    val busy by model.busy.collectAsStateWithLifecycle()
    WelcomeContent(busy) { model.signIn(context) }
}

@Composable internal fun WelcomeContent(busy: Boolean, onContinue: () -> Unit) {
    val context = LocalContext.current
    val motionEnabled = remember(context) { runCatching { Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) > 0f }.getOrDefault(true) }
    Box(Modifier.fillMaxSize().background(MMColor.bgApp)) {
        if (motionEnabled) TapeConfetti(Modifier.matchParentSize())
        BoxWithConstraints(Modifier.fillMaxSize()) {
            val flexibleSpace = (maxHeight - 413.dp).coerceAtLeast(40.dp)
            Column(
                Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = 32.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
            Spacer(Modifier.height(40.dp))
            MMLogo(Modifier.size(104.dp))
            Spacer(Modifier.height(24.dp))
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("mat monkey", style = MaterialTheme.typography.headlineLarge.copy(fontSize = 44.sp, lineHeight = 44.sp, letterSpacing = (-1.98).sp), maxLines = 1)
                Text(".", style = MaterialTheme.typography.headlineLarge.copy(fontSize = 44.sp, lineHeight = 44.sp), color = MMColor.accent)
            }
            Spacer(Modifier.height(24.dp))
            Text("Make plans. Meet on the mat.", style = MaterialTheme.typography.bodyLarge, color = MMColor.textSecondary, textAlign = TextAlign.Center)
            Spacer(Modifier.height(flexibleSpace))
            TapePile(Modifier.fillMaxWidth().height(56.dp))
            Spacer(Modifier.height(8.dp))
            Button(
                onContinue, Modifier.fillMaxWidth().heightIn(min = 56.dp), enabled = !busy,
                shape = CircleShape, colors = ButtonDefaults.buttonColors(containerColor = MMColor.accent),
            ) {
                if (busy) CircularProgressIndicator(Modifier.size(22.dp), color = MMColor.white, strokeWidth = 2.dp)
                else Box(Modifier.size(28.dp).clip(CircleShape).background(Color.White), contentAlignment = Alignment.Center) { MMGoogleSignInIcon() }
                Spacer(Modifier.width(12.dp))
                Text(if (busy) "Getting ready…" else "Continue with Google")
            }
            Spacer(Modifier.height(32.dp))
            }
        }
    }
}

@Composable private fun TapeConfetti(modifier: Modifier = Modifier) {
    val transition = rememberInfiniteTransition(label = "tape-confetti")
    val progress by transition.animateFloat(
        0f, 1f, infiniteRepeatable(tween(14_000, easing = LinearEasing), RepeatMode.Restart), label = "fall",
    )
    Canvas(modifier) {
        val travel = size.height + 60f
        val clearCenter = size.height * 0.36f
        val clearHalf = size.height * 0.19f
        fallingTape.forEachIndexed { index, strip ->
            val y = ((strip.phase + progress * (0.75f + index % 4 * 0.11f)) % 1f) * travel - 30f
            val distance = kotlin.math.abs(y - clearCenter) / clearHalf
            val alpha = ((distance - 0.6f) * 1.6f).coerceIn(0f, 1f)
            if (alpha > 0.02f) rotate(strip.angle + progress * 360f * if (index % 2 == 0) 1f else -1f, pivot = androidx.compose.ui.geometry.Offset(strip.x * size.width, y)) {
                drawRoundRect(tapeColors[strip.hue].copy(alpha = alpha), topLeft = androidx.compose.ui.geometry.Offset(strip.x * size.width - strip.width / 2, y - strip.height / 2), size = androidx.compose.ui.geometry.Size(strip.width, strip.height), cornerRadius = CornerRadius(3f, 3f))
            }
        }
    }
}

@Composable private fun TapePile(modifier: Modifier = Modifier) {
    Canvas(modifier) {
        piledTape.forEach { piece ->
            val x = piece.x * size.width
            val y = piece.phase * (size.height - 12f) + 6f
            rotate(piece.angle, pivot = androidx.compose.ui.geometry.Offset(x, y)) {
                drawRoundRect(tapeColors[piece.hue], topLeft = androidx.compose.ui.geometry.Offset(x - piece.width / 2, y - piece.height / 2), size = androidx.compose.ui.geometry.Size(piece.width, piece.height), cornerRadius = CornerRadius(3f, 3f))
            }
        }
    }
}
