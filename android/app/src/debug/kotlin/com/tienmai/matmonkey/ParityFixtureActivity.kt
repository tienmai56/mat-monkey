package com.tienmai.matmonkey

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.*
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.Density
import com.tienmai.matmonkey.design.*
import com.tienmai.matmonkey.model.*
import java.time.*

/** Isolated, non-exported debug fixtures; never an authentication path or release screen. */
class ParityFixtureActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContent {
            val density = LocalDensity.current
            CompositionLocalProvider(LocalDensity provides Density(density.density, intent.getFloatExtra("fontScale", 1f))) {
                MatMonkeyTheme {
                    androidx.compose.material3.Surface(Modifier.fillMaxSize(), color = MMColor.bgApp) {
                    ScreenContent("Android parity checks") {
                        when (intent.getStringExtra("fixture")) {
                            "calendar" -> {
                                var picked by remember { mutableStateOf(setOf("2028-02-29")) }
                                SessionCalendar(picked, false, editingDate = "2028-02-29") { picked = it }
                                Text("Selected: ${picked.sorted().joinToString()}")
                                SessionTimeChoices("18:00", true) {}
                            }
                            "waitlist" -> {
                                var joined by remember { mutableStateOf(false) }
                                var confirmation by remember { mutableStateOf(false) }
                                OpenMatsTeaser(joined, confirmation, false) { joined = true; confirmation = true }
                                MMButton("End visit", { confirmation = false }, primary = false)
                            }
                            "upcoming" -> {
                                val plans = (1..3).map { jsonObject("id" to "plan$it", "title" to "Training $it", "starts_at" to "2026-11-1${it}T18:00:00Z", "venue" to "Test academy") }
                                UpcomingTickets(plans, SocialSnapshot()) {}
                            }
                            else -> {
                                val now = YearMonth.now()
                                val date = now.atDay(3)
                                val snapshot = SocialSnapshot(profiles = listOf(jsonObject("id" to "me", "name" to "Test member", "monkey" to "happy.ink-900.clean")),
                                    posts = listOf(jsonObject("id" to "post", "author" to "me", "occurred_at" to "${date}T18:00:00Z", "title" to "Calendar memory", "venue" to "Test academy"),
                                        jsonObject("id" to "old", "author" to "me", "occurred_at" to "${now.minusMonths(1).atDay(4)}T18:00:00Z", "title" to "Earlier memory")))
                                ProfileActivityCalendar(snapshot, "me") {}
                            }
                        }
                    }
                    }
                }
            }
        }
    }
}
