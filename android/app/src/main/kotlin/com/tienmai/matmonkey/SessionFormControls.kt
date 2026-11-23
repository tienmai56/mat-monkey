package com.tienmai.matmonkey

import android.app.TimePickerDialog
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.clickable
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import com.tienmai.matmonkey.design.*
import com.tienmai.matmonkey.model.*
import java.time.LocalTime
import java.time.format.DateTimeFormatter

@OptIn(ExperimentalLayoutApi::class)
@Composable fun SessionTimeChoices(time: String, enabled: Boolean, select: (String) -> Unit) {
    val context = LocalContext.current
    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        (listOf("06:30", "12:15", "18:00", "19:30") + time).distinct().forEach { value ->
            MMChoiceChip(time == value, { select(value) }, LocalTime.parse(value).format(DateTimeFormatter.ofPattern("h:mm a")), enabled = enabled)
        }
        MMChoiceChip(false, {
            val value = LocalTime.parse(time)
            TimePickerDialog(context, { _, h, m -> select(LocalTime.of(h, m).toString()) }, value.hour, value.minute, false).show()
        }, "Other", enabled = enabled)
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable fun SessionInvitePicker(snapshot: SocialSnapshot, people: List<String>, invited: Set<String>, enabled: Boolean, select: (Set<String>) -> Unit) {
    var expanded by remember { mutableStateOf(false) }
    var query by remember { mutableStateOf("") }
    if (people.isEmpty()) {
        Text("Follow friends to invite them here.", style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
        return
    }
    Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        people.take(8).forEach { id -> MMChoiceChip(id in invited, { select(if (id in invited) invited - id else invited + id) }, snapshot.name(id), enabled = enabled) }
    }
    TextButton({ expanded = true }, enabled = enabled) { Text("Search / See all") }
    if (expanded) ModalBottomSheet(onDismissRequest = { expanded = false }, containerColor = MMColor.bgApp) {
        Column(Modifier.padding(16.dp)) {
            MMInput(query, { query = it }, "Search training partners")
            androidx.compose.foundation.lazy.LazyColumn(Modifier.weight(1f, fill = false)) {
                items(people.filter { snapshot.name(it).contains(query, true) || snapshot.person(it)?.text("username")?.contains(query, true) == true }.size) { index ->
                    val id = people.filter { snapshot.name(it).contains(query, true) || snapshot.person(it)?.text("username")?.contains(query, true) == true }[index]
                    Row(verticalAlignment = androidx.compose.ui.Alignment.CenterVertically) {
                        Text(snapshot.name(id), Modifier.weight(1f))
                        Checkbox(id in invited, { checked -> select(if (checked) invited + id else invited - id) }, enabled = enabled)
                    }
                }
            }
            MMButton("Done", { expanded = false }, Modifier.fillMaxWidth(), primary = false)
        }
    }
}

@Composable fun RepeatRow(weeks: Int, endsOn: String?, first: String, enabled: Boolean, change: (Int) -> Unit, end: (String?) -> Unit) {
    var menu by remember { mutableStateOf(false) }
    val context = androidx.compose.ui.platform.LocalContext.current
    Box {
        Row(
            Modifier.fillMaxWidth().heightIn(min = MMSpacing.tapTarget).clickable(enabled = enabled) { menu = true },
            verticalAlignment = androidx.compose.ui.Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            MMIcon("repeat-2", null, Modifier.size(22.dp))
            Text("Repeat", style = MaterialTheme.typography.titleSmall)
            Spacer(Modifier.weight(1f))
            Text(when (weeks) { 1 -> "Every week"; 2 -> "Every 2 weeks"; else -> "Doesn't repeat" }, color = MMColor.textSecondary)
            MMIcon("chevron-right", null, Modifier.size(18.dp), MMColor.textSecondary)
        }
        DropdownMenu(menu, { menu = false }) {
            listOf(0 to "Doesn't repeat", 1 to "Every week", 2 to "Every 2 weeks").forEach { (value, label) ->
                DropdownMenuItem(text = { Text(label) }, onClick = { menu = false; change(value) })
            }
        }
    }
    if (weeks > 0) Row(verticalAlignment = androidx.compose.ui.Alignment.CenterVertically) {
        TextButton({
            val initial = java.time.LocalDate.parse(endsOn ?: first)
            android.app.DatePickerDialog(context, { _, y, m, d -> end(java.time.LocalDate.of(y, m + 1, d).toString()) }, initial.year, initial.monthValue - 1, initial.dayOfMonth).apply {
                datePicker.minDate = java.time.LocalDate.parse(first).atStartOfDay(java.time.ZoneId.systemDefault()).toInstant().toEpochMilli()
            }.show()
        }, enabled = enabled) { Text(endsOn?.let { "Ends $it" } ?: "Add an end date (optional)") }
        if (endsOn != null) TextButton({ end(null) }, enabled = enabled) { Text("Clear") }
    }
}

@Composable fun StopRepeatsButton(model: MatMonkeyViewModel, series: String) {
    var confirm by remember { mutableStateOf(false) }
    val busy by model.busy.collectAsStateWithLifecycle()
    TextButton({ confirm = true }, enabled = !busy) { Text("Stop all future repeats") }
    if (confirm) AlertDialog(onDismissRequest = { confirm = false }, title = { Text("Stop all future repeats?") },
        text = { Text("Future planned sessions in this series will be cancelled. Past sessions and completed memories stay.") },
        confirmButton = { TextButton({ model.run { model.command("stop_recurring_session", jsonObject("series_id" to series)); confirm = false; model.message.value = "Future repeats stopped." } }, enabled = !busy) { Text("Stop repeats") } },
        dismissButton = { TextButton({ confirm = false }) { Text("Keep repeating") } })
}
