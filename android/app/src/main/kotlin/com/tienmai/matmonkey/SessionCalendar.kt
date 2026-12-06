package com.tienmai.matmonkey

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.tienmai.matmonkey.design.*
import com.tienmai.matmonkey.model.CalendarWindow
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import kotlinx.coroutines.delay

@Composable fun SessionCalendar(selected: Set<String>, past: Boolean, enabled: Boolean = true, editingDate: String? = null, single: Boolean = false, onSelect: (Set<String>) -> Unit) {
    var today by remember { mutableStateOf(LocalDate.now()) }
    LaunchedEffect(Unit) { while (true) { delay(30_000); today = LocalDate.now() } }
    var window by remember(past, editingDate) { mutableStateOf(CalendarWindow(today, past, editingDate = editingDate?.let(LocalDate::parse), anchor = if (editingDate != null) LocalDate.parse(selected.firstOrNull() ?: editingDate) else if (single) selected.firstOrNull()?.let(LocalDate::parse) ?: today else CalendarWindow.home(today, past))) }
    LaunchedEffect(today, past, editingDate) {
        window = window.copy(today = today)
        if (editingDate == null) {
            val valid = selected.filter { value -> runCatching { window.contains(LocalDate.parse(value)) }.getOrDefault(false) }.toSet()
            if (valid != selected) onSelect(valid)
        }
    }
    val days = window.days
    val range = DateTimeFormatter.ofPattern("MMM d")
    val title = if (window.expanded) window.anchor.format(DateTimeFormatter.ofPattern(if (window.anchor.year == today.year) "MMMM" else "MMMM yyyy"))
        else "${maxOf(days.first(), window.first).format(range)}–${minOf(days.last(), window.last).format(range)}"
    val visible = days.toSet()
    val elsewhere = selected.mapNotNull { runCatching { LocalDate.parse(it) }.getOrNull() }.filterNot(visible::contains)
        .groupingBy { it.month }.eachCount().entries.sortedBy { it.key.value }
    MMCard(contentPadding = PaddingValues(start = 8.dp, end = 8.dp, top = 8.dp), spacing = 0.dp) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Text(title, Modifier.weight(1f).padding(start = 8.dp), style = MaterialTheme.typography.titleMedium)
            IconButton({ window = window.page(-1) }, enabled = window.page(-1) != window) { MMIcon("chevron-left", "Earlier dates") }
            IconButton({ window = window.page(1) }, enabled = window.page(1) != window) { MMIcon("chevron-right", "Later dates") }
        }
        Row(Modifier.fillMaxWidth().padding(top = 6.dp, bottom = 8.dp)) {
            listOf("M", "T", "W", "T", "F", "S", "S").forEach {
                Box(Modifier.weight(1f), contentAlignment = Alignment.Center) { Text(it, style = MaterialTheme.typography.bodySmall, fontWeight = FontWeight.SemiBold, color = MMColor.textSecondary) }
            }
        }
        days.chunked(7).forEach { week ->
            Row(Modifier.fillMaxWidth()) { week.forEach { day ->
                val chosen = day.toString() in selected
                val pickable = enabled && window.contains(day)
                Box(Modifier.weight(1f).height(46.dp), contentAlignment = Alignment.Center) {
                    if (!window.expanded && day.dayOfMonth == 1) Text(day.month.name.take(3), Modifier.align(Alignment.TopCenter), style = MaterialTheme.typography.labelSmall, color = MMColor.coral700)
                    Box(Modifier.size(40.dp).clip(CircleShape)
                        .background(if (chosen) MMColor.ink900 else MMColor.white)
                        .then(if (day == today && !chosen) Modifier.border(1.5.dp, MMColor.accent, CircleShape) else Modifier)
                        .semantics { contentDescription = day.format(DateTimeFormatter.ofPattern("EEEE, MMMM d, yyyy")); this.selected = chosen }
                        .clickable(enabled = pickable) {
                        val key = day.toString()
                        onSelect(if (single || editingDate != null || past) setOf(key) else if (chosen) selected - key else selected + key)
                        }, contentAlignment = Alignment.Center) {
                        Text(day.dayOfMonth.toString(), style = MaterialTheme.typography.bodyLarge.copy(fontSize = 16.sp), fontWeight = if (chosen) FontWeight.SemiBold else FontWeight.Normal,
                            color = if (chosen) MMColor.paper else if (pickable) MMColor.textPrimary else MMColor.textDisabled)
                    }
                }
            } }
        }
        Box(
            Modifier.fillMaxWidth().height(MMSpacing.tapTarget).clickable { window = window.expand() }
                .semantics { contentDescription = if (window.expanded) "Show two weeks" else "Show whole month" },
            contentAlignment = Alignment.Center,
        ) { Box(Modifier.width(36.dp).height(4.dp).clip(CircleShape).background(MMColor.ink200)) }
        if (elsewhere.isNotEmpty()) Text(
            elsewhere.joinToString(prefix = "Also ") { (month, count) -> "$count in ${month.name.take(3).lowercase().replaceFirstChar(Char::uppercase)}" },
            style = MaterialTheme.typography.bodySmall,
            color = MMColor.textSecondary,
        )
        if (editingDate != null || single) Text("Choose one day.", style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
    }
}
