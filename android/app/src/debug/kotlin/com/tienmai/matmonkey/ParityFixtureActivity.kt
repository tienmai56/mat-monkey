package com.tienmai.matmonkey

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInWindow
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.rememberNavController
import androidx.navigation.toRoute
import com.tienmai.matmonkey.design.*
import com.tienmai.matmonkey.model.*
import java.time.*

/** Isolated, non-exported debug fixtures; never an authentication path or release screen. */
class ParityFixtureActivity : ComponentActivity() {
    var sheetDismissAllowed by mutableStateOf(true)
    @Volatile var sheetTop = Float.NaN
    @Volatile var sheetBaseline = Float.NaN
    @Volatile var sheetMaxDrift = 0f
    @Volatile var sheetDismissed = false
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContent {
            val density = LocalDensity.current
            CompositionLocalProvider(LocalDensity provides Density(density.density, intent.getFloatExtra("fontScale", 1f))) {
                MatMonkeyTheme {
                    androidx.compose.material3.Surface(Modifier.fillMaxSize(), color = MMColor.bgApp) {
                    val fixture = intent.getStringExtra("fixture")
                    when (fixture) {
                        "sheet-saving-transition" -> {
                            var open by remember { mutableStateOf(true) }
                            if (open) MMSheet(
                                onDismissRequest = { sheetDismissed = true; open = false },
                                dismissEnabled = sheetDismissAllowed,
                                skipPartiallyExpanded = true,
                            ) {
                                Column(Modifier.fillMaxWidth().height(300.dp).padding(24.dp)) {
                                    Text("Bad habits saving regression", Modifier.onGloballyPositioned { coordinates ->
                                        sheetTop = coordinates.positionInWindow().y
                                        if (!sheetBaseline.isNaN()) {
                                            sheetMaxDrift = maxOf(sheetMaxDrift, kotlin.math.abs(sheetTop - sheetBaseline))
                                        }
                                    })
                                    Text(if (sheetDismissAllowed) "Ready" else "Saving…")
                                }
                            }
                        }
                        "retired-extras" -> {
                            val model = viewModel<MatMonkeyViewModel> { MatMonkeyViewModel(application as MatMonkeyApplication) }
                            val announcement by model.announcement.collectAsState()
                            var saved by remember { mutableStateOf<String?>(null) }
                            LaunchedEffect(Unit) { model.announcement.value = "extras" }
                            Column(Modifier.fillMaxSize()) {
                                if (announcement == "extras") Text("Retired announcement loaded")
                                if (saved != null) Text("Accessories saved: $saved")
                                else Box(Modifier.weight(1f)) {
                                    MonkeyEditScreen("Sam", "happy.ink-900.tuft", "", false, false, {}) { _, gear -> saved = gear }
                                }
                            }
                            AnnouncementSheet(model, {})
                        }
                        "phone-discovery" -> {
                            var outcome by remember { mutableStateOf<String?>(null) }
                            if (outcome == null) PhoneDiscoverySheet(
                                onLater = { outcome = "Phone introduction postponed" },
                                sendCode = { kotlinx.coroutines.delay(350) },
                                confirmNumber = { _, code ->
                                    kotlinx.coroutines.delay(350)
                                    if (code != "123456") throw com.tienmai.matmonkey.network.CloudError("That code didn't work. Try again.")
                                },
                                onDone = { outcome = "Number confirmed. Teammates can find you" },
                            ) else Text(outcome!!)
                        }
                        "session-photo-reminder" -> {
                            var count by remember { mutableIntStateOf(0) }
                            Column(Modifier.verticalScroll(rememberScrollState()).padding(16.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
                                Text("Upcoming training")
                                SessionPhotoSectionHeading(count, animate = false)
                                MMButton("Add fixture photo", { count++ })
                            }
                        }
                        "session-time-wheel" -> {
                            var time by remember { mutableStateOf("10:00") }
                            Column(Modifier.padding(16.dp)) {
                                Text("Selected time: $time")
                                SessionTimeChoices(time, true, latest = LocalTime.of(11, 0)) { time = it }
                            }
                        }
                        "quick-log-stamp" -> {
                            var logged by remember { mutableStateOf(false) }
                            var opened by remember { mutableStateOf(false) }
                            val day = LocalDate.now().toString()
                            Column(Modifier.verticalScroll(rememberScrollState()).padding(16.dp)) {
                                MMButton("Log training", { logged = true })
                                ProfileActivityCalendar(
                                    SocialSnapshot(quick_logs = if (logged) listOf(jsonObject("id" to "log", "user_id" to "me", "logged_on" to day)) else emptyList()), "me",
                                    showTitle = false,
                                    openQuickLog = { opened = it == "log" },
                                ) {}
                                if (opened) Text("Opened private training log")
                            }
                        }
                        "training-planner" -> {
                            val model = viewModel<MatMonkeyViewModel> { MatMonkeyViewModel(application as MatMonkeyApplication) }
                            val snapshot = remember { SocialSnapshot(profiles = listOf(jsonObject("id" to "planner-fixture", "gym" to "Rogue Jiu-Jitsu"))) }
                            CreateScreen(model, snapshot, "planner-fixture", back = {}, created = { _, _ -> }, goalID = "planner-visual-fixture")
                        }
                        "welcome" -> WelcomeContent(busy = false, onContinue = {})
                        "habit-onboarding" -> {
                            var finished by remember { mutableStateOf(false) }
                            if (finished) Text("Stamp introduction")
                            else BadHabitIntroduction("happy.ink-900.clean", "") { finished = true }
                        }
                        "widget-prompt" -> WidgetIntroduction(onDone = {})
                        "monkey-editor" -> {
                            var editing by remember { mutableStateOf(false) }
                            var extrasFirst by remember { mutableStateOf(false) }
                            var code by remember { mutableStateOf("tapped.sky-700.clean") }
                            var extras by remember { mutableStateOf("none.shades.none") }
                            if (editing) MonkeyEditScreen("Sam", code, extras, extrasFirst, false,
                                onCancel = { editing = false }) { monkey, gear ->
                                code = monkey
                                extras = gear
                                editing = false
                            } else Column {
                                MemberName(jsonObject("name" to "Sam", "monkey" to code, "monkey_extras" to extras),
                                    editMonkey = { extrasFirst = false; editing = true })
                                MMButton("Try on extras", { extrasFirst = true; editing = true })
                                Text("Saved $code / ${extras.ifEmpty { "bare" }}")
                            }
                        }
                        "profile-setup" -> ProfileSetupParityFixture()
                        "phone-discovery-setting", "phone-discovery-save-error" -> PhoneDiscoveryFixture(fixture == "phone-discovery-save-error")
                        "activity-empty" -> ActivityMemoryEmptyState(false, {}, {}, {})
                        "training-empty" -> EmptyTabFixture("Training", 1) {
                            MMTabs(listOf("Upcoming", "Past"), 0, {}, Modifier.padding(horizontal = MMSpacing.gutterScreen))
                            MMIllustratedEmptyState(
                                MMEmptyArtwork.Plan,
                                "Summon\nyour crew",
                                "Pick a day. Bring your people.\nThe rounds will follow.",
                                "Plan a training session",
                                "plus",
                                "Already trained? Log it",
                                "history",
                                {},
                                {},
                            )
                        }
                        "goal-creation" -> {
                            val model = viewModel<MatMonkeyViewModel> { MatMonkeyViewModel(application as MatMonkeyApplication) }
                            var goals by remember { mutableStateOf(emptyList<LocalGoal>()) }
                            GoalsTab(model, SocialSnapshot(), "goal-fixture", rememberNavController(), goals, emptyMap()) { saved ->
                                goals = upsertGoal(goals, saved)
                            }
                        }
                        "goals-empty" -> EmptyTabFixture("Goals", 2) {
                            MMTabs(listOf("Mine", "Shared"), 0, {}, Modifier.padding(horizontal = MMSpacing.gutterScreen))
                            MMIllustratedEmptyState(
                                MMEmptyArtwork.Goals,
                                "What are you\nchasing?",
                                "Name it. Bring it to the mat.",
                                "Add a goal",
                                "plus",
                                onAction = {},
                            )
                        }
                        "open-mat-form" -> OpenMatFormParityFixture()
                        "coming-up-focus" -> {
                            val model = viewModel<MatMonkeyViewModel> { MatMonkeyViewModel(application as MatMonkeyApplication) }
                            val nav = rememberNavController()
                            val session = remember { jsonObject("id" to "fixture-session", "organizer" to "fixture-host", "status" to "planned",
                                "title" to "Practice rounds", "venue" to "Test academy", "starts_at" to Instant.now().plusSeconds(86400).toString(), "version" to 4) }
                            val snapshot = SocialSnapshot(sessions = listOf(session))
                            NavHost(nav, startDestination = Home) {
                                composable<Home> {
                                    UpcomingTickets(listOf(session), snapshot, "fixture-host") { nav.navigate(TrainingDetail(it)) }
                                }
                                composable<TrainingDetail> {
                                    SessionScreen(model, snapshot, "fixture-host", it.toRoute<TrainingDetail>().id, nav)
                                }
                                composable<EditTraining> {
                                    CreateScreen(model, snapshot, "fixture-host", { nav.popBackStack() }, { _, _ -> nav.popBackStack() }, editing = session)
                                }
                            }
                        }
                        "session-detail-focus" -> {
                            var session by remember { mutableStateOf(jsonObject("id" to "session", "version" to 4, "note" to "Bring a gi")) }
                            var failFirstSave by remember { mutableStateOf(true) }
                            ScreenContent("Session details", back = {}) {
                                SessionDetailFocus(session, true, false, listOf(LocalGoal("guard", "Guard retention")), onToggle = { _, _ -> }) { draft ->
                                    if (failFirstSave) {
                                        failFirstSave = false
                                        throw java.io.IOException()
                                    }
                                    val payload = draft.payload(session.id)
                                    check(payload.number("version") == session.number("version"))
                                    session = jsonObject("id" to session.id, "version" to session.number("version") + 1, "note" to payload.text("note"))
                                }
                            }
                        }
                        "account" -> {
                            var open by remember { mutableStateOf(false) }
                            var belt by remember { mutableStateOf("blue") }
                            TopLevelHeader("Stats", showMark = false) { HeaderIconButton("settings", "Settings", filled = true) { open = true } }
                            if (open) AccountModal({ open = false }) {
                                AccountProfileForm(jsonObject("name" to "Jordan", "username" to "jordan"), "Jordan", "jordan",
                                    "Test academy", belt, 2, "member@example.test", false, emptyList(),
                                    {}, {}, {}, {}, {}, { belt = it }, {}, {}, {})
                            }
                        }
                        "session-delete-confirmation" -> {
                            var open by remember { mutableStateOf(true) }
                            Box(Modifier.fillMaxSize()) {
                                Text(if (open) "Training behind confirmation" else "Session kept", Modifier.padding(24.dp))
                                if (open) MMConfirmationSheet(
                                    title = "Delete Jiu-Jitsu training?",
                                    message = "This planned session comes off everyone's schedule. Other sessions in a repeat schedule stay saved.",
                                    confirmTitle = "Delete session",
                                    dismissTitle = "Keep it",
                                    onConfirm = { open = false },
                                    onDismissRequest = { open = false },
                                )
                            }
                        }
                        "review-sent-modal" -> {
                            var open by remember { mutableStateOf(true) }
                            Box(Modifier.fillMaxSize()) {
                                Text(if (open) "Open mat form behind modal" else "Review confirmation closed", Modifier.padding(24.dp))
                                if (open) MMModalDialog(
                                    title = "Sent for review",
                                    description = "It usually takes less than 2 hours to approve. You'll get a notification once it's published.",
                                    onDismissRequest = { open = false },
                                ) {
                                    MMDialogAction("Done", { open = false }, Modifier.weight(1f), MMDialogActionStyle.Primary)
                                }
                            }
                        }
                        "bad-habit-reflection" -> {
                            val model = viewModel<MatMonkeyViewModel> { MatMonkeyViewModel(application as MatMonkeyApplication) }
                            val nav = rememberNavController()
                            val session = jsonObject(
                                "id" to "reflection-session", "organizer" to "me", "status" to "completed",
                                "title" to "Evening rounds", "starts_at" to "2026-12-03T18:00:00Z",
                            )
                            val snapshot = SocialSnapshot(
                                sessions = listOf(session),
                                participants = listOf(jsonObject("session_id" to session.id, "user_id" to "me", "rsvp" to "going", "attended" to true)),
                                private_reflections_available = true,
                                bad_habits = listOf(jsonObject("id" to "habit", "title" to "Looking away", "created_at" to "2026-12-01T18:00:00Z")),
                                private_reflections = emptyList(),
                                bad_habit_check_ins = emptyList(),
                            )
                            PrivateReflectionScreen(model, snapshot, "me", session.id, true, nav)
                        }
                        "bad-habit-progress" -> {
                            val model = viewModel<MatMonkeyViewModel> { MatMonkeyViewModel(application as MatMonkeyApplication) }
                            val nav = rememberNavController()
                            val session = jsonObject(
                                "id" to "habit-session", "organizer" to "me", "status" to "completed",
                                "title" to "Open mat", "starts_at" to "2026-12-03T18:00:00Z",
                            )
                            val snapshot = SocialSnapshot(
                                profiles = listOf(jsonObject("id" to "me", "name" to "Test member")),
                                sessions = listOf(session),
                                participants = listOf(jsonObject("session_id" to session.id, "user_id" to "me", "rsvp" to "going", "attended" to true)),
                                private_reflections_available = true,
                                bad_habit_removal_available = true,
                                bad_habits = listOf(jsonObject("id" to "habit", "title" to "Looking away", "created_at" to "2026-12-01T18:00:00Z")),
                                private_reflections = listOf(jsonObject("id" to "reflection", "session_id" to session.id, "note" to "", "updated_at" to "2026-12-03T19:00:00Z")),
                                bad_habit_check_ins = listOf(jsonObject("id" to "check", "habit_id" to "habit", "session_id" to session.id, "outcome" to "caught_myself", "created_at" to "2026-12-03T19:00:00Z")),
                            )
                            NavHost(nav, startDestination = Home) {
                                composable<Home> {
                                    Column(Modifier.fillMaxSize()) {
                                        TopLevelHeader("Stats")
                                        LazyColumn {
                                            item { ProfileRhythm(snapshot, "me") }
                                            badHabitStatsSection(model, snapshot, "me") { nav.navigate(BadHabitDetail(it)) }
                                        }
                                    }
                                }
                                composable<BadHabitDetail> { entry ->
                                    BadHabitDetailScreen(model, snapshot, "me", entry.toRoute<BadHabitDetail>().id, nav)
                                }
                            }
                        }
                        "completed-actions", "completed-actions-narrow" -> {
                            val model = viewModel<MatMonkeyViewModel> { MatMonkeyViewModel(application as MatMonkeyApplication) }
                            val nav = rememberNavController()
                            var shared by remember { mutableStateOf(false) }
                            var checked by remember { mutableStateOf(false) }
                            val session = remember { jsonObject(
                                "id" to "completed-session", "organizer" to "me", "status" to "completed", "title" to "Evening rounds",
                                "venue" to "Test academy", "starts_at" to Instant.now().minusSeconds(7200).toString(),
                            ) }
                            val snapshot = SocialSnapshot(
                                sessions = listOf(session),
                                participants = listOf(jsonObject("session_id" to session.id, "user_id" to "me", "rsvp" to "going", "attended" to true)),
                                shared_session_ids = if (shared) listOf(session.id) else emptyList(),
                                posts = if (shared) listOf(jsonObject("id" to "memory", "session_id" to session.id)) else emptyList(),
                                private_reflections_available = true, bad_habits = emptyList(),
                                private_reflections = if (checked) listOf(jsonObject("id" to "reflection", "session_id" to session.id)) else emptyList(),
                                bad_habit_check_ins = if (checked) listOf(jsonObject("session_id" to session.id, "habit_id" to "habit", "outcome" to "caught_myself")) else emptyList(),
                            )
                            NavHost(nav, startDestination = Home) {
                                composable<Home> {
                                    Box(Modifier.fillMaxWidth()) {
                                        Box(if (fixture == "completed-actions-narrow") Modifier.width(320.dp) else Modifier.fillMaxWidth()) {
                                            TrainingScreen(model, snapshot, "me", nav)
                                        }
                                    }
                                }
                                composable<Complete> {
                                    ScreenContent("Memory composer") {
                                        MMButton("Publish test memory", { shared = true; nav.popBackStack() })
                                    }
                                }
                                composable<PrivateReflectionRoute> {
                                    ScreenContent(if (checked) "Saved check-in" else "New check-in", { nav.popBackStack() }) {
                                        MMButton("Save test check-in", { checked = true; nav.popBackStack() })
                                    }
                                }
                                composable<PostDetail> { ScreenContent("Published memory opened", { nav.popBackStack() }) {} }
                            }
                        }
                        "completed-sharing" -> {
                            val model = viewModel<MatMonkeyViewModel> { MatMonkeyViewModel(application as MatMonkeyApplication) }
                            val nav = rememberNavController()
                            val session = jsonObject(
                                "id" to "completed-session", "organizer" to "me", "status" to "completed", "title" to "Evening rounds",
                                "venue" to "Test academy", "starts_at" to Instant.now().minusSeconds(7200).toString(), "join_mode" to "friends",
                            )
                            val snapshot = SocialSnapshot(
                                sessions = listOf(session),
                                participants = listOf(jsonObject("session_id" to session.id, "user_id" to "me", "rsvp" to "going", "attended" to true)),
                                session_media_available = true, session_photo_comments_available = true,
                            )
                            NavHost(nav, startDestination = Home) {
                                composable<Home> { TrainingScreen(model, snapshot, "me", nav) }
                                composable<TrainingDetail> { entry -> SessionScreen(model, snapshot, "me", entry.toRoute<TrainingDetail>().id, nav) }
                                composable<Complete> { entry -> CompleteScreen(model, snapshot, "me", entry.toRoute<Complete>().id, nav) }
                            }
                        }
                        "stats-design" -> {
                            val snapshot = SocialSnapshot(
                                profiles = listOf(
                                    jsonObject("id" to "me", "name" to "Test member", "username" to "test_member", "gym" to "Ralph Gracie Jiu Jitsu", "belt" to "blue", "stripes" to 0, "monkey" to "happy.ink-900.clean"),
                                    jsonObject("id" to "friend", "name" to "Training partner"),
                                ),
                                friendships = listOf(jsonObject("id" to "friendship", "a" to "me", "b" to "friend", "active" to true)),
                                quick_logs = listOf(jsonObject("id" to "log", "logged_on" to LocalDate.now().toString())),
                            )
                            Column(Modifier.fillMaxSize()) {
                                TopLevelHeader("Stats", showMark = false) { HeaderIconButton("settings", "Settings", filled = true) {} }
                                Column(Modifier.weight(1f).verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(MMSpacing.space6)) {
                                    StatsProfileHeader(snapshot, "me", {}, {})
                                    MMSectionTabs(
                                        listOf(MMSectionTab("Progress", "chart-column"), MMSectionTab("Activity", "activity"), MMSectionTab("Gallery", "images")),
                                        0,
                                        {},
                                    )
                                    ProfileRhythm(snapshot, "me")
                                }
                                FixtureTabBar(3)
                            }
                        }
                        "friend-profile" -> {
                            val partner = jsonObject(
                                "id" to "friend",
                                "name" to "Tien Mai",
                                "username" to "tien",
                                "gym" to "Ralph Gracie Jiu Jitsu",
                                "belt" to "blue",
                                "stripes" to 0,
                                "monkey" to "happy.sky-700.tuft",
                            )
                            val snapshot = SocialSnapshot(
                                server_time = Instant.now().toString(),
                                profiles = listOf(jsonObject("id" to "me", "name" to "Test member"), partner),
                                friendships = listOf(jsonObject("id" to "friends", "a" to "me", "b" to "friend", "active" to true, "timezone" to "UTC")),
                                follows = listOf(jsonObject("follower" to "me", "followee" to "friend")),
                                training_invitations = emptyList(),
                            )
                            val partners = listOf(
                                jsonObject("id" to "me", "name" to "Test member"),
                                jsonObject("id" to "other", "name" to "Alex Rivera"),
                            )
                            var section by remember { mutableIntStateOf(0) }
                            ScreenContent(
                                "",
                                back = {},
                                action = { HeaderIconButton("ellipsis", "More options", filled = true) {} },
                                horizontalPadding = 0.dp,
                            ) {
                                FriendProfileHeader(snapshot, "me", partner, partners, true, false, {}, {}, {})
                                MMSectionTabs(
                                    listOf(MMSectionTab("Activity", "activity"), MMSectionTab("Gallery", "images")),
                                    section,
                                    { section = it },
                                    Modifier.padding(top = 12.dp),
                                )
                                if (section == 0) Column(Modifier.padding(horizontal = MMSpacing.gutterScreen, vertical = 12.dp)) {
                                    ProfileActivityCalendar(
                                        snapshot,
                                        "friend",
                                        own = false,
                                        showTitle = false,
                                        emptyText = "No sessions yet with you or your training partners.",
                                    ) {}
                                } else Text(
                                    "No photos yet from sessions with you or your training partners.",
                                    Modifier.fillMaxWidth().padding(32.dp),
                                    color = MMColor.textSecondary,
                                )
                                Text(
                                    "You see the sessions Tien trained in with you or your training partners.",
                                    Modifier.fillMaxWidth().padding(32.dp),
                                    color = MMColor.textTertiary,
                                )
                            }
                        }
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
                                OpenMatList(listOf(jsonObject("id" to "mat", "venue" to "Test academy", "weekday" to 6, "starts_minute" to 660, "style" to "both", "me_going" to true)), owner = "fixture-owner") { opened = true }
                            }
                            "open-mats-empty" -> OpenMatsEmptyCard {}
                            "training-focus" -> {
                                var items by remember { mutableStateOf(emptyList<TrainingFocus>()) }
                                Text("What are we working on?", style = androidx.compose.material3.MaterialTheme.typography.titleMedium)
                                FocusEditor(items, allowsCompletion = false) { items = it }
                            }
                            "repeat" -> {
                                var weeks by remember { mutableIntStateOf(0) }
                                var end by remember { mutableStateOf<String?>(null) }
                                RepeatRow(
                                    weeks = weeks,
                                    endsOn = end,
                                    first = "2026-12-01",
                                    time = "18:00",
                                    enabled = true,
                                    apply = { value, valueEnd -> weeks = value; end = valueEnd },
                                )
                                Text("Interval: $weeks")
                            }
                            "quick-log" -> {
                                var rows by remember { mutableStateOf(emptyList<kotlinx.serialization.json.JsonObject>()) }
                                var undo by remember { mutableStateOf<String?>(null) }
                                QuickLogWeekContent(SocialSnapshot(quick_logs = rows, quick_log_habit_check_ins = emptyList()), "me", undo,
                                    onToggle = { day ->
                                        if (rows.any { it.text("logged_on") == day.toString() }) {
                                            rows = rows.filterNot { it.text("logged_on") == day.toString() }; undo = null; null
                                        } else {
                                            val id = java.util.UUID.randomUUID().toString()
                                            rows = rows + jsonObject("id" to id, "logged_on" to day.toString()); undo = id; id
                                        }
                                    },
                                    onRemove = { id -> rows = rows.filterNot { it.id == id }; undo = rows.lastOrNull()?.id }, onHabits = {})
                                Text("Private logs: ${rows.size}")
                            }
                            "technique-sheet" -> {
                                TechniqueSheetFixture()
                            }
                            "empty-calendar" -> ProfileActivityCalendar(SocialSnapshot(), "me") {}
                            "stamps", "stamps-onboarding" -> {
                                var opened by remember { mutableStateOf(false) }
                                var dismissed by remember { mutableStateOf(false) }
                                if (opened) Text("Stats Activity opened")
                                else if (dismissed) Text("Stamp introduction dismissed")
                                else StampIntroductionSheet("happy.ink-900.clean", { opened = true }, { dismissed = true }, onboarding = fixture == "stamps-onboarding")
                            }
                            "photo" -> PhotoContribution({ Text("Test photo author") }, { Text("Great rounds together") }, { Text("Test photograph") })
                            "video" -> VideoThumbnail(intent.getStringExtra("videoPath").orEmpty())
                            "rhythm" -> {
                                val today = LocalDate.of(2026, 12, 3)
                                val logs = (0L..27L).map { day ->
                                    jsonObject("id" to "log-$day", "logged_on" to today.minusDays(day).toString())
                                }
                                ProfileRhythm(SocialSnapshot(quick_logs = logs), "me", today)
                            }
                            "suggestions" -> {
                                var followed by remember { mutableStateOf(emptySet<String>()) }
                                SuggestionRows(
                                    listOf(FollowSuggestion(jsonObject("id" to "p", "name" to "Test partner", "username" to "test_partner", "belt" to "blue"), "In your contacts")),
                                    followed,
                                    false,
                                    compact = true,
                                ) { followed = if (it.person.id in followed) followed - it.person.id else followed + it.person.id }
                            }
                            "suggestions-card" -> {
                                val suggestion = FollowSuggestion(
                                    jsonObject(
                                        "id" to "tien",
                                        "name" to "tien",
                                        "username" to "tien",
                                        "gym" to "Ralph Gracie Jiu Jitsu",
                                        "belt" to "blue",
                                        "monkey" to "happy.sky-700.tuft",
                                    ),
                                    "At Ralph Gracie Jiu Jitsu",
                                )
                                var followed by remember { mutableStateOf(emptySet<String>()) }
                                FollowSuggestionsCard(
                                    people = listOf(suggestion),
                                    followed = followed,
                                    busy = false,
                                    dismiss = {},
                                    open = {},
                                    seeAll = {},
                                ) { followed = if (it.person.id in followed) followed - it.person.id else followed + it.person.id }
                            }
                            "session-ticket" -> SessionTicket(
                                session = jsonObject(
                                    "id" to "ticket",
                                    "title" to "Saturday open mat",
                                    "starts_at" to "2026-12-05T18:00:00Z",
                                    "venue" to "Ralph Gracie Jiu Jitsu",
                                    "organizer" to "me",
                                ),
                                snapshot = SocialSnapshot(profiles = listOf(jsonObject("id" to "me", "name" to "Test member"))),
                                owner = "me",
                                big = true,
                            )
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
}

@Composable private fun PhoneDiscoveryFixture(failSave: Boolean) {
    val flow = remember {
        ContactDiscoveryFlow(ContactDiscoveryStatus(false, false), { true },
            sendCode = { kotlinx.coroutines.delay(100) },
            confirmCode = { _, code ->
                kotlinx.coroutines.delay(100)
                require(code == "123456") { "Invalid code. Try again." }
            },
            saveDiscovery = { enabled ->
                kotlinx.coroutines.delay(100)
                check(!failSave) { "Couldn't save that. Try again." }
                ContactDiscoveryStatus(true, enabled, "2671")
            }, onSaved = { _, _ -> })
    }
    AccountModal(onClose = {}) { ContactDiscoveryContent(flow) }
}

@Composable
private fun OpenMatFormParityFixture() {
    var draft by remember {
        mutableStateOf(
            OpenMatDraft(
                venue = "Ralph Gracie Jiu Jitsu",
                city = "San Francisco",
                date = nextOpenMatSaturday(),
            ),
        )
    }
    ScreenContent(
        "Add an open mat",
        {},
        footer = {
            OpenMatFormFooter(
                problem = draft.problem(),
                editing = false,
                sentBack = false,
                busy = false,
                locked = false,
                findingCity = false,
                sent = false,
                viewFeedback = {},
                submit = {},
            )
        },
        horizontalPadding = 0.dp,
        navigationIcon = "x",
        navigationLabel = "Close",
        centerTitle = true,
    ) {
        OpenMatFormContent(
            draft = draft,
            enabled = true,
            cityLine = "In San Francisco. Once it's live, members whose home gym is in San Francisco can see it and join.",
            knownGyms = emptyList(),
            change = { draft = it },
            changeVenue = { draft = draft.copy(venue = it) },
            pickedVenue = {},
        )
    }
}

@Composable
private fun TechniqueSheetFixture() {
    val techniques = remember { listOf(QuickTechnique("heel-hook", "Heel hook"), QuickTechnique("back-take", "Back take"), QuickTechnique("armbar", "Armbar")) }
    var counts by remember { mutableStateOf(mapOf<String, Int>()) }
    var editing by remember { mutableStateOf(false) }
    var adding by remember { mutableStateOf(false) }
    var name by remember { mutableStateOf("") }
    TechniqueModalBottomSheet(onDismissRequest = {}) {
        TechniqueSheetContent(
            title = "What landed on Sunday?",
            description = "Subs, sweeps, passes. Optional, and it saves as you tap.",
            rows = techniques,
            counts = counts,
            editing = editing,
            adding = adding,
            name = name,
            nameError = null,
            removedName = null,
            saved = counts.values.any { it > 0 },
            saving = false,
            saveFailed = false,
            draft = false,
            onClose = {},
            onToggleEditing = { editing = !editing },
            onChangeCount = { technique, delta -> counts = counts + (technique.id to ((counts[technique.id] ?: 0) + delta).coerceAtLeast(0)) },
            onRemove = {},
            onUndoRemove = {},
            onBeginAdd = { adding = true },
            onNameChange = { name = it },
            onCancelAdd = { adding = false },
            onConfirmAdd = { adding = false },
            onDone = {},
            onSave = {},
        )
    }
}

@Composable
private fun EmptyTabFixture(title: String, selected: Int, content: @Composable ColumnScope.() -> Unit) {
    Column(Modifier.fillMaxSize()) {
        TopLevelHeader(title) { HeaderIconButton("search", "Search people", filled = true) {} }
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()),
            verticalArrangement = Arrangement.spacedBy(MMSpacing.space6),
            content = content,
        )
        FixtureTabBar(selected)
    }
}

@Composable
private fun FixtureTabBar(selected: Int) {
    MMTabBar(
        listOf(
            MMTabBarItem("Activity", "house"),
            MMTabBarItem("Training", "calendar"),
            MMTabBarItem("Goals", "notebook-pen"),
            MMTabBarItem("Stats", "user"),
        ),
        selected,
        {},
        {},
    )
}
