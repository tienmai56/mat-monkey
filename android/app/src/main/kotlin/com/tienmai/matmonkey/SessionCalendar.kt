package com.tienmai.matmonkey

import androidx.compose.foundation.background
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
    MMCard {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            IconButton({ window = window.page(-1) }, enabled = window.page(-1) != window) { MMIcon("chevron-left", "Earlier dates") }
            Text(title, Modifier.weight(1f), style = MaterialTheme.typography.titleLarge)
            IconButton({ window = window.page(1) }, enabled = window.page(1) != window) { MMIcon("chevron-right", "Later dates") }
        }
        Row(Modifier.fillMaxWidth()) {
            listOf("Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun").forEach {
                Box(Modifier.weight(1f), contentAlignment = Alignment.Center) { Text(it, style = MaterialTheme.typography.bodySmall, fontWeight = FontWeight.SemiBold, color = MMColor.textSecondary) }
            }
        }
        days.chunked(7).forEach { week ->
            Row(Modifier.fillMaxWidth()) { week.forEach { day ->
                val chosen = day.toString() in selected
                val pickable = enabled && window.contains(day)
                Box(Modifier.weight(1f).heightIn(min = 44.dp).clip(CircleShape)
                    .background(if (chosen) MMColor.accent else MMColor.white)
                    .semantics { contentDescription = day.format(DateTimeFormatter.ofPattern("EEEE, MMMM d, yyyy")); this.selected = chosen }
                    .clickable(enabled = pickable) {
                        val key = day.toString()
                        onSelect(if (single || editingDate != null || past) setOf(key) else if (chosen) selected - key else selected + key)
                    }, contentAlignment = Alignment.Center) {
                    Text(day.dayOfMonth.toString(), style = MaterialTheme.typography.titleSmall,
                        color = if (chosen) MMColor.white else if (pickable) MMColor.textPrimary else MMColor.textDisabled)
                }
            } }
        }
        TextButton({ window = window.expand() }) { Text(if (window.expanded) "Show two weeks" else "Show full month") }
        Text(if (editingDate != null) "Choose one day for this session." else if (past) "Choose a day up to today and a time that has already passed." else if (single) "Choose one day." else "Choose any days up to a year ahead.", style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
    }
}
