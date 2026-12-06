package com.tienmai.matmonkey

import android.location.Geocoder
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.spring
import androidx.compose.animation.animateColorAsState
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.google.android.libraries.places.api.Places
import com.google.android.libraries.places.api.model.AutocompleteSessionToken
import com.tienmai.matmonkey.data.PhotoPipeline
import com.tienmai.matmonkey.design.*
import com.tienmai.matmonkey.model.MonkeyExtras
import com.tienmai.matmonkey.model.ProfileSetupPolicy
import com.tienmai.matmonkey.model.SocialSnapshot
import com.tienmai.matmonkey.model.jsonObject
import com.tienmai.matmonkey.model.text
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.jsonObject
import java.io.File
import java.util.UUID

private val setupBorder = MMColor.ink900.copy(alpha = 0.12f)

/** The four-step first-run profile flow. This is kept separate from Account editing. */
@Composable
fun ProfileSetupScreen(model: MatMonkeyViewModel, snapshot: SocialSnapshot) {
    val owner by model.owner.collectAsStateWithLifecycle()
    val appBusy by model.busy.collectAsStateWithLifecycle()
    val context = LocalContext.current
    val scope = rememberCoroutineScope()

    var step by rememberSaveable { mutableIntStateOf(1) }
    var name by rememberSaveable { mutableStateOf("") }
    var gym by rememberSaveable { mutableStateOf("") }
    var countryCode by rememberSaveable { mutableStateOf("+1") }
    var phone by rememberSaveable { mutableStateOf("") }
    var verificationCode by rememberSaveable { mutableStateOf("") }
    var verificationSentTo by rememberSaveable { mutableStateOf<String?>(null) }
    var verifiedPhone by rememberSaveable { mutableStateOf<String?>(null) }
    var phoneProblem by rememberSaveable { mutableStateOf<String?>(null) }
    var phoneBusy by remember { mutableStateOf(false) }
    var belt by rememberSaveable { mutableStateOf<String?>(null) }
    var photoPath by rememberSaveable { mutableStateOf<String?>(null) }
    var photoKey by rememberSaveable { mutableStateOf(UUID.randomUUID().toString()) }
    var loadingPhoto by remember { mutableStateOf(false) }
    var saving by remember { mutableStateOf(false) }
    var photoRequest by remember { mutableIntStateOf(0) }

    var mood by rememberSaveable { mutableStateOf(moodOptions.random().code) }
    var fur by rememberSaveable { mutableStateOf(furOptions.random().code) }
    var haircut by rememberSaveable { mutableStateOf(haircutOptions.random().code) }
    var head by rememberSaveable { mutableStateOf("none") }
    var eyes by rememberSaveable { mutableStateOf("none") }
    var mouth by rememberSaveable { mutableStateOf("none") }

    val uid = owner.orEmpty()
    val number = ProfileSetupPolicy.phoneNumber(countryCode, phone)
    val canAdvance = ProfileSetupPolicy.canAdvance(
        name, gym, belt, countryCode, phone, verifiedPhone,
        phoneBusy = phoneBusy, photoBusy = loadingPhoto, saving = saving, appBusy = appBusy,
    )
    val monkeyCode = "$mood.$fur.$haircut"
    val extrasCode = if (head == "none" && eyes == "none" && mouth == "none") "" else "$head.$eyes.$mouth"

    fun phoneChanged(nextCountry: String = countryCode, nextPhone: String = phone) {
        if (ProfileSetupPolicy.phoneNumber(nextCountry, nextPhone) != verifiedPhone) {
            verificationSentTo = null
            verificationCode = ""
            phoneProblem = null
        }
    }

    LaunchedEffect(uid) {
        if (uid.isBlank() || phone.isNotEmpty()) return@LaunchedEffect
        val confirmed = runCatching { model.repository.backend.confirmedPhone() }.getOrNull() ?: return@LaunchedEffect
        if (model.owner.value != uid || phone.isNotEmpty()) return@LaunchedEffect
        ProfileSetupPolicy.splitConfirmedPhone(confirmed)?.let { (code, local) ->
            countryCode = code
            phone = local
            verifiedPhone = confirmed
        }
    }

    val picker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
        if (uri == null || uid.isBlank()) return@rememberLauncherForActivityResult
        val request = ++photoRequest
        loadingPhoto = true
        scope.launch {
            try {
                val file = PhotoPipeline.import(context, uri, uid, square = true)
                if (request == photoRequest && model.owner.value == uid) {
                    photoPath = file.absolutePath
                    photoKey = UUID.randomUUID().toString()
                } else file.delete()
            } catch (error: CancellationException) {
                throw error
            } catch (_: Exception) {
                if (request == photoRequest) model.error.value = "Couldn't read that photo. Try another one."
            } finally {
                if (request == photoRequest) loadingPhoto = false
            }
        }
    }

    fun sendPhoneCode() {
        if (phoneBusy || !ProfileSetupPolicy.phoneValid(countryCode, phone)) return
        val requestedOwner = uid
        val requestedNumber = number
        phoneBusy = true
        phoneProblem = null
        scope.launch {
            try {
                model.repository.backend.sendPhoneCode(requestedNumber)
                if (model.owner.value == requestedOwner && ProfileSetupPolicy.phoneNumber(countryCode, phone) == requestedNumber) {
                    verificationSentTo = requestedNumber
                }
            } catch (error: CancellationException) {
                throw error
            } catch (error: Exception) {
                if (model.owner.value == requestedOwner) phoneProblem = error.message ?: "Couldn't send a code. Try again."
            } finally {
                if (model.owner.value == requestedOwner) phoneBusy = false
            }
        }
    }

    fun confirmPhone() {
        if (phoneBusy || verificationSentTo != number || verificationCode.filter(Char::isDigit).length != 6) return
        val requestedOwner = uid
        val requestedNumber = number
        phoneBusy = true
        phoneProblem = null
        scope.launch {
            try {
                model.repository.backend.confirmPhoneCode(requestedNumber, verificationCode.filter(Char::isDigit))
                if (model.owner.value == requestedOwner && ProfileSetupPolicy.phoneNumber(countryCode, phone) == requestedNumber) {
                    verifiedPhone = requestedNumber
                    verificationCode = ""
                }
            } catch (error: CancellationException) {
                throw error
            } catch (error: Exception) {
                if (model.owner.value == requestedOwner) phoneProblem = error.message ?: "That code didn't work. Try again."
            } finally {
                if (model.owner.value == requestedOwner) phoneBusy = false
            }
        }
    }

    fun save() {
        if (!canAdvance || uid.isBlank()) return
        val savedPhone = number.takeIf { phone.isNotBlank() }
        saving = true
        model.run {
            try {
                check(model.owner.value == uid) { "Sign-in changed. Try again." }
                var avatar: String? = null
                photoPath?.let { path ->
                    val bytes = withContext(Dispatchers.IO) { File(path).readBytes() }
                    val key = "${uid.lowercase()}/${photoKey.lowercase()}.jpg"
                    try {
                        model.repository.backend.upload(bytes, key, "avatars")
                    } catch (error: Exception) {
                        val existing = runCatching { model.repository.backend.image(key, "avatars") }.getOrNull()
                        if (existing == null || !existing.contentEquals(bytes)) {
                            throw IllegalArgumentException("Couldn't upload your photo: ${error.message ?: "Try again."}")
                        }
                    }
                    avatar = key
                }
                check(model.owner.value == uid) { "Sign-in changed. Try again." }
                val profile = jsonObject(
                    "name" to name.trim(), "gym" to gym.trim(), "belt" to belt,
                    "stripes" to 0, "timezone" to model.timezone, "phone" to savedPhone,
                ).let { base -> avatar?.let { kotlinx.serialization.json.JsonObject(base + jsonObject("avatar_key" to it)) } ?: base }
                model.command("save_profile", profile, refresh = false)
                if (savedPhone == null) {
                    model.contactDiscovery.value = jsonObject("phone_confirmed" to false, "phone_hint" to null, "discoverable" to false)
                    model.contactDiscoveryLoaded.value = true
                    model.answerAnnouncement("phone")
                } else {
                    try {
                        model.contactDiscovery.value = model.repository.backend
                            .rpc("set_contact_discovery", jsonObject("enabled" to true), uid).jsonObject
                        model.contactDiscoveryLoaded.value = true
                    } catch (error: CancellationException) {
                        throw error
                    } catch (_: Exception) {
                        // The profile trigger owns the default; the direct call only makes it visible sooner.
                    }
                }
                val monkeySaved = try {
                    model.command("set_monkey", jsonObject("monkey" to monkeyCode, "extras" to extrasCode))
                    true
                } catch (error: CancellationException) {
                    throw error
                } catch (_: Exception) {
                    false
                }
                if (!monkeySaved) try {
                    model.repository.refresh()
                } catch (error: CancellationException) {
                    throw error
                } catch (_: Exception) {
                    // The profile exists; Account still offers Build my monkey after the next refresh.
                }
                model.completedProfileSetup()
            } finally {
                saving = false
            }
        }
    }

    when (step) {
        1 -> ProfileDetailsStep(
            name = name,
            onName = { name = it.take(120) },
            gym = gym,
            onGym = { gym = it },
            knownGyms = snapshot.profiles.map { it.text("gym") }.filter(String::isNotBlank).distinct(),
            countryCode = countryCode,
            onCountryCode = { next -> phoneChanged(nextCountry = next); countryCode = next },
            phone = phone,
            onPhone = { next -> phoneChanged(nextPhone = next); phone = next.take(24) },
            verificationCode = verificationCode,
            onVerificationCode = { verificationCode = it.filter(Char::isDigit).take(6) },
            verificationSent = verificationSentTo == number,
            verified = verifiedPhone == number && ProfileSetupPolicy.phoneValid(countryCode, phone),
            phoneProblem = phoneProblem,
            phoneBusy = phoneBusy,
            phoneValid = ProfileSetupPolicy.phoneValid(countryCode, phone),
            belt = belt,
            onBelt = { belt = it },
            photoPath = photoPath,
            loadingPhoto = loadingPhoto,
            onPhoto = { picker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) },
            onRemovePhoto = { photoRequest++; photoPath = null },
            onSendCode = ::sendPhoneCode,
            onConfirmCode = ::confirmPhone,
            onSignOut = model::signOut,
            canAdvance = canAdvance,
            controlsBusy = appBusy || phoneBusy || saving,
            onNext = { step = 2 },
        )
        2 -> MonkeyMeetStep(monkeyCode, extrasCode, onBack = { step = 1 }, onBuild = { step = 3 }, onKeep = { step = 4 })
        3 -> MonkeyBuilder(
            name = name.trim(), mood = mood, fur = fur, haircut = haircut, head = head, eyes = eyes, mouth = mouth,
            onMood = { mood = it }, onFur = { fur = it }, onHaircut = { haircut = it },
            onHead = { head = it }, onEyes = { eyes = it }, onMouth = { mouth = it },
            onBack = { step = 2 }, onSkip = { step = 4 }, onDone = { step = 4 },
        )
        else -> MonkeyRevealStep(
            name = name.trim(), detail = listOfNotNull(belt?.let { "${it.replaceFirstChar { c -> c.uppercase() }} belt" }, gym.trim().takeIf(String::isNotEmpty)).joinToString(" · "),
            monkeyCode = monkeyCode, extrasCode = extrasCode, busy = saving || appBusy,
            onBack = { step = 3 }, onComplete = ::save,
        )
    }
}

@Composable
private fun PhoneSetupField(
    countryCode: String,
    onCountryCode: (String) -> Unit,
    phone: String,
    onPhone: (String) -> Unit,
    verificationCode: String,
    onVerificationCode: (String) -> Unit,
    verificationSent: Boolean,
    verified: Boolean,
    problem: String?,
    busy: Boolean,
    valid: Boolean,
    onSend: () -> Unit,
    onConfirm: () -> Unit,
) {
    var countryMenu by remember { mutableStateOf(false) }
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        SetupFieldLabel("Phone number (optional)", required = false)
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Box {
                Row(
                    Modifier
                        .height(50.dp)
                        .clip(RoundedCornerShape(MMRadius.radiusMd))
                        .background(MMColor.surfaceInput)
                        .border(1.5.dp, setupBorder, RoundedCornerShape(MMRadius.radiusMd))
                        .clickable(role = Role.Button) { countryMenu = true }
                        .semantics { contentDescription = "Country code $countryCode" }
                        .padding(horizontal = 12.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    Text(countryCode, style = MaterialTheme.typography.bodyMedium.copy(fontSize = 16.sp))
                    MMIcon("chevron-down", null, Modifier.size(16.dp), MMColor.textTertiary)
                }
                MMDropdownMenu(expanded = countryMenu, onDismissRequest = { countryMenu = false }) {
                    ProfileSetupPolicy.countryCodes.forEach { country ->
                        MMMenuItem(
                            text = "${country.name} ${country.code}",
                            onClick = { countryMenu = false; onCountryCode(country.code) },
                        )
                    }
                }
            }
            SetupTextField(
                phone,
                onPhone,
                "(555) 000-0000",
                Modifier.weight(1f),
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Phone, imeAction = ImeAction.Next),
                accessibilityLabel = "Phone number",
            )
        }
        Text(
            "Optional for now. Confirm it by text if you want training partners to find you by number.",
            style = MaterialTheme.typography.bodySmall,
            color = MMColor.textTertiary,
        )
        when {
            verified -> Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                MMIcon("circle-check", null, Modifier.size(16.dp), MMColor.mint700)
                Text("Number confirmed", style = MaterialTheme.typography.bodySmall.copy(fontWeight = FontWeight.SemiBold), color = MMColor.mint700)
            }
            verificationSent -> {
                LabeledSetupField(
                    "Verification code", false, verificationCode, onVerificationCode, "123456",
                    error = problem,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.NumberPassword, imeAction = ImeAction.Done),
                )
                SetupButton(
                    if (busy) "Confirming…" else "Confirm number",
                    onConfirm,
                    Modifier.fillMaxWidth(),
                    variant = SetupButtonVariant.Secondary,
                    enabled = !busy && verificationCode.length == 6,
                )
            }
            else -> {
                SetupButton(
                    if (busy) "Sending…" else "Text me a code",
                    onSend,
                    Modifier.fillMaxWidth(),
                    variant = SetupButtonVariant.Secondary,
                    enabled = !busy && valid,
                )
                if (problem != null) Text(problem, style = MaterialTheme.typography.bodySmall, color = MMColor.danger500)
            }
        }
    }
}

@Composable
private fun ProfilePhotoRow(path: String?, loading: Boolean, onPick: () -> Unit, onRemove: () -> Unit) {
    Row(horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(
            Modifier
                .size(96.dp)
                .clip(CircleShape)
                .clickable(role = Role.Button, onClick = onPick)
                .semantics { contentDescription = if (path == null) "Add a profile photo" else "Change profile photo" },
            contentAlignment = Alignment.Center,
        ) {
            val bitmap = remember(path) { path?.let(android.graphics.BitmapFactory::decodeFile) }
            if (bitmap != null) {
                androidx.compose.foundation.Image(
                    bitmap.asImageBitmap(),
                    null,
                    Modifier.fillMaxSize(),
                    contentScale = ContentScale.Crop,
                )
            } else {
                Canvas(Modifier.fillMaxSize()) {
                    drawCircle(MMColor.paper2)
                    drawCircle(
                        MMColor.ink300,
                        radius = size.minDimension / 2 - 1.dp.toPx(),
                        style = Stroke(2.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(6.dp.toPx(), 5.dp.toPx()))),
                    )
                }
                MMIcon(if (loading) "clock" else "camera", null, Modifier.size(28.dp), MMColor.textSecondary)
            }
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(if (path == null) "Add a photo" else "Looking sharp", style = MaterialTheme.typography.titleSmall.copy(fontSize = 17.sp))
            Text(
                "Optional. Helps your partners spot you on the mat.",
                style = MaterialTheme.typography.bodySmall.copy(fontSize = 14.sp),
                color = MMColor.textSecondary,
            )
            if (path != null) TextButton(onRemove, Modifier.heightIn(min = MMSpacing.tapTarget).padding(0.dp)) {
                Text("Remove photo", style = MaterialTheme.typography.bodySmall.copy(fontSize = 14.sp, fontWeight = FontWeight.SemiBold), color = MMColor.textLink)
            }
        }
    }
}

@Composable
private fun ProfileSetupGymField(value: String, onValue: (String) -> Unit, knownGyms: List<String>) {
    val context = LocalContext.current
    val focusManager = LocalFocusManager.current
    val placesClient = remember(context) { if (Places.isInitialized()) Places.createClient(context) else null }
    var focused by remember { mutableStateOf(false) }
    var sessionToken by remember { mutableStateOf<AutocompleteSessionToken?>(null) }
    var places by remember { mutableStateOf(emptyList<GymSuggestion>()) }
    var searching by remember { mutableStateOf(false) }
    var unavailable by remember { mutableStateOf(false) }
    LaunchedEffect(value, focused, placesClient, sessionToken) {
        places = emptyList()
        searching = false
        unavailable = false
        if (!focused || value.trim().length < 2) return@LaunchedEffect
        delay(350)
        searching = true
        try {
            val googleResults = placesClient?.let { client ->
                runCatching {
                    client.autocomplete(value.trim(), sessionToken ?: AutocompleteSessionToken.newInstance())
                }.getOrElse { error ->
                    if (error is CancellationException) throw error
                    emptyList()
                }
            }.orEmpty()
            if (googleResults.isNotEmpty()) {
                places = googleResults
            } else {
                @Suppress("DEPRECATION")
                places = withContext(Dispatchers.IO) {
                    Geocoder(context).getFromLocationName(value.trim(), 5).orEmpty().mapNotNull { address ->
                        val fullAddress = address.getAddressLine(0)?.trim().orEmpty()
                        val title = address.featureName?.trim().orEmpty().ifBlank { fullAddress }
                        title.takeIf(String::isNotBlank)?.let {
                            GymSuggestion(title, fullAddress.takeUnless { line -> line.equals(title, ignoreCase = true) }.orEmpty())
                        }
                    }
                }.distinct()
            }
        } catch (error: CancellationException) {
            throw error
        } catch (_: Exception) {
            unavailable = true
        } finally {
            searching = false
        }
    }
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        SetupFieldLabel("Home gym", required = true)
        SetupTextField(
            value, onValue, "Search for your academy",
            Modifier.onFocusChanged { focus ->
                focused = focus.isFocused
                sessionToken = if (focus.isFocused) sessionToken ?: AutocompleteSessionToken.newInstance() else null
            },
            keyboardOptions = KeyboardOptions(imeAction = ImeAction.Done),
            accessibilityLabel = "Home gym",
        )
        if (focused && value.trim().length >= 2) {
            val suggestions = (knownGyms.filter { it.contains(value, ignoreCase = true) }.map(::GymSuggestion) + places)
                .distinctBy { it.title to it.subtitle }
                .filterNot { it.title.equals(value, ignoreCase = true) && it.subtitle.isBlank() }
                .take(5)
            if (suggestions.isNotEmpty()) Surface(
                modifier = Modifier.fillMaxWidth(),
                shape = RoundedCornerShape(MMRadius.radiusMd),
                color = MMColor.surfaceCard,
                shadowElevation = 2.dp,
            ) {
                Column {
                    suggestions.forEach { suggestion ->
                        GymSuggestionRow(suggestion) {
                            focused = false
                            sessionToken = null
                            onValue(suggestion.title)
                            focusManager.clearFocus()
                        }
                    }
                }
            }
            if (suggestions.any(GymSuggestion::fromGoogle)) {
                androidx.compose.foundation.Image(
                    painterResource(com.google.android.libraries.places.R.drawable.google_maps_attribution_image),
                    contentDescription = "Google Maps",
                    modifier = Modifier.height(16.dp),
                )
            }
            Text(
                when {
                    searching -> "Searching…"
                    unavailable -> "Search unavailable. You can enter the venue name."
                    suggestions.isEmpty() -> "No matches. You can keep the name you entered."
                    else -> "Choose a gym or keep your own name."
                },
                style = MaterialTheme.typography.bodySmall,
                color = MMColor.textTertiary,
            )
        }
    }
}

@Composable
private fun BeltPicker(selected: String?, onSelect: (String) -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        SetupFieldLabel("Belt", required = true)
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            ProfileSetupPolicy.adultBelts.forEach { belt ->
                val active = selected == belt
                val beltColor = when (belt) {
                    "blue" -> MMColor.beltBlue
                    "purple" -> MMColor.beltPurple
                    "brown" -> MMColor.beltBrown
                    "black" -> MMColor.beltBlack
                    else -> MMColor.beltWhite
                }
                val bar = if (belt == "black") MMColor.beltBarRed else MMColor.beltBarBlack
                Column(
                    Modifier
                        .weight(1f)
                        .heightIn(min = 64.dp)
                        .clip(RoundedCornerShape(MMRadius.radiusMd))
                        .background(if (active) MMColor.paper2 else MMColor.surfaceCard)
                        .border(if (active) 2.dp else 1.5.dp, if (active) MMColor.ink900 else setupBorder, RoundedCornerShape(MMRadius.radiusMd))
                        .selectable(active, role = Role.RadioButton) { onSelect(belt) }
                        .semantics { contentDescription = "${belt.replaceFirstChar { it.uppercase() }} belt" }
                        .padding(horizontal = 4.dp, vertical = 8.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.Center,
                ) {
                    Row(
                        Modifier.width(40.dp).height(10.dp).clip(RoundedCornerShape(3.dp)).background(beltColor)
                            .border(1.dp, MMColor.ink900.copy(alpha = .16f), RoundedCornerShape(3.dp)),
                        horizontalArrangement = Arrangement.End,
                    ) { Box(Modifier.width(10.dp).fillMaxHeight().background(bar)) }
                    Spacer(Modifier.height(7.dp))
                    Text(belt.replaceFirstChar { it.uppercase() }, style = MaterialTheme.typography.bodySmall.copy(fontSize = 12.sp, fontWeight = FontWeight.Bold), maxLines = 1)
                }
            }
        }
    }
}

@Composable
private fun MonkeyMeetStep(
    monkeyCode: String,
    extrasCode: String,
    onBack: () -> Unit,
    onBuild: () -> Unit,
    onKeep: () -> Unit,
) {
    ProfileSetupShell(
        header = { MonkeyStepHeader(2, onBack, onKeep) },
        footer = {
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                SetupButton("Build my monkey", onBuild, Modifier.fillMaxWidth(), height = 56.dp)
                SetupButton("Keep this one", onKeep, Modifier.fillMaxWidth(), variant = SetupButtonVariant.Ghost)
            }
        },
    ) {
        Column(
            Modifier.fillMaxWidth().padding(horizontal = MMSpacing.gutterScreen).padding(top = 40.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(28.dp),
        ) {
            MMMonkey(monkeyCode, 188.dp, extrasCode)
            Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text("Meet your monkey.", style = MaterialTheme.typography.headlineLarge, textAlign = TextAlign.Center)
                Text(
                    "It sits next to your name on posts, sessions and streaks. Make it look like you.",
                    style = MaterialTheme.typography.bodyLarge,
                    color = MMColor.textSecondary,
                    textAlign = TextAlign.Center,
                )
            }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                listOf(
                    "side.ink-900.curls", "grin.coral-700.mohawk", "focused.ink-500.clean",
                    "happy.ink-500.topknot", "tired.ink-900.fringe",
                ).forEach { MMMonkey(it, 44.dp) }
            }
        }
    }
}

private enum class MonkeyPart(val label: String, val hint: String) {
    Mood("Mood", "How do you show up to class?"),
    Fur("Fur", "Pick your fur."),
    Haircut("Haircut", "Fresh cut or post-roll chaos?"),
    Extras("Extras", "Mix up to three: one per spot."),
}

private data class MonkeyOption(val code: String, val title: String)

private val moodOptions = listOf(
    MonkeyOption("happy", "Oss."), MonkeyOption("grin", "Good rolls"), MonkeyOption("focused", "Game face"),
    MonkeyOption("tired", "Round six"), MonkeyOption("side", "Side-eye"), MonkeyOption("tapped", "Tapped"),
)
private val furOptions = listOf(
    MonkeyOption("ink-900", "Midnight"), MonkeyOption("ink-700", "Charcoal"), MonkeyOption("ink-500", "Smoke"),
    MonkeyOption("coral-700", "Ginger"), MonkeyOption("sky-700", "Navy"), MonkeyOption("plum-700", "Grape"), MonkeyOption("mint-700", "Moss"),
)
private val haircutOptions = listOf(
    MonkeyOption("clean", "Clean"), MonkeyOption("tuft", "Tuft"), MonkeyOption("fringe", "Fringe"),
    MonkeyOption("mohawk", "Mohawk"), MonkeyOption("topknot", "Top knot"), MonkeyOption("curls", "Curls"),
)
private val headOptions = listOf(MonkeyOption("earguards", "Ear guards"), MonkeyOption("headband", "Headband"))
private val eyeOptions = listOf(
    MonkeyOption("specs", "Specs"), MonkeyOption("shades", "Shades"), MonkeyOption("goggles", "Goggles"),
    MonkeyOption("bandit", "Bandit"), MonkeyOption("luchador", "Luchador"), MonkeyOption("sleep", "Sleep mask"),
)
private val mouthOptions = listOf(MonkeyOption("mouthguard", "Mouthguard"))

@Composable
internal fun MonkeyEditScreen(
    name: String,
    savedMonkey: String,
    savedExtras: String,
    startsOnExtras: Boolean,
    busy: Boolean,
    onCancel: () -> Unit,
    onSave: (String, String) -> Unit,
) {
    val look = remember {
        savedMonkey.split('.').takeIf { parts ->
            parts.size == 3 && moodOptions.any { it.code == parts[0] } &&
                furOptions.any { it.code == parts[1] } && haircutOptions.any { it.code == parts[2] }
        }
    }
    val gear = remember { savedExtras.takeIf { look != null && MonkeyExtras.valid(it) }?.split('.') }
    var mood by rememberSaveable { mutableStateOf(look?.get(0) ?: moodOptions.random().code) }
    var fur by rememberSaveable { mutableStateOf(look?.get(1) ?: furOptions.random().code) }
    var haircut by rememberSaveable { mutableStateOf(look?.get(2) ?: haircutOptions.random().code) }
    var head by rememberSaveable { mutableStateOf(gear?.get(0) ?: "none") }
    var eyes by rememberSaveable { mutableStateOf(gear?.get(1) ?: "none") }
    var mouth by rememberSaveable { mutableStateOf(gear?.get(2) ?: "none") }

    BackHandler(enabled = busy) { /* Keep the editor attached until saving finishes. */ }
    MonkeyBuilder(
        name, mood, fur, haircut, head, eyes, mouth,
        onMood = { mood = it }, onFur = { fur = it }, onHaircut = { haircut = it },
        onHead = { head = it }, onEyes = { eyes = it }, onMouth = { mouth = it },
        onBack = onCancel, onSkip = null, startsOnExtras = startsOnExtras, busy = busy,
        onDone = {
            val extras = "$head.$eyes.$mouth".takeUnless { it == "none.none.none" }.orEmpty()
            onSave("$mood.$fur.$haircut", extras)
        },
    )
}

@Composable
private fun MonkeyBuilder(
    name: String,
    mood: String,
    fur: String,
    haircut: String,
    head: String,
    eyes: String,
    mouth: String,
    onMood: (String) -> Unit,
    onFur: (String) -> Unit,
    onHaircut: (String) -> Unit,
    onHead: (String) -> Unit,
    onEyes: (String) -> Unit,
    onMouth: (String) -> Unit,
    onBack: () -> Unit,
    onSkip: (() -> Unit)?,
    onDone: () -> Unit,
    startsOnExtras: Boolean = false,
    busy: Boolean = false,
) {
    var partName by rememberSaveable { mutableStateOf(if (startsOnExtras) MonkeyPart.Extras.name else MonkeyPart.Mood.name) }
    val part = MonkeyPart.valueOf(partName)
    val hasExtras = head != "none" || eyes != "none" || mouth != "none"
    val extras = if (hasExtras) "$head.$eyes.$mouth" else ""
    val code = "$mood.$fur.$haircut"
    val scale = remember { Animatable(1f) }
    var lastLook by remember { mutableStateOf(code to extras) }
    LaunchedEffect(code, extras) {
        if (lastLook != (code to extras)) {
            lastLook = code to extras
            scale.snapTo(.9f)
            scale.animateTo(1f, spring())
        }
    }
    ProfileSetupShell(
        header = {
            if (onSkip != null) MonkeyStepHeader(3, onBack, onSkip)
            else Box(Modifier.fillMaxWidth().heightIn(min = MMSpacing.headerHeight).padding(horizontal = 10.dp),
                contentAlignment = Alignment.Center) {
                Text("Your monkey", style = MaterialTheme.typography.titleMedium)
                androidx.compose.material3.IconButton(onBack, Modifier.align(Alignment.CenterStart), enabled = !busy) {
                    MMIcon("x", "Cancel")
                }
            }
        },
        footer = {
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                if (part == MonkeyPart.Extras && hasExtras) {
                    SetupButton("Clear all", { onHead("none"); onEyes("none"); onMouth("none") }, variant = SetupButtonVariant.Ghost, height = 56.dp)
                }
                SetupButton(if (onSkip == null) "Save my monkey" else "Looks like me", onDone, Modifier.weight(1f), height = 56.dp, enabled = !busy)
            }
        },
    ) {
        Column(
            Modifier.fillMaxWidth().padding(horizontal = MMSpacing.gutterScreen).padding(top = 12.dp, bottom = 16.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            Box(Modifier.graphicsLayer { scaleX = scale.value; scaleY = scale.value }
                .semantics { contentDescription = "Your monkey preview" }) {
                MMMonkey(code, 180.dp, extras)
            }
            Row(
                Modifier
                    .height(36.dp)
                    .shadow(2.dp, CircleShape)
                    .clip(CircleShape)
                    .background(MMColor.white)
                    .semantics { contentDescription = "Preview: ${name.ifEmpty { "You" }} with your monkey after the name" }
                    .padding(horizontal = 14.dp),
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(name.ifEmpty { "You" }, style = MaterialTheme.typography.bodyMedium.copy(fontWeight = FontWeight.Bold))
                MMMonkey(code, 22.dp, extras)
            }
            if (part == MonkeyPart.Extras && hasExtras) {
                Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    if (head != "none") WornExtraChip(headOptions.first { it.code == head }.title) { onHead("none") }
                    if (eyes != "none") WornExtraChip(eyeOptions.first { it.code == eyes }.title) { onEyes("none") }
                    if (mouth != "none") WornExtraChip(mouthOptions.first { it.code == mouth }.title) { onMouth("none") }
                }
            } else Text(part.hint, style = MaterialTheme.typography.bodyMedium, color = MMColor.textSecondary)
            MonkeyTabs(part) { partName = it.name }
            when (part) {
                MonkeyPart.Mood -> MonkeyOptionGrid(moodOptions, mood, { option -> "$option.ink-900.tuft" }, { "" }, onMood)
                MonkeyPart.Fur -> MonkeyOptionGrid(furOptions, fur, { option -> "happy.$option.tuft" }, { "" }, onFur)
                MonkeyPart.Haircut -> MonkeyOptionGrid(haircutOptions, haircut, { option -> "happy.ink-900.$option" }, { "" }, onHaircut)
                MonkeyPart.Extras -> Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(22.dp)) {
                    ExtraGroup("Head", "Mat gear", headOptions, head, { option -> "$option.none.none" }, onHead)
                    ExtraGroup("Eyes", "Eyewear and masks", eyeOptions, eyes, { option -> "none.$option.none" }, onEyes)
                    ExtraGroup("Mouth", "Mat gear", mouthOptions, mouth, { option -> "none.none.$option" }, onMouth)
                }
            }
        }
    }
}

@Composable
private fun MonkeyTabs(selected: MonkeyPart, onSelect: (MonkeyPart) -> Unit) {
    Row(
        Modifier.fillMaxWidth().clip(CircleShape).background(MMColor.paper2).padding(4.dp),
        horizontalArrangement = Arrangement.spacedBy(2.dp),
    ) {
        MonkeyPart.entries.forEach { part ->
            val active = part == selected
            Box(
                Modifier
                    .weight(1f)
                    .height(38.dp)
                    .then(if (active) Modifier.shadow(2.dp, CircleShape).background(MMColor.white, CircleShape) else Modifier)
                    .selectable(active, role = Role.Tab) { onSelect(part) },
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    part.label,
                    style = MaterialTheme.typography.titleSmall.copy(fontSize = 15.sp),
                    color = if (active) MMColor.textPrimary else MMColor.textTertiary,
                    maxLines = 1,
                )
            }
        }
    }
}

@Composable
private fun MonkeyOptionGrid(
    options: List<MonkeyOption>,
    selected: String,
    previewCode: (String) -> String,
    previewExtras: (String) -> String,
    onSelect: (String) -> Unit,
) {
    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        options.chunked(3).forEach { row ->
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                row.forEach { option ->
                    MonkeyOptionTile(option, option.code == selected, previewCode(option.code), previewExtras(option.code)) { onSelect(option.code) }
                }
                repeat(3 - row.size) { Spacer(Modifier.weight(1f)) }
            }
        }
    }
}

@Composable
private fun ExtraGroup(
    title: String,
    note: String,
    options: List<MonkeyOption>,
    selected: String,
    extras: (String) -> String,
    onSelect: (String) -> Unit,
) {
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(verticalAlignment = Alignment.Bottom) {
            Text(title, Modifier.weight(1f), style = MaterialTheme.typography.titleSmall)
            Text(note, style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
        }
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            options.chunked(3).forEach { row ->
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    row.forEach { option ->
                        MonkeyOptionTile(option, selected == option.code, "happy.ink-900.tuft", extras(option.code), checked = selected == option.code) {
                            onSelect(if (selected == option.code) "none" else option.code)
                        }
                    }
                    repeat(3 - row.size) { Spacer(Modifier.weight(1f)) }
                }
            }
        }
    }
}

@Composable
private fun RowScope.MonkeyOptionTile(
    option: MonkeyOption,
    selected: Boolean,
    monkeyCode: String,
    extrasCode: String,
    checked: Boolean = false,
    onClick: () -> Unit,
) {
    Box(
        Modifier
            .weight(1f)
            .shadow(if (selected) 0.dp else 2.dp, RoundedCornerShape(MMRadius.radiusLg))
            .clip(RoundedCornerShape(MMRadius.radiusLg))
            .background(MMColor.white)
            .then(if (selected) Modifier.border(2.dp, MMColor.ink900, RoundedCornerShape(MMRadius.radiusLg)) else Modifier)
            .selectable(selected, role = Role.RadioButton, onClick = onClick)
            .semantics { contentDescription = option.title }
            .padding(top = 12.dp, bottom = 10.dp),
        contentAlignment = Alignment.TopCenter,
    ) {
        Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
            MMMonkey(monkeyCode, 64.dp, extrasCode)
            Text(option.title, style = MaterialTheme.typography.bodySmall.copy(fontWeight = FontWeight.SemiBold), textAlign = TextAlign.Center, maxLines = 1)
        }
        if (checked) Box(
            Modifier.align(Alignment.TopEnd).padding(8.dp).size(22.dp).clip(CircleShape).background(MMColor.ink900),
            contentAlignment = Alignment.Center,
        ) { MMIcon("check", null, Modifier.size(13.dp), MMColor.white) }
    }
}

@Composable
private fun WornExtraChip(title: String, remove: () -> Unit) {
    Row(
        Modifier
            .heightIn(min = MMSpacing.tapTarget)
            .clickable(role = Role.Button, onClick = remove)
            .semantics { contentDescription = "Take off $title" }
            .padding(vertical = 6.dp)
            .shadow(2.dp, CircleShape).background(MMColor.white, CircleShape)
            .padding(start = 14.dp, end = 10.dp),
        horizontalArrangement = Arrangement.spacedBy(6.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(title, style = MaterialTheme.typography.bodySmall.copy(fontWeight = FontWeight.SemiBold))
        MMIcon("x", null, Modifier.size(14.dp), MMColor.textTertiary)
    }
}

@Composable
private fun MonkeyRevealStep(
    name: String,
    detail: String,
    monkeyCode: String,
    extrasCode: String,
    busy: Boolean,
    onBack: () -> Unit,
    onComplete: () -> Unit,
) {
    val firstName = name.split(' ').firstOrNull().orEmpty().ifEmpty { name }
    ProfileSetupShell(
        header = { MonkeyStepHeader(4, onBack) },
        footer = { SetupButton("Complete my profile", onComplete, Modifier.fillMaxWidth(), enabled = !busy, height = 56.dp) },
    ) {
        Column(
            Modifier.fillMaxWidth().padding(horizontal = MMSpacing.gutterScreen).padding(top = 32.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(28.dp),
        ) {
            Column(
                Modifier.rotate(-4f).shadow(8.dp, RoundedCornerShape(MMRadius.radiusMd)).background(MMColor.white, RoundedCornerShape(MMRadius.radiusMd))
                    .padding(horizontal = 18.dp).padding(top = 18.dp, bottom = 20.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Box(
                    Modifier.size(190.dp).background(MMColor.paper2, RoundedCornerShape(MMRadius.radiusSm)),
                    contentAlignment = Alignment.Center,
                ) { MMMonkey(monkeyCode, 160.dp, extrasCode) }
                Text(
                    if (detail.isBlank()) firstName else "$firstName, ${detail.lowercase()}",
                    style = MaterialTheme.typography.titleMedium,
                    textAlign = TextAlign.Center,
                )
            }
            Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text("Looking sharp, $firstName.", style = MaterialTheme.typography.headlineLarge, textAlign = TextAlign.Center)
                Text(
                    "Your monkey goes next to your name. Change it any time in Account.",
                    style = MaterialTheme.typography.bodyLarge,
                    color = MMColor.textSecondary,
                    textAlign = TextAlign.Center,
                )
            }
            Row(
                Modifier.fillMaxWidth().shadow(2.dp, RoundedCornerShape(MMRadius.radiusLg)).background(MMColor.white, RoundedCornerShape(MMRadius.radiusLg)).padding(horizontal = 16.dp, vertical = 14.dp),
                horizontalArrangement = Arrangement.spacedBy(12.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                SetupAvatar(name)
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                    Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text(name, style = MaterialTheme.typography.bodyMedium.copy(fontWeight = FontWeight.Bold))
                        MMMonkey(monkeyCode, 22.dp, extrasCode)
                    }
                    if (detail.isNotBlank()) Text(detail, style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
                }
            }
        }
    }
}

@Composable
private fun SetupAvatar(name: String) {
    Box(Modifier.size(40.dp).clip(CircleShape).background(MMColor.mint100), contentAlignment = Alignment.Center) {
        Text(
            name.split(' ').mapNotNull { it.firstOrNull()?.uppercase() }.take(2).joinToString(""),
            style = MaterialTheme.typography.titleMedium,
            color = MMColor.mint700,
        )
    }
}

@Composable
private fun MonkeyStepHeader(step: Int, onBack: () -> Unit, onSkip: (() -> Unit)? = null) {
    Row(
        Modifier.fillMaxWidth().height(MMSpacing.headerHeight).padding(horizontal = MMSpacing.gutterScreen),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Box(
            Modifier.size(MMSpacing.tapTarget).clickable(role = Role.Button, onClick = onBack).semantics { contentDescription = "Back" },
            contentAlignment = Alignment.Center,
        ) { MMIcon("chevron-left", null) }
        MonkeyStepDots(step)
        Spacer(Modifier.weight(1f))
        if (onSkip != null) SetupButton("Skip", onSkip, variant = SetupButtonVariant.Ghost, height = MMSpacing.tapTarget, textColor = MMColor.textTertiary)
    }
}

@Composable
private fun MonkeyStepDots(step: Int) {
    Row(
        Modifier.semantics { contentDescription = "Step $step of 4" },
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        (1..4).forEach { index ->
            Box(
                Modifier.width(if (index == step) 26.dp else 8.dp).height(6.dp).clip(CircleShape)
                    .background(if (index == step) MMColor.ink900 else MMColor.ink200),
            )
        }
    }
}

@Composable
private fun SetupWordmark(modifier: Modifier = Modifier) {
    Row(
        modifier.semantics { contentDescription = "Mat Monkey" },
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        MMLogo(Modifier.size(24.dp))
        Row {
            Text("mat monkey", style = MaterialTheme.typography.headlineMedium.copy(fontSize = 24.sp, lineHeight = 24.sp))
            Text(".", style = MaterialTheme.typography.headlineMedium.copy(fontSize = 24.sp, lineHeight = 24.sp), color = MMColor.accent)
        }
    }
}

@Composable
private fun ProfileSetupShell(
    header: @Composable () -> Unit,
    footer: @Composable () -> Unit,
    content: @Composable () -> Unit,
) {
    Column(Modifier.fillMaxSize().background(MMColor.bgApp)) {
        header()
        Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState())) { content() }
        Box(
            Modifier.fillMaxWidth().imePadding().background(
                Brush.verticalGradient(listOf(MMColor.bgApp.copy(alpha = 0f), MMColor.bgApp), startY = 0f, endY = 48f),
            ).padding(horizontal = MMSpacing.gutterScreen).padding(top = 12.dp, bottom = 8.dp),
        ) { footer() }
    }
}

@Composable
private fun SetupFieldLabel(text: String, required: Boolean) {
    Row(horizontalArrangement = Arrangement.spacedBy(3.dp)) {
        Text(text, style = MaterialTheme.typography.titleSmall.copy(fontSize = 14.sp))
        if (required) Text("*", style = MaterialTheme.typography.titleSmall.copy(fontSize = 14.sp), color = MMColor.danger500)
    }
}

@Composable
private fun LabeledSetupField(
    label: String,
    required: Boolean,
    value: String,
    onValue: (String) -> Unit,
    placeholder: String,
    modifier: Modifier = Modifier,
    error: String? = null,
    keyboardOptions: KeyboardOptions = KeyboardOptions.Default,
) {
    Column(modifier, verticalArrangement = Arrangement.spacedBy(8.dp)) {
        SetupFieldLabel(label, required)
        SetupTextField(value, onValue, placeholder, error = error, keyboardOptions = keyboardOptions, accessibilityLabel = label)
        if (error != null) Text(error, style = MaterialTheme.typography.bodySmall, color = MMColor.danger500)
    }
}

@Composable
private fun SetupTextField(
    value: String,
    onValue: (String) -> Unit,
    placeholder: String,
    modifier: Modifier = Modifier,
    error: String? = null,
    keyboardOptions: KeyboardOptions = KeyboardOptions.Default,
    accessibilityLabel: String = placeholder,
) {
    var focused by remember { mutableStateOf(false) }
    val borderColor by animateColorAsState(
        when {
            error != null -> MMColor.danger500
            focused -> MMColor.borderFocus
            else -> setupBorder
        },
        label = "setup field border",
    )
    BasicTextField(
        value,
        onValue,
        modifier
            .fillMaxWidth()
            .heightIn(min = 50.dp)
            .onFocusChanged { focused = it.isFocused }
            .drawBehind {
                if (focused && error == null) drawRoundRect(
                    MMColor.accentTint,
                    topLeft = Offset(-4.dp.toPx(), -4.dp.toPx()),
                    size = androidx.compose.ui.geometry.Size(size.width + 8.dp.toPx(), size.height + 8.dp.toPx()),
                    cornerRadius = androidx.compose.ui.geometry.CornerRadius((MMRadius.radiusMd + 4.dp).toPx()),
                )
            }
            .clip(RoundedCornerShape(MMRadius.radiusMd))
            .background(MMColor.surfaceInput)
            .border(1.5.dp, borderColor, RoundedCornerShape(MMRadius.radiusMd))
            .semantics { contentDescription = accessibilityLabel }
            .padding(horizontal = 16.dp),
        textStyle = TextStyle(fontFamily = BodyFont, fontSize = 16.sp, color = MMColor.textPrimary),
        singleLine = true,
        keyboardOptions = keyboardOptions,
        decorationBox = { field ->
            Box(Modifier.fillMaxWidth().heightIn(min = 47.dp), contentAlignment = Alignment.CenterStart) {
                if (value.isEmpty()) Text(placeholder, style = MaterialTheme.typography.bodyMedium.copy(fontSize = 16.sp), color = MMColor.textTertiary)
                field()
            }
        },
    )
}

internal enum class SetupButtonVariant { Primary, Secondary, Ghost }

@Composable
internal fun SetupButton(
    text: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    variant: SetupButtonVariant = SetupButtonVariant.Primary,
    enabled: Boolean = true,
    height: Dp = 48.dp,
    textColor: Color? = null,
    iconLeft: String? = null,
) {
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    val background = when (variant) {
        SetupButtonVariant.Primary -> MMColor.accent
        SetupButtonVariant.Secondary -> MMColor.white
        SetupButtonVariant.Ghost -> Color.Transparent
    }
    val edge = when (variant) {
        SetupButtonVariant.Primary -> MMColor.accentShade
        SetupButtonVariant.Secondary -> MMColor.ink200
        SetupButtonVariant.Ghost -> null
    }
    val foreground = textColor ?: when (variant) {
        SetupButtonVariant.Primary -> MMColor.textOnAccent
        else -> MMColor.textPrimary
    }
    Box(
        modifier
            .height(height)
            .graphicsLayer { translationY = if (pressed && enabled && edge != null) 2.dp.toPx() else 0f }
            .clickable(interactionSource = interaction, indication = null, enabled = enabled, role = Role.Button, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        if (edge != null && enabled) Box(
            Modifier.matchParentSize().graphicsLayer { translationY = if (pressed) 1.dp.toPx() else 3.dp.toPx() }.background(edge, CircleShape),
        )
        if (variant != SetupButtonVariant.Ghost || !enabled) Box(
            Modifier.matchParentSize().background(if (enabled) background else MMColor.ink100, CircleShape)
                .then(if (variant == SetupButtonVariant.Secondary && enabled) Modifier.border(1.5.dp, setupBorder, CircleShape) else Modifier),
        )
        val color = if (enabled) foreground else MMColor.textDisabled
        Row(
            Modifier.then(if (iconLeft != null) Modifier.padding(horizontal = 20.dp) else Modifier),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            if (iconLeft != null) MMIcon(iconLeft, null, Modifier.size(18.dp), color)
            Text(text, style = MaterialTheme.typography.labelLarge.copy(fontSize = if (height >= 56.dp) 17.sp else 16.sp),
                color = color, maxLines = 1)
        }
    }
}

/** Deterministic debug-only host used by the runtime parity suite. */
@Composable
internal fun ProfileSetupParityFixture() {
    var step by rememberSaveable { mutableIntStateOf(1) }
    var name by rememberSaveable { mutableStateOf("Sam Rivera") }
    var gym by rememberSaveable { mutableStateOf("Mat Academy") }
    var country by rememberSaveable { mutableStateOf("+1") }
    var phone by rememberSaveable { mutableStateOf("") }
    var code by rememberSaveable { mutableStateOf("") }
    var belt by rememberSaveable { mutableStateOf<String?>("blue") }
    var mood by rememberSaveable { mutableStateOf("happy") }
    var fur by rememberSaveable { mutableStateOf("ink-900") }
    var haircut by rememberSaveable { mutableStateOf("tuft") }
    var head by rememberSaveable { mutableStateOf("none") }
    var eyes by rememberSaveable { mutableStateOf("none") }
    var mouth by rememberSaveable { mutableStateOf("none") }
    val monkey = "$mood.$fur.$haircut"
    val extras = if (head == "none" && eyes == "none" && mouth == "none") "" else "$head.$eyes.$mouth"
    when (step) {
        1 -> ProfileDetailsStep(
            name, { name = it }, gym, { gym = it }, emptyList(), country, { country = it }, phone, { phone = it }, code, { code = it },
            verificationSent = false, verified = false, phoneProblem = null, phoneBusy = false, phoneValid = false,
            belt = belt, onBelt = { belt = it }, photoPath = null, loadingPhoto = false, onPhoto = {}, onRemovePhoto = {},
            onSendCode = {}, onConfirmCode = {}, onSignOut = {}, canAdvance = true, controlsBusy = false, onNext = { step = 2 },
        )
        2 -> MonkeyMeetStep(monkey, extras, { step = 1 }, { step = 3 }, { step = 4 })
        3 -> MonkeyBuilder(
            name, mood, fur, haircut, head, eyes, mouth,
            { mood = it }, { fur = it }, { haircut = it }, { head = it }, { eyes = it }, { mouth = it },
            { step = 2 }, { step = 4 }, { step = 4 },
        )
        else -> MonkeyRevealStep(name, "Blue belt · $gym", monkey, extras, false, { step = 3 }, {})
    }
}

@Composable
private fun ProfileDetailsStep(
    name: String,
    onName: (String) -> Unit,
    gym: String,
    onGym: (String) -> Unit,
    knownGyms: List<String>,
    countryCode: String,
    onCountryCode: (String) -> Unit,
    phone: String,
    onPhone: (String) -> Unit,
    verificationCode: String,
    onVerificationCode: (String) -> Unit,
    verificationSent: Boolean,
    verified: Boolean,
    phoneProblem: String?,
    phoneBusy: Boolean,
    phoneValid: Boolean,
    belt: String?,
    onBelt: (String) -> Unit,
    photoPath: String?,
    loadingPhoto: Boolean,
    onPhoto: () -> Unit,
    onRemovePhoto: () -> Unit,
    onSendCode: () -> Unit,
    onConfirmCode: () -> Unit,
    onSignOut: () -> Unit,
    canAdvance: Boolean,
    controlsBusy: Boolean,
    onNext: () -> Unit,
) {
    ProfileSetupShell(
        header = {
            Row(Modifier.fillMaxWidth().height(MMSpacing.headerHeight).padding(horizontal = MMSpacing.gutterScreen), verticalAlignment = Alignment.CenterVertically) {
                SetupWordmark(Modifier.weight(1f))
                SetupButton("Sign out", onSignOut, variant = SetupButtonVariant.Ghost, height = MMSpacing.tapTarget, enabled = !controlsBusy)
            }
        },
        footer = { SetupButton("Next", onNext, Modifier.fillMaxWidth(), enabled = canAdvance, height = 56.dp) },
    ) {
        Column(
            Modifier.fillMaxWidth().padding(horizontal = MMSpacing.gutterScreen).padding(top = 8.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(20.dp),
        ) {
            MonkeyStepDots(1)
            Text("First, who's rolling?", style = MaterialTheme.typography.headlineMedium.copy(fontSize = 30.sp, lineHeight = 32.sp))
            ProfilePhotoRow(photoPath, loadingPhoto, onPhoto, onRemovePhoto)
            LabeledSetupField("Name", true, name, onName, "What your partners call you", keyboardOptions = KeyboardOptions(imeAction = ImeAction.Next))
            PhoneSetupField(
                countryCode, onCountryCode, phone, onPhone, verificationCode, onVerificationCode,
                verificationSent, verified, phoneProblem, phoneBusy, phoneValid, onSendCode, onConfirmCode,
            )
            ProfileSetupGymField(gym, onGym, knownGyms)
            BeltPicker(belt, onBelt)
        }
    }
}
