package com.tienmai.matmonkey

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.tienmai.matmonkey.design.*
import com.tienmai.matmonkey.model.*
import kotlinx.serialization.json.JsonObject

@Composable
internal fun MemoryMediaPanel(
    model: MatMonkeyViewModel, owner: String, paths: List<String>, saved: List<JsonObject>,
    limit: Int, enabled: Boolean, takePhoto: () -> Unit, upload: () -> Unit, onChange: (List<String>) -> Unit,
) {
    val count = paths.size.takeIf { it > 0 } ?: saved.size
    val shape = RoundedCornerShape(26.dp)
    if (count == 0) {
        Column(
            Modifier.fillMaxWidth().heightIn(min = 300.dp).clip(shape).background(MMColor.paper2)
                .drawBehind {
                    var x = -size.height
                    while (x < size.width) {
                        drawLine(MMColor.ink900.copy(alpha = .025f), Offset(x, size.height),
                            Offset(x + size.height, 0f), strokeWidth = 10.dp.toPx())
                        x += 28.dp.toPx()
                    }
                }.border(2.dp, MMColor.ink200, shape).padding(16.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(14.dp, Alignment.CenterVertically),
        ) {
            Text(if (limit == 1) "Add a photo" else "Add a photo or video", style = MaterialTheme.typography.titleLarge, textAlign = TextAlign.Center)
            Text("Optional", style = MaterialTheme.typography.bodyMedium, color = MMColor.textSecondary)
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                SetupButton("Take photo", takePhoto, variant = SetupButtonVariant.Secondary, enabled = enabled, iconLeft = "camera")
                SetupButton("Upload", upload, variant = SetupButtonVariant.Secondary, enabled = enabled, iconLeft = "image-plus")
            }
        }
        return
    }

    var selection by rememberSaveable { mutableIntStateOf(0) }
    val index = selection.coerceIn(0, count - 1)
    val local = paths.isNotEmpty()
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Text("Photos & videos", Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
            Text("$count/$limit", style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
        }
        Box(Modifier.fillMaxWidth().height(280.dp).clip(shape).background(MMColor.paper2), contentAlignment = Alignment.Center) {
            if (!local) PrivateMedia(model, saved[index], owner)
            else if (SessionMedia.isVideo(paths[index])) LocalVideoAttachment(paths[index])
            else LocalPhoto(paths[index], Modifier.fillMaxSize())
            Surface(Modifier.align(Alignment.TopEnd).padding(12.dp), shape = RoundedCornerShape(50), color = MMColor.ink900.copy(alpha = .55f)) {
                Text("${index + 1}/$count", Modifier.padding(horizontal = 10.dp, vertical = 4.dp), color = MMColor.white, style = MaterialTheme.typography.bodySmall)
            }
        }
        val tile = RoundedCornerShape(12.dp)
        Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            repeat(count) { i ->
                val path = if (local) paths[i] else saved[i].text("object_key")
                Box(Modifier.size(76.dp).clip(tile).background(MMColor.paper2)
                    .then(if (i == index) Modifier.border(2.dp, MMColor.accent, tile) else Modifier)
                    .clickable { selection = i }.semantics {
                        contentDescription = "Attachment ${i + 1}"; selected = i == index
                    }.padding(3.dp).clip(tile), contentAlignment = Alignment.Center) {
                    if (SessionMedia.isVideo(path)) MMIcon("play", null)
                    else if (local) LocalPhoto(path, Modifier.fillMaxSize())
                    else PrivatePhoto(model, path, owner = owner, modifier = Modifier.fillMaxSize())
                    if (local) IconButton({
                        onChange(paths.filterIndexed { item, _ -> item != i })
                        selection = if (i < index) index - 1 else index.coerceAtMost(count - 2).coerceAtLeast(0)
                    }, Modifier.align(Alignment.TopEnd).size(44.dp), enabled = enabled) {
                        Box(Modifier.size(26.dp).background(MMColor.ink900.copy(alpha = .6f), RoundedCornerShape(50)), contentAlignment = Alignment.Center) {
                            MMIcon("x", "Remove media ${i + 1}", Modifier.size(16.dp), MMColor.white)
                        }
                    }
                }
            }
            if (!local || count < limit) {
                Column(Modifier.size(76.dp).clip(tile).background(MMColor.paper2).clickable(enabled = enabled, onClick = upload),
                    horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
                    MMIcon("plus", null)
                    Text(if (local) "Add" else "Replace", style = MaterialTheme.typography.bodySmall)
                }
            }
        }
        Row(verticalAlignment = Alignment.CenterVertically) {
            if (!local || count < limit) IconButton(takePhoto, enabled = enabled) { MMIcon("camera", if (local) "Take photo" else "Replace with a photo") }
            if (local) {
                if (index > 0) TextButton({
                    onChange(paths.toMutableList().apply { add(index - 1, removeAt(index)) })
                    selection = index - 1
                }, enabled = enabled) { Text("Move earlier") }
            }
        }
        Text(if (limit == 1) "One photo" else if (count >= limit) "Limit reached · Remove an item to add another" else "Up to $limit photos and videos total",
            style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
    }
}
