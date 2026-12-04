package com.tienmai.matmonkey.design

import android.provider.Settings
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

enum class MMEmptyArtwork { Plan, Goals, Techniques }

/** Native counterpart of SwiftUI MMEmptyState for the non-memory artwork variants. */
@Composable
fun MMIllustratedEmptyState(
    artwork: MMEmptyArtwork,
    title: String,
    message: String,
    actionTitle: String? = null,
    actionIcon: String? = null,
    secondaryTitle: String? = null,
    secondaryIcon: String? = null,
    onAction: (() -> Unit)? = null,
    onSecondaryAction: (() -> Unit)? = null,
    modifier: Modifier = Modifier,
) {
    Column(
        modifier.fillMaxWidth().padding(horizontal = MMSpacing.space8, vertical = MMSpacing.space8),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Box(
            Modifier.fillMaxWidth().height(if (artwork == MMEmptyArtwork.Plan) 250.dp else 200.dp)
                .clearAndSetSemantics { },
            contentAlignment = Alignment.Center,
        ) {
            when (artwork) {
                MMEmptyArtwork.Plan -> TiedInPlanArtwork()
                MMEmptyArtwork.Goals -> GoalTapesArtwork()
                MMEmptyArtwork.Techniques -> MMTechniqueCardArtwork()
            }
        }
        Text(
            title,
            Modifier.padding(top = MMSpacing.space6).semantics { heading() },
            style = MaterialTheme.typography.headlineMedium.copy(
                fontSize = 28.sp,
                lineHeight = 29.4.sp,
                letterSpacing = (-0.84).sp,
            ),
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

@Composable
private fun TiedInPlanArtwork() {
    val elapsed = animatedElapsed("training-plan-empty", 4_500f, 2_200f)
    val arrive = illustratedSegment(elapsed, 700f, 1_180f, IllustratedBounce)
    val depart = illustratedSegment(elapsed, 3_350f, 3_850f, IllustratedEaseOut)
    val together = arrive * (1f - depart)
    val bumpIn = illustratedSegment(elapsed, 1_180f, 1_320f, IllustratedBounce)
    val bumpOut = illustratedSegment(elapsed, 1_320f, 1_520f, IllustratedEaseOut)
    val bump = bumpIn * (1f - bumpOut)

    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(44.dp)) {
        PlanTicket(
            together = together,
            modifier = Modifier.graphicsLayer {
                rotationZ = 4f - (2f * bump)
                translationY = -3.dp.toPx() * bump
            },
        )
        Box(Modifier.width(256.dp).height(72.dp), contentAlignment = Alignment.BottomCenter) {
            Canvas(Modifier.fillMaxSize()) {
                if (bump > 0f) {
                    val center = Offset(size.width / 2f, 18.dp.toPx())
                    listOf(-35f to 12.dp.toPx(), 0f to 14.dp.toPx(), 35f to 12.dp.toPx()).forEach { (angle, length) ->
                        rotate(angle, center) {
                            drawLine(
                                MMColor.accent.copy(alpha = bump),
                                center,
                                center.copy(y = center.y - length),
                                strokeWidth = 4.dp.toPx(),
                            )
                        }
                    }
                }
            }
            MMLogo(
                Modifier.size(width = 64.dp, height = 72.dp).graphicsLayer {
                    translationX = lerpFloat(-98.dp.toPx(), -24.dp.toPx(), together)
                    rotationZ = lerpFloat(-12f, 6f, together)
                    transformOrigin = TransformOrigin(0.5f, 1f)
                },
            )
            MMLogo(
                Modifier.size(width = 64.dp, height = 72.dp).graphicsLayer {
                    translationX = lerpFloat(98.dp.toPx(), 24.dp.toPx(), together)
                    rotationZ = lerpFloat(12f, -6f, together)
                    transformOrigin = TransformOrigin(0.5f, 1f)
                },
            )
            Box(
                Modifier
                    .align(Alignment.BottomCenter)
                    .offset(y = 10.dp)
                    .size(26.dp)
                    .graphicsLayer { scaleX = together.coerceAtLeast(0.01f); scaleY = together.coerceAtLeast(0.01f) }
                    .background(MMColor.sun400, CircleShape)
                    .border(3.dp, MMColor.bgApp, CircleShape),
            )
        }
    }
}

@Composable
private fun PlanTicket(together: Float, modifier: Modifier = Modifier) {
    Box(modifier.width(256.dp).height(124.dp)) {
        Surface(
            Modifier.fillMaxSize(),
            shape = RoundedCornerShape(24.dp),
            color = MMColor.surfaceCard,
            shadowElevation = 4.dp,
        ) {
            Row {
                Box(
                    Modifier.width(76.dp).fillMaxHeight().background(lerp(MMColor.surfaceSunken, MMColor.sun100, together)),
                    contentAlignment = Alignment.Center,
                ) {
                    MMIcon(
                        "calendar-plus",
                        null,
                        Modifier.size(32.dp),
                        tint = lerp(MMColor.textTertiary, MMColor.textPrimary, together),
                    )
                }
                Canvas(Modifier.width(1.dp).height(100.dp).align(Alignment.CenterVertically)) {
                    drawLine(
                        MMColor.controlOff,
                        Offset(0f, 0f),
                        Offset(0f, size.height),
                        strokeWidth = 1.5.dp.toPx(),
                        pathEffect = androidx.compose.ui.graphics.PathEffect.dashPathEffect(floatArrayOf(5.dp.toPx(), 4.dp.toPx())),
                    )
                }
                Box(Modifier.weight(1f).fillMaxHeight().padding(horizontal = MMSpacing.space6), contentAlignment = Alignment.CenterStart) {
                    Text(
                        "Next up?\nYou decide.",
                        style = MaterialTheme.typography.titleMedium.copy(fontSize = 20.sp, lineHeight = 23.sp, letterSpacing = (-0.4).sp),
                        color = MMColor.textSecondary,
                    )
                }
            }
        }
        Box(Modifier.offset(x = 68.dp, y = (-8).dp).size(16.dp).background(MMColor.bgApp, CircleShape))
        Box(Modifier.align(Alignment.BottomStart).offset(x = 68.dp, y = 8.dp).size(16.dp).background(MMColor.bgApp, CircleShape))
    }
}

private data class TapeStrip(val text: String, val rotation: Float, val x: Int, val y: Int)

@Composable
private fun GoalTapesArtwork() {
    val elapsed = animatedElapsed("goals-tapes-empty", 4_800f, 2_400f)
    val strips = listOf(
        TapeStrip("Single leg", -6f, -34, -54),
        TapeStrip("RNC finish", 4f, 30, 0),
        TapeStrip("Knee cut", -3f, -16, 54),
    )
    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        strips.forEachIndexed { index, strip ->
            val landed = illustratedSegment(elapsed, 400f + index * 140f, 920f + index * 140f, IllustratedBounce)
            val sway = kotlin.math.sin(((elapsed - 1_400f).coerceAtLeast(0f) / 2_600f) * Math.PI * 2).toFloat()
            Text(
                strip.text,
                Modifier
                    .offset(x = strip.x.dp, y = (strip.y - 150f * (1f - landed) + sway * if (index % 2 == 0) -4f else 4f).dp)
                    .graphicsLayer { rotationZ = strip.rotation * (3f - 2f * landed) + sway * if (index % 2 == 0) 1.5f else -1.5f; alpha = landed }
                    .shadow(3.dp, MMTapeShape())
                    .background(MMColor.paper, MMTapeShape())
                    .padding(horizontal = 18.dp, vertical = 12.dp),
                style = MaterialTheme.typography.titleMedium.copy(fontSize = 20.sp, lineHeight = 20.sp),
                color = MMColor.ink900,
            )
        }
    }
}

private class MMTapeShape : Shape {
    override fun createOutline(size: androidx.compose.ui.geometry.Size, layoutDirection: LayoutDirection, density: Density) =
        androidx.compose.ui.graphics.Outline.Generic(Path().apply {
            moveTo(size.width * 0.02f, 0f)
            lineTo(size.width * 0.98f, size.height * 0.04f)
            lineTo(size.width, size.height * 0.5f)
            lineTo(size.width * 0.97f, size.height)
            lineTo(size.width * 0.03f, size.height * 0.96f)
            lineTo(0f, size.height * 0.5f)
            close()
        })
}

/** Shared counterpart of iOS `PeekABooCardArtwork(techniques: true)`. */
@Composable
fun MMTechniqueCardArtwork(modifier: Modifier = Modifier) {
    val elapsed = animatedElapsed("technique-card-empty", 5_000f, 2_700f)
    val enter = illustratedSegment(elapsed, 700f, 1_120f, IllustratedBounce)
    val leave = illustratedSegment(elapsed, 4_000f, 4_400f, IllustratedEaseOut)
    val revealed = enter * (1f - leave)
    val clickIn = illustratedSegment(elapsed, 1_900f, 1_980f, IllustratedEaseOut)
    val clickOut = illustratedSegment(elapsed, 1_980f, 2_060f, IllustratedEaseOut)
    val click = clickIn * (1f - clickOut)

    Box(modifier.width(280.dp).height(200.dp), contentAlignment = Alignment.TopCenter) {
        Box(
            Modifier.align(Alignment.TopEnd).size(width = 64.dp, height = 72.dp).graphicsLayer {
                translationX = lerpFloat(-52.dp.toPx(), 0f, revealed)
                translationY = lerpFloat(26.dp.toPx(), -2.dp.toPx(), revealed)
                rotationZ = lerpFloat(0f, 16f, revealed)
                transformOrigin = TransformOrigin(0f, 1f)
            },
        ) { MMLogo(Modifier.size(width = 64.dp, height = 72.dp)) }
        Surface(
            Modifier.align(Alignment.TopCenter).padding(top = MMSpacing.space5).width(200.dp).height(120.dp)
                .graphicsLayer { rotationZ = -6f - click },
            shape = RoundedCornerShape(MMRadius.radiusLg),
            color = MMColor.surfaceCard,
            shadowElevation = 4.dp,
        ) {
            Column(Modifier.padding(MMSpacing.space6), verticalArrangement = Arrangement.spacedBy(MMSpacing.space6)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Box(Modifier.weight(1f).height(2.dp).background(MMColor.paper3, CircleShape))
                    Spacer(Modifier.width(MMSpacing.space6))
                    MMIcon("plus", null, Modifier.size(24.dp).graphicsLayer { scaleX = 1f - click * .14f; scaleY = 1f - click * .14f }, tint = MMColor.accent)
                }
                Box(Modifier.fillMaxWidth().height(2.dp).background(MMColor.paper3, CircleShape))
                Box(Modifier.width(96.dp).height(2.dp).background(MMColor.paper3, CircleShape))
            }
        }
    }
}

@Composable
private fun animatedElapsed(label: String, loopMillis: Float, stillMillis: Float): Float {
    val context = LocalContext.current
    val motionEnabled = remember(context) {
        runCatching { Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) > 0f }.getOrDefault(true)
    }
    val value by if (motionEnabled) {
        rememberInfiniteTransition(label = label).animateFloat(
            initialValue = 0f,
            targetValue = loopMillis,
            animationSpec = infiniteRepeatable(tween(loopMillis.toInt(), easing = LinearEasing), RepeatMode.Restart),
            label = "$label-phase",
        )
    } else remember { mutableFloatStateOf(stillMillis) }
    return value
}

private val IllustratedBounce = CubicBezierEasing(0.34f, 1.56f, 0.64f, 1f)
private val IllustratedEaseOut = CubicBezierEasing(0.2f, 0.8f, 0.2f, 1f)
private fun illustratedSegment(value: Float, start: Float, end: Float, easing: CubicBezierEasing): Float =
    easing.transform(((value - start) / (end - start)).coerceIn(0f, 1f)).coerceIn(0f, 1f)
private fun lerpFloat(start: Float, end: Float, amount: Float) = start + (end - start) * amount
