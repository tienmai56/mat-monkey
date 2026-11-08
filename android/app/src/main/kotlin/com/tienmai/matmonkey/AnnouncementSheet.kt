package com.tienmai.matmonkey

import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.tienmai.matmonkey.design.*

@OptIn(ExperimentalMaterial3Api::class)
@Composable fun AnnouncementSheet(model: MatMonkeyViewModel, editMonkey: () -> Unit) {
    val kind by model.announcement.collectAsStateWithLifecycle()
    val current = kind ?: return
    ModalBottomSheet(onDismissRequest = { model.answerAnnouncement(current) }, containerColor = MMColor.bgApp) {
        Column(Modifier.padding(24.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            Text(when (current) { "monkey" -> "Your monkey's waiting"; "extras" -> "Your monkey got new gear"; else -> "Log training in one tap" }, style = MaterialTheme.typography.headlineMedium)
            Text(when (current) {
                "monkey" -> "Give your training partners a little you. Pick a mood, a fur color, and a haircut."
                "extras" -> "Ear guards, shades, a mouthguard—try up to three extras, one per spot."
                else -> "Add Your rhythm to your home screen. Touch and hold a blank space, tap Widgets, and choose Mat Monkey. Tap Log training whenever you step off the mat."
            })
            MMButton(if (current == "widget") "Got it" else if (current == "monkey") "Build my monkey" else "Try on extras", {
                model.answerAnnouncement(current)
                if (current != "widget") editMonkey()
            }, Modifier.fillMaxWidth())
            MMButton("Maybe later", { model.answerAnnouncement(current) }, Modifier.fillMaxWidth(), primary = false)
        }
    }
}
