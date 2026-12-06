package com.tienmai.matmonkey

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.layout
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.*
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.tienmai.matmonkey.design.*
import com.tienmai.matmonkey.model.*
import java.time.*
import java.time.format.DateTimeFormatter

@Composable fun QuickLogWeek(model: MatMonkeyViewModel, snapshot: SocialSnapshot, owner: String) {
    val undo by model.undoLog.collectAsStateWithLifecycle()
    val removing by model.removingQuickLogDays.collectAsStateWithLifecycle()
    DisposableEffect(owner) { onDispose { model.clearActivityUndo() } }
    QuickLogWeekContent(snapshot, owner, undo, onToggle = model::toggleQuickLogDay,
        onRemove = model::undoQuickLog,
        onHabits = { if (snapshot.quickLogHabitsAvailable) model.habitLog.value = it },
        removingDays = removing,
    )
}

@Composable fun QuickLogWeekContent(snapshot: SocialSnapshot, owner: String, undo: String?, onToggle: (LocalDate) -> String?, onRemove: (String) -> Unit, onHabits: (String) -> Unit, removingDays: Set<String> = emptySet()) {
    var week by rememberSaveable(owner) { mutableIntStateOf(0) }
    var followUp by rememberSaveable(owner) { mutableStateOf<String?>(null) }
    fun page(delta: Int) { week = (week + delta).coerceIn(-52, 0); followUp = null }
    val today = LocalDate.now()
    val monday = CalendarWindow.monday(today).plusWeeks(week.toLong())
    val days = (0L..6L).map { monday.plusDays(it) }
    val me = snapshot.person(owner)
    val logsByDay = remember(snapshot.quick_logs) {
        snapshot.quick_logs.orEmpty().groupBy { it.text("logged_on") }
    }
    MMCard(color = MMColor.ink900) {
        Column(verticalArrangement = Arrangement.spacedBy(MMSpacing.space2)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(when (week) { 0 -> "This week"; -1 -> "Last week"; else -> "Earlier week" }, Modifier.weight(1f), style = MaterialTheme.typography.titleMedium, color = MMColor.paper)
                if (undo != null) TextButton({ onRemove(undo!!); followUp = null }, modifier = Modifier.compactWeekHeaderAction()) { Text("Undo", color = MMColor.paper) }
                else if (week < 0) TextButton({ week = 0; followUp = null }, modifier = Modifier.compactWeekHeaderAction()) { Text("Today", color = MMColor.paper) }
                IconButton({ page(-1) }, modifier = Modifier.compactWeekHeaderAction(), enabled = week > -52) { MMIcon("chevron-left", "Previous week", tint = MMColor.paper) }
                IconButton({ page(1) }, modifier = Modifier.compactWeekHeaderAction(), enabled = week < 0) { MMIcon("chevron-right", "Next week", tint = if (week < 0) MMColor.paper else MMColor.ink400) }
            }
            Text(if (week == 0) "Tap to track a day. Tap again to untrack." else "${monday.format(DateTimeFormatter.ofPattern("MMM d"))} – ${days.last().format(DateTimeFormatter.ofPattern("MMM d, yyyy"))} · Tap to track. Tap again to untrack.", style = MaterialTheme.typography.bodySmall, color = MMColor.ink200)
        }
        val plannedDays = snapshot.upcoming(owner, Instant.now()).mapNotNull {
            it.instant("starts_at")?.atZone(ZoneId.systemDefault())?.toLocalDate()
        }.toSet()
        Row(Modifier.fillMaxWidth().pointerInput(week) {
            var drag = 0f
            detectHorizontalDragGestures(onDragStart = { drag = 0f }, onDragEnd = { if (kotlin.math.abs(drag) > 50.dp.toPx()) page(if (drag > 0) -1 else 1) }) { _, amount -> drag += amount }
        }, horizontalArrangement = Arrangement.SpaceBetween) {
            days.forEach { day ->
                val tracked = !logsByDay[day.toString()].isNullOrEmpty()
                val removing = day.toString() in removingDays
                val planned = day in plannedDays
                val sample = remember(day, owner) { LongArray(2) }
                val frameTiming = if (!BuildConfig.DEBUG) Modifier else Modifier.drawWithContent {
                    drawContent()
                    if (sample[0] != 0L && tracked == (sample[1] == 1L)) {
                        android.util.Log.d("QuickLog", "tap to stamp draw ms=" + (System.nanoTime() - sample[0]) / 1_000_000.0)
                        sample[0] = 0
                    }
                }
                Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
                    Text(day.dayOfWeek.name.take(1), style = MaterialTheme.typography.bodySmall, color = MMColor.ink300)
                    Box(Modifier.size(52.dp).then(frameTiming).semantics {
                        contentDescription = "${day.format(DateTimeFormatter.ofPattern("EEEE, MMMM d"))}, ${if (tracked) "tracked" else "not tracked"}${if (planned) ", planned session" else ""}"
                        stateDescription = if (tracked) "Tracked" else "Not tracked"
                    }.clickable(enabled = !removing && day <= today && day >= today.minusYears(1), onClickLabel = if (tracked) "Untrack day" else "Track day") {
                        if (BuildConfig.DEBUG) {
                            sample[0] = System.nanoTime()
                            sample[1] = if (tracked) 0L else 1L
                        }
                        followUp = onToggle(day)
                    }, contentAlignment = Alignment.Center) {
                        Box(Modifier.size(40.dp).background(if (tracked) MMColor.sun100 else MMColor.ink700, CircleShape), contentAlignment = Alignment.Center) {
                            if (tracked && !me?.text("monkey").isNullOrBlank()) MMMonkey(me!!.text("monkey"), 28.dp, me.text("monkey_extras"))
                            else Text(day.dayOfMonth.toString(), color = if (tracked) MMColor.ink900 else if (day > today) MMColor.ink400 else MMColor.paper)
                        }
                        if (planned) MMIcon("calendar", null, Modifier.size(12.dp).align(Alignment.BottomEnd), tint = MMColor.paper)
                    }
                }
            }
        }
        followUp?.takeIf { id -> snapshot.quickLogHabitsAvailable && snapshot.quick_logs.orEmpty().any { it.id == id } }?.let { id ->
            val outcomes = snapshot.quickLogHabitOutcomes(id)
            HorizontalDivider(color = MMColor.paper.copy(alpha = .14f))
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(MMSpacing.space3)) {
                if (outcomes.isEmpty()) {
                    TextButton({ followUp = null }, Modifier.widthIn(min = 96.dp).heightIn(min = MMSpacing.tapTarget)) {
                        Text("Not now", color = MMColor.ink300, fontWeight = androidx.compose.ui.text.font.FontWeight.Bold)
                    }
                    OutlinedButton(
                        { onHabits(id) },
                        Modifier.weight(1f).heightIn(min = MMSpacing.tapTarget),
                        border = androidx.compose.foundation.BorderStroke(1.5.dp, MMColor.paper.copy(alpha = .35f)),
                        shape = CircleShape,
                        colors = ButtonDefaults.outlinedButtonColors(contentColor = MMColor.paper),
                    ) {
                        MMIcon("plus", null, Modifier.size(15.dp), MMColor.paper)
                        Spacer(Modifier.width(MMSpacing.space3))
                        Text("Track a bad habit", fontWeight = androidx.compose.ui.text.font.FontWeight.Bold)
                    }
                } else {
                    MMIcon("check", null, Modifier.size(15.dp), MMColor.coral300)
                    Text(
                        snapshot.badHabits().mapNotNull { habit -> outcomes[habit.id]?.let { "${habit.title} · ${it.title}" } }.joinToString("\n"),
                        Modifier.weight(1f),
                        style = MaterialTheme.typography.bodySmall.copy(fontWeight = androidx.compose.ui.text.font.FontWeight.SemiBold),
                        color = MMColor.ink200,
                        maxLines = 2,
                    )
                    TextButton({ onHabits(id) }, Modifier.heightIn(min = MMSpacing.tapTarget)) {
                        MMIcon("pencil", null, Modifier.size(14.dp), MMColor.paper)
                        Spacer(Modifier.width(MMSpacing.space2))
                        Text("Edit", color = MMColor.paper, fontWeight = androidx.compose.ui.text.font.FontWeight.Bold)
                    }
                    IconButton({ followUp = null }) { MMIcon("x", "Hide", tint = MMColor.ink300) }
                }
            }
        }
    }
}

// Like iOS TrainingWeekCard, let the full button touch areas bleed into the
// surrounding space instead of making the title-to-instruction gap taller.
private fun Modifier.compactWeekHeaderAction(): Modifier = layout { measurable, constraints ->
    val button = measurable.measure(constraints)
    val bleed = 10.dp.roundToPx()
    layout(button.width, (button.height - bleed * 2).coerceAtLeast(0)) {
        button.placeRelative(0, -bleed)
    }
}
