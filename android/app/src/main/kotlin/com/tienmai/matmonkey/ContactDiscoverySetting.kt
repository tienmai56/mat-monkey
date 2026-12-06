package com.tienmai.matmonkey

import androidx.compose.animation.core.animateDpAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.contentType
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.unit.IntOffset
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewModelScope
import com.tienmai.matmonkey.design.*
import com.tienmai.matmonkey.model.*
import kotlinx.coroutines.launch
import kotlinx.coroutines.CoroutineScope
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonObject
import java.util.Locale

private fun JsonObject.discoveryStatus() = ContactDiscoveryStatus(flag("phone_confirmed"), flag("discoverable"), text("phone_hint"))

@Composable fun ContactDiscoverySetting(model: MatMonkeyViewModel) {
    val owner by model.owner.collectAsStateWithLifecycle()
    val shared by model.contactDiscovery.collectAsStateWithLifecycle()
    val loaded by model.contactDiscoveryLoaded.collectAsStateWithLifecycle()
    val uid = owner ?: return
    key(uid) {
        val scope = rememberCoroutineScope()
        val flow = remember(uid) {
            ContactDiscoveryFlow(
                initial = shared?.discoveryStatus(),
                isCurrentAccount = { model.owner.value == uid && model.repository.backend.identity == uid },
                sendCode = { model.repository.backend.sendPhoneCode(it) },
                confirmCode = { number, code ->
                    // Auth may already have accepted this OTP before a save failed or the activity restarted.
                    if (model.repository.backend.confirmedPhone() != number) model.repository.backend.confirmPhoneCode(number, code)
                },
                saveDiscovery = { enabled ->
                    model.repository.backend.rpc("set_contact_discovery", jsonObject("enabled" to enabled), uid).jsonObject.discoveryStatus()
                },
                onSaved = { status, confirmed ->
                    model.publishContactDiscovery(jsonObject("phone_confirmed" to status.confirmed, "discoverable" to status.discoverable, "phone_hint" to status.hint))
                    model.message.value = if (confirmed) "Number confirmed. Teammates can find you"
                        else if (status.discoverable) "Teammates can find you by number" else "You're out of contact suggestions"
                    if (confirmed) model.answerAnnouncement("phone")
                },
            )
        }
        // Reconcile Auth/server changes after an interrupted verification or a lost save response.
        LaunchedEffect(uid) { model.loadContactDiscovery(force = true) }
        LaunchedEffect(shared) { flow.refresh(shared?.discoveryStatus()) }
        ContactDiscoveryContent(flow, unavailable = loaded && shared == null,
            retry = { scope.launch { model.loadContactDiscovery(force = true) } },
            operationScope = model.viewModelScope)
    }
}

/** Shared by production Settings/Roll call and isolated runtime fixtures. */
@Composable internal fun ContactDiscoveryContent(
    flow: ContactDiscoveryFlow,
    unavailable: Boolean = false,
    retry: () -> Unit = {},
    operationScope: CoroutineScope? = null,
) {
    val state by flow.state.collectAsStateWithLifecycle()
    val uiScope = rememberCoroutineScope()
    // Like the iOS account task, a save must survive closing Account or rotating the activity.
    val scope = operationScope ?: uiScope
    var privacy by rememberSaveable { mutableStateOf(false) }
    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Text("Find me by number", Modifier.weight(1f), style = MaterialTheme.typography.titleSmall.copy(fontSize = 14.sp, lineHeight = 17.sp))
            IconButton({ privacy = true }, Modifier.size(44.dp)) {
                MMIcon("info", "About finding you by number", Modifier.size(16.dp))
            }
            DiscoverySwitch(state.status?.discoverable == true, !state.busy && state.status != null) {
                scope.launch { flow.toggle(it) }
            }
        }
        Text("Teammates with your number can see you in suggestions. Your number stays private.",
            style = MaterialTheme.typography.bodySmall.copy(fontSize = 13.sp, lineHeight = 18.sp), color = MMColor.textTertiary)
        if (state.status?.confirmed == true) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                Row(Modifier.weight(1f).semantics(mergeDescendants = true) {
                    contentDescription = "Confirmed number ending ${state.status?.hint}"
                }, verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    MMIcon("circle-check", null, Modifier.size(14.dp), MMColor.mint700)
                    Text("Number ending ${state.status?.hint}", style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
                }
                MMButton("Change", flow::changeNumber, enabled = !state.busy, primary = false)
            }
        }
        if (unavailable) {
            Text("Couldn't load this setting. Check your connection and try again.", style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
            TextButton(retry) { Text("Try again") }
        }
        if (!state.confirming) state.problem?.let { Text(it, color = MMColor.danger500, style = MaterialTheme.typography.bodySmall) }
    }
    if (state.confirming) DiscoverySheet(flow::dismiss, state.busy) { PhoneConfirmationContent(flow, operationScope = scope) }
    if (privacy) DiscoverySheet({ privacy = false }) {
        Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
            MMDialogHeader("Find me by number", onClose = { privacy = false })
            Text("Teammates who have your number can see you in their Activity suggestions. They see your name, gym and belt, never your number.", color = MMColor.textSecondary)
            Text("Mat Monkey uses a scrambled copy of your confirmed number for matching and never texts your contacts. Turning this off takes you out of matches straight away.", color = MMColor.textSecondary)
            MMButton("Done", { privacy = false }, Modifier.fillMaxWidth(), primary = false)
        }
    }
}

@Composable private fun DiscoverySwitch(checked: Boolean, enabled: Boolean, onChange: (Boolean) -> Unit) {
    val offset by animateDpAsState(if (checked) 20.dp else 0.dp, label = "Discovery switch")
    Box(Modifier.size(52.dp, 44.dp).toggleable(checked, enabled = enabled, role = Role.Switch, onValueChange = onChange)
        .semantics { contentDescription = "Find me by number" }.alpha(if (enabled) 1f else .48f), contentAlignment = Alignment.CenterStart) {
        Box(Modifier.size(52.dp, 32.dp).background(if (checked) MMColor.accent else MMColor.controlOff, CircleShape)) {
            Box(Modifier.padding(3.dp).offset { IntOffset(offset.roundToPx(), 0) }.size(26.dp).shadow(2.dp, CircleShape).background(MMColor.white, CircleShape))
        }
    }
}

@Composable private fun DiscoverySheet(dismiss: () -> Unit, busy: Boolean = false, content: @Composable () -> Unit) {
    MMSheet(onDismissRequest = dismiss, dismissEnabled = !busy, skipPartiallyExpanded = true) {
        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).imePadding()
            .padding(horizontal = 20.dp).padding(bottom = 20.dp)) { content() }
    }
}

@Composable private fun PhoneConfirmationContent(flow: ContactDiscoveryFlow, dismiss: () -> Unit = flow::dismiss, operationScope: CoroutineScope? = null) {
    val state by flow.state.collectAsStateWithLifecycle()
    val uiScope = rememberCoroutineScope()
    val scope = operationScope ?: uiScope
    var phone by rememberSaveable { mutableStateOf("") }
    var code by rememberSaveable(state.sentTo) { mutableStateOf("") }
    val sentTo = state.sentTo
    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(16.dp)) {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(if (sentTo == null) "Step 1 of 2" else "Step 2 of 2", style = MaterialTheme.typography.bodySmall.copy(fontWeight = FontWeight.SemiBold), color = MMColor.textTertiary)
            Text(if (sentTo == null) "Add your number" else "Check your texts", style = MaterialTheme.typography.headlineMedium.copy(fontSize = 28.sp, letterSpacing = (-.84).sp))
            Text(if (sentTo == null) "Confirming proves the number is yours, so no one can pose as you in someone else's contacts."
                else "Enter the 6-digit code sent to $sentTo.", style = MaterialTheme.typography.bodyMedium, color = MMColor.textSecondary)
        }
        val label = if (sentTo == null) "Mobile number" else "Code"
        Text(label, style = MaterialTheme.typography.bodySmall.copy(fontWeight = FontWeight.SemiBold))
        OutlinedTextField(
            value = if (sentTo == null) phone else code,
            onValueChange = { if (sentTo == null) phone = it else code = it.filter { digit -> digit in '0'..'9' }.take(6); flow.clearProblem() },
            modifier = Modifier.fillMaxWidth().semantics {
                contentDescription = label
                contentType = if (sentTo == null) ContentType.PhoneNumberNational else ContentType.SmsOtpCode
            },
            enabled = !state.busy, singleLine = true,
            placeholder = { Text(if (sentTo == null) "+1 555 123 4567" else "123456") },
            keyboardOptions = KeyboardOptions(keyboardType = if (sentTo == null) KeyboardType.Phone else KeyboardType.NumberPassword),
            shape = RoundedCornerShape(MMRadius.radiusMd), isError = state.problem != null,
            colors = OutlinedTextFieldDefaults.colors(unfocusedBorderColor = MMColor.ink900.copy(alpha = .12f), focusedBorderColor = MMColor.borderFocus),
        )
        state.problem?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = MMColor.danger500) }
            ?: if (sentTo == null) Text("Leave off the country code and your region's is used.", style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
                else Spacer(Modifier.height(0.dp))
        if (sentTo == null) {
            MMButton(if (state.busy) "Sending…" else "Send code", {
                scope.launch { flow.send(PhoneDiscoveryPolicy.e164(phone, PhoneDiscoveryPolicy.callingCodes[Locale.getDefault().country] ?: "1")) }
            }, Modifier.fillMaxWidth(), enabled = !state.busy && phone.count(Char::isDigit) >= 7)
            TextButton(dismiss, Modifier.fillMaxWidth(), enabled = !state.busy) { Text("Cancel") }
        } else {
            MMButton(if (state.busy) "Confirming…" else "Confirm my number", { scope.launch { flow.confirm(code) } },
                Modifier.fillMaxWidth(), enabled = !state.busy && code.length == 6)
            TextButton({ flow.differentNumber() }, Modifier.fillMaxWidth(), enabled = !state.busy) { Text("Use a different number") }
        }
    }
}
