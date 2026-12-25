package com.tienmai.matmonkey

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.tienmai.matmonkey.design.*
import com.tienmai.matmonkey.model.*
import kotlinx.coroutines.launch
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.util.Locale

const val NEW_TECHNIQUE_LOG = "new-technique-log"

private data class RemovedTechnique(val technique: QuickTechnique, val index: Int, val count: Int)

@OptIn(ExperimentalMaterial3Api::class)
@Composable fun TechniqueSheet(model: MatMonkeyViewModel) {
    val id by model.techniqueLog.collectAsStateWithLifecycle()
    val selected = id ?: return
    val stored by model.techniques.collectAsStateWithLifecycle()
    val snapshot by model.snapshot.collectAsStateWithLifecycle()
    val draft = selected == NEW_TECHNIQUE_LOG
    val log = snapshot?.quick_logs.orEmpty().firstOrNull { it.id == selected }
    LaunchedEffect(selected, log?.id) { if (!draft && log == null) model.techniqueLog.value = null }
    val date = log?.text("logged_on")?.let { runCatching { LocalDate.parse(it) }.getOrNull() } ?: LocalDate.now()
    val weekday = date.format(DateTimeFormatter.ofPattern("EEEE", Locale.getDefault()))
    var rows by remember(selected) { mutableStateOf(stored.techniques) }
    var counts by remember(selected) { mutableStateOf(stored.hitsByID[selected.lowercase()].orEmpty().associate { it.id to it.count }) }
    var editing by rememberSaveable(selected) { mutableStateOf(false) }
    var adding by rememberSaveable(selected) { mutableStateOf(false) }
    var name by rememberSaveable(selected) { mutableStateOf("") }
    var nameError by rememberSaveable(selected) { mutableStateOf<String?>(null) }
    var removed by remember(selected) { mutableStateOf<RemovedTechnique?>(null) }
    var saving by rememberSaveable(selected) { mutableStateOf(false) }
    var saveFailed by rememberSaveable(selected) { mutableStateOf(false) }
    val scope = rememberCoroutineScope()

    LaunchedEffect(stored.techniques) { rows = stored.techniques }

    fun changeCount(technique: QuickTechnique, delta: Int) {
        val value = ((counts[technique.id] ?: 0) + delta).coerceIn(0, 999)
        counts = counts + (technique.id to value)
        saveFailed = false
        if (!draft) model.setQuickLogHits(selected, counts)
    }
    fun close() { if (!saving) model.techniqueLog.value = null }

    TechniqueModalBottomSheet(onDismissRequest = ::close) {
        TechniqueSheetContent(
            title = if (draft) "What did you hit today?" else "What landed on $weekday?",
            description = if (draft) null else "Subs, sweeps, passes. Optional, and it saves as you tap.",
            rows = rows,
            counts = counts,
            editing = editing,
            adding = adding,
            name = name,
            nameError = nameError,
            removedName = removed?.technique?.name,
            saved = !draft && counts.values.any { it > 0 },
            saving = saving,
            saveFailed = saveFailed,
            draft = draft,
            onClose = ::close,
            onToggleEditing = { editing = !editing },
            onChangeCount = ::changeCount,
            onRemove = { technique ->
                val index = rows.indexOfFirst { it.id == technique.id }
                if (index >= 0) {
                    removed = RemovedTechnique(technique, index, counts[technique.id] ?: 0)
                    rows = rows.filterNot { it.id == technique.id }
                    counts = counts - technique.id
                    model.setQuickLogTechniques(rows)
                }
            },
            onUndoRemove = {
                removed?.let { value ->
                    rows = rows.toMutableList().also { it.add(value.index.coerceIn(0, it.size), value.technique) }
                    counts = counts + (value.technique.id to value.count)
                    model.setQuickLogTechniques(rows)
                    if (!draft) model.setQuickLogHits(selected, counts)
                }
                removed = null
            },
            onBeginAdd = { adding = true; name = ""; nameError = null },
            onNameChange = { name = it.take(80); nameError = null },
            onCancelAdd = { adding = false; name = ""; nameError = null },
            onConfirmAdd = {
                val title = name.trim()
                nameError = when {
                    title.isEmpty() -> "Enter a technique name."
                    rows.any { it.name.equals(title, true) } -> "That technique is already in your list."
                    else -> null
                }
                if (nameError == null) {
                    rows = rows + QuickTechnique(name = title)
                    model.setQuickLogTechniques(rows)
                    adding = false; name = ""
                }
            },
            onDone = ::close,
            onSave = {
                if (!saving && counts.values.any { it > 0 }) {
                    saving = true; saveFailed = false
                    scope.launch {
                        if (model.saveNewQuickLog(counts)) model.techniqueLog.value = null else saveFailed = true
                        saving = false
                    }
                }
            },
        )
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable internal fun TechniqueModalBottomSheet(
    onDismissRequest: () -> Unit,
    content: @Composable ColumnScope.() -> Unit,
) {
    // Material's partial detent is shorter than the default technique form and
    // leaves its actions below the viewport. Open at the expanded detent; the
    // content itself remains scrollable on short screens and with large text.
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    ModalBottomSheet(
        onDismissRequest = onDismissRequest,
        sheetState = sheetState,
        containerColor = MMColor.surfaceCard,
        shape = RoundedCornerShape(topStart = MMRadius.radiusXl, topEnd = MMRadius.radiusXl),
        dragHandle = { BottomSheetDefaults.DragHandle(color = MMColor.ink700) },
        content = content,
    )
}

@Composable internal fun TechniqueSheetContent(
    title: String,
    description: String?,
    rows: List<QuickTechnique>,
    counts: Map<String, Int>,
    editing: Boolean,
    adding: Boolean,
    name: String,
    nameError: String?,
    removedName: String?,
    saved: Boolean,
    saving: Boolean,
    saveFailed: Boolean,
    draft: Boolean,
    onClose: () -> Unit,
    onToggleEditing: () -> Unit,
    onChangeCount: (QuickTechnique, Int) -> Unit,
    onRemove: (QuickTechnique) -> Unit,
    onUndoRemove: () -> Unit,
    onBeginAdd: () -> Unit,
    onNameChange: (String) -> Unit,
    onCancelAdd: () -> Unit,
    onConfirmAdd: () -> Unit,
    onDone: () -> Unit,
    onSave: () -> Unit,
) {
    val focusManager = LocalFocusManager.current
    Column(
        Modifier.fillMaxWidth().heightIn(max = 700.dp).verticalScroll(rememberScrollState())
            .navigationBarsPadding().padding(horizontal = MMSpacing.gutterScreen).padding(top = MMSpacing.space4, bottom = MMSpacing.space6),
        verticalArrangement = Arrangement.spacedBy(MMSpacing.space6),
    ) {
        Row(verticalAlignment = Alignment.Top) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(MMSpacing.space3)) {
                Text(title, style = MaterialTheme.typography.headlineMedium, color = MMColor.textPrimary)
                description?.let { Text(it, style = MaterialTheme.typography.bodyMedium, color = MMColor.textTertiary) }
            }
            IconButton(onClose, enabled = !saving, modifier = Modifier.size(MMSpacing.tapTarget)) {
                MMIcon("x", "Close technique logger", Modifier.size(20.dp), MMColor.textPrimary)
            }
        }

        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
            TextButton(onToggleEditing) {
                Text(if (editing) (if (draft) "Done" else "Done editing") else "Edit", style = MaterialTheme.typography.labelLarge, color = MMColor.textPrimary)
            }
        }

        Column {
            rows.forEachIndexed { index, technique ->
                Row(
                    Modifier.fillMaxWidth().heightIn(min = MMSpacing.tapTarget).padding(vertical = MMSpacing.space5),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(MMSpacing.space4),
                ) {
                    Text(technique.name, Modifier.weight(1f), style = MaterialTheme.typography.titleSmall, color = MMColor.textPrimary)
                    if (editing) {
                        TechniqueIconButton("circle-minus", "Remove ${technique.name}", MMColor.accentTint, MMColor.coral700) { onRemove(technique) }
                    } else {
                        val count = counts[technique.id] ?: 0
                        TechniqueIconButton("minus", "One fewer ${technique.name}", MMColor.surfaceSunken, if (count == 0) MMColor.textDisabled else MMColor.textPrimary, enabled = count > 0) { onChangeCount(technique, -1) }
                        Text(
                            count.toString(),
                            Modifier.widthIn(min = 28.dp).semantics { contentDescription = "${technique.name}, $count reps" },
                            style = MaterialTheme.typography.bodyLarge.copy(fontWeight = FontWeight.Bold),
                            color = if (count == 0) MMColor.textTertiary else MMColor.textPrimary,
                        )
                        TechniqueIconButton("plus", "One more ${technique.name}", MMColor.surfaceInverse, MMColor.textInverse) { onChangeCount(technique, 1) }
                    }
                }
                if (index != rows.lastIndex) HorizontalDivider(color = MMColor.ink100)
            }
        }

        if (adding) {
            Column(verticalArrangement = Arrangement.spacedBy(MMSpacing.space5)) {
                MMInput(name, onNameChange, "Technique name")
                nameError?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = MMColor.danger500) }
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    TextButton({ focusManager.clearFocus(); onCancelAdd() }, Modifier.heightIn(min = MMSpacing.tapTarget)) {
                        Text("Cancel", style = MaterialTheme.typography.labelLarge, color = MMColor.textPrimary)
                    }
                    Spacer(Modifier.weight(1f))
                    MMButton("Add technique", { focusManager.clearFocus(); onConfirmAdd() }, enabled = name.isNotBlank(), primary = false)
                }
            }
        } else {
            MMButton("Add technique", onBeginAdd, Modifier.fillMaxWidth(), primary = false)
        }

        removedName?.let { removed ->
            Surface(shape = RoundedCornerShape(MMRadius.radiusPill), color = MMColor.surfaceInverse) {
                Row(Modifier.fillMaxWidth().padding(horizontal = MMSpacing.space6, vertical = MMSpacing.space4), verticalAlignment = Alignment.CenterVertically) {
                    Text("$removed removed", Modifier.weight(1f), style = MaterialTheme.typography.bodySmall, color = MMColor.textInverse)
                    TextButton(onUndoRemove) { Text("Undo", style = MaterialTheme.typography.labelLarge, color = MMColor.coral300) }
                }
            }
        }
        if (saveFailed) Text("Couldn't save your log. Try again.", style = MaterialTheme.typography.bodySmall, color = MMColor.danger500)

        if (draft) {
            MMButton(if (saving) "Saving…" else "Save log", onSave, Modifier.fillMaxWidth(), enabled = !saving && counts.values.any { it > 0 })
        } else {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(MMSpacing.space4)) {
                if (saved) {
                    Row(Modifier.weight(1f), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(MMSpacing.space2)) {
                        MMIcon("circle-check", null, Modifier.size(14.dp), MMColor.mint500)
                        Text("Saved to Stats", style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
                    }
                } else Spacer(Modifier.weight(1f))
                Button(
                    onDone,
                    enabled = !saving,
                    shape = RoundedCornerShape(MMRadius.radiusPill),
                    colors = ButtonDefaults.buttonColors(containerColor = MMColor.surfaceInverse, contentColor = MMColor.textInverse),
                    modifier = Modifier.heightIn(min = 48.dp),
                ) { Text("Done", style = MaterialTheme.typography.labelLarge) }
            }
        }
    }
}

@Composable private fun TechniqueIconButton(
    icon: String,
    description: String,
    container: androidx.compose.ui.graphics.Color,
    tint: androidx.compose.ui.graphics.Color,
    enabled: Boolean = true,
    onClick: () -> Unit,
) {
    Surface(
        onClick = onClick,
        enabled = enabled,
        modifier = Modifier.size(MMSpacing.tapTarget),
        shape = CircleShape,
        color = container,
    ) { Box(contentAlignment = Alignment.Center) { MMIcon(icon, description, Modifier.size(20.dp), tint) } }
}

internal fun LazyListScope.techniqueStats(
    trends: List<TechniquePeriod>,
    today: LocalDate,
    monthly: Boolean,
    supportsQuickLogs: Boolean,
    onPeriodChange: (Boolean) -> Unit,
    onLogHits: () -> Unit,
) {
    val rowModifier = Modifier.padding(
        start = MMSpacing.gutterScreen,
        end = MMSpacing.gutterScreen,
        top = MMSpacing.space8 - MMSpacing.space6,
    )
    item(key = "techniques-heading") {
        Text("Techniques", modifier = rowModifier, style = MaterialTheme.typography.titleLarge)
    }
    if (trends.isEmpty()) {
        if (supportsQuickLogs) item(key = "techniques-empty") {
            MMIllustratedEmptyState(
                artwork = MMEmptyArtwork.Techniques,
                title = "What did you hit?",
                message = "Your technique charts start with one log.",
                actionTitle = "Log hits",
                actionIcon = "plus",
                onAction = onLogHits,
                modifier = rowModifier,
            )
        }
    } else {
        item(key = "techniques-period") {
            MMTabs(listOf("Weekly", "Monthly"), if (monthly) 1 else 0, { onPeriodChange(it == 1) }, rowModifier)
        }
        items(trends, key = { "technique-${it.name.trim().lowercase()}" }, contentType = { "technique" }) { trend ->
            TechniqueChartCard(trend, today, monthly, rowModifier)
        }
    }
}

@Composable
private fun TechniqueChartCard(trend: TechniquePeriod, today: LocalDate, monthly: Boolean, modifier: Modifier) {
    MMCard(modifier) {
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
    }
}
