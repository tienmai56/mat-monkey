package com.tienmai.matmonkey.design

import android.provider.Settings
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.Easing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/**
 * Activity's native photo-memory invitation, ported from SwiftUI's MMEmptyState(.memory).
 * The supplied Silverback mark moves as one piece; its artwork is never redrawn or recolored.
 */
@Composable
fun MMMemoryEmptyState(
    title: String,
    message: String,
    actionTitle: String? = null,
    actionIcon: String? = null,
    secondaryTitle: String? = null,
    secondaryIcon: String? = null,
    onAction: (() -> Unit)? = null,
    onSecondaryAction: (() -> Unit)? = null,
) {
    Column(
        Modifier.fillMaxWidth().padding(horizontal = MMSpacing.space8, vertical = MMSpacing.space8),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        PeekABooMemoryArtwork()
        Text(
            title,
            Modifier.padding(top = MMSpacing.space6).semantics { heading() },
            style = MaterialTheme.typography.headlineMedium,
            color = MMColor.textPrimary,
            textAlign = TextAlign.Center,
        )
        Text(
            message,
            Modifier.padding(top = MMSpacing.space5),
            style = MaterialTheme.typography.bodyMedium,
            color = MMColor.textSecondary,
            textAlign = TextAlign.Center,
        )
        if (actionTitle != null && onAction != null) {
            Button(
                onClick = onAction,
                modifier = Modifier.fillMaxWidth().padding(top = MMSpacing.space8).heightIn(min = 56.dp),
                shape = RoundedCornerShape(MMRadius.radiusPill),
                colors = ButtonDefaults.buttonColors(containerColor = MMColor.accent),
            ) {
                if (actionIcon != null) {
                    MMIcon(actionIcon, null, Modifier.size(20.dp), tint = MMColor.white)
                    Spacer(Modifier.width(MMSpacing.space4))
                }
                Text(actionTitle)
            }
        }
        if (secondaryTitle != null && onSecondaryAction != null) {
            TextButton(
                onClick = onSecondaryAction,
                modifier = Modifier.padding(top = MMSpacing.space4).heightIn(min = MMSpacing.tapTarget),
            ) {
                if (secondaryIcon != null) {
                    MMIcon(secondaryIcon, null, Modifier.size(20.dp), tint = MMColor.ink900)
                    Spacer(Modifier.width(MMSpacing.space4))
                }
                Text(secondaryTitle, color = MMColor.ink900)
            }
        }
    }
}

/**
 * Peek, camera click, nod, hold, and hide on a five-second loop. Disabling Android's
 * animator duration scale keeps the same still peeking pose used by iOS Reduce Motion.
 */
@Composable
private fun PeekABooMemoryArtwork() {
    val context = LocalContext.current
    val motionEnabled = remember(context) {
        runCatching {
            Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) > 0f
        }.getOrDefault(true)
    }
    val elapsed by if (motionEnabled) {
        val transition = rememberInfiniteTransition(label = "activity-memory-empty")
        transition.animateFloat(
            initialValue = 0f,
            targetValue = LOOP_MILLIS,
            animationSpec = infiniteRepeatable(
                animation = tween(LOOP_MILLIS.toInt(), easing = LinearEasing),
                repeatMode = RepeatMode.Restart,
            ),
            label = "peek-camera-nod",
        )
    } else {
        remember { mutableFloatStateOf(STILL_MILLIS) }
    }

    val enter = segment(elapsed, 700f, 1_120f, BounceEasing)
    val leave = segment(elapsed, 4_000f, 4_400f, EaseOutEasing)
    val revealed = enter * (1f - leave)
    val pressIn = segment(elapsed, 1_900f, 1_980f, EaseOutEasing)
    val pressOut = segment(elapsed, 1_980f, 2_060f, EaseOutEasing)
    val click = pressIn * (1f - pressOut)
    val nodDown = segment(elapsed, 2_060f, 2_280f, BounceEasing)
    val nodUp = segment(elapsed, 2_280f, 2_500f, BounceEasing)
    val nod = nodDown * (1f - nodUp)
    val monkeyX = lerp(-52f, 0f, revealed)
    val monkeyY = lerp(26f, -2f, revealed)
    val monkeyRotation = lerp(0f, 16f, revealed) - (10f * nod)

    Box(
        Modifier.width(280.dp).height(200.dp).clearAndSetSemantics { },
        contentAlignment = Alignment.TopCenter,
    ) {
        // Offset is applied outside the rotated mark so it follows the same bottom-leading peek arc.
        Box(
            Modifier
                .align(Alignment.TopEnd)
                .size(width = 64.dp, height = 72.dp)
                .graphicsLayer {
                    translationX = monkeyX.dp.toPx()
                    translationY = monkeyY.dp.toPx()
                    rotationZ = monkeyRotation
                    transformOrigin = TransformOrigin(0f, 1f)
                },
        ) {
            MMLogo(Modifier.size(width = 64.dp, height = 72.dp))
        }
        Surface(
            modifier = Modifier
                .align(Alignment.TopCenter)
                .padding(top = MMSpacing.space5)
                .width(200.dp)
                .graphicsLayer { rotationZ = -6f - click },
            shape = RoundedCornerShape(MMRadius.radiusLg),
            color = MMColor.surfaceCard,
            shadowElevation = 4.dp,
        ) {
            Column(
                Modifier.padding(MMSpacing.space4),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(MMSpacing.space5),
            ) {
                Box(
                    Modifier.fillMaxWidth().height(120.dp).background(
                        MMColor.surfaceSunken,
                        RoundedCornerShape(MMRadius.radiusMd),
                    ),
                    contentAlignment = Alignment.Center,
                ) {
                    MMIcon(
                        "camera",
                        null,
                        Modifier.size(36.dp).graphicsLayer {
                            scaleX = 1f - (0.14f * click)
                            scaleY = 1f - (0.14f * click)
                        },
                        tint = MMColor.textTertiary,
                    )
                    Box(
                        Modifier.matchParentSize().background(
                            MMColor.surfaceCard.copy(alpha = 0.95f * click),
                            RoundedCornerShape(MMRadius.radiusMd),
                        ),
                    )
                }
                Text(
                    "Gi wrinkled.\nHair wrecked. Perfect.",
                    modifier = Modifier.padding(bottom = MMSpacing.space2),
                    style = MaterialTheme.typography.bodySmall.copy(
                        fontFamily = DisplayFont,
                        fontWeight = FontWeight.Bold,
                        fontSize = 13.sp,
                        lineHeight = 13.sp,
                    ),
                    color = MMColor.textSecondary,
                    textAlign = TextAlign.Center,
                )
            }
        }
    }
}

private const val LOOP_MILLIS = 5_000f
private const val STILL_MILLIS = 2_700f
private val BounceEasing = CubicBezierEasing(0.34f, 1.56f, 0.64f, 1f)
private val EaseOutEasing = CubicBezierEasing(0.2f, 0.8f, 0.2f, 1f)

private fun segment(value: Float, start: Float, end: Float, easing: Easing): Float =
    easing.transform(((value - start) / (end - start)).coerceIn(0f, 1f)).coerceIn(0f, 1f)

private fun lerp(start: Float, end: Float, amount: Float): Float = start + ((end - start) * amount)

/** Session detail's small photo reminder, using the original Silverback asset. */
@Composable
fun MMSessionPhotoReminder(modifier: Modifier = Modifier, animate: Boolean = true) {
    val context = LocalContext.current
    val motionEnabled = animate && remember(context) {
        runCatching { Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) > 0f }.getOrDefault(true)
    }
    val elapsed by if (motionEnabled) {
        rememberInfiniteTransition(label = "session-photo-reminder").animateFloat(
            0f, LOOP_MILLIS,
            infiniteRepeatable(tween(LOOP_MILLIS.toInt(), easing = LinearEasing), RepeatMode.Restart),
            label = "peek-click-nod",
        )
    } else remember { mutableFloatStateOf(STILL_MILLIS) }
    val reveal = segment(elapsed, 700f, 1120f, BounceEasing) * (1f - segment(elapsed, 4000f, 4400f, EaseOutEasing))
    val click = segment(elapsed, 1720f, 1800f, EaseOutEasing) * (1f - segment(elapsed, 1900f, 2120f, EaseOutEasing))
    val nod = segment(elapsed, 1900f, 2120f, BounceEasing) * (1f - segment(elapsed, 2520f, 2740f, EaseOutEasing))
    Row(modifier.fillMaxWidth().heightIn(min = 128.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(MMSpacing.space5)) {
        Box(Modifier.width(104.dp).height(112.dp).clearAndSetSemantics {}) {
            MMLogo(Modifier.size(44.dp, 50.dp).graphicsLayer {
                translationX = lerp(13f, 49f, reveal).dp.toPx()
                translationY = lerp(34f, 6f, reveal).dp.toPx()
                rotationZ = (12f + 8f * nod) * reveal
                transformOrigin = TransformOrigin(0f, 1f)
            })
            Surface(
                Modifier.width(68.dp).height(67.dp).graphicsLayer {
                    translationX = 10.dp.toPx(); translationY = 34.dp.toPx()
                    rotationZ = -9f + 3f * click
                },
                shape = RoundedCornerShape(MMRadius.radiusSm), color = MMColor.surfaceCard, shadowElevation = 4.dp,
            ) {
                Box(Modifier.padding(start = 6.dp, end = 6.dp, top = 6.dp, bottom = 14.dp).background(MMColor.surfaceSunken, RoundedCornerShape(MMRadius.radiusXs)), contentAlignment = Alignment.Center) {
                    MMIcon("camera", null, Modifier.size(23.dp).graphicsLayer { scaleX = 1f - .14f * click; scaleY = 1f - .14f * click }, MMColor.textTertiary)
                    Box(Modifier.matchParentSize().background(MMColor.surfaceCard.copy(alpha = .95f * click), RoundedCornerShape(MMRadius.radiusXs)))
                }
            }
        }
        Text("Post-roll photos land here.", Modifier.weight(1f), style = MaterialTheme.typography.titleMedium, color = MMColor.textPrimary)
    }
}
