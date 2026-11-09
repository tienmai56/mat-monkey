package com.tienmai.matmonkey

import android.Manifest
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.*
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.tienmai.matmonkey.design.*

@Composable fun OpenMatsCard(model: MatMonkeyViewModel, owner: String) { OpenMatsTeaser() }

@Composable fun OpenMatsTeaser() {
    MMCard {
        Box(Modifier.fillMaxWidth().height(156.dp).clip(RoundedCornerShape(MMRadius.radiusLg)).background(MMColor.paper2)
            .semantics { contentDescription = "Free open mats map, coming soon" }) {
            Canvas(Modifier.matchParentSize()) {
                val road = MMColor.white
                listOf(0.2f, 0.65f).forEach { y -> drawLine(road, Offset(0f, size.height * y), Offset(size.width, size.height * (y + 0.15f)), 12.dp.toPx()) }
                listOf(0.25f, 0.72f).forEach { x -> drawLine(road, Offset(size.width * x, 0f), Offset(size.width * (x - 0.1f), size.height), 10.dp.toPx()) }
            }
            listOf(0.18f to 0.2f, 0.7f to 0.35f, 0.45f to 0.7f).forEach { (x, y) ->
                BoxWithConstraints(Modifier.fillMaxSize()) {
                    MMIcon("map-pin", null, Modifier.offset(maxWidth * x, maxHeight * y), tint = MMColor.ink300)
                }
            }
            Column(Modifier.align(Alignment.Center).clearAndSetSemantics {}, horizontalAlignment = Alignment.CenterHorizontally) {
                MMLogo(Modifier.size(54.dp))
                Surface(color = MMColor.sun100, shape = RoundedCornerShape(6.dp)) { Text("Coming soon", Modifier.padding(horizontal = 12.dp, vertical = 6.dp), style = MaterialTheme.typography.titleSmall) }
            }
        }
        Text("Free open mats in town", style = MaterialTheme.typography.titleMedium)
        Text("Every free mat near you on one map. Coming soon.", style = MaterialTheme.typography.bodySmall, color = MMColor.textSecondary)
    }
}
