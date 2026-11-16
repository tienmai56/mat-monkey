package com.tienmai.matmonkey

import android.animation.ValueAnimator
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.tienmai.matmonkey.design.BodyFont
import com.tienmai.matmonkey.design.DisplayFont
import com.tienmai.matmonkey.design.MMColor
import com.tienmai.matmonkey.design.MMGoogleLogo
import com.tienmai.matmonkey.design.MMLogo
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.random.Random

/** Android's platform-auth wrapper around the shared iOS welcome composition. */
@Composable
fun WelcomeScreen(model: MatMonkeyViewModel) {
    val context = LocalContext.current
    val busy by model.busy.collectAsStateWithLifecycle()
    WelcomeScreenContent(
        isBusy = busy,
        reduceMotion = !ValueAnimator.areAnimatorsEnabled(),
        onGoogle = { model.signIn(context) },
    )
}

/**
 * Compose counterpart of `WelcomeScreen.swift`'s “S2 · Tape confetti” design.
 * Authentication stays platform-native, while layout, copy, motion, and tokens
 * deliberately mirror iOS.
 */
@Composable
fun WelcomeScreenContent(
    isBusy: Boolean,
    reduceMotion: Boolean,
    onGoogle: () -> Unit,
) {
    BoxWithConstraints(
        Modifier
            .fillMaxSize()
            .background(MMColor.bgApp),
    ) {
        TapeConfetti(falling = !reduceMotion, modifier = Modifier.fillMaxSize())

        // The two flexible gaps in SwiftUI share whatever space remains. Computing
        // their resting size keeps that composition while retaining a scrollable
        // small-screen and large-text fallback in Compose.
        val flexibleGap = ((maxHeight - 364.dp) / 2).coerceAtLeast(40.dp)
        Column(
            Modifier
                .align(Alignment.TopCenter)
                .fillMaxWidth()
                .widthIn(max = 480.dp)
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 24.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Spacer(Modifier.height(flexibleGap))
            WelcomeBrand(reduceMotion)
            Spacer(Modifier.height(flexibleGap))
            TapePile(Modifier.fillMaxWidth().height(56.dp))
            Spacer(Modifier.height(8.dp))
            GoogleContinueButton(isBusy = isBusy, onClick = onGoogle)
            Spacer(Modifier.height(24.dp))
        }
    }
}

@Composable
private fun WelcomeBrand(reduceMotion: Boolean) {
    var appeared by remember { mutableStateOf(reduceMotion) }
    LaunchedEffect(Unit) { appeared = true }
    val opacity by animateFloatAsState(
        targetValue = if (appeared) 1f else 0f,
        animationSpec = tween(if (reduceMotion) 0 else 350),
        label = "welcome brand opacity",
    )
    val offset by animateDpAsState(
        targetValue = if (appeared) 0.dp else 10.dp,
        animationSpec = tween(if (reduceMotion) 0 else 350),
        label = "welcome brand offset",
    )
    Column(
        Modifier.alpha(opacity).offset(y = offset),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(24.dp),
    ) {
        MMLogo(
            modifier = Modifier
                .size(104.dp)
                .semantics { contentDescription = "Mat Monkey logo" },
            description = null,
        )
        Text(
            text = buildAnnotatedString {
                append("mat monkey")
                withStyle(SpanStyle(color = MMColor.accent)) { append(".") }
            },
            style = MaterialTheme.typography.displayLarge.copy(
                fontSize = 44.sp,
                lineHeight = 44.sp,
                letterSpacing = (-1.98).sp,
            ),
            color = MMColor.ink900,
            maxLines = 1,
            modifier = Modifier.semantics { heading() },
        )
        Text(
            text = "Make plans. Meet on the mat.",
            style = MaterialTheme.typography.bodyLarge.copy(
                fontFamily = BodyFont,
                fontSize = 18.sp,
                lineHeight = 24.sp,
                fontWeight = FontWeight.SemiBold,
            ),
            color = MMColor.textSecondary,
        )
    }
}

@Composable
private fun GoogleContinueButton(isBusy: Boolean, onClick: () -> Unit) {
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    val pressOffset by animateDpAsState(
        targetValue = if (pressed && !isBusy) 2.dp else 0.dp,
        animationSpec = tween(120),
        label = "welcome button press",
    )
    Box(Modifier.fillMaxWidth().height(59.dp)) {
        if (!isBusy) {
            Box(
                Modifier
                    .fillMaxWidth()
                    .height(56.dp)
                    .offset(y = 3.dp)
                    .clip(RoundedCornerShape(999.dp))
                    .background(MMColor.accentShade),
            )
        }
        Button(
            onClick = onClick,
            modifier = Modifier.fillMaxWidth().height(56.dp).offset(y = pressOffset),
            enabled = !isBusy,
            interactionSource = interaction,
            shape = RoundedCornerShape(999.dp),
            colors = ButtonDefaults.buttonColors(
                containerColor = MMColor.accent,
                contentColor = MMColor.textOnAccent,
                disabledContainerColor = MMColor.ink100,
                disabledContentColor = MMColor.textDisabled,
            ),
            elevation = ButtonDefaults.buttonElevation(0.dp, 0.dp, 0.dp, 0.dp, 0.dp),
            contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 24.dp),
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                if (isBusy) {
                    CircularProgressIndicator(
                        modifier = Modifier.size(24.dp),
                        color = MMColor.textOnAccent,
                        strokeWidth = 2.dp,
                    )
                } else {
                    Box(
                        Modifier.size(28.dp).clip(CircleShape).background(Color.White),
                        contentAlignment = Alignment.Center,
                    ) {
                        MMGoogleLogo(Modifier.size(18.dp))
                    }
                }
                Text(
                    text = if (isBusy) "Getting ready…" else "Continue with Google",
                    style = MaterialTheme.typography.labelLarge.copy(
                        fontFamily = DisplayFont,
                        fontSize = 17.sp,
                        lineHeight = 17.sp,
                        fontWeight = FontWeight.Bold,
                        letterSpacing = (-0.17).sp,
                    ),
                    maxLines = 1,
                )
            }
        }
    }
}

private data class TapeStrip(
    val x: Float,
    val speed: Float,
    val phase: Float,
    val width: Float,
    val height: Float,
    val spin: Float,
    val angle: Float,
    val hue: Int,
)

private data class TapePiece(
    val x: Float,
    val y: Float,
    val width: Float,
    val height: Float,
    val angle: Float,
    val hue: Int,
)

private val tapeHues = listOf(MMColor.coral500, MMColor.sun400, MMColor.mint500, MMColor.sky500, MMColor.plum500)

private val tapeStrips = Random(7).let { random ->
    List(16) { index ->
        TapeStrip(
            x = random.nextFloat(),
            speed = 46f + random.nextFloat() * 36f,
            phase = random.nextFloat(),
            width = 6f + random.nextFloat() * 3f,
            height = 14f + random.nextFloat() * 8f,
            spin = (random.nextFloat() - .5f) * 2.4f,
            angle = random.nextFloat() * PI.toFloat(),
            hue = index % tapeHues.size,
        )
    }
}

private val tapePieces = Random(21).let { random ->
    List(26) { index ->
        TapePiece(
            x = random.nextFloat(),
            y = .25f + random.nextFloat() * .75f,
            width = 6f + random.nextFloat() * 3f,
            height = 14f + random.nextFloat() * 8f,
            angle = (random.nextFloat() - .5f) * PI.toFloat(),
            hue = (index * 2) % tapeHues.size,
        )
    }
}

@Composable
private fun TapeConfetti(falling: Boolean, modifier: Modifier = Modifier) {
    val elapsedSeconds by produceState(0f, falling) {
        if (!falling) return@produceState
        var startedAt = 0f
        while (true) {
            withFrameNanos { frame ->
                val seconds = frame / 1_000_000_000f
                if (startedAt == 0f) startedAt = seconds
                value = seconds - startedAt
            }
        }
    }
    Canvas(modifier) {
        if (!falling) return@Canvas
        val travel = size.height + 60.dp.toPx()
        val clearCenter = size.height * .42f
        val clearHalf = size.height * .2f
        tapeStrips.forEach { strip ->
            val y = (strip.phase * travel + elapsedSeconds * strip.speed.dp.toPx()) % travel - 30.dp.toPx()
            val distance = abs(y - clearCenter) / clearHalf
            val opacity = min(1f, max(0f, (distance - .6f) * 1.6f))
            if (opacity > .02f) {
                val x = strip.x * size.width
                val width = strip.width.dp.toPx()
                val height = strip.height.dp.toPx()
                val degrees = Math.toDegrees((strip.angle + elapsedSeconds * strip.spin).toDouble()).toFloat()
                rotate(degrees, Offset(x, y)) {
                    drawRoundRect(
                        color = tapeHues[strip.hue].copy(alpha = opacity),
                        topLeft = Offset(x - width / 2, y - height / 2),
                        size = Size(width, height),
                        cornerRadius = CornerRadius(3.dp.toPx()),
                    )
                }
            }
        }
    }
}

@Composable
private fun TapePile(modifier: Modifier = Modifier) {
    Canvas(modifier) {
        tapePieces.forEach { piece ->
            val x = piece.x * size.width
            val y = piece.y * (size.height - 12.dp.toPx()) + 6.dp.toPx()
            val width = piece.width.dp.toPx()
            val height = piece.height.dp.toPx()
            rotate(Math.toDegrees(piece.angle.toDouble()).toFloat(), Offset(x, y)) {
                drawRoundRect(
                    color = tapeHues[piece.hue],
                    topLeft = Offset(x - width / 2, y - height / 2),
                    size = Size(width, height),
                    cornerRadius = CornerRadius(3.dp.toPx()),
                )
            }
        }
    }
}
