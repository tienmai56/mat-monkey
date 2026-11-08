package com.tienmai.matmonkey

import android.app.TimePickerDialog
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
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
            FilterChip(time == value, { select(value) }, { Text(LocalTime.parse(value).format(DateTimeFormatter.ofPattern("h:mm a"))) }, enabled = enabled)
        }
        FilterChip(false, {
            val value = LocalTime.parse(time)
            TimePickerDialog(context, { _, h, m -> select(LocalTime.of(h, m).toString()) }, value.hour, value.minute, false).show()
        }, { Text("Other") }, enabled = enabled)
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable fun SessionInvitePicker(snapshot: SocialSnapshot, people: List<String>, invited: Set<String>, enabled: Boolean, select: (Set<String>) -> Unit) {
    var expanded by remember { mutableStateOf(false) }
    var query by remember { mutableStateOf("") }
    Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        people.take(8).forEach { id -> FilterChip(id in invited, { select(if (id in invited) invited - id else invited + id) }, { Text(snapshot.name(id)) }, enabled = enabled) }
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
