package com.tienmai.matmonkey

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.*
import androidx.compose.ui.unit.dp
import com.tienmai.matmonkey.design.*
import com.tienmai.matmonkey.model.*
import java.time.*
import java.time.format.DateTimeFormatter

@Composable fun ProfileActivityCalendar(
    snapshot: SocialSnapshot,
    owner: String,
    own: Boolean = true,
    showTitle: Boolean = true,
    emptyText: String = "Your stamps will appear here as you finish sessions.",
    openQuickLog: (String) -> Unit = {},
    openSession: (String) -> Unit = {},
    open: (String) -> Unit,
) {
    val history = remember(snapshot, owner, own) { if (own) snapshot.trainingStampHistory(owner) else snapshot.profileHistory(owner) }
    if (showTitle) Text("Activity", style = MaterialTheme.typography.titleLarge)

    var month by rememberSaveable(owner) { mutableStateOf(YearMonth.now().toString()) }
    var picked by rememberSaveable(owner) { mutableStateOf<String?>(null) }
    val calendar = ProfileCalendar(LocalDate.now(), history, YearMonth.parse(month), picked?.let(LocalDate::parse))
    val person = snapshot.person(owner)
    MMCard(Modifier.semantics { contentDescription = "Training activity calendar" }) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            IconButton({ month = calendar.page(-1).month.toString(); picked = null }, enabled = calendar.month > calendar.firstMonth) { MMIcon("chevron-left", "Previous month") }
            Text(calendar.month.format(DateTimeFormatter.ofPattern(if (calendar.month.year == LocalDate.now().year) "MMMM" else "MMMM yyyy")), Modifier.weight(1f), style = MaterialTheme.typography.titleLarge)
            IconButton({ month = calendar.page(1).month.toString(); picked = null }, enabled = calendar.month < YearMonth.now()) { MMIcon("chevron-right", "Next month") }
        }
        Row(Modifier.fillMaxWidth().clearAndSetSemantics {}) {
            listOf("M", "T", "W", "T", "F", "S", "S").forEach { Text(it, Modifier.weight(1f), style = MaterialTheme.typography.bodySmall, textAlign = androidx.compose.ui.text.style.TextAlign.Center) }
        }
        val start = calendar.month.atDay(1)
        val lead = start.dayOfWeek.value - 1
        (0 until (lead + calendar.month.lengthOfMonth() + 6) / 7).forEach { week ->
            Row(Modifier.fillMaxWidth()) {
                (0..6).forEach { index ->
                    val number = week * 7 + index - lead + 1
                    val day = if (number in 1..calendar.month.lengthOfMonth()) calendar.month.atDay(number) else null
                    val sessions = calendar.byDay[day].orEmpty()
                    val selected = day == calendar.selected
                    Box(Modifier.weight(1f).heightIn(min = 48.dp), contentAlignment = Alignment.Center) {
                        if (day != null && sessions.isNotEmpty()) Box(Modifier.sizeIn(minWidth = 44.dp, minHeight = 44.dp)
                            .clip(CircleShape).background(if (selected) MMColor.sun400 else MMColor.sun100)
                            .then(if (selected) Modifier.border(2.dp, MMColor.ink900, CircleShape) else Modifier)
                            .semantics { contentDescription = "Trained ${day.format(DateTimeFormatter.ofPattern("EEEE, MMMM d"))}, ${sessions.size} ${if (sessions.size == 1) "session" else "sessions"}"; this.selected = selected }
                            .clickable { picked = day.toString() }, contentAlignment = Alignment.Center) {
                            if (person?.text("monkey").isNullOrBlank()) MMLogo(Modifier.size(28.dp).clearAndSetSemantics {})
                            else MMMonkey(person!!.text("monkey"), 32.dp, person.text("monkey_extras"))
                            Text(sessions.size.toString(), Modifier.align(Alignment.BottomEnd).background(MMColor.paper, CircleShape).padding(horizontal = 4.dp), style = MaterialTheme.typography.labelSmall)
                        } else if (day != null) Text(number.toString(), color = if (day > LocalDate.now()) MMColor.textDisabled else MMColor.textTertiary, style = MaterialTheme.typography.bodySmall)
                    }
                }
            }
        }
    }
    if (own) Row(
        Modifier
            .fillMaxWidth()
            .padding(top = 14.dp)
            .semantics { contentDescription = "Training calendar commentary" },
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        verticalAlignment = Alignment.Top,
    ) {
        MMLogo(Modifier.size(36.dp))
        MMCard(Modifier.weight(1f)) { Text(calendar.quip(snapshot::name), style = MaterialTheme.typography.bodySmall) }
    }
    val selected = calendar.selected
    if (selected != null) {
        Text(selected.format(DateTimeFormatter.ofPattern("EEE, MMM d, yyyy")), style = MaterialTheme.typography.titleMedium)
        calendar.byDay[selected].orEmpty().forEach { item ->
            val quickLogID = item.quickLogID
            val sessionID = item.unsharedSessionID
            MMCard(Modifier.clickable {
                when {
                    quickLogID != null -> openQuickLog(quickLogID)
                    sessionID != null -> openSession(sessionID)
                    else -> open(item.post.id)
                }
            }) {
                Text(item.post.text("title"), style = MaterialTheme.typography.titleMedium)
                Text(item.post.text("venue")); Text(displayDate(item.post.text("occurred_at")), style = MaterialTheme.typography.bodySmall)
                Text(if (item.quickLogID != null) "View training log" else if (item.unsharedSessionID != null) "View training" else "View memory", color = MMColor.textSecondary)
            }
        }
    } else if (!own) Text(
        if (history.isEmpty()) emptyText else "Nothing logged in ${calendar.month.format(DateTimeFormatter.ofPattern("MMMM"))}.",
        Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 22.dp),
        color = MMColor.textSecondary,
        style = MaterialTheme.typography.bodyMedium,
        textAlign = androidx.compose.ui.text.style.TextAlign.Center,
    )
}
