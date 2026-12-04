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
import androidx.compose.ui.Modifier
import androidx.compose.ui.zIndex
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
    QuickLogWeekContent(snapshot, owner, undo, onLog = { day -> model.quickLog(day); model.undoLog.value },
        onRemove = model::undoQuickLog, onTechniques = { model.techniqueLog.value = it }, removingDays = removing)
}

@Composable fun QuickLogWeekContent(snapshot: SocialSnapshot, owner: String, undo: String?, onLog: (LocalDate) -> String?, onRemove: (String) -> Unit, onTechniques: (String) -> Unit, removingDays: Set<String> = emptySet()) {
    var week by rememberSaveable(owner) { mutableIntStateOf(0) }
    var followUp by rememberSaveable(owner) { mutableStateOf<String?>(null) }
    fun page(delta: Int) { week = (week + delta).coerceIn(-52, 0); followUp = null }
    val today = LocalDate.now()
    val monday = CalendarWindow.monday(today).plusWeeks(week.toLong())
    val days = (0L..6L).map { monday.plusDays(it) }
    val me = snapshot.person(owner)
    MMCard(color = MMColor.ink900) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(when (week) { 0 -> "This week"; -1 -> "Last week"; else -> "Earlier week" }, Modifier.weight(1f), style = MaterialTheme.typography.titleMedium, color = MMColor.paper)
            if (undo != null) TextButton({ onRemove(undo!!); followUp = null }) { Text("Undo", color = MMColor.paper) }
            else if (week < 0) TextButton({ week = 0; followUp = null }) { Text("Today", color = MMColor.paper) }
            IconButton({ page(-1) }, enabled = week > -52) { MMIcon("chevron-left", "Previous week", tint = MMColor.paper) }
            IconButton({ page(1) }, enabled = week < 0) { MMIcon("chevron-right", "Next week", tint = if (week < 0) MMColor.paper else MMColor.ink400) }
        }
        Text(if (week == 0) "Tap a day you trained. It counts right away." else "${monday.format(DateTimeFormatter.ofPattern("MMM d"))} – ${days.last().format(DateTimeFormatter.ofPattern("MMM d, yyyy"))} · Tap a day you trained.", style = MaterialTheme.typography.bodySmall, color = MMColor.ink200)
        var drag by remember { mutableFloatStateOf(0f) }
        Row(Modifier.fillMaxWidth().pointerInput(week) {
            detectHorizontalDragGestures(onDragStart = { drag = 0f }, onDragEnd = { if (kotlin.math.abs(drag) > 50.dp.toPx()) page(if (drag > 0) -1 else 1) }) { _, amount -> drag += amount }
        }, horizontalArrangement = Arrangement.SpaceBetween) {
            days.forEach { day ->
                val logs = snapshot.quick_logs.orEmpty().filter { it.text("logged_on") == day.toString() }
                val removing = day.toString() in removingDays
                val planned = snapshot.upcoming(owner, Instant.now()).any { it.instant("starts_at")?.atZone(ZoneId.systemDefault())?.toLocalDate() == day }
                Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
                    Text(day.dayOfWeek.name.take(1), style = MaterialTheme.typography.bodySmall, color = MMColor.ink300)
                    Box(Modifier.size(52.dp).semantics {
                        contentDescription = "${day.format(DateTimeFormatter.ofPattern("EEEE, MMMM d"))}, ${logs.size} training logs"
                        if (logs.isNotEmpty() && !removing) customActions = listOf(CustomAccessibilityAction("Remove one quick log") { onRemove(logs.maxBy { it.text("logged_at") }.id); true })
                    }.clickable(enabled = day <= today && day >= today.minusYears(1)) { followUp = onLog(day) }, contentAlignment = Alignment.Center) {
                        Box(Modifier.size(40.dp).background(if (logs.isNotEmpty()) MMColor.accent else MMColor.ink700, CircleShape), contentAlignment = Alignment.Center) {
                            if (logs.isNotEmpty() && !me?.text("monkey").isNullOrBlank()) MMMonkey(me!!.text("monkey"), 28.dp, me.text("monkey_extras"))
                            else Text(day.dayOfMonth.toString(), color = if (day > today) MMColor.ink400 else MMColor.paper)
                        }
                        if (logs.isNotEmpty()) Box(
                            Modifier.align(Alignment.TopEnd)
                                // Keep the required 44dp remove target, but park it outside the
                                // center of the day. Previously it covered almost the entire 52dp
                                // log target, so a second physical tap removed instead of logging.
                                .offset(x = 20.dp, y = (-20).dp)
                                .size(MMSpacing.tapTarget)
                                .zIndex(1f)
                                .semantics { contentDescription = "Remove one quick log from ${day.format(DateTimeFormatter.ofPattern("MMMM d"))}" }
                                .clickable(enabled = !removing) { onRemove(logs.maxBy { it.text("logged_at") }.id) },
                            contentAlignment = Alignment.Center,
                        ) {
                            Surface(Modifier.height(24.dp).widthIn(min = 24.dp), shape = CircleShape, color = if (removing) MMColor.ink500 else MMColor.ink900) {
                                Box(Modifier.padding(horizontal = 2.dp), contentAlignment = Alignment.Center) {
                                    Text(
                                        text = if (logs.size > 1) "x${logs.size}" else "1",
                                        color = Color.White,
                                        style = MaterialTheme.typography.labelSmall,
                                        maxLines = 1,
                                    )
                                }
                            }
                        }
                        if (planned) MMIcon("calendar", null, Modifier.size(12.dp).align(Alignment.BottomEnd), tint = MMColor.paper)
                    }
                }
            }
        }
        followUp?.takeIf { id -> snapshot.quick_logs.orEmpty().any { it.id == id } }?.let { id ->
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("Training logged", Modifier.weight(1f), style = MaterialTheme.typography.bodySmall, color = MMColor.paper)
                TextButton({ onTechniques(id) }) { Text("Log techniques", color = MMColor.coral300) }
                IconButton({ followUp = null }) { MMIcon("x", "Dismiss log follow-up", tint = MMColor.paper) }
            }
        }
    }
}
