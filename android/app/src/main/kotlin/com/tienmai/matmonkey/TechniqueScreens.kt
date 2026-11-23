package com.tienmai.matmonkey

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.semantics.*
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.tienmai.matmonkey.design.*
import com.tienmai.matmonkey.model.*
import java.time.LocalDate

@OptIn(ExperimentalMaterial3Api::class)
@Composable fun TechniqueSheet(model: MatMonkeyViewModel) {
    val id by model.techniqueLog.collectAsStateWithLifecycle()
    val selected = id ?: return
    val stored by model.techniques.collectAsStateWithLifecycle()
    var rows by remember(selected) { mutableStateOf(stored.techniques) }
    var counts by remember(selected) { mutableStateOf(stored.hitsByID[selected.lowercase()].orEmpty().associate { it.id to it.count }) }
    var name by remember(selected) { mutableStateOf("") }
    var removed by remember(selected) { mutableStateOf<QuickTechnique?>(null) }
    ModalBottomSheet(onDismissRequest = { model.techniqueLog.value = null }, containerColor = MMColor.bgApp) {
        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(24.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Text("What did you hit?", style = MaterialTheme.typography.headlineMedium)
            Text("Optional, and just for you.", color = MMColor.textTertiary)
            rows.forEach { technique -> Row {
                Text(technique.name, Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
                IconButton({ counts = counts + (technique.id to ((counts[technique.id] ?: 0) - 1).coerceAtLeast(0)) }) { MMIcon("chevron-left", "Fewer ${technique.name} hits") }
                Text((counts[technique.id] ?: 0).toString())
                IconButton({ counts = counts + (technique.id to ((counts[technique.id] ?: 0) + 1).coerceAtMost(999)) }) { MMIcon("plus", "More ${technique.name} hits") }
                IconButton({ removed = technique; rows = rows.filterNot { it.id == technique.id } }) { MMIcon("x", "Remove ${technique.name} from your usual techniques") }
            } }
            if (removed != null) TextButton({ rows = rows + removed!!; removed = null }) { Text("Undo remove") }
            MMInput(name, { name = it.take(80) }, "Add a technique")
            MMButton("Add technique", {
                val title = name.trim()
                if (title.isNotEmpty() && rows.none { it.name.equals(title, true) }) { rows = rows + QuickTechnique(name = title); name = "" }
            }, enabled = name.isNotBlank(), primary = false)
            MMButton("Save techniques", { model.run {
                require(model.snapshot.value?.quick_logs.orEmpty().any { it.id == selected }) { "This log was removed. Choose another training log." }
                val hits = rows.mapNotNull { row -> (counts[row.id] ?: 0).takeIf { it > 0 }?.let { TechniqueHit(row.id, row.name, it) } }
                model.saveTechniques(stored.copy(techniques = rows, hitsByID = stored.hitsByID + (selected.lowercase() to hits)), selected)
                model.techniqueLog.value = null
            } }, Modifier.fillMaxWidth())
        }
    }
}

@Composable fun TechniqueStats(model: MatMonkeyViewModel, snapshot: SocialSnapshot) {
    val stored by model.techniques.collectAsStateWithLifecycle()
    val today = LocalDate.now()
    var monthly by androidx.compose.runtime.saveable.rememberSaveable { mutableStateOf(false) }
    val trends = stored.periodTrends(snapshot.quick_logs.orEmpty(), today, monthly)
    Text("Techniques", style = MaterialTheme.typography.titleLarge)
    if (trends.isEmpty() && snapshot.quick_logs != null) MMIllustratedEmptyState(
        artwork = MMEmptyArtwork.Techniques,
        title = "What did you hit?",
        message = "Your technique charts start with one log.",
        actionTitle = "Log hits",
        actionIcon = "plus",
        onAction = { model.quickLog(); model.techniqueLog.value = model.undoLog.value },
    )
    if (trends.isNotEmpty()) MMTabs(listOf("Weekly", "Monthly"), if (monthly) 1 else 0, { monthly = it == 1 })
    trends.forEach { trend -> MMCard {
        Text(trend.name, style = MaterialTheme.typography.titleMedium)
        Text(if (monthly) "${trend.current.sum()} hits this month · ${trend.previous.sum()} last month" else "${trend.current.sum()} hits this week · ${trend.previous.sum()} last week", style = MaterialTheme.typography.bodySmall)
        Canvas(Modifier.fillMaxWidth().height(132.dp).semantics {
            contentDescription = "${trend.name}, ${if (monthly) "monthly" else "weekly"} comparison. ${trend.current.sum()} hits this period; ${trend.previous.sum()} previous period. Solid coral is current; dashed is previous."
        }) {
            val peak = maxOf(2, (trend.current + trend.previous).maxOrNull() ?: 2).toFloat()
            fun line(values: List<Int>, end: Int): Path = Path().apply {
                (0..end).forEach { day ->
                    val x = size.width * day / (maxOf(trend.current.size, trend.previous.size) - 1); val y = size.height - 8 - values[day] / peak * (size.height - 16)
                    if (day == 0) moveTo(x, y) else lineTo(x, y)
                }
            }
            drawPath(line(trend.previous, trend.previous.lastIndex), MMColor.ink400, style = Stroke(width = 2.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(8f, 8f))))
            val day = if (monthly) today.dayOfMonth - 1 else today.dayOfWeek.value - 1
            drawPath(line(trend.current, day), MMColor.accent, style = Stroke(width = 2.5.dp.toPx()))
            drawCircle(MMColor.accent, 4.dp.toPx(), Offset(size.width * day / (maxOf(trend.current.size, trend.previous.size) - 1), size.height - 8 - trend.current[day] / peak * (size.height - 16)))
        }
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) { (if (monthly) listOf("1", "8", "15", "22", trend.current.size.toString()) else listOf("M", "T", "W", "T", "F", "S", "S")).forEach { Text(it, style = MaterialTheme.typography.bodySmall) } }
    } }
}
