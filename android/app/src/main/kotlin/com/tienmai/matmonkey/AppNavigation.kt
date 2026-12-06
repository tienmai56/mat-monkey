package com.tienmai.matmonkey

import android.content.Intent
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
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
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.compose.*
import androidx.navigation.toRoute
import com.tienmai.matmonkey.design.*
import com.tienmai.matmonkey.model.*
import kotlinx.serialization.Serializable
import java.time.ZoneId

@Serializable data object Home
@Serializable data class Create(val past: Boolean = false, val goalID: String? = null, val friendID: String? = null)
@Serializable data class EditTraining(val id: String)
@Serializable data class TrainingDetail(val id: String)
@Serializable data class SharedGoal(val id: String)
@Serializable data class PostDetail(val id: String)
@Serializable data class Complete(val id: String)
@Serializable data class ParticipantMemory(val id: String)
@Serializable data class PrivateReflectionRoute(val id: String, val afterCompletion: Boolean = false)
@Serializable data class BadHabitDetail(val id: String)
@Serializable data object RollCall
@Serializable data object Friends
@Serializable data object PeopleSearch
@Serializable data class AddFriends(val scan: Boolean = false)
@Serializable data class FriendDetail(val id: String)
@Serializable data class PartnerList(val id: String)
@Serializable data class GoalEditorRoute(val id: String? = null)
@Serializable data class GoalDetail(val id: String)
@Serializable data object Notifications
@Serializable data object BlockedPeople
@Serializable data class EditMonkey(val startsOnExtras: Boolean = false)
@Serializable data class OpenMatDetail(val id: String)
@Serializable data object OpenMats
@Serializable data class OpenMatForm(val id: String? = null)
@Serializable data object OpenMatReview
@Serializable data object EditProfile
@Serializable data class MonthReviewStory(val period: String)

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
                if (offline && owner != null && snapshot != null) Row(Modifier.fillMaxWidth().background(MMColor.sun100).padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text("Showing saved training", Modifier.weight(1f), style = MaterialTheme.typography.bodySmall)
                    TextButton(model::refresh) { Text("Retry") }
                }
                when {
                    // Sign-in publishes the account before its first snapshot arrives.
                    !ready || (owner != null && snapshot == null && busy) -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
                    owner == null -> WelcomeScreen(model)
                    snapshot == null -> ScreenContent("Your training") { MMEmpty("Let's reconnect", "Your training could not load. Check your connection and try again.", action = "Try again", onAction = model::refresh); MMButton("Sign out", model::signOut, primary = false) }
                    snapshot!!.person(owner!!) == null -> ProfileSetupScreen(model, snapshot!!)
                    else -> key(owner) { SignedInNavigation(model, snapshot!!, owner!!) }
                }
            }
        }
    }
    error?.let { text ->
        MMModalDialog(
            title = "Couldn't finish that",
            description = text,
            onDismissRequest = { model.error.value = null },
        ) {
            MMDialogAction("Got it", { model.error.value = null }, Modifier.weight(1f), MMDialogActionStyle.Primary)
        }
    }
}
@Composable private fun SignedInNavigation(model: MatMonkeyViewModel, snapshot: SocialSnapshot, owner: String) {
    val nav = rememberNavController()
    val tap by model.notificationTap.collectAsStateWithLifecycle()
    val accountCreatedAt by model.accountCreatedAt.collectAsStateWithLifecycle()
    val context = LocalContext.current
    val notificationPermission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        if (granted) PushCoordinator.register(context)
    }
    val widget by model.widgetRequest.collectAsStateWithLifecycle()
    LaunchedEffect(owner) {
        if (PushCoordinator.configured()) {
            if (android.os.Build.VERSION.SDK_INT >= 33 && !PushCoordinator.allowed(context)) {
                notificationPermission.launch(android.Manifest.permission.POST_NOTIFICATIONS)
            } else {
                PushCoordinator.register(context)
            }
        }
        model.loadGoals()
    }
    LaunchedEffect(widget, owner) {
        widget?.let { (action, id, requestedOwner) ->
            model.widgetRequest.value = null
            if (requestedOwner != owner) return@let
            if (action.endsWith("WIDGET_LOG")) { nav.navigate(Home) { popUpTo<Home>() }; model.quickLog() }
            else if (action.endsWith("WIDGET_STATS")) { nav.navigate(Home) { popUpTo<Home>() }; model.showStatsProgress.value = true }
            else if (action.endsWith("WIDGET_PLAN")) nav.navigate(Create())
            else if (id != null) nav.navigate(TrainingDetail(id))
        }
    }
    LaunchedEffect(tap, accountCreatedAt) { tap?.let { (kind,id) ->
        when (kind) {
            "month_review" -> {
                val joinedAt = accountCreatedAt ?: return@let
                MonthReviewPeriod.current()?.takeIf { it.isAvailableTo(joinedAt) }?.let { nav.navigate(MonthReviewStory(it.key)) }
                ?: run { nav.navigate(Home) { popUpTo<Home>() }; model.message.value = "That review has rolled off. The next one lands on the 1st." }
            }
            in NotificationPolicy.trainingKinds -> nav.navigate(TrainingDetail(id))
            "open_mat_review" -> nav.navigate(OpenMatReview)
            "open_mat_live", "open_mat_sent_back", "open_mat_nearby", "open_mat_cancelled" -> nav.navigate(OpenMatDetail(id))
            "friend" -> nav.navigate(FriendDetail(id))
            "goal_share", "goal_update" -> nav.navigate(SharedGoal(id))
            else -> nav.navigate(PostDetail(id))
        }
        model.notificationTap.value = null
    } }

    QuickLogHabitSheet(model)
    NavHost(nav, startDestination = Home) {
        composable<Home> { HomeScreen(model, snapshot, owner, nav) }
        composable<Create> { entry ->
            val route = entry.toRoute<Create>()
            CreateScreen(
                model,
                snapshot,
                owner,
                { nav.popBackStack() },
                { id, wasPast ->
                    if (wasPast && model.snapshot.value?.canReflect(owner, id) == true) {
                        nav.navigate(PrivateReflectionRoute(id, afterCompletion = true)) { popUpTo<Create> { inclusive = true } }
                    }
                    else if (wasPast) nav.navigate(Complete(id)) { popUpTo<Create> { inclusive = true } }
                    else nav.navigate(TrainingDetail(id)) { popUpTo<Create> { inclusive = true } }
                },
                initialPast = route.past,
                goalID = route.goalID,
                initialFriendID = route.friendID,
            )
        }
        composable<EditTraining> { entry ->
            val session = snapshot.session(entry.toRoute<EditTraining>().id)
            if (session == null) ScreenContent("Edit training", { nav.popBackStack() }) { Text("Training unavailable. Refresh and try again.") }
            else CreateScreen(model, snapshot, owner, { nav.popBackStack() }, { _, _ -> nav.popBackStack() }, editing = session)
        }
        composable<TrainingDetail> { entry -> SessionScreen(model, snapshot, owner, entry.toRoute<TrainingDetail>().id, nav) }
        composable<SharedGoal> { entry -> SharedGoalScreen(model, snapshot, owner, entry.toRoute<SharedGoal>().id) { nav.popBackStack() } }
        composable<PostDetail> { entry -> PostScreen(model, snapshot, owner, entry.toRoute<PostDetail>().id, nav) }
        composable<Complete> { entry -> CompleteScreen(model, snapshot, owner, entry.toRoute<Complete>().id, nav) }
        composable<ParticipantMemory> { entry ->
            ParticipantMemoryScreen(model, snapshot, owner, entry.toRoute<ParticipantMemory>().id) { nav.popBackStack() }
        }
        composable<PrivateReflectionRoute> { entry ->
            val route = entry.toRoute<PrivateReflectionRoute>()
            PrivateReflectionScreen(model, snapshot, owner, route.id, route.afterCompletion, nav)
        }
        composable<BadHabitDetail> { entry ->
            BadHabitDetailScreen(model, snapshot, owner, entry.toRoute<BadHabitDetail>().id, nav)
        }
        composable<RollCall> { RollCallScreen(model, snapshot, owner, back = { nav.popBackStack() }) }
        composable<Friends> { FriendsScreen(model, snapshot, owner, nav) }
        composable<PeopleSearch> { PeopleSearchScreen(model, snapshot, owner, nav) }
        composable<AddFriends> { entry -> AddFriendsScreen(model, snapshot, owner, nav, entry.toRoute<AddFriends>().scan) }
        composable<FriendDetail> { entry -> FriendScreen(model, snapshot, owner, entry.toRoute<FriendDetail>().id, nav) }
        composable<PartnerList> { entry -> PartnerListScreen(model, snapshot, owner, entry.toRoute<PartnerList>().id, nav) }
        composable<GoalEditorRoute> { entry -> GoalEditorRouteScreen(model, snapshot, owner, entry.toRoute<GoalEditorRoute>().id, back = { nav.popBackStack() }) }
        composable<GoalDetail> { entry ->
            val id = entry.toRoute<GoalDetail>().id
            GoalEditorRouteScreen(model, snapshot, owner, id, onPlan = { nav.navigate(Create(goalID = id)) }) { nav.popBackStack() }
        }
        composable<Notifications> { NotificationsScreen(model, snapshot, nav) }
        composable<BlockedPeople> { BlockedPeopleScreen(model) { nav.popBackStack() } }
        composable<OpenMatDetail> { entry -> OpenMatScreen(model, owner, entry.toRoute<OpenMatDetail>().id, nav) }
        composable<OpenMats> { OpenMatsBoardScreen(model, owner, nav) }
        composable<OpenMatForm> { entry -> OpenMatEditor(model, owner, entry.toRoute<OpenMatForm>().id, nav) }
        composable<OpenMatReview> { OpenMatReviewScreen(model, nav) }
        composable<EditMonkey> { entry ->
            val person = snapshot.person(owner) ?: return@composable
            val busy by model.busy.collectAsStateWithLifecycle()
            MonkeyEditScreen(person.text("name"), person.text("monkey"), person.text("monkey_extras"),
                entry.toRoute<EditMonkey>().startsOnExtras, busy, onCancel = { nav.popBackStack() }) { monkey, extras ->
                model.run {
                    require(model.owner.value == owner) { "Sign-in changed. Try again." }
                    model.command("set_monkey", jsonObject("monkey" to monkey, "extras" to extras))
                    if (model.owner.value == owner) {
                        model.answerAnnouncement("monkey")
                        model.message.value = "Fresh monkey on the mat"
                        nav.popBackStack()
                    }
                }
            }
        }
        // Older saved navigation stacks can still point at the profile editor.
        composable<EditProfile> {
            AccountSheet(model, snapshot, owner, dismiss = { nav.popBackStack() },
                editMonkey = { nav.navigate(EditMonkey()) }, review = { nav.navigate(OpenMatReview) },
                blocked = { nav.navigate(BlockedPeople) })
        }
        composable<MonthReviewStory> { entry ->
            val key = entry.toRoute<MonthReviewStory>().period
            val period = MonthReviewPeriod.parse(key, ZoneId.systemDefault())
            if (period == null) ScreenContent("A month in review", { nav.popBackStack() }) { Text("This review could not be opened.") }
            else MonthReviewStoryScreen(model, snapshot, owner, period, nav)
        }
    }
}
@Composable fun ScreenContent(
    title: String,
    back: (() -> Unit)? = null,
    action: (@Composable () -> Unit)? = null,
    footer: (@Composable () -> Unit)? = null,
    horizontalPadding: Dp = MMSpacing.gutterScreen,
    showMark: Boolean = back == null,
    navigationIcon: String = "chevron-left",
    navigationLabel: String = "Go back",
    navigationEnabled: Boolean = true,
    centerTitle: Boolean = false,
    navigationText: String? = null,
    content: @Composable ColumnScope.() -> Unit,
) {
    Column(Modifier.fillMaxSize()) {
        if (back == null) {
            TopLevelHeader(title, showMark, action)
        } else {
            Row(
                Modifier.fillMaxWidth().heightIn(min = MMSpacing.headerHeight).padding(horizontal = 10.dp, vertical = 4.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                if (navigationText == null) IconButton(back, enabled = navigationEnabled) { MMIcon(navigationIcon, navigationLabel) }
                else TextButton(back, Modifier.semantics { contentDescription = navigationLabel }, enabled = navigationEnabled,
                    colors = ButtonDefaults.textButtonColors(contentColor = MMColor.textPrimary)) { Text(navigationText) }
                Text(
                    title,
                    Modifier.weight(1f),
                    style = MaterialTheme.typography.titleMedium,
                    maxLines = 1,
                    textAlign = if (centerTitle) androidx.compose.ui.text.style.TextAlign.Center else androidx.compose.ui.text.style.TextAlign.Start,
                )
                action?.invoke() ?: Spacer(Modifier.size(MMSpacing.tapTarget))
            }
        }
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = horizontalPadding)
                .padding(bottom = MMSpacing.space8).imePadding(),
            verticalArrangement = Arrangement.spacedBy(MMSpacing.space6),
            content = content,
        )
        footer?.invoke()
    }
}

@Composable fun TopLevelHeader(
    title: String,
    showMark: Boolean = true,
    actions: (@Composable () -> Unit)? = null,
) {
    Row(
        Modifier.fillMaxWidth().heightIn(min = MMSpacing.headerHeight)
            .padding(start = 20.dp, end = 10.dp, top = 6.dp, bottom = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        if (showMark) {
            MMLogo(Modifier.size(32.dp))
            Spacer(Modifier.width(4.dp))
        }
        Text(
            title,
            Modifier.weight(1f),
            style = MaterialTheme.typography.headlineMedium.copy(fontSize = 32.sp, lineHeight = 32.sp, letterSpacing = (-1.12).sp),
            maxLines = 1,
        )
        Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) { actions?.invoke() }
    }
}

@Composable fun HeaderIconButton(
    icon: String,
    label: String,
    filled: Boolean = false,
    badge: Int = 0,
    onClick: () -> Unit,
) {
    Box(Modifier.size(MMSpacing.tapTarget)) {
        IconButton(
            onClick,
            Modifier.fillMaxSize().then(if (filled) Modifier.background(MMColor.paper2, androidx.compose.foundation.shape.CircleShape) else Modifier),
        ) { MMIcon(icon, label, Modifier.size(22.dp)) }
        if (badge > 0) {
            Box(
                Modifier.align(Alignment.TopEnd).size(18.dp).background(MMColor.accent, androidx.compose.foundation.shape.CircleShape)
                    .semantics { contentDescription = "$badge unread" },
                contentAlignment = Alignment.Center,
            ) { Text(badge.coerceAtMost(99).toString(), color = MMColor.white, style = MaterialTheme.typography.labelSmall) }
        }
    }
}

@Composable fun MainHeaderActions(snapshot: SocialSnapshot, nav: androidx.navigation.NavHostController) {
    val unread = snapshot.notifications.count { it.text("read_at").isBlank() }
    HeaderIconButton("search", "Search people", filled = true) { nav.navigate(PeopleSearch) }
    HeaderIconButton("bell", "Notifications", badge = unread) { nav.navigate(Notifications) }
    HeaderIconButton("qr-code", "My code", filled = true) { nav.navigate(AddFriends()) }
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
                    AnnouncementSheet(model) { nav.navigate(EditMonkey()) }
                }
                1 -> TrainingScreen(model, snapshot, owner, nav)
                2 -> GoalsScreen(model, snapshot, owner, nav)
                else -> StatsScreen(model, snapshot, owner, nav, statsTab) { statsTab = it }
            }
        }
        MMTabBar(
            items = listOf(
                MMTabBarItem("Activity", "house"),
                MMTabBarItem("Training", "calendar"),
                MMTabBarItem("Goals", "notebook-pen"),
                MMTabBarItem("Stats", "user"),
            ),
            selectedIndex = tab,
            onSelect = { tab = it },
            onPlan = { nav.navigate(Create()) },
        )
    }
}
fun share(context: android.content.Context, text: String) { context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text), "Share with a partner")) }
fun openWeb(context: android.content.Context, url: String) { if (url.startsWith("https://")) context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url))) }
