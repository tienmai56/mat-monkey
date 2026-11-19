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
                    val fixture = intent.getStringExtra("fixture")
                    when (fixture) {
                        "welcome" -> WelcomeContent(false) {}
                        "profile-setup-details" -> ProfileSetupPreview(ProfileSetupStep.Details)
                        "profile-setup-meet" -> ProfileSetupPreview(ProfileSetupStep.Meet)
                        "profile-setup-build" -> ProfileSetupPreview(ProfileSetupStep.Build)
                        "profile-setup-reveal" -> ProfileSetupPreview(ProfileSetupStep.Reveal)
                        else -> ScreenContent("Android parity checks") {
                        when (fixture) {
                            "calendar" -> {
                                var picked by remember { mutableStateOf(setOf("2028-02-29")) }
                                SessionCalendar(picked, false, editingDate = "2028-02-29") { picked = it }
                                Text("Selected: ${picked.sorted().joinToString()}")
                                SessionTimeChoices("18:00", true) {}
                            }
                            "waitlist" -> {
                                var opened by remember { mutableStateOf(false) }
                                if (opened) Text("Open mat details opened")
                                OpenMatList(listOf(jsonObject("id" to "mat", "venue" to "Test academy", "weekday" to 6, "starts_minute" to 660, "style" to "both", "me_going" to true))) { opened = true }
                            }
                            "repeat" -> {
                                var weeks by remember { mutableIntStateOf(0) }
                                var end by remember { mutableStateOf<String?>(null) }
                                RepeatRow(weeks, end, "2026-12-01", true, { weeks = it }, { end = it })
                                Text("Interval: $weeks")
                            }
                            "quick-log" -> {
                                var rows by remember { mutableStateOf(emptyList<kotlinx.serialization.json.JsonObject>()) }
                                var undo by remember { mutableStateOf<String?>(null) }
                                QuickLogWeekContent(SocialSnapshot(quick_logs = rows), "me", undo,
                                    onLog = { day -> val id = java.util.UUID.randomUUID().toString(); rows = rows + jsonObject("id" to id, "logged_on" to day.toString()); undo = id; id },
                                    onRemove = { id -> rows = rows.filterNot { it.id == id }; undo = rows.lastOrNull()?.id }, onTechniques = {})
                                Text("Private logs: ${rows.size}")
                            }
                            "empty-calendar" -> ProfileActivityCalendar(SocialSnapshot(), "me") {}
                            "stamps" -> {
                                var opened by remember { mutableStateOf(false) }
                                if (opened) Text("Stats Activity opened")
                                else StampIntroduction("happy.ink-900.clean", { opened = true }, {})
                            }
                            "photo" -> PhotoContribution({ Text("Test photo author") }, { Text("Great rounds together") }, { Text("Test photograph") })
                            "video" -> VideoThumbnail(intent.getStringExtra("videoPath").orEmpty())
                            "rhythm" -> ProfileRhythm(SocialSnapshot(quick_logs = listOf(jsonObject("id" to "log", "logged_on" to LocalDate.now().toString()))), "me")
                            "suggestions" -> {
                                var followed by remember { mutableStateOf(emptySet<String>()) }
                                SuggestionRows(listOf(FollowSuggestion(jsonObject("id" to "p", "name" to "Test partner", "username" to "test_partner"), "In your contacts")), followed, false) { followed = if (it.person.id in followed) followed - it.person.id else followed + it.person.id }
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
                        } }
                    }
                    }
                }
            }
        }
    }
}
