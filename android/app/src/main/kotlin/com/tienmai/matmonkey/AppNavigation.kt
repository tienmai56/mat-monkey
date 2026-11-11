package com.tienmai.matmonkey

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.compose.*
import androidx.navigation.toRoute
import com.tienmai.matmonkey.design.*
import com.tienmai.matmonkey.model.*
import kotlinx.serialization.Serializable

@Serializable data object Home
@Serializable data object Create
@Serializable data class EditTraining(val id: String)
@Serializable data class TrainingDetail(val id: String)
@Serializable data class SharedGoal(val id: String)
@Serializable data class PostDetail(val id: String)
@Serializable data class Complete(val id: String)
@Serializable data object RollCall
@Serializable data object Friends
@Serializable data class FriendDetail(val id: String)
@Serializable data object Notifications
@Serializable data object BlockedPeople
@Serializable data object Settings
@Serializable data object EditMonkey
@Serializable data class OpenMatDetail(val id: String)
@Serializable data class OpenMatForm(val id: String? = null)
@Serializable data object OpenMatReview
@Serializable data object EditProfile

@Composable fun MatMonkeyApp(model: MatMonkeyViewModel) {
    val ready by model.ready.collectAsStateWithLifecycle()
    val owner by model.owner.collectAsStateWithLifecycle()
    val snapshot by model.snapshot.collectAsStateWithLifecycle()
    val busy by model.busy.collectAsStateWithLifecycle()
    val error by model.error.collectAsStateWithLifecycle()
    val message by model.message.collectAsStateWithLifecycle()
    val offline by model.offline.collectAsStateWithLifecycle()
    val linkVersion by model.linkVersion.collectAsStateWithLifecycle()
    val snack = remember { SnackbarHostState() }
    LaunchedEffect(message) { message?.let { snack.showSnackbar(it); model.message.value = null } }
    LaunchedEffect(owner, snapshot?.person(owner.orEmpty())?.id, linkVersion) {
        if (owner != null && snapshot?.person(owner!!) != null) model.redeemPending()
    }
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) { if (ready && owner != null) model.refresh() }
    Surface(Modifier.fillMaxSize(), color = MMColor.bgApp) {
        Scaffold(containerColor = MMColor.bgApp, snackbarHost = { SnackbarHost(snack) }) { insets ->
            Column(Modifier.fillMaxSize().padding(insets)) {
                if (busy) LinearProgressIndicator(Modifier.fillMaxWidth(), color = MMColor.accent)
                if (offline && owner != null) Row(Modifier.fillMaxWidth().background(MMColor.sun100).padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text("Showing saved training", Modifier.weight(1f), style = MaterialTheme.typography.bodySmall)
                    TextButton(model::refresh) { Text("Retry") }
                }
                when {
                    !ready -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
                    owner == null -> WelcomeScreen(model)
                    snapshot == null -> ScreenContent("Your training") { MMEmpty("Let's reconnect", "Your training could not load. Check your connection and try again.", action = "Try again", onAction = model::refresh); MMButton("Sign out", model::signOut, primary = false) }
                    snapshot!!.person(owner!!) == null -> ProfileEditor(model, snapshot!!, setup = true, onDone = {})
                    else -> key(owner) { SignedInNavigation(model, snapshot!!, owner!!) }
                }
            }
        }
    }
    error?.let { text -> AlertDialog(onDismissRequest = { model.error.value = null }, title = { Text("Couldn't finish that") }, text = { Text(text) }, confirmButton = { TextButton({ model.error.value = null }) { Text("Got it") } }) }
}
@Composable private fun SignedInNavigation(model: MatMonkeyViewModel, snapshot: SocialSnapshot, owner: String) {
    val nav = rememberNavController()
    val tap by model.notificationTap.collectAsStateWithLifecycle()
    val context = LocalContext.current
    val widget by model.widgetRequest.collectAsStateWithLifecycle()
    val onboardingContacts by model.showOnboardingContacts.collectAsStateWithLifecycle()
    LaunchedEffect(owner) { PushCoordinator.register(context); model.loadGoals() }
    LaunchedEffect(onboardingContacts) { if (onboardingContacts) { nav.navigate(RollCall) } }
    LaunchedEffect(widget, owner) {
        widget?.let { (action, id, requestedOwner) ->
            model.widgetRequest.value = null
            if (requestedOwner != owner) return@let
            if (action.endsWith("WIDGET_LOG")) { nav.navigate(Home) { popUpTo<Home>() }; model.quickLog() }
            else if (action.endsWith("WIDGET_STATS")) { nav.navigate(Home) { popUpTo<Home>() }; model.showStatsProgress.value = true }
            else if (action.endsWith("WIDGET_PLAN")) nav.navigate(Create)
            else if (id != null) nav.navigate(TrainingDetail(id))
        }
    }
    LaunchedEffect(tap) { tap?.let { (kind,id) ->
        when (kind) {
            "invite", "joined", "session_today", "session_photo" -> nav.navigate(TrainingDetail(id))
            "open_mat_review" -> nav.navigate(OpenMatReview)
            "open_mat_live", "open_mat_sent_back", "open_mat_nearby", "open_mat_cancelled" -> nav.navigate(OpenMatDetail(id))
            "friend" -> nav.navigate(FriendDetail(id))
            "goal_share", "goal_update" -> nav.navigate(SharedGoal(id))
            else -> nav.navigate(PostDetail(id))
        }
        model.notificationTap.value = null
    } }

    TechniqueSheet(model)
    NavHost(nav, startDestination = Home) {
        composable<Home> { HomeScreen(model, snapshot, owner, nav) }
        composable<Create> { CreateScreen(model, snapshot, owner, { nav.popBackStack() }, { id -> nav.navigate(TrainingDetail(id)) { popUpTo<Create> { inclusive = true } } }) }
        composable<EditTraining> { entry ->
            val session = snapshot.session(entry.toRoute<EditTraining>().id)
            if (session == null) ScreenContent("Edit training", { nav.popBackStack() }) { Text("Training unavailable. Refresh and try again.") }
            else CreateScreen(model, snapshot, owner, { nav.popBackStack() }, { nav.popBackStack() }, editing = session)
        }
        composable<TrainingDetail> { entry -> SessionScreen(model, snapshot, owner, entry.toRoute<TrainingDetail>().id, nav) }
        composable<SharedGoal> { entry -> SharedGoalScreen(model, snapshot, owner, entry.toRoute<SharedGoal>().id) { nav.popBackStack() } }
        composable<PostDetail> { entry -> PostScreen(model, snapshot, owner, entry.toRoute<PostDetail>().id, nav) }
        composable<Complete> { entry -> CompleteScreen(model, snapshot, owner, entry.toRoute<Complete>().id, nav) }
        composable<RollCall> { RollCallScreen(model, snapshot, owner, back = { nav.popBackStack() }) }
        composable<Friends> { FriendsScreen(model, snapshot, owner, nav) }
        composable<FriendDetail> { entry -> FriendScreen(model, snapshot, owner, entry.toRoute<FriendDetail>().id, nav) }
        composable<Notifications> { NotificationsScreen(model, snapshot, nav) }
        composable<BlockedPeople> { BlockedPeopleScreen(model) { nav.popBackStack() } }
        composable<OpenMatDetail> { entry -> OpenMatScreen(model, owner, entry.toRoute<OpenMatDetail>().id, nav) }
        composable<OpenMatForm> { entry -> OpenMatEditor(model, owner, entry.toRoute<OpenMatForm>().id, nav) }
        composable<OpenMatReview> { OpenMatReviewScreen(model, nav) }
        composable<Settings> { SettingsScreen(model, nav) }
        composable<EditMonkey> { ProfileEditor(model, snapshot, false, { nav.popBackStack() }, monkeyOnly = true) }
        composable<EditProfile> { ProfileEditor(model, snapshot, false, onDone = { nav.popBackStack() }) }
    }
}
@Composable fun ScreenContent(title: String, back: (() -> Unit)? = null, action: (@Composable () -> Unit)? = null, footer: (@Composable () -> Unit)? = null, content: @Composable ColumnScope.() -> Unit) {
    Column(Modifier.fillMaxSize()) {
        Row(Modifier.fillMaxWidth().heightIn(min = 64.dp).padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically) {
            if (back != null) IconButton(back) { MMIcon("arrow-left", "Go back") } else MMLogo(Modifier.size(32.dp))
            Text(title, Modifier.weight(1f).padding(start = 8.dp), style = if (back == null) MaterialTheme.typography.headlineMedium else MaterialTheme.typography.titleLarge)
            action?.invoke()
        }
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = 16.dp).padding(bottom = 24.dp).imePadding(), verticalArrangement = Arrangement.spacedBy(16.dp), content = content)
        footer?.invoke()
    }
}
@Composable private fun WelcomeScreen(model: MatMonkeyViewModel) {
    val context = LocalContext.current
    val busy by model.busy.collectAsStateWithLifecycle()
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(24.dp), verticalArrangement = Arrangement.spacedBy(24.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) { MMLogo(); Text("mat monkey.", style = MaterialTheme.typography.headlineMedium) }
        Spacer(Modifier.height(24.dp))
        MMCard(color = MMColor.sun100) {
            Spacer(Modifier.height(16.dp))
            MMIcon("swords", null, Modifier.size(56.dp))
            Text("Good rolls.\nBetter company.", style = MaterialTheme.typography.displayLarge)
            Text("Make a plan. Show up for your people. Keep the memories.", style = MaterialTheme.typography.bodyLarge)
            Spacer(Modifier.height(16.dp))
        }
        Text("Rolls are better\nwith friends.", style = MaterialTheme.typography.headlineLarge)
        Text("Your little corner of jiu-jitsu. Plan training, connect with partners, and keep showing up together.", color = MMColor.textSecondary)
        MMButton("Continue with Google", { model.signIn(context) }, Modifier.fillMaxWidth(), enabled = !busy)
        Text("Have an invitation? Open your link again after you sign in.", style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
    }
}
@Composable private fun HomeScreen(model: MatMonkeyViewModel, snapshot: SocialSnapshot, owner: String, nav: androidx.navigation.NavHostController) {
    var tab by rememberSaveable { mutableIntStateOf(0) }
    val jobs by model.jobs.collectAsStateWithLifecycle()
    val statsProgress by model.showStatsProgress.collectAsStateWithLifecycle()
    val statsActivity by model.showStatsActivity.collectAsStateWithLifecycle()
    var statsTab by rememberSaveable { mutableIntStateOf(0) }
    LaunchedEffect(statsProgress) { if (statsProgress) { tab = 3; statsTab = 0; model.showStatsProgress.value = false } }
    LaunchedEffect(statsActivity) { if (statsActivity) { tab = 3; statsTab = 1; model.showStatsActivity.value = false } }
    LaunchedEffect(tab) { if (tab != 0) model.clearActivityUndo() }
    Column(Modifier.fillMaxSize()) {
        Box(Modifier.weight(1f)) {
            when (tab) {
                0 -> {
                    ActivityFeedScreen(model, snapshot, owner, jobs, nav)
                    AnnouncementSheet(model) { nav.navigate(EditProfile) }
                }
                1 -> TrainingScreen(model, snapshot, owner, nav)
                2 -> GoalsScreen(model, snapshot, owner, nav)
                else -> ScreenContent("Stats", action = { IconButton({ nav.navigate(Settings) }) { MMIcon("settings", "Settings") } }) {
                    val me = snapshot.person(owner)!!
                    MMCard {
                        MMAvatar(me.text("name"), Modifier.size(80.dp))
                        MemberName(me, large = true, editMonkey = { nav.navigate(EditMonkey) })
                        Text(me.text("gym"), color = MMColor.textSecondary)
                        Text("${me.text("belt").replaceFirstChar { it.uppercase() }} belt · ${me.number("stripes")} stripes")
                        if (me.text("username").isNotBlank()) Text("@${me.text("username")}", fontFamily = MonoFont)
                        MMButton("Edit your profile", { nav.navigate(EditProfile) }, primary = false)
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        FilterChip(statsTab == 0, { statsTab = 0 }, label = { Text("Progress") })
                        FilterChip(statsTab == 1, { statsTab = 1 }, label = { Text("Activity") })
                    }
                    if (statsTab == 1) ProfileActivityCalendar(snapshot, owner) { nav.navigate(PostDetail(it)) }
                    else { ProfileRhythm(snapshot, owner); TechniqueStats(model, snapshot) }
                    MMButton("Find your training partners", { nav.navigate(Friends) }, Modifier.fillMaxWidth())
                    MMEmpty("Make time for your people", "A weekly roll is a good excuse to catch up. Your friendship streaks live with your partners.", "users")
                }
            }
        }
        NavigationBar(containerColor = MMColor.white) {
            listOf("Activity" to "activity", "Training" to "calendar", "Plan" to "plus", "Goals" to "notebook-pen", "Stats" to "chart-column").forEachIndexed { i, (label, icon) ->
                if (i == 2) NavigationBarItem(false, { nav.navigate(Create) }, icon = { MMIcon(icon, "Plan a training", tint = MMColor.accent) }, label = { Text("Plan") })
                else { val index = if (i > 2) i - 1 else i
                    NavigationBarItem(tab == index, { tab = index }, icon = { MMIcon(icon, null, tint = if (tab == index) MMColor.accent else MMColor.ink500) }, label = { Text(label) }, colors = NavigationBarItemDefaults.colors(indicatorColor = MMColor.accentTint))
                }
            }
        }
    }
}
fun share(context: android.content.Context, text: String) { context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text), "Share with a partner")) }
fun openWeb(context: android.content.Context, url: String) { if (url.startsWith("https://")) context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url))) }
