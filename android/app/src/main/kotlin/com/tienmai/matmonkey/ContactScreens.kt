package com.tienmai.matmonkey

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.ContactsContract
import android.provider.ContactsContract.CommonDataKinds.Phone
import android.telephony.PhoneNumberUtils
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.tienmai.matmonkey.design.*
import com.tienmai.matmonkey.model.*
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.*
import java.util.Locale

internal suspend fun readRollCallContacts(context: Context): List<RollCallContact> = withContext(Dispatchers.IO) {
    val rows = mutableListOf<RollCallContact>()
    context.contentResolver.query(Phone.CONTENT_URI, arrayOf(Phone.CONTACT_ID, Phone.DISPLAY_NAME, Phone.NUMBER), null, null, Phone.DISPLAY_NAME + " ASC")?.use { cursor ->
        while (cursor.moveToNext()) {
            val normalized = PhoneNumberUtils.formatNumberToE164(cursor.getString(2), Locale.getDefault().country)
            if (normalized != null) rows += RollCallContact(cursor.getString(0), cursor.getString(1).orEmpty(), normalized)
        }
    }
    rows.distinctBy { it.phone }
}

@Composable fun ContactSuggestionSyncEffect(model: MatMonkeyViewModel, owner: String) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val request by model.requestContactPermission.collectAsStateWithLifecycle()
    val launcher = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        model.finishContactPermissionPrompt()
        if (granted) scope.launch { runCatching { model.syncContactSuggestions(context, force = true) } }
    }
    LaunchedEffect(owner) {
        model.loadContactDiscovery()
        model.snapshot.value?.let { model.checkAnnouncement(it, owner) }
        if (context.checkSelfPermission(Manifest.permission.READ_CONTACTS) == PackageManager.PERMISSION_GRANTED) runCatching { model.syncContactSuggestions(context) }
    }
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) {
        if (context.checkSelfPermission(Manifest.permission.READ_CONTACTS) == PackageManager.PERMISSION_GRANTED) {
            scope.launch { runCatching { model.syncContactSuggestions(context) } }
        }
    }
    LaunchedEffect(request, owner) {
        if (!request) return@LaunchedEffect
        if (context.checkSelfPermission(Manifest.permission.READ_CONTACTS) == PackageManager.PERMISSION_GRANTED) {
            model.finishContactPermissionPrompt()
            runCatching { model.syncContactSuggestions(context, force = true) }
        } else launcher.launch(Manifest.permission.READ_CONTACTS)
    }
}

@Composable fun RollCallScreen(model: MatMonkeyViewModel, snapshot: SocialSnapshot, owner: String, back: () -> Unit) {
    val context = LocalContext.current
    var permission by remember { mutableStateOf(context.checkSelfPermission(Manifest.permission.READ_CONTACTS) == PackageManager.PERMISSION_GRANTED) }
    var contacts by remember(owner) { mutableStateOf(emptyList<RollCallContact>()) }
    var matches by remember(owner) { mutableStateOf<List<JsonObject>?>(null) }
    var denied by rememberSaveable { mutableStateOf(false) }
    var trigger by remember { mutableIntStateOf(0) }
    var query by rememberSaveable(owner) { mutableStateOf("") }
    var leftOut by rememberSaveable(owner) { mutableStateOf(emptySet<String>()) }

    val busy by model.busy.collectAsStateWithLifecycle()
    val requester = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted -> permission = granted; denied = !granted; if (granted) trigger++ }
    LaunchedEffect(owner, permission, trigger) {
        if (permission) model.run {
            val local = readRollCallContacts(context)
            val found = mutableListOf<JsonObject>()
            // The server accepts 1,000 per request, 5,000 per member per day.
            require(local.size <= 5000) { "Choose a smaller address book to check up to 5,000 numbers per day." }
            for (batch in local.map { it.phone }.distinct().chunked(1000)) {
                val result = model.repository.backend.rpc("match_contacts", jsonObject("phones" to batch), owner).jsonArray.map { it.jsonObject }
                if (model.owner.value != owner) return@run
                found += result
            }
            if (model.owner.value == owner) { contacts = local; matches = found; model.saveContactSuggestions(found, owner) }
        }
    }
    val onboarding by model.showOnboardingContacts.collectAsStateWithLifecycle()
    fun finish() { back(); if (onboarding) model.finishContactOnboarding() }
    androidx.activity.compose.BackHandler(onboarding) { finish() }
    ScreenContent("Roll call", if (onboarding) ({ finish() }) else back) {
        if (onboarding) TextButton({ finish() }) { Text("Skip to widget setup") }
        Text("Find your people on the mat.", style = MaterialTheme.typography.headlineMedium)
        if (!permission) MMButton("Check my contacts", { requester.launch(Manifest.permission.READ_CONTACTS) }, Modifier.fillMaxWidth(), enabled = !busy)
        if (denied) {
            Text("Contacts are off for Mat Monkey. You can still connect by QR code or username.")
            TextButton({ context.startActivity(Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:${context.packageName}"))) }) { Text("Open app settings") }
        }
        val connected = snapshot.connectionIDs(owner).toSet()
        val result = RollCallResult.build(contacts, matches.orEmpty(), owner)
        val filtered = result.searching(query)
        val newPartners = result.newPartners(connected)
        val visibleNew = filtered.newPartners(connected)
        val existing = filtered.trainingPartners(connected)
        val selected = newPartners.filterNot { it.id in leftOut }
        if (matches != null) {
            OutlinedTextField(query, { query = it }, label = { Text("Search name, username or phone") }, singleLine = true,
                modifier = Modifier.fillMaxWidth(), shape = androidx.compose.foundation.shape.RoundedCornerShape(MMRadius.radiusMd),
                trailingIcon = { if (query.isNotEmpty()) IconButton({ query = "" }) { MMIcon("x", "Clear contact search") } })
            if (existing.isNotEmpty()) {
                Text("Your training partners · ${existing.size}", style = MaterialTheme.typography.titleMedium)
                existing.forEach { match -> MMCard {
                    MemberName(match.person)
                    Text("In your contacts as ${match.contactName}", color = MMColor.textTertiary)
                    MMButton("Following", { model.run { model.command("set_follow", jsonObject("user_id" to match.id, "follow" to false)) } }, primary = false, enabled = !busy)
                } }
            }
            if (query.isNotBlank() && filtered.matches.isEmpty())
                MMEmpty("No contacts found", "Try another name or clear your search.", "search")
            if (newPartners.isNotEmpty()) {
                Text("New training partners · ${visibleNew.size}", style = MaterialTheme.typography.titleMedium)
                TextButton({ leftOut = RollCallResult.toggleVisible(leftOut, visibleNew) }, enabled = visibleNew.isNotEmpty()) {
                    val allPicked = visibleNew.none { it.id in leftOut }
                    Text(if (query.isNotBlank()) if (allPicked) "Clear results" else "Select results" else if (allPicked) "Clear all" else "Select all")
                }
            }
            visibleNew.forEach { match -> MMCard {
                Row {
                    Column(Modifier.weight(1f)) {
                        MemberName(match.person)
                        Text("In your contacts as ${match.contactName}", color = MMColor.textTertiary)
                    }
                    Checkbox(match.id !in leftOut, { checked -> leftOut = if (checked) leftOut - match.id else leftOut + match.id })
                }
            } }
            if (true) {
                MMButton(if (newPartners.isEmpty()) "Continue" else "Follow ${selected.size} ${if (selected.size == 1) "partner" else "partners"}", { model.run {
                    try {
                        for (match in selected) model.command("follow_username", jsonObject("username" to match.person.text("username"), "user_id" to match.id), refresh = false)
                    } finally { if (selected.isNotEmpty()) model.repository.refresh() }
                    finish()
                } }, Modifier.fillMaxWidth(), enabled = !busy && (newPartners.isEmpty() || selected.isNotEmpty()))
                if (newPartners.isNotEmpty()) TextButton({ finish() }) { Text("Skip for now") }
            }
        } else if (permission) {
            Text(if (busy) "Checking your crew…" else "Your contacts haven't loaded yet.")
            TextButton({ trigger++ }, enabled = !busy) { Text("Check again") }
        }
        ContactDiscoverySetting(model)
        MMButton(if (onboarding) "Continue to widgets" else "Done", { finish() }, Modifier.fillMaxWidth(), primary = false)
    }
}

@Composable fun ContactDiscoverySetting(model: MatMonkeyViewModel, prompt: Boolean = false) {
    val owner by model.owner.collectAsStateWithLifecycle()
    val sharedState by model.contactDiscovery.collectAsStateWithLifecycle()
    var state by remember(owner) { mutableStateOf<JsonObject?>(sharedState) }
    var phone by rememberSaveable { mutableStateOf("") }
    var code by rememberSaveable { mutableStateOf("") }
    var sent by rememberSaveable { mutableStateOf(false) }
    var editing by rememberSaveable { mutableStateOf(false) }
    var unavailable by remember(owner) { mutableStateOf(false) }
    LaunchedEffect(owner) { model.loadContactDiscovery(force = true); state = model.contactDiscovery.value; unavailable = model.contactDiscovery.value == null }
    LaunchedEffect(sharedState) { if (sharedState != null) { state = sharedState; unavailable = false } }
    LaunchedEffect(state, prompt) { if (prompt && state?.flag("phone_confirmed") == false) editing = true }
    var privacy by rememberSaveable(owner) { mutableStateOf(false) }
    val busy by model.busy.collectAsStateWithLifecycle()
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(Modifier.fillMaxWidth()) {
            Text("Find me by number", Modifier.align(androidx.compose.ui.Alignment.CenterVertically), style = MaterialTheme.typography.titleSmall)
            IconButton({ privacy = true }) { MMIcon("info", "About number discovery", Modifier.size(16.dp)) }
            Spacer(Modifier.weight(1f))
            Switch(state?.flag("discoverable") == true, { enabled ->
                if (enabled && state?.flag("phone_confirmed") != true) editing = true
                else model.run {
                    val uid = owner ?: return@run
                    state = model.repository.backend.rpc("set_contact_discovery", jsonObject("enabled" to enabled), uid).jsonObject
                    if (model.owner.value == uid) model.contactDiscovery.value = state
                }
            }, enabled = !busy && !unavailable && state != null, modifier = Modifier.semantics { contentDescription = "Find me by number" })
        }
        AccountHint("Teammates with your number can see you in suggestions. Your number stays private.")
        if (state?.flag("phone_confirmed") == true && !editing) Row(verticalAlignment = androidx.compose.ui.Alignment.CenterVertically) {
            MMIcon("circle-check", null, Modifier.size(16.dp), MMColor.mint700)
            Text("Number ending ${state?.text("phone_hint")}", Modifier.weight(1f).padding(start = 6.dp))
            TextButton({ editing = true }, enabled = !busy) { Text("Change") }
        }
        if (unavailable) Text("Contact matching isn't available on this backend yet.", style = MaterialTheme.typography.bodySmall)
        if (editing) {
            TextButton({ editing = false; phone = ""; code = ""; sent = false }, enabled = !busy) { Text("Cancel") }
            MMInput(phone, { phone = it }, "Phone number, including country code")
            MMButton(if (sent) "Resend code" else "Send code", { model.run {
                require(Regex("\\+[1-9][0-9]{6,14}").matches(phone)) { "Use a full international number, such as +14155552671." }
                model.repository.backend.sendPhoneCode(phone); sent = true
            } }, primary = false)
            if (sent) {
                MMInput(code, { code = it }, "SMS verification code")
                MMButton("Confirm & let partners find me", { model.run {
                    val uid = owner ?: return@run
                    model.repository.backend.confirmPhoneCode(phone, code)
                    state = model.repository.backend.rpc("set_contact_discovery", jsonObject("enabled" to true), uid).jsonObject
                    if (model.owner.value != uid) return@run
                    model.contactDiscovery.value = state; model.answerAnnouncement("phone")
                    editing = false; phone = ""; code = ""
                } }, enabled = code.length >= 6)
            }
        }
    }
    if (privacy) MMSheet(onDismissRequest = { privacy = false }) {
        Column(
            Modifier.fillMaxWidth().padding(horizontal = 20.dp).padding(bottom = 34.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            MMDialogHeader("Find me by number", onClose = { privacy = false })
            Text(
                "Teammates who have your number can see you in their Activity suggestions. They see your name, gym and belt, never your number.",
                style = MaterialTheme.typography.bodyMedium,
                color = MMColor.textSecondary,
            )
            Text(
                "Mat Monkey uses a scrambled copy of your confirmed number for matching and never texts your contacts. Turning this off takes you out of matches straight away.",
                style = MaterialTheme.typography.bodyMedium,
                color = MMColor.textSecondary,
            )
            MMDialogAction("Done", { privacy = false }, Modifier.fillMaxWidth())
        }
    }
}
