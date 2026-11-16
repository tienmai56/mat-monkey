package com.tienmai.matmonkey

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.horizontalScroll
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
        if (editMonkey != null && person.text("monkey").isNotBlank()) {
            IconButton(editMonkey, Modifier.semantics { contentDescription = "Edit my monkey" }) { MMMonkey(person.text("monkey"), 28.dp, person.text("monkey_extras")) }
        } else MMMonkey(person.text("monkey"), if (large) 28.dp else 20.dp, person.text("monkey_extras"))
    }
}
@Composable fun ProfileEditor(model: MatMonkeyViewModel, snapshot: SocialSnapshot, setup: Boolean, onDone: () -> Unit, monkeyOnly: Boolean = false) {
    val owner = model.owner.collectAsStateWithLifecycle().value.orEmpty()
    val me = snapshot.person(owner)
    val context = LocalContext.current
    var name by rememberSaveable { mutableStateOf(me?.text("name").orEmpty()) }
    var gym by rememberSaveable { mutableStateOf(me?.text("gym").orEmpty()) }
    var phone by rememberSaveable { mutableStateOf("") }
    var verifiedPhone by rememberSaveable { mutableStateOf<String?>(null) }
    var phoneCode by rememberSaveable { mutableStateOf("") }
    var codeSentTo by rememberSaveable { mutableStateOf<String?>(null) }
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
    var step by rememberSaveable { mutableIntStateOf(0) }
    val busy by model.busy.collectAsStateWithLifecycle()
    LaunchedEffect(owner, setup) {
        if (setup) runCatching { model.repository.backend.confirmedPhone() }.getOrNull()?.let { confirmed -> phone = confirmed; verifiedPhone = confirmed }
    }
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri -> if (uri != null) model.run { photo = PhotoPipeline.import(context, uri, owner, square = true).absolutePath } }
    ScreenContent(if (setup) "Meet your crew" else if (monkeyOnly) "Your monkey" else "Edit profile", if (setup) null else onDone) {
        if ((!setup || step == 0) && !monkeyOnly) {
            Text("A face your partners know.", style = MaterialTheme.typography.headlineMedium)
            photo?.let { LocalPhoto(it) }
            MMButton("Choose a profile photo", { picker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) }, primary = false)
            MMInput(name, { name = it }, "Your name")
            GymSearchField(gym, { gym = it }, snapshot.profiles.map { it.text("gym") }.filter { it.isNotBlank() }.distinct())
            if (setup) {
                MMInput(phone, {
                    phone = it.filterNot(Char::isWhitespace)
                    if (phone != verifiedPhone) { codeSentTo = null; phoneCode = "" }
                }, "Phone number, including country code")
                Text("Required and private. We'll text a code to confirm it's yours before setup finishes.", style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
                if (verifiedPhone == phone && Regex("\\+[1-9][0-9]{6,14}").matches(phone)) {
                    Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                        MMIcon("circle-check", null, tint = MMColor.mint700); Text("Number confirmed", color = MMColor.mint700)
                    }
                } else if (codeSentTo == phone) {
                    MMInput(phoneCode, { phoneCode = it.filter(Char::isDigit).take(6) }, "Verification code")
                    MMButton("Confirm number", { model.run {
                        model.repository.backend.confirmPhoneCode(phone, phoneCode)
                        verifiedPhone = phone; phoneCode = ""
                    } }, Modifier.fillMaxWidth(), enabled = phoneCode.length == 6 && !busy, primary = false)
                } else MMButton("Text me a code", { model.run {
                    require(Regex("\\+[1-9][0-9]{6,14}").matches(phone)) { "Use a full international number, such as +14155552671." }
                    model.repository.backend.sendPhoneCode(phone); codeSentTo = phone
                } }, Modifier.fillMaxWidth(), enabled = Regex("\\+[1-9][0-9]{6,14}").matches(phone) && !busy, primary = false)
            }
            Text("Your belt", style = MaterialTheme.typography.titleMedium)
            ChipChoices(listOf("white", "blue", "purple", "brown", "black", "coral", "red", "grey", "yellow", "orange", "green"), belt) { belt = it }
            Text("Stripes", style = MaterialTheme.typography.titleMedium)
            ChipChoices((0..4).map(Int::toString), stripes.toString()) { stripes = it.toInt() }
        }
        if (setup && step == 0) MMButton("Meet your monkey", { step = 1 }, Modifier.fillMaxWidth(), enabled = name.isNotBlank() && name.length <= 120 && verifiedPhone == phone && !busy)
        else {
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
            if (setup) TextButton({ step = 0 }) { Text("Back to your details") }
            MMButton(if (setup) "That's my monkey" else if (monkeyOnly) "Save monkey" else "Save profile", { model.run {
                if (setup) require(verifiedPhone == phone && Regex("\\+[1-9][0-9]{6,14}").matches(phone)) { "Confirm your phone number before finishing setup." }
                if (!monkeyOnly) {
                var avatar = me?.text("avatar_key")
                photo?.let { path ->
                    val bytes = withContext(Dispatchers.IO) { java.io.File(path).readBytes() }
                    avatar = "$owner/${UUID.randomUUID()}.jpg"
                    model.repository.backend.upload(bytes, avatar!!, "avatars")
                }
                val profile = jsonObject("name" to name.trim(), "gym" to gym.trim(), "belt" to belt, "stripes" to stripes, "timezone" to model.timezone, "avatar_key" to avatar)
                model.command("save_profile", if (setup) JsonObject(profile + jsonObject("phone" to phone)) else profile, refresh = false)
                if (setup) {
                    model.contactDiscovery.value = model.repository.backend.rpc("set_contact_discovery", jsonObject("enabled" to true), owner).jsonObject
                    model.contactDiscoveryLoaded.value = true
                }
                }
                model.command("set_monkey", jsonObject("monkey" to "$mood.$fur.$hair", "extras" to "$head.$eyes.$mouth"))
                if (setup) model.completedProfileSetup()
                else { model.answerAnnouncement("monkey"); model.answerAnnouncement("extras") }
                onDone()
            } }, Modifier.fillMaxWidth(), enabled = !busy && name.isNotBlank() && name.length <= 120)
        }
        if (setup) TextButton(model::signOut) { Text("Sign out") }
    }
}
@Composable fun ChipChoices(values: List<String>, selected: String, onSelect: (String) -> Unit) {
    Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        values.forEach { value -> FilterChip(value == selected, { onSelect(value) }, { Text(value.replaceFirstChar { it.uppercase() }) }) }
    }
}
@Composable fun SettingsScreen(model: MatMonkeyViewModel, nav: NavHostController) {
    val context = LocalContext.current
    val permission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted -> if (granted) PushCoordinator.register(context) }
    var delete by remember { mutableStateOf(false) }
    var confirm by rememberSaveable { mutableStateOf("") }
    var username by rememberSaveable { mutableStateOf(model.snapshot.value?.person(model.owner.value.orEmpty())?.text("username").orEmpty()) }
    val busy by model.busy.collectAsStateWithLifecycle()
    ScreenContent("Settings", { nav.popBackStack() }) {
        val board by model.openMatBoard.collectAsStateWithLifecycle()
        LaunchedEffect(Unit) { model.loadOpenMats() }
        if (board?.admin == true) TextButton({ nav.navigate(OpenMatReview) }) { Text("Open mat review") }
        Text("Your account", style = MaterialTheme.typography.titleLarge)
        OutlinedTextField(model.repository.backend.accountEmail.orEmpty(), {}, label = { Text("Email") }, readOnly = true, modifier = Modifier.fillMaxWidth(), shape = androidx.compose.foundation.shape.RoundedCornerShape(MMRadius.radiusMd))
        ContactDiscoverySetting(model)
        MMButton("Edit profile & monkey", { nav.navigate(EditProfile) }, Modifier.fillMaxWidth(), primary = false)
        MMButton("Blocked people", { nav.navigate(BlockedPeople) }, Modifier.fillMaxWidth(), primary = false)
        MMInput(username, { username = it }, "Username")
        MMButton("Save username", { model.run { model.command("set_username", jsonObject("username" to username)); model.message.value = "Username saved." } }, enabled = Regex("[A-Za-z0-9_]{3,40}").matches(username) && !busy, primary = false)
        Text("Notifications", style = MaterialTheme.typography.titleLarge)
        if (PushCoordinator.configured()) MMButton("Enable notifications", {
            if (android.os.Build.VERSION.SDK_INT >= 33 && !PushCoordinator.allowed(context)) permission.launch(android.Manifest.permission.POST_NOTIFICATIONS)
            else PushCoordinator.register(context)
        }, primary = false)
        else Text("Your invitations and updates are available in the app. Android push will be enabled after the shared backend supports Firebase delivery.", color = MMColor.textSecondary)
        if (BuildConfig.TERMS_URL.startsWith("https://")) TextButton({ openWeb(context, BuildConfig.TERMS_URL) }) { Text("Terms & community guidelines") }
        if (BuildConfig.PRIVACY_URL.startsWith("https://")) TextButton({ openWeb(context, BuildConfig.PRIVACY_URL) }) { Text("Privacy policy") }
        TextButton({ model.run {
            val uid = model.owner.value ?: return@run
            val export = jsonObject("quick_logs" to model.snapshot.value?.quick_logs.orEmpty(), "local_goals" to model.repository.draft("local-goals"), "private_techniques" to model.repository.draft("private-techniques"))
            val file = withContext(Dispatchers.IO) { java.io.File(java.io.File(context.cacheDir, "exports/$uid").apply { mkdirs() }, "mat-monkey-${java.util.UUID.randomUUID()}.json").also { it.writeText(export.toString()) } }
            require(model.owner.value == uid) { "Sign-in changed. Try again." }
            val uri = androidx.core.content.FileProvider.getUriForFile(context, "${context.packageName}.files", file)
            context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("application/json").putExtra(Intent.EXTRA_STREAM, uri).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION), "Export local training"))
        } }) { MMIcon("download", null); Text("Export local training") }
        MMButton("Copy diagnostic info", {
            val info = "Mat Monkey ${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE})\n${BuildConfig.FLAVOR} / ${BuildConfig.BUILD_TYPE}\nAndroid ${android.os.Build.VERSION.RELEASE}\nPush: ${if (PushCoordinator.configured()) "configured" else "disabled pending provider rollout"}"
            (context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager).setPrimaryClip(ClipData.newPlainText("Mat Monkey diagnostics", info))
            model.message.value = "Diagnostic info copied."
        }, primary = false)
        MMButton("Sign out", model::signOut, Modifier.fillMaxWidth(), enabled = !busy, primary = false)
        TextButton({ delete = true }) { Text("Delete my account", color = MMColor.danger500) }
        Text("${BuildConfig.VERSION_NAME} · ${BuildConfig.FLAVOR}", style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
    }
    if (delete) AlertDialog(onDismissRequest = { delete = false }, title = { Text("Delete your account?") }, text = { Column(verticalArrangement = Arrangement.spacedBy(12.dp)) { Text("This permanently deletes your cloud account, shared training data, and media. You will also be signed out on this device. Type DELETE to continue."); MMInput(confirm, { confirm = it }, "Type DELETE") } }, confirmButton = { TextButton({ delete = false; model.deleteAccount() }, enabled = confirm == "DELETE" && !busy) { Text("Delete account") } }, dismissButton = { TextButton({ delete = false }) { Text("Keep account") } })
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
