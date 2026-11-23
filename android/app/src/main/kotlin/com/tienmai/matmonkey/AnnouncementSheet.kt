package com.tienmai.matmonkey

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.border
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
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.tienmai.matmonkey.design.*
import com.tienmai.matmonkey.model.*
import java.time.*

@OptIn(ExperimentalMaterial3Api::class)
@Composable fun AnnouncementSheet(model: MatMonkeyViewModel, editMonkey: () -> Unit) {
    val kind by model.announcement.collectAsStateWithLifecycle()
    val snapshot by model.snapshot.collectAsStateWithLifecycle()
    val owner by model.owner.collectAsStateWithLifecycle()
    val current = kind ?: return
    key(current) {
        ModalBottomSheet(onDismissRequest = { model.answerAnnouncement(current) }, containerColor = MMColor.bgApp) {
            if (current == "widget") {
                WidgetIntroduction(onDone = { model.answerAnnouncement(current) })
            } else {
                Column(Modifier.verticalScroll(rememberScrollState()).padding(24.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
                    if (current == "phone") {
                        Text("Let your crew find you", style = MaterialTheme.typography.headlineMedium)
                        Text("Confirm your private number once. Mat Monkey can then suggest you only to members who already have that number in their contacts.")
                        ContactDiscoverySetting(model, prompt = true)
                        MMButton("Maybe later", { model.answerAnnouncement(current) }, Modifier.fillMaxWidth(), primary = false)
                    } else if (current == "stamps") {
                        StampIntroduction(snapshot?.person(owner.orEmpty())?.text("monkey").orEmpty(), { model.answerAnnouncement(current); model.showStatsActivity.value = true }, { model.answerAnnouncement(current) }, onboarding = model.isOnboardingIntroduction)
                    } else {
                        Text(when (current) { "monkey" -> "Your monkey's waiting"; "extras" -> "Your monkey got new gear"; else -> "Log training in one tap" }, style = MaterialTheme.typography.headlineMedium)
                        Text(when (current) {
                            "monkey" -> "Give your training partners a little you. Pick a mood, a fur color, and a haircut."
                            "extras" -> "Ear guards, shades, a mouthguard—try up to three extras, one per spot."
                            else -> "Add Your rhythm to your home screen. Touch and hold a blank space, tap Widgets, and choose Mat Monkey. Tap Log training whenever you step off the mat. On devices with Lock Screen widgets, add Mat Monkey from the system Lock Screen widget picker; unlock to view private training."
                        })
                        MMButton(if (current == "monkey") "Build my monkey" else "Try on extras", {
                            model.answerAnnouncement(current)
                            editMonkey()
                        }, Modifier.fillMaxWidth())
                        MMButton("Maybe later", { model.answerAnnouncement(current) }, Modifier.fillMaxWidth(), primary = false)
                    }
                }
            }
        }
    }
}

/** Progressive Android setup guide for the one-time Your rhythm announcement. */
@Composable internal fun WidgetIntroduction(onDone: () -> Unit, modifier: Modifier = Modifier) {
    var showingSteps by rememberSaveable { mutableStateOf(false) }
    Column(
        modifier.fillMaxWidth().verticalScroll(rememberScrollState())
            .padding(horizontal = MMSpacing.gutterScreen).padding(bottom = MMSpacing.space6),
    ) {
        AnimatedContent(
            targetState = showingSteps,
            modifier = Modifier.fillMaxWidth().animateContentSize(),
            transitionSpec = { fadeIn(tween(220)) togetherWith fadeOut(tween(140)) },
            label = "Widget setup guide",
        ) { steps ->
            if (steps) WidgetSetupSteps(onDone)
            else WidgetSetupIntro(onShowSteps = { showingSteps = true }, onDone = onDone)
        }
    }
}

@Composable private fun WidgetSetupIntro(onShowSteps: () -> Unit, onDone: () -> Unit) {
    Column(
        Modifier.fillMaxWidth(),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(MMSpacing.space6),
    ) {
        Box(
            Modifier.fillMaxWidth().heightIn(min = 168.dp)
                .background(MMColor.surfaceSunken, RoundedCornerShape(MMRadius.radiusXl)),
            contentAlignment = Alignment.Center,
        ) { RhythmWidgetPreview() }
        Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(MMSpacing.space4)) {
            Text("Log training in one tap", Modifier.fillMaxWidth(), style = MaterialTheme.typography.headlineMedium, textAlign = TextAlign.Center)
            Text(
                "Your rhythm opens today’s quick log from your home screen.",
                Modifier.fillMaxWidth(),
                style = MaterialTheme.typography.bodyLarge,
                color = MMColor.textSecondary,
                textAlign = TextAlign.Center,
            )
        }
        Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(MMSpacing.space2)) {
            MMButton("Show me how", onShowSteps, Modifier.fillMaxWidth())
            WidgetLaterButton(onDone)
        }
    }
}

@Composable private fun WidgetSetupSteps(onDone: () -> Unit) {
    Column(
        Modifier.fillMaxWidth(),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(MMSpacing.space5),
    ) {
        Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(MMSpacing.space4)) {
            Text("Add Your rhythm", Modifier.fillMaxWidth(), style = MaterialTheme.typography.headlineMedium, textAlign = TextAlign.Center)
            Text(
                "Three quick steps. Your log stays private.",
                Modifier.fillMaxWidth(),
                style = MaterialTheme.typography.bodyMedium,
                color = MMColor.textSecondary,
                textAlign = TextAlign.Center,
            )
        }
        Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(MMSpacing.space4)) {
            WidgetSetupStep(1, "Press and hold", "An empty area on your home screen.", "hand")
            WidgetSetupStep(2, "Open Widgets", "Then choose Mat Monkey.", "layout-dashboard")
            WidgetSetupStep(3, "Add Your rhythm", "Place it where you want.", "plus")
        }
        Row(
            Modifier.fillMaxWidth().heightIn(min = MMSpacing.tapTarget),
            horizontalArrangement = Arrangement.Center,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            MMIcon("lock", null, Modifier.size(MMSpacing.space6), MMColor.textTertiary)
            Spacer(Modifier.width(MMSpacing.space4))
            Text("Supported lock screens can add Mat Monkey too.", style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary, textAlign = TextAlign.Center)
        }
        Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(MMSpacing.space2)) {
            MMButton("Got it", onDone, Modifier.fillMaxWidth())
            WidgetLaterButton(onDone)
        }
    }
}

@Composable private fun WidgetSetupStep(number: Int, title: String, body: String, icon: String) {
    Surface(
        Modifier.fillMaxWidth().clearAndSetSemantics { contentDescription = "Step $number. $title. $body" },
        shape = RoundedCornerShape(MMRadius.radiusLg),
        color = MMColor.surfaceCard,
        shadowElevation = MMSpacing.space1,
    ) {
        Row(
            Modifier.padding(MMSpacing.space5),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(MMSpacing.space5),
        ) {
            Box(Modifier.size(MMSpacing.space10).background(MMColor.ink900, CircleShape), contentAlignment = Alignment.Center) {
                Text(number.toString(), style = MaterialTheme.typography.titleSmall, color = MMColor.paper)
            }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(MMSpacing.space2)) {
                Text(title, style = MaterialTheme.typography.titleSmall)
                Text(body, style = MaterialTheme.typography.bodySmall, color = MMColor.textSecondary)
            }
            Box(
                Modifier.size(MMSpacing.space10).background(MMColor.surfaceSunken, RoundedCornerShape(MMRadius.radiusMd)),
                contentAlignment = Alignment.Center,
            ) { MMIcon(icon, null, Modifier.size(MMSpacing.space7)) }
        }
    }
}

@Composable private fun WidgetLaterButton(onClick: () -> Unit) {
    TextButton(
        onClick,
        Modifier.fillMaxWidth().heightIn(min = 48.dp),
        shape = CircleShape,
        colors = ButtonDefaults.textButtonColors(contentColor = MMColor.textPrimary),
    ) { Text("Maybe later", style = MaterialTheme.typography.labelLarge) }
}

/** Illustration only; the real Android widget is rendered by [RhythmWidget]. */
@Composable private fun RhythmWidgetPreview() {
    val weeks = remember {
        listOf(
            listOf(1, 0, 1, 0, 0, 1, 0), listOf(0, 1, 0, 0, 1, 0, 0), listOf(1, 0, 0, 1, 0, 1, 0),
            listOf(0, 1, 0, 1, 0, 0, 1), listOf(1, 0, 1, 0, 0, 2, 3),
        )
    }
    Surface(
        Modifier.size(140.dp).clearAndSetSemantics { contentDescription = "The Your rhythm widget, with a Log training button" },
        shape = RoundedCornerShape(MMRadius.radiusXl),
        color = MMColor.paper,
        shadowElevation = MMSpacing.space1,
    ) {
        Column(Modifier.padding(MMSpacing.space5)) {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.Top) {
                Column(verticalArrangement = Arrangement.spacedBy(MMSpacing.space1)) {
                    Text("12", style = MaterialTheme.typography.headlineMedium)
                    Text("sessions", style = MaterialTheme.typography.titleSmall.copy(fontSize = 12.sp, lineHeight = 13.sp))
                    Text("this month", style = MaterialTheme.typography.labelMedium.copy(fontSize = 11.sp), color = MMColor.textSecondary, maxLines = 1)
                }
                Spacer(Modifier.weight(1f))
                Row(horizontalArrangement = Arrangement.spacedBy(MMSpacing.space1)) {
                    weeks.forEach { week ->
                        Column(verticalArrangement = Arrangement.spacedBy(MMSpacing.space1)) {
                            week.forEach { state -> RhythmWidgetCell(state) }
                        }
                    }
                }
            }
            Spacer(Modifier.weight(1f))
            Surface(Modifier.fillMaxWidth().height(MMSpacing.space9), shape = CircleShape, color = MMColor.accent) {
                Row(horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically) {
                    MMIcon("plus", null, Modifier.size(14.dp), MMColor.textOnAccent)
                    Spacer(Modifier.width(MMSpacing.space2))
                    Text("Log training", style = MaterialTheme.typography.titleSmall.copy(fontSize = 12.sp), color = MMColor.textOnAccent)
                }
            }
        }
    }
}

@Composable private fun RhythmWidgetCell(state: Int) {
    val shape = RoundedCornerShape(MMSpacing.space1)
    val modifier = Modifier.size(7.dp).clip(shape).let {
        when (state) {
            1 -> it.background(MMColor.accent)
            2 -> it.background(MMColor.paper3).border(1.5.dp, MMColor.ink900, shape)
            3 -> it.border(1.dp, MMColor.ink200, shape)
            else -> it.background(MMColor.paper3)
        }
    }
    Box(modifier)
}

@Composable fun StampIntroduction(monkey: String, show: () -> Unit, later: () -> Unit, onboarding: Boolean = false) {
    Text(if (onboarding) "Your training story" else "What's new", color = MMColor.accent, style = MaterialTheme.typography.labelLarge)
    Text("Your monkey. Every mat memory.", style = MaterialTheme.typography.headlineMedium)
    Text("Your training memories now wear your monkey. Browse each month in Stats → Activity, and tap a stamp to revisit that day's sessions.")
    val now = LocalDate.now()
    val owner = "stamp-preview"
    val snapshot = remember(now, monkey) { SocialSnapshot(profiles = listOf(jsonObject("id" to owner, "name" to "Your monkey", "monkey" to monkey)), posts = listOf(1L, 3L, 4L, 5L).map { offset ->
        val day = now.withDayOfMonth(maxOf(1, now.dayOfMonth - offset.toInt()))
        jsonObject("id" to "preview-$offset", "author" to owner, "occurred_at" to day.atStartOfDay(ZoneId.systemDefault()).toInstant().toString(), "title" to "Training memory")
    }.distinctBy { it.text("occurred_at") }) }
    ProfileActivityCalendar(snapshot, owner, own = false) {}
    Text("An example month with your monkey. Tap a stamp to try it.", style = MaterialTheme.typography.bodySmall, color = MMColor.textSecondary)
    MMButton("See my stamps", show, Modifier.fillMaxWidth())
    MMButton("Maybe later", later, Modifier.fillMaxWidth(), primary = false)
}
