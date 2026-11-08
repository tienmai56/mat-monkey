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

@Composable fun OpenMatsCard(model: MatMonkeyViewModel, owner: String) {
    val visit by model.openMats.collectAsStateWithLifecycle()
    val state = visit?.takeIf { it.owner == owner } ?: return
    val context = LocalContext.current
    val permission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        if (granted) PushCoordinator.register(context)
        else model.message.value = "You're on the list. You can enable notifications in Settings."
    }
    LaunchedEffect(state.requestNotifications) {
        if (state.requestNotifications) {
            model.notificationsRequested()
            if (!PushCoordinator.configured()) model.message.value = "You're on the list. Push notifications aren't configured for this build yet."
            else if (Build.VERSION.SDK_INT >= 33 && !PushCoordinator.allowed(context)) permission.launch(Manifest.permission.POST_NOTIFICATIONS)
            else PushCoordinator.register(context)
        }
    }
    OpenMatsTeaser(state.joined, state.confirmation, state.saving) { model.joinOpenMats() }
}

@Composable fun OpenMatsTeaser(joined: Boolean, confirmation: Boolean, saving: Boolean, join: () -> Unit) {
    MMCard {
        Box(Modifier.fillMaxWidth().height(156.dp).clip(RoundedCornerShape(MMRadius.radiusLg)).background(MMColor.paper2)
            .semantics { contentDescription = if (joined) "Free open mats are coming soon. You're on the list." else "Free open mats map, coming soon" }) {
            Canvas(Modifier.matchParentSize()) {
                val road = MMColor.white
                listOf(0.2f, 0.65f).forEach { y -> drawLine(road, Offset(0f, size.height * y), Offset(size.width, size.height * (y + 0.15f)), 12.dp.toPx()) }
                listOf(0.25f, 0.72f).forEach { x -> drawLine(road, Offset(size.width * x, 0f), Offset(size.width * (x - 0.1f), size.height), 10.dp.toPx()) }
            }
            listOf(0.18f to 0.2f, 0.7f to 0.35f, 0.45f to 0.7f).forEach { (x, y) ->
                BoxWithConstraints(Modifier.fillMaxSize()) {
                    MMIcon("map-pin", null, Modifier.offset(maxWidth * x, maxHeight * y), tint = if (joined) MMColor.ink900 else MMColor.ink300)
                }
            }
            Column(Modifier.align(Alignment.Center).clearAndSetSemantics {}, horizontalAlignment = Alignment.CenterHorizontally) {
                MMLogo(Modifier.size(54.dp))
                Surface(color = MMColor.sun100, shape = RoundedCornerShape(6.dp)) { Text("Coming soon", Modifier.padding(horizontal = 12.dp, vertical = 6.dp), style = MaterialTheme.typography.titleSmall) }
            }
        }
        if (!joined || confirmation) {
            Text("Free open mats in town", style = MaterialTheme.typography.titleMedium)
            Text(if (joined) "Soon you'll see every free mat near you and who from your crew is going." else "Every free mat near you on one map.", style = MaterialTheme.typography.bodySmall, color = MMColor.textSecondary)
            if (joined) Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(50)).background(MMColor.mint100).padding(12.dp), horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically) {
                MMIcon("check", null, tint = MMColor.mint700)
                Text("You're on the list", color = MMColor.mint700, style = MaterialTheme.typography.titleSmall)
            } else MMButton(if (saving) "Joining…" else "Notify me when it's live", join, Modifier.fillMaxWidth(), enabled = !saving, primary = false)
        }
    }
}
