package com.tienmai.matmonkey

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.tienmai.matmonkey.design.*
import com.tienmai.matmonkey.model.BadHabitOutcome

/** No repository or session is used by the practice check-in. */
@Composable
internal fun BadHabitIntroduction(monkey: String, extras: String, onContinue: () -> Unit) {
    var step by rememberSaveable { mutableIntStateOf(0) }
    var name by rememberSaveable { mutableStateOf("Late frames") }
    var path by rememberSaveable { mutableIntStateOf(0) }
    var outcome by rememberSaveable { mutableStateOf<BadHabitOutcome?>(null) }
    val habit = name.trim().ifEmpty { "Late frames" }
    Column(Modifier.fillMaxWidth().fillMaxHeight(.92f).imePadding().padding(horizontal = MMSpacing.gutterScreen)) {
        Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
            Text("Your training guide", color = MMColor.textAccent, style = MaterialTheme.typography.labelLarge)
            if (step > 0) Box(Modifier.align(Alignment.CenterStart)) {
                HeaderIconButton("chevron-left", "Previous step") { step-- }
            }
            Box(Modifier.align(Alignment.CenterEnd)) {
                HeaderIconButton("x", "Close introduction", onClick = onContinue)
            }
        }
        key(step) {
            Column(
                Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).padding(vertical = MMSpacing.space6),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(MMSpacing.space5),
            ) {
                Text("Step ${step + 1} of 3", style = MaterialTheme.typography.labelMedium, color = MMColor.textTertiary)
                Text(listOf("Track a bad habit", "Check in after training", "See your pattern")[step],
                    style = MaterialTheme.typography.headlineMedium, textAlign = TextAlign.Center)
                val description = when (step) {
                    0 -> "Name something you want to fix on the mat. Check in over time to see what changes."
                    1 -> if (path == 0) "Tap a day in Activity. Once it’s logged, you can track a habit."
                         else "Complete a planned session. You can track a habit before you share a memory."
                    else -> "In Stats → Progress, each block is a session where you tracked this habit. See when the habit repeats and when you correct it."
                }
                Text(description, style = MaterialTheme.typography.bodyLarge, color = MMColor.textSecondary, textAlign = TextAlign.Center)
                when (step) {
                    0 -> {
                        Box(Modifier.fillMaxWidth().height(128.dp), contentAlignment = Alignment.Center) {
                            MMTechniqueCardArtwork(Modifier.graphicsLayer { scaleX = .82f; scaleY = .82f })
                        }
                        Text("Try a habit name", Modifier.align(Alignment.Start), style = MaterialTheme.typography.titleSmall)
                        MMFormInput(name, { name = it }, "e.g. Late frames", accessibilityLabel = "Try a habit name")
                        Text("Add yours in Stats → Progress or during a check-in.", style = MaterialTheme.typography.bodySmall, color = MMColor.textSecondary)
                    }
                    1 -> {
                        MMTabs(listOf("Quick log", "Planned session"), path, { path = it })
                        if (path == 0) ExampleQuickLog(monkey, extras) else MMCard {
                            Text("Session complete", color = MMColor.mint700, style = MaterialTheme.typography.labelMedium)
                            Text("Gi fundamentals", style = MaterialTheme.typography.titleMedium)
                            Text("Only you · Optional", style = MaterialTheme.typography.bodySmall)
                            Text("Skip habit tracking", style = MaterialTheme.typography.labelLarge)
                        }
                        Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(MMSpacing.space4)) {
                            Text(habit, style = MaterialTheme.typography.titleMedium)
                            HabitOutcomeChoices(outcome) { outcome = it }
                            Text("Try a label, or leave it blank.", style = MaterialTheme.typography.bodySmall)
                        }
                    }
                    else -> ExampleHabitHistory(habit, outcome ?: BadHabitOutcome.Untracked)
                }
            }
        }
        MMButton(listOf("Try a check-in", "See my example", "Continue to stamps")[step],
            { if (step == 2) onContinue() else step++ },
            Modifier.fillMaxWidth().padding(vertical = MMSpacing.space5))
    }
}

@Composable private fun ExampleQuickLog(monkey: String, extras: String) {
    MMCard(color = MMColor.ink900) {
        Text("This week", style = MaterialTheme.typography.titleMedium, color = MMColor.paper)
        Row(Modifier.fillMaxWidth().clearAndSetSemantics { contentDescription = "Example week with Friday logged" }) {
            "MTWTFSS".forEachIndexed { i, weekday ->
                Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
                    Text(weekday.toString(), style = MaterialTheme.typography.bodySmall, color = MMColor.ink300)
                    Box(Modifier.size(34.dp).background(if (i == 4) MMColor.sun100 else MMColor.ink700, CircleShape),
                        contentAlignment = Alignment.Center) {
                        if (i == 4 && monkey.isNotBlank()) MMMonkey(monkey, 28.dp, extras)
                        else Text((i + 1).toString(), color = if (i == 4) MMColor.ink900 else MMColor.paper)
                    }
                }
            }
        }
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
            Text("Not now", style = MaterialTheme.typography.labelLarge, color = MMColor.ink300)
            Text("＋ Track a bad habit", style = MaterialTheme.typography.labelLarge, color = MMColor.paper)
        }
    }
}

@Composable private fun ExampleHabitHistory(name: String, latest: BadHabitOutcome) {
    val outcomes = listOf(BadHabitOutcome.Repeated, BadHabitOutcome.Repeated, BadHabitOutcome.Untracked,
        BadHabitOutcome.Corrected, BadHabitOutcome.Corrected, latest)
    val tracked = outcomes.filter { it != BadHabitOutcome.Untracked }
    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(MMSpacing.space5)) {
        Text("Example history", style = MaterialTheme.typography.labelMedium)
        MMCard {
            Text(name, style = MaterialTheme.typography.titleMedium)
            Row(Modifier.clearAndSetSemantics { contentDescription = tracked.joinToString { it.title } },
                horizontalArrangement = Arrangement.spacedBy(MMSpacing.space3)) {
                tracked.forEach { HabitMark(it, Modifier.size(24.dp, 30.dp)) }
            }
            Text("${tracked.size} of ${outcomes.size} sessions tracked", style = MaterialTheme.typography.bodySmall)
        }
        HabitLegend()
        Text("First two sessions · ${BadHabitOutcome.Repeated.title}", style = MaterialTheme.typography.bodyMedium)
        Text("Latest session · ${latest.title}", style = MaterialTheme.typography.bodyMedium)
    }
}
