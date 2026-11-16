package com.tienmai.matmonkey

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import com.tienmai.matmonkey.model.*
import java.time.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.tienmai.matmonkey.design.*

@OptIn(ExperimentalMaterial3Api::class)
@Composable fun AnnouncementSheet(model: MatMonkeyViewModel, editMonkey: () -> Unit) {
    val kind by model.announcement.collectAsStateWithLifecycle()
    val snapshot by model.snapshot.collectAsStateWithLifecycle()
    val owner by model.owner.collectAsStateWithLifecycle()
    val current = kind ?: return
    key(current) { ModalBottomSheet(onDismissRequest = { model.answerAnnouncement(current) }, containerColor = MMColor.bgApp) {
        Column(Modifier.verticalScroll(rememberScrollState()).padding(24.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            if (current == "phone") {
                Text("Let your crew find you", style = MaterialTheme.typography.headlineMedium)
                Text("Confirm your private number once. Mat Monkey can then suggest you only to members who already have that number in their contacts.")
                ContactDiscoverySetting(model, prompt = true)
                MMButton("Maybe later", { model.answerAnnouncement(current) }, Modifier.fillMaxWidth(), primary = false)
            } else if (current == "stamps") {
                StampIntroduction(snapshot?.person(owner.orEmpty())?.text("monkey").orEmpty(), { model.answerAnnouncement(current); model.showStatsActivity.value = true }, { model.answerAnnouncement(current) }, onboarding = model.isOnboardingIntroduction)
            } else {
            Text(when (current) { "monkey" -> "Your monkey's waiting"; "extras" -> "Your monkey got new gear"; else -> "Log training in one tap" }, style = MaterialTheme.typography.headlineMedium)
            Text(when (current) {
                "monkey" -> "Give your training partners a little you. Pick a mood, a fur color, and a haircut."
                "extras" -> "Ear guards, shades, a mouthguard—try up to three extras, one per spot."
                else -> "Add Your rhythm to your home screen. Touch and hold a blank space, tap Widgets, and choose Mat Monkey. Tap Log training whenever you step off the mat. On devices with Lock Screen widgets, add Mat Monkey from the system Lock Screen widget picker; unlock to view private training."
            })
            MMButton(if (current == "widget") "Got it" else if (current == "monkey") "Build my monkey" else "Try on extras", {
                model.answerAnnouncement(current)
                if (current != "widget") editMonkey()
            }, Modifier.fillMaxWidth())
            MMButton("Maybe later", { model.answerAnnouncement(current) }, Modifier.fillMaxWidth(), primary = false)
            }
        }
    }
    }
}

@Composable fun StampIntroduction(monkey: String, show: () -> Unit, later: () -> Unit, onboarding: Boolean = false) {
    Text(if (onboarding) "Your training story" else "What's new", color = MMColor.accent, style = MaterialTheme.typography.labelLarge)
    Text("Your monkey. Every mat memory.", style = MaterialTheme.typography.headlineMedium)
    Text("Your training memories now wear your monkey. Browse each month in Stats → Activity, and tap a stamp to revisit that day's sessions.")
    val now = LocalDate.now()
    val owner = "stamp-preview"
    val snapshot = remember(now, monkey) { SocialSnapshot(profiles = listOf(jsonObject("id" to owner, "name" to "Your monkey", "monkey" to monkey)), posts = listOf(1L, 3L, 4L, 5L).map { offset ->
        val day = now.withDayOfMonth(maxOf(1, now.dayOfMonth - offset.toInt()))
        jsonObject("id" to "preview-$offset", "author" to owner, "occurred_at" to day.atStartOfDay(ZoneId.systemDefault()).toInstant().toString(), "title" to "Training memory")
    }.distinctBy { it.text("occurred_at") }) }
    ProfileActivityCalendar(snapshot, owner, own = false) {}
    Text("An example month with your monkey. Tap a stamp to try it.", style = MaterialTheme.typography.bodySmall, color = MMColor.textSecondary)
    MMButton("See my stamps", show, Modifier.fillMaxWidth())
    MMButton("Maybe later", later, Modifier.fillMaxWidth(), primary = false)
}
