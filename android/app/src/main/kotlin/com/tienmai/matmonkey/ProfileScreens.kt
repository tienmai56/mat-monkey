package com.tienmai.matmonkey

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.ui.draw.clip
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavHostController
import com.tienmai.matmonkey.data.PhotoPipeline
import com.tienmai.matmonkey.design.*
import com.tienmai.matmonkey.model.*
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.*
import java.util.UUID

@Composable fun MemberName(person: JsonObject, large: Boolean = false, editMonkey: (() -> Unit)? = null) {
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(person.text("name"), style = if (large) MaterialTheme.typography.headlineMedium else MaterialTheme.typography.titleMedium)
        if (person.text("monkey").isNotBlank()) {
            if (editMonkey != null) {
                IconButton(editMonkey, Modifier.semantics { contentDescription = "Edit my monkey" }) { MMMonkey(person.text("monkey"), 28.dp, person.text("monkey_extras")) }
            } else MMMonkey(person.text("monkey"), if (large) 28.dp else 20.dp, person.text("monkey_extras"))
        }
    }
}
@Composable fun ProfileEditor(model: MatMonkeyViewModel, snapshot: SocialSnapshot, onDone: () -> Unit, monkeyOnly: Boolean = false) {
    val owner = model.owner.collectAsStateWithLifecycle().value.orEmpty()
    val me = snapshot.person(owner)
    val context = LocalContext.current
    var name by rememberSaveable { mutableStateOf(me?.text("name").orEmpty()) }
    var gym by rememberSaveable { mutableStateOf(me?.text("gym").orEmpty()) }
    var belt by rememberSaveable { mutableStateOf(me?.text("belt") ?: "white") }
    var stripes by rememberSaveable { mutableIntStateOf(me?.number("stripes") ?: 0) }
    var mood by rememberSaveable { mutableStateOf(me?.text("monkey")?.split('.')?.getOrNull(0)?.ifBlank { null } ?: "happy") }
    var fur by rememberSaveable { mutableStateOf(me?.text("monkey")?.split('.')?.getOrNull(1) ?: "ink-900") }
    var hair by rememberSaveable { mutableStateOf(me?.text("monkey")?.split('.')?.getOrNull(2) ?: "tuft") }
    val initialExtras = me?.text("monkey_extras").orEmpty().split('.')
    var head by rememberSaveable { mutableStateOf(initialExtras.getOrNull(0)?.ifBlank { null } ?: "none") }
    var eyes by rememberSaveable { mutableStateOf(initialExtras.getOrNull(1)?.ifBlank { null } ?: "none") }
    var mouth by rememberSaveable { mutableStateOf(initialExtras.getOrNull(2)?.ifBlank { null } ?: "none") }
    var photo by rememberSaveable { mutableStateOf<String?>(null) }
    val busy by model.busy.collectAsStateWithLifecycle()
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri -> if (uri != null) model.run { photo = PhotoPipeline.import(context, uri, owner, square = true).absolutePath } }
    ScreenContent(if (monkeyOnly) "Your monkey" else "Edit profile", onDone) {
        if (!monkeyOnly) {
            Text("A face your partners know.", style = MaterialTheme.typography.headlineMedium)
            photo?.let { LocalPhoto(it) }
            MMButton("Choose a profile photo", { picker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) }, primary = false)
            MMInput(name, { name = it }, "Your name")
            GymSearchField(gym, { gym = it }, snapshot.profiles.map { it.text("gym") }.filter { it.isNotBlank() }.distinct())
            Text("Your belt", style = MaterialTheme.typography.titleMedium)
            ChipChoices(listOf("white", "blue", "purple", "brown", "black", "coral", "red", "grey", "yellow", "orange", "green"), belt) { belt = it }
            Text("Stripes", style = MaterialTheme.typography.titleMedium)
            ChipChoices((0..4).map(Int::toString), stripes.toString()) { stripes = it.toInt() }
        }
        Text("A little you. A little monkey.", style = MaterialTheme.typography.headlineMedium)
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.Center) { MMMonkey("$mood.$fur.$hair", 160.dp, "$head.$eyes.$mouth") }
        Text("Mood", style = MaterialTheme.typography.titleMedium)
        ChipChoices(listOf("happy", "grin", "focused", "tired", "side", "tapped"), mood) { mood = it }
        Text("Fur", style = MaterialTheme.typography.titleMedium)
        ChipChoices(listOf("ink-900", "ink-700", "ink-500", "coral-700", "sky-700", "plum-700", "mint-700"), fur) { fur = it }
        Text("Haircut", style = MaterialTheme.typography.titleMedium)
        ChipChoices(listOf("clean", "tuft", "fringe", "mohawk", "topknot", "curls"), hair) { hair = it }
        Text("Extras", style = MaterialTheme.typography.titleLarge)
        Text("Up to three, one per spot.", color = MMColor.textTertiary)
        ChipChoices(MonkeyExtras.heads, head) { head = it }
        ChipChoices(MonkeyExtras.eyes, eyes) { eyes = it }
        ChipChoices(MonkeyExtras.mouths, mouth) { mouth = it }
        MMButton(if (monkeyOnly) "Save monkey" else "Save profile", { model.run {
            if (!monkeyOnly) {
                var avatar = me?.text("avatar_key")
                photo?.let { path ->
                    val bytes = withContext(Dispatchers.IO) { java.io.File(path).readBytes() }
                    avatar = "$owner/${UUID.randomUUID()}.jpg"
                    model.repository.backend.upload(bytes, avatar!!, "avatars")
                }
                val profile = jsonObject("name" to name.trim(), "gym" to gym.trim(), "belt" to belt, "stripes" to stripes, "timezone" to model.timezone, "avatar_key" to avatar)
                model.command("save_profile", profile, refresh = false)
            }
            model.command("set_monkey", jsonObject("monkey" to "$mood.$fur.$hair", "extras" to "$head.$eyes.$mouth"))
            model.answerAnnouncement("monkey")
            model.answerAnnouncement("extras")
            onDone()
        } }, Modifier.fillMaxWidth(), enabled = !busy && name.isNotBlank() && name.length <= 120)
    }
}
@Composable fun ChipChoices(values: List<String>, selected: String, onSelect: (String) -> Unit) {
    Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        values.forEach { value -> MMChoiceChip(value == selected, { onSelect(value) }, value.replaceFirstChar { it.uppercase() }) }
    }
}
@Composable internal fun AccountSheet(model: MatMonkeyViewModel, snapshot: SocialSnapshot, owner: String, dismiss: () -> Unit, editMonkey: () -> Unit, review: () -> Unit, blocked: () -> Unit) {
    val context = LocalContext.current
    val me = snapshot.person(owner) ?: return
    val busy by model.busy.collectAsStateWithLifecycle()
    val board by model.openMatBoard.collectAsStateWithLifecycle()
    LaunchedEffect(owner) { model.loadOpenMats() }
    var name by rememberSaveable(owner) { mutableStateOf(me.text("name")) }
    var username by rememberSaveable(owner) { mutableStateOf(me.text("username")) }
    var gym by rememberSaveable(owner) { mutableStateOf(me.text("gym")) }
    var belt by rememberSaveable(owner) { mutableStateOf(me.text("belt")) }
    var stripes by rememberSaveable(owner) { mutableIntStateOf(me.number("stripes")) }
    var more by rememberSaveable(owner) { mutableStateOf(false) }
    var delete by rememberSaveable(owner) { mutableStateOf(false) }
    var confirm by rememberSaveable(owner) { mutableStateOf("") }
    val effectiveName = name.trim().ifBlank { me.text("name") }
    val dirty = effectiveName != me.text("name") || gym.trim() != me.text("gym") || belt != me.text("belt") || stripes != me.number("stripes")
    suspend fun saveProfile(avatar: String?) {
        require(model.owner.value == owner) { "Sign-in changed. Try again." }
        model.command("save_profile", jsonObject("name" to effectiveName, "gym" to gym.trim(), "belt" to belt,
            "stripes" to stripes, "timezone" to model.timezone, "avatar_key" to avatar))
    }
    fun leave(next: () -> Unit) {
        if (busy) return
        if (dirty) model.run {
            saveProfile(model.snapshot.value?.person(owner)?.text("avatar_key")?.ifBlank { null })
            if (model.owner.value == owner) { dismiss(); next() }
        } else { dismiss(); next() }
    }
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
        if (uri != null) model.run {
            val file = PhotoPipeline.import(context, uri, owner, square = true)
            val bytes = withContext(Dispatchers.IO) { file.readBytes() }
            val avatar = "$owner/${UUID.randomUUID()}.jpg"
            require(model.owner.value == owner) { "Sign-in changed. Try again." }
            model.repository.backend.upload(bytes, avatar, "avatars")
            saveProfile(avatar)
        }
    }
    val pickPhoto = { picker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) }
    AccountModal(onClose = { leave {} }) {
        AccountProfileForm(me, name, username, gym, belt, stripes, model.repository.backend.accountEmail.orEmpty(), busy,
            snapshot.profiles.map { it.text("gym") }.distinct(), pickPhoto, { leave(editMonkey) },
            { name = it.take(120) }, { username = it }, { gym = it }, { belt = it }, { stripes = it },
            saveUsername = { model.run {
                model.command("set_username", jsonObject("username" to username))
                if (model.owner.value == owner) {
                    username = model.snapshot.value?.person(owner)?.text("username") ?: username
                    model.message.value = "Username saved"
                }
            } },
            avatarPhoto = { avatar -> PrivatePhoto(model, avatar, "avatars", owner, Modifier.fillMaxSize()) },
        )
        ContactDiscoverySetting(model)
        if (board?.admin == true) {
            val waiting = board?.review.orEmpty().count { it.text("status") == "in_review" }
            AccountAction(if (waiting > 0) "Open mat review ($waiting waiting)" else "Open mat review", "shield", !busy) { leave(review) }
        }
        AccountCalendarSetting(model, owner)
        AccountAction("Export local sessions", "download") { model.run {
            val uid = model.owner.value ?: return@run
            val export = jsonObject("quick_logs" to model.snapshot.value?.quick_logs.orEmpty(), "local_goals" to model.repository.draft("local-goals"), "private_techniques" to model.repository.draft("private-techniques"))
            val file = withContext(Dispatchers.IO) { java.io.File(java.io.File(context.cacheDir, "exports/$uid").apply { mkdirs() }, "mat-monkey-${java.util.UUID.randomUUID()}.json").also { it.writeText(export.toString()) } }
            require(model.owner.value == uid) { "Sign-in changed. Try again." }
            val uri = androidx.core.content.FileProvider.getUriForFile(context, "${context.packageName}.files", file)
            context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("application/json").putExtra(Intent.EXTRA_STREAM, uri).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION), "Export local training"))
        } }
        AccountNotifications()
        AccountAction("Delete account", "trash-2", !busy) { confirm = ""; delete = true }
        AccountAction("Sign out", "log-out", !busy) { model.run {
            if (dirty) saveProfile(me.text("avatar_key").ifBlank { null })
            if (model.owner.value == owner) model.signOutSession()
        } }
        AccountAction("More settings", if (more) "chevron-up" else "chevron-down") { more = !more }
        if (more) {
            AccountAction("Blocked people", "shield", !busy) { leave(blocked) }
            if (BuildConfig.TERMS_URL.startsWith("https://")) AccountAction("Terms & community guidelines", "external-link") { openWeb(context, BuildConfig.TERMS_URL) }
            if (BuildConfig.PRIVACY_URL.startsWith("https://")) AccountAction("Privacy policy", "lock") { openWeb(context, BuildConfig.PRIVACY_URL) }
            AccountAction("Copy diagnostic info", "copy") {
                val info = "Mat Monkey ${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE})\n${BuildConfig.FLAVOR} / ${BuildConfig.BUILD_TYPE}\nAndroid ${android.os.Build.VERSION.RELEASE}\nPush: ${if (PushCoordinator.configured()) "configured" else "disabled"}"
                (context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager).setPrimaryClip(ClipData.newPlainText("Mat Monkey diagnostics", info))
                model.message.value = "Diagnostic info copied."
            }
        }
    }
    if (delete) AlertDialog(onDismissRequest = { delete = false }, title = { Text("Delete your account?") }, text = { Column(verticalArrangement = Arrangement.spacedBy(12.dp)) { Text("This permanently deletes your cloud account, shared training data, and media. You will also be signed out on this device. Type DELETE to continue."); MMInput(confirm, { confirm = it }, "Type DELETE") } }, confirmButton = { TextButton({ delete = false; model.deleteAccount() }, enabled = confirm == "DELETE" && !busy) { Text("Delete account") } }, dismissButton = { TextButton({ delete = false }) { Text("Keep account") } })
}

@Composable internal fun AccountProfileForm(
    me: JsonObject, name: String, username: String, gym: String, belt: String, stripes: Int, email: String,
    busy: Boolean, knownGyms: List<String>, pickPhoto: () -> Unit, onMonkey: () -> Unit,
    onName: (String) -> Unit, onUsername: (String) -> Unit, onGym: (String) -> Unit,
    onBelt: (String) -> Unit, onStripes: (Int) -> Unit, saveUsername: () -> Unit,
    avatarPhoto: @Composable (String) -> Unit,
) {
    val monkey = me.text("monkey")
    MMCard(Modifier.fillMaxWidth().clickable(enabled = !busy) { onMonkey() }) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            MMMonkey(monkey.ifBlank { "happy.ink-500.clean" }, 52.dp, me.text("monkey_extras"))
            Column(Modifier.weight(1f)) {
                Text(if (monkey.isBlank()) "Build my monkey" else "Edit my monkey", style = MaterialTheme.typography.titleMedium)
                AccountHint("Your monkey goes next to your name.")
            }
            MMIcon("chevron-right", null)
        }
    }
    val avatar = me.text("avatar_key")
    Row(Modifier.fillMaxWidth().clickable(enabled = !busy, onClick = pickPhoto), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(16.dp)) {
        Box(Modifier.size(72.dp)) {
            Box(Modifier.fillMaxSize().clip(CircleShape), contentAlignment = Alignment.Center) {
                if (avatar.isBlank()) MMAvatar(me.text("name"), Modifier.fillMaxSize())
                else avatarPhoto(avatar)
            }
            Box(Modifier.align(Alignment.BottomEnd).size(28.dp).background(MMColor.white, CircleShape), contentAlignment = Alignment.Center) { MMIcon("camera", null, Modifier.size(14.dp)) }
        }
        Column {
            Text("Profile photo", style = MaterialTheme.typography.titleSmall)
            Text(if (avatar.isBlank()) "Add a photo" else "Change photo", color = MMColor.textLink)
        }
    }
    AccountField("Name") { MMFormInput(name, onName, "", enabled = !busy, accessibilityLabel = "Name") }
    AccountField("Username") { MMFormInput(username, onUsername, "hippo", enabled = !busy, accessibilityLabel = "Username") }
    AccountHint("Use 3–40 letters, numbers or underscores. Friends can tag you with @username.")
    MMButton("Save username", saveUsername, enabled = !busy && username != me.text("username") && Regex("[A-Za-z0-9_]{3,40}").matches(username), primary = false)
    AccountField("Home gym") { GymSearchField(gym, onGym, knownGyms, "Search for your academy", formStyle = true, enabled = !busy) }
    AccountField("Email") { MMFormInput(email, {}, "", enabled = false, accessibilityLabel = "Email") }
    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) { MMIcon("lock", null, Modifier.size(14.dp)); AccountHint("Private. Only you can see this.") }
    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        AccountSelect("Belt", belt, (listOf("white", "blue", "purple", "brown", "black") + belt).distinct(), Modifier.weight(1f), !busy, onBelt)
        AccountSelect("Stripes", stripes.toString(), (0..4).map(Int::toString), Modifier.width(110.dp), !busy) { onStripes(it.toInt()) }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable internal fun AccountModal(onClose: () -> Unit, content: @Composable ColumnScope.() -> Unit) {
    val close by rememberUpdatedState(onClose)
    val sheet = rememberModalBottomSheetState(skipPartiallyExpanded = true, confirmValueChange = {
        if (it == SheetValue.Hidden) { close(); false } else true
    })
    ModalBottomSheet(onDismissRequest = onClose, sheetState = sheet, containerColor = MMColor.white,
        shape = RoundedCornerShape(topStart = MMRadius.radiusXl, topEnd = MMRadius.radiusXl)) {
        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).imePadding().padding(horizontal = 20.dp, vertical = 12.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("Account", Modifier.weight(1f), style = MaterialTheme.typography.headlineMedium)
                IconButton(onClose) { MMIcon("x", "Close account") }
            }
            content()
        }
    }
}

@Composable private fun AccountField(label: String, content: @Composable () -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(label, style = MaterialTheme.typography.titleSmall)
        content()
    }
}

@Composable internal fun AccountHint(text: String) {
    Text(text, style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
}

@Composable internal fun AccountAction(label: String, icon: String, enabled: Boolean = true, action: () -> Unit) {
    Row(Modifier.fillMaxWidth().heightIn(min = 44.dp).clickable(enabled = enabled, role = androidx.compose.ui.semantics.Role.Button, onClick = action),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        MMIcon(icon, null, Modifier.size(18.dp))
        Text(label, style = MaterialTheme.typography.titleSmall, color = if (enabled) MMColor.textPrimary else MMColor.textDisabled)
    }
}

@Composable private fun AccountSelect(label: String, value: String, options: List<String>, modifier: Modifier, enabled: Boolean, change: (String) -> Unit) {
    var expanded by remember { mutableStateOf(false) }
    Column(modifier) {
        AccountField(label) {
            Box {
                Surface(shape = RoundedCornerShape(MMRadius.radiusMd), color = MMColor.surfaceInput, border = androidx.compose.foundation.BorderStroke(1.dp, MMColor.ink900.copy(alpha = .12f))) {
                    Row(Modifier.fillMaxWidth().clickable(enabled) { expanded = true }.heightIn(min = 50.dp).padding(horizontal = 14.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text(value.replaceFirstChar(Char::uppercase), Modifier.weight(1f))
                        MMIcon("chevron-down", null, Modifier.size(16.dp))
                    }
                }
                MMDropdownMenu(expanded, { expanded = false }) { options.forEach { MMMenuItem(it.replaceFirstChar(Char::uppercase), { change(it); expanded = false }) } }
            }
        }
    }
}

@Composable private fun AccountNotifications() {
    val context = LocalContext.current
    val manager = context.getSystemService(android.app.NotificationManager::class.java)
    var allowed by remember { mutableStateOf(manager.areNotificationsEnabled()) }
    var asked by rememberSaveable { mutableStateOf(false) }
    val configured = PushCoordinator.configured()
    val request = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        asked = true
        allowed = manager.areNotificationsEnabled()
        if (granted) PushCoordinator.register(context)
    }
    androidx.lifecycle.compose.LifecycleEventEffect(androidx.lifecycle.Lifecycle.Event.ON_RESUME) {
        allowed = manager.areNotificationsEnabled()
        if (allowed && configured) PushCoordinator.register(context)
    }
    val settings = !allowed && (asked || android.os.Build.VERSION.SDK_INT < 33 || PushCoordinator.allowed(context))
    AccountAction(if (settings) "Turn on in Settings" else "Enable notifications", "bell", configured) {
        if (settings) context.startActivity(Intent(android.provider.Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(android.provider.Settings.EXTRA_APP_PACKAGE, context.packageName))
        else if (!allowed && android.os.Build.VERSION.SDK_INT >= 33) request.launch(android.Manifest.permission.POST_NOTIFICATIONS)
        else PushCoordinator.register(context)
    }
    if (!configured) AccountHint("Push notifications are unavailable in this build. Your invitations and updates are in the app.")
    else if (settings) AccountHint("Notifications are off for Mat Monkey, so you could miss an invite to train.")
}

@Composable fun BlockedPeopleScreen(model: MatMonkeyViewModel, back: () -> Unit) {
    var people by remember { mutableStateOf<List<JsonObject>?>(null) }
    var refresh by remember { mutableIntStateOf(0) }
    val owner by model.owner.collectAsStateWithLifecycle()
    LaunchedEffect(refresh) { model.run {
        val rows = model.repository.backend.rpc("blocked_people", jsonObject()).jsonArray.map { it.jsonObject }
        if (model.owner.value == owner) people = rows
    } }
    ScreenContent("Blocked people", back) {
        if (people == null) Text("Loading blocked people…")
        else if (people!!.isEmpty()) MMEmpty("A clear mat", "You haven't blocked anyone.", "shield")
        people.orEmpty().forEach { person -> MMCard {
            Text(person.text("name"), style = MaterialTheme.typography.titleMedium)
            Text("Unblocking lets you reconnect. It doesn't follow them or restore a friendship.", style = MaterialTheme.typography.bodySmall)
            MMButton("Unblock", { model.run { model.command("unblock_user", jsonObject("user_id" to person.id)); people = people.orEmpty().filterNot { it.id == person.id } } }, primary = false)
        } }
        TextButton({ refresh++ }) { Text("Refresh") }
    }
}
