package com.tienmai.matmonkey

import android.provider.Settings
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.tienmai.matmonkey.design.*
import com.tienmai.matmonkey.model.*
import com.tienmai.matmonkey.network.CloudError
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.text.Collator
import java.util.Locale

@Composable
internal fun PhoneDiscoveryIntroduction(model: MatMonkeyViewModel, owner: String?) {
    if (owner == null) return
    PhoneDiscoverySheet(
        onLater = { if (model.owner.value == owner) model.answerAnnouncement("phone") },
        sendCode = { model.sendDiscoveryCode(owner, it) },
        confirmNumber = { phone, code -> model.verifyDiscoveryNumber(owner, phone, code) },
        onDone = {
            if (model.owner.value == owner) {
                model.message.value = "Number confirmed. Teammates can find you"
                model.answerAnnouncement("phone")
            }
        },
    )
}

/** Production iOS PhoneDiscoveryPromptSheet, with Android keyboard and accessibility support. */
@Composable
internal fun PhoneDiscoverySheet(
    onLater: () -> Unit,
    sendCode: suspend (String) -> Unit,
    confirmNumber: suspend (String, String) -> Unit,
    onDone: () -> Unit,
    account: Boolean = false,
) {
    var region by rememberSaveable { mutableStateOf(Locale.getDefault().country.takeIf { it in PhoneDiscoveryPolicy.callingCodes } ?: "US") }
    var phone by rememberSaveable { mutableStateOf("") }
    var code by rememberSaveable { mutableStateOf("") }
    var sentTo by rememberSaveable { mutableStateOf<String?>(null) }
    var problem by rememberSaveable { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val focus = LocalFocusManager.current
    val callingCode = PhoneDiscoveryPolicy.callingCodes.getValue(region)
    fun submit() {
        if (busy) return
        val destination = sentTo
        val number = destination ?: PhoneDiscoveryPolicy.e164(phone, callingCode)
        if (number == null) { problem = "That doesn't look like a full mobile number."; return }
        val digits = PhoneDiscoveryPolicy.digits(code)
        if (destination != null && digits.length != 6) { problem = "Enter the 6-digit code."; return }
        focus.clearFocus()
        busy = true
        problem = null
        scope.launch {
            try {
                if (destination == null) { sendCode(number); sentTo = number }
                else { confirmNumber(number, digits); onDone() }
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (error: Exception) {
                problem = (error as? CloudError)?.message ?: "Could not connect. Check your connection and try again."
            } finally { busy = false }
        }
    }
    val verifying = sentTo != null
    val canSubmit = !busy && if (verifying) code.length == 6 else PhoneDiscoveryPolicy.digits(phone).length >= 7
    val secondaryAction = {
        if (!verifying) onLater() else { sentTo = null; code = ""; problem = null }
    }
    val field: @Composable () -> Unit = {
        key(verifying) {
            DiscoveryNumberField(
                verifying = verifying, value = if (verifying) code else phone,
                onChange = { if (verifying) code = PhoneDiscoveryPolicy.digits(it) else phone = it; problem = null },
                region = region, onRegion = { region = it; problem = null }, busy = busy,
                problem = problem, onSubmit = ::submit, account = account,
            )
        }
    }
    if (account) {
        val title = if (verifying) "Check your texts" else "Add your number"
        MMSheet(onDismissRequest = onLater, dismissEnabled = !busy, skipPartiallyExpanded = true) {
            Column(
                Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).imePadding()
                    .padding(horizontal = 20.dp).padding(bottom = 24.dp).semantics { paneTitle = title },
                verticalArrangement = Arrangement.spacedBy(16.dp),
            ) {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(if (verifying) "Step 2 of 2" else "Step 1 of 2", style = MaterialTheme.typography.bodySmall.copy(fontWeight = FontWeight.SemiBold), color = MMColor.textTertiary)
                    Text(title, Modifier.semantics { heading() }, style = MaterialTheme.typography.headlineMedium.copy(fontSize = 28.sp, lineHeight = 30.sp, letterSpacing = (-.84).sp))
                    Text(sentTo?.let { "Enter the 6-digit code sent to $it." }
                        ?: "Confirming proves the number is yours, so no one can pose as you in someone else's contacts.",
                        style = MaterialTheme.typography.bodyMedium, color = MMColor.textSecondary)
                }
                field()
                SetupButton(if (verifying) "Confirm my number" else "Send code", ::submit, Modifier.fillMaxWidth(), height = 56.dp, enabled = canSubmit)
                SetupButton(if (verifying) "Use a different number" else "Cancel", secondaryAction, Modifier.fillMaxWidth(), SetupButtonVariant.Ghost, enabled = !busy)
            }
        }
        return
    }
    MMSheet(onDismissRequest = onLater, dismissEnabled = !busy, skipPartiallyExpanded = true, containerColor = MMColor.bgApp) {
        Column(Modifier.fillMaxWidth().fillMaxHeight(.95f).semantics { paneTitle = "Let your crew find you" }) {
            Column(
                Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = 16.dp).padding(top = 12.dp, bottom = 16.dp),
                verticalArrangement = Arrangement.spacedBy(16.dp),
            ) {
                FindYourCrewArt()
                Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text("One quick thing", Modifier.fillMaxWidth(), style = MaterialTheme.typography.bodySmall.copy(fontSize = 12.sp, fontWeight = FontWeight.Bold), color = MMColor.textAccent, textAlign = TextAlign.Center)
                    Text(if (sentTo == null) "Let your crew find you." else "Check your texts.", Modifier.fillMaxWidth().semantics { heading() }, style = MaterialTheme.typography.headlineMedium.copy(fontSize = 30.sp, lineHeight = 31.5.sp, letterSpacing = (-.9).sp), textAlign = TextAlign.Center)
                    Text(
                        sentTo?.let { "Enter the 6-digit code sent to ${PhoneDiscoveryPolicy.maskedDestination(it)}." }
                            ?: "Add and confirm your number. Training partners who already have it can find you on Mat Monkey.",
                        Modifier.fillMaxWidth(), style = MaterialTheme.typography.bodyLarge.copy(fontSize = 17.sp, lineHeight = 24.65.sp), color = MMColor.textSecondary, textAlign = TextAlign.Center,
                    )
                }
                field()
            }
            Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                SetupButton(
                    if (sentTo == null) { if (busy) "Sending…" else "Text me a code" } else { if (busy) "Confirming…" else "Confirm my number" },
                    ::submit, Modifier.fillMaxWidth(),
                    height = 56.dp,
                    enabled = canSubmit,
                )
                TextButton(
                    onClick = secondaryAction,
                    modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp), enabled = !busy,
                    colors = ButtonDefaults.textButtonColors(contentColor = MMColor.textPrimary),
                ) { Text(if (sentTo == null) "Maybe later" else "Use a different number", style = MaterialTheme.typography.labelLarge) }
            }
        }
    }
}

@Composable
private fun DiscoveryNumberField(
    verifying: Boolean, value: String, onChange: (String) -> Unit, region: String, onRegion: (String) -> Unit,
    busy: Boolean, problem: String?, onSubmit: () -> Unit, account: Boolean,
) {
    var menu by remember { mutableStateOf(false) }
    var focused by remember { mutableStateOf(false) }
    val requester = remember { FocusRequester() }
    val reveal = remember { BringIntoViewRequester() }
    val locale = Locale.getDefault()
    val countries = remember(locale) {
        val collator = Collator.getInstance(locale)
        PhoneDiscoveryPolicy.callingCodes.keys.sortedWith { a, b -> collator.compare(Locale.Builder().setRegion(a).build().getDisplayCountry(locale), Locale.Builder().setRegion(b).build().getDisplayCountry(locale)) }
    }
    val label = if (!verifying) "Mobile number" else if (account) "Code" else "Verification code"
    val shape = RoundedCornerShape(14.dp)
    Column(Modifier.bringIntoViewRequester(reveal), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(3.dp)) {
            Text(label, Modifier.clearAndSetSemantics {}, style = MaterialTheme.typography.titleSmall.copy(fontSize = 14.sp, lineHeight = 16.8.sp))
            if (!account) Text("*", style = MaterialTheme.typography.titleSmall.copy(fontSize = 14.sp, lineHeight = 16.8.sp), color = MMColor.danger500, modifier = Modifier.clearAndSetSemantics {})
        }
        Box {
            if (focused && problem == null) Box(Modifier.matchParentSize().graphicsLayer { scaleX = (size.width + 8.dp.toPx()) / size.width; scaleY = (size.height + 8.dp.toPx()) / size.height }.background(MMColor.accentTint, RoundedCornerShape(18.dp)))
            Row(
                Modifier.fillMaxWidth().background(MMColor.surfaceInput, shape)
                    .border(1.5.dp, if (problem != null) MMColor.danger500 else if (focused) MMColor.borderFocus else MMColor.ink900.copy(alpha = .12f), shape),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                if (!verifying && !account) {
                    Box {
                        Row(
                            Modifier.widthIn(min = 68.dp).heightIn(min = 50.dp).clickable(enabled = !busy, role = Role.Button) { menu = true }
                                .semantics { contentDescription = "Country calling code, plus ${PhoneDiscoveryPolicy.callingCodes.getValue(region)}" }.padding(horizontal = 8.dp),
                            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp, Alignment.CenterHorizontally),
                        ) {
                            Text("+${PhoneDiscoveryPolicy.callingCodes.getValue(region)}", style = MaterialTheme.typography.bodyMedium.copy(fontSize = 16.sp, fontWeight = FontWeight.SemiBold))
                            MMIcon("chevron-down", null, Modifier.size(14.dp), MMColor.textTertiary)
                        }
                        MMDropdownMenu(menu, { menu = false }) {
                            countries.forEach { iso ->
                                MMMenuItem("${Locale.Builder().setRegion(iso).build().getDisplayCountry(locale)} +${PhoneDiscoveryPolicy.callingCodes.getValue(iso)}", { menu = false; onRegion(iso) })
                            }
                        }
                    }
                    Box(Modifier.width(1.dp).height(26.dp).background(MMColor.ink900.copy(alpha = .12f)))
                }
                BasicTextField(
                    value, onChange,
                    Modifier.weight(1f).heightIn(min = 50.dp).focusRequester(requester).onFocusChanged { focused = it.isFocused }.semantics {
                        contentDescription = label
                        stateDescription = "Required"
                        contentType = if (verifying) ContentType.SmsOtpCode else ContentType.PhoneNumberNational
                        if (problem != null) error(problem)
                    },
                    enabled = !busy, singleLine = true,
                    textStyle = MaterialTheme.typography.bodyMedium.copy(fontSize = 16.sp, color = MMColor.textPrimary), cursorBrush = SolidColor(MMColor.accent),
                    keyboardOptions = KeyboardOptions(keyboardType = if (verifying) KeyboardType.Number else KeyboardType.Phone, imeAction = ImeAction.Done),
                    keyboardActions = KeyboardActions(onDone = { onSubmit() }),
                    decorationBox = { field ->
                        Box(Modifier.padding(horizontal = if (verifying || account) 16.dp else 8.dp), contentAlignment = Alignment.CenterStart) {
                            if (value.isEmpty()) Text(if (verifying) "123456" else if (account) "+1 555 123 4567" else "(555) 123-4567", style = MaterialTheme.typography.bodyMedium.copy(fontSize = 16.sp), color = MMColor.textTertiary)
                            field()
                        }
                    },
                )
            }
        }
        if (problem != null) Text(problem, Modifier.semantics { liveRegion = LiveRegionMode.Polite }, style = MaterialTheme.typography.bodySmall.copy(fontSize = 13.sp), color = MMColor.danger500)
        else if (account) {
            if (!verifying) AccountHint("Leave off the country code and your region's is used.")
        } else Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
            if (!verifying) MMIcon("lock", null, Modifier.size(14.dp), MMColor.textTertiary)
            Text(if (verifying) "You can turn this off anytime in Account." else "Private. Used only to match you with people who already have it.", style = MaterialTheme.typography.bodySmall.copy(fontSize = 13.sp, lineHeight = 16.9.sp), color = MMColor.textTertiary)
        }
    }
    LaunchedEffect(verifying) { if (account || verifying) requester.requestFocus() }
    LaunchedEffect(problem) {
        if (problem != null) {
            withFrameNanos { }
            reveal.bringIntoView()
        }
    }
}

@Composable
private fun FindYourCrewArt() {
    val context = LocalContext.current
    val animate = remember(context) { runCatching { Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) > 0f }.getOrDefault(true) }
    Box(Modifier.fillMaxWidth().height(176.dp).clip(RoundedCornerShape(28.dp)).background(MMColor.paper2).clearAndSetSemantics {}, contentAlignment = Alignment.Center) {
        MMLogo(Modifier.size(86.dp))
        CrewBubble(MMColor.mint100, MMColor.mint700, 58, -112, -48, 40, animate)
        CrewBubble(MMColor.sky100, MMColor.sky700, 50, 106, -56, 100, animate)
        CrewBubble(MMColor.plum100, MMColor.plum700, 46, -96, 58, 160, animate)
        CrewBubble(MMColor.coral100, MMColor.coral700, 62, 108, 52, 220, animate)
        CrewBubble(MMColor.sun100, MMColor.ink700, 36, 0, -68, 280, animate)
    }
}

@Composable
private fun CrewBubble(fill: Color, ink: Color, diameter: Int, x: Int, y: Int, delayMillis: Long, animate: Boolean) {
    val progress = remember { Animatable(if (animate) 0f else 1f) }
    LaunchedEffect(Unit) { if (animate) { delay(delayMillis); progress.animateTo(1f, tween(420, easing = CubicBezierEasing(.34f, 1.56f, .64f, 1f))) } }
    Box(Modifier.size(diameter.dp).graphicsLayer {
        val t = progress.value
        scaleX = .35f + .65f * t; scaleY = scaleX; alpha = t.coerceIn(0f, 1f)
        translationX = x.dp.toPx() * (.18f + .82f * t); translationY = y.dp.toPx() * (.18f + .82f * t)
    }.background(fill, CircleShape), contentAlignment = Alignment.Center) { MMIcon("user", null, Modifier.size((diameter * .42f).dp), ink) }
}
