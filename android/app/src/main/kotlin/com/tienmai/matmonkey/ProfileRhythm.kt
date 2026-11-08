package com.tienmai.matmonkey

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.compose.ui.semantics.*
import com.tienmai.matmonkey.design.*
import com.tienmai.matmonkey.model.*
import java.time.LocalDate

@Composable fun ProfileRhythm(model: MatMonkeyViewModel, snapshot: SocialSnapshot, owner: String) {
    val trained = snapshot.trainedDays(owner)
    val today = LocalDate.now()
    val monday = CalendarWindow.monday(today)
    var selected by remember { mutableStateOf<String?>(null) }
    MMCard {
        Text("Your rhythm", style = MaterialTheme.typography.titleLarge)
        Text("Your training, one week at a time. Only you can see this.", color = MMColor.textTertiary, style = MaterialTheme.typography.bodySmall)
        Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(4.dp)) {
            (16L downTo 0L).forEach { week -> Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                (0L..6L).forEach { index ->
                    val day = monday.minusWeeks(week).plusDays(index)
                    Box(Modifier.size(24.dp).background(if (day.toString() in trained) MMColor.accent else MMColor.paper3, RoundedCornerShape(6.dp))
                        .semantics { contentDescription = "$day, ${if (day.toString() in trained) "trained" else "no training logged"}" }
                        .clickable(day <= today) { selected = day.toString() })
                }
            } }
        }
        selected?.let { day ->
            Text(day, style = MaterialTheme.typography.titleMedium)
            snapshot.quick_logs.orEmpty().filter { it.text("logged_on") == day }.forEach { log ->
                Row { Text("Training logged", Modifier.weight(1f)); TextButton({ model.techniqueLog.value = log.id }) { Text("Techniques") }; TextButton({ model.undoQuickLog(log.id) }) { Text("Remove") } }
            }
            if (day !in trained) MMButton("Log training on this day", { model.quickLog(LocalDate.parse(day)) }, primary = false)
        }
    }
}
