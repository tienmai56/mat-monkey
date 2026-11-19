package com.tienmai.matmonkey

import android.graphics.BitmapFactory
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.tienmai.matmonkey.data.PhotoPipeline
import com.tienmai.matmonkey.design.*
import com.tienmai.matmonkey.model.ProfileSetupDetails
import com.tienmai.matmonkey.model.ProfileSetupPolicy
import com.tienmai.matmonkey.model.ProfileSetupStep
import com.tienmai.matmonkey.model.SocialSnapshot
import com.tienmai.matmonkey.model.jsonObject
import com.tienmai.matmonkey.model.text
import com.tienmai.matmonkey.network.CloudError
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.jsonObject
import java.util.UUID

private data class SetupCountry(val code: String, val name: String)
private val setupCountries = listOf(
    SetupCountry("+1", "United States / Canada"), SetupCountry("+44", "United Kingdom"),
    SetupCountry("+61", "Australia"), SetupCountry("+64", "New Zealand"), SetupCountry("+353", "Ireland"),
    SetupCountry("+55", "Brazil"), SetupCountry("+49", "Germany"), SetupCountry("+33", "France"),
    SetupCountry("+81", "Japan"), SetupCountry("+84", "Vietnam"),
)

private val setupMoods = listOf("happy" to "Oss.", "grin" to "Good rolls", "focused" to "Game face", "tired" to "Round six", "side" to "Side-eye", "tapped" to "Tapped")
private val setupFurs = listOf("ink-900" to "Midnight", "ink-700" to "Charcoal", "ink-500" to "Smoke", "coral-700" to "Ginger", "sky-700" to "Navy", "plum-700" to "Grape", "mint-700" to "Moss")
private val setupHaircuts = listOf("clean" to "Clean", "tuft" to "Tuft", "fringe" to "Fringe", "mohawk" to "Mohawk", "topknot" to "Top knot", "curls" to "Curls")
private val setupHeads = listOf("earguards" to "Ear guards", "headband" to "Headband")
private val setupEyes = listOf("specs" to "Specs", "shades" to "Shades", "goggles" to "Goggles", "bandit" to "Bandit", "luchador" to "Luchador", "sleep" to "Sleep mask")
private val setupMouths = listOf("mouthguard" to "Mouthguard")

/** Native Compose port of iOS LiveProfileSetup at the pinned main revision. */
@Composable fun ProfileSetupFlow(model: MatMonkeyViewModel, snapshot: SocialSnapshot, onDone: () -> Unit) {
    val owner by model.owner.collectAsStateWithLifecycle()
    val busy by model.busy.collectAsStateWithLifecycle()
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var stepName by rememberSaveable { mutableStateOf(ProfileSetupStep.Details.name) }
    val step = ProfileSetupStep.valueOf(stepName)
    var name by rememberSaveable { mutableStateOf("") }
    var gym by rememberSaveable { mutableStateOf("") }
    var countryCode by rememberSaveable { mutableStateOf("+1") }
    var phone by rememberSaveable { mutableStateOf("") }
    var verificationCode by rememberSaveable { mutableStateOf("") }
    var verificationSentTo by rememberSaveable { mutableStateOf<String?>(null) }
    var verifiedPhone by rememberSaveable { mutableStateOf<String?>(null) }
    var phoneProblem by rememberSaveable { mutableStateOf<String?>(null) }
    var phoneBusy by rememberSaveable { mutableStateOf(false) }
    var belt by rememberSaveable { mutableStateOf<String?>(null) }
    var photo by rememberSaveable { mutableStateOf<String?>(null) }
    var photoKey by rememberSaveable { mutableStateOf(UUID.randomUUID().toString().lowercase()) }
    var loadingPhoto by rememberSaveable { mutableStateOf(false) }
    var photoRequest by remember { mutableIntStateOf(0) }
    var mood by rememberSaveable { mutableStateOf(setupMoods.random().first) }
    var fur by rememberSaveable { mutableStateOf(setupFurs.random().first) }
    var hair by rememberSaveable { mutableStateOf(setupHaircuts.random().first) }
    var head by rememberSaveable { mutableStateOf("none") }
    var eyes by rememberSaveable { mutableStateOf("none") }
    var mouth by rememberSaveable { mutableStateOf("none") }

    fun phoneError(error: Throwable): String = (error as? CloudError)?.message ?: "Couldn't confirm that number. Try again."
    val number = ProfileSetupPolicy.phoneNumber(countryCode, phone)
    val details = ProfileSetupDetails(name, gym, countryCode, phone, verifiedPhone, belt, loadingPhoto, phoneBusy)

    LaunchedEffect(owner) {
        if (phone.isNotEmpty()) return@LaunchedEffect
        val confirmed = runCatching { model.repository.backend.confirmedPhone() }.getOrNull() ?: return@LaunchedEffect
        val country = setupCountries.sortedByDescending { it.code.length }.firstOrNull { confirmed.startsWith(it.code) } ?: return@LaunchedEffect
        if (phone.isEmpty()) {
            countryCode = country.code
            phone = confirmed.removePrefix(country.code)
            verifiedPhone = confirmed
        }
    }

    val picker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
        if (uri == null) return@rememberLauncherForActivityResult
        val request = ++photoRequest
        val requestedOwner = owner
        loadingPhoto = true
        scope.launch {
            try {
                val imported = PhotoPipeline.import(context, uri, requestedOwner.orEmpty(), square = true)
                if (owner == requestedOwner && request == photoRequest) {
                    photo = imported.absolutePath
                    photoKey = UUID.randomUUID().toString().lowercase()
                }
            } catch (_: Exception) {
                if (owner == requestedOwner && request == photoRequest) model.error.value = "Couldn't read that photo. Try another one."
            } finally {
                if (request == photoRequest) loadingPhoto = false
            }
        }
    }

    fun go(next: ProfileSetupStep) { stepName = next.name }
    fun sendPhoneCode() {
        if (!ProfileSetupPolicy.validPhone(countryCode, phone) || phoneBusy) return
        val requestedOwner = owner
        val requestedNumber = number
        phoneBusy = true; phoneProblem = null
        scope.launch {
            try {
                model.repository.backend.sendPhoneCode(requestedNumber)
                if (owner == requestedOwner && ProfileSetupPolicy.phoneNumber(countryCode, phone) == requestedNumber) verificationSentTo = requestedNumber
            } catch (error: Exception) {
                if (owner == requestedOwner) phoneProblem = phoneError(error)
            } finally { if (owner == requestedOwner) phoneBusy = false }
        }
    }
    fun confirmPhone() {
        if (verificationSentTo != number || verificationCode.filter(Char::isDigit).length != 6 || phoneBusy) return
        val requestedOwner = owner
        val requestedNumber = number
        phoneBusy = true; phoneProblem = null
        scope.launch {
            try {
                model.repository.backend.confirmPhoneCode(requestedNumber, verificationCode.filter(Char::isDigit))
                if (owner == requestedOwner && ProfileSetupPolicy.phoneNumber(countryCode, phone) == requestedNumber) {
                    verifiedPhone = requestedNumber; verificationCode = ""
                }
            } catch (error: Exception) {
                if (owner == requestedOwner) phoneProblem = phoneError(error)
            } finally { if (owner == requestedOwner) phoneBusy = false }
        }
    }
    fun complete() {
        if (!details.canContinue(busy)) return
        val savedOwner = owner ?: return
        val savedPhone = number.takeIf { phone.isNotBlank() }
        model.run {
            var avatar: String? = null
            photo?.let { path ->
                val bytes = withContext(Dispatchers.IO) { java.io.File(path).readBytes() }
                avatar = "$savedOwner/$photoKey.jpg"
                try { model.repository.backend.upload(bytes, avatar!!, "avatars") }
                catch (error: Exception) {
                    val stored = runCatching { model.repository.backend.image(avatar!!, "avatars") }.getOrNull()
                    if (stored == null || !stored.contentEquals(bytes)) throw error
                }
            }
            require(model.owner.value == savedOwner) { "Sign-in changed. Try again." }
            val profile = jsonObject(
                "name" to details.trimmedName, "gym" to details.trimmedGym, "belt" to belt,
                "stripes" to 0, "timezone" to model.timezone, "phone" to savedPhone, "avatar_key" to avatar,
            )
            model.command("save_profile", profile, refresh = false)
            model.contactDiscovery.value = if (savedPhone != null) {
                model.repository.backend.rpc("set_contact_discovery", jsonObject("enabled" to true), savedOwner).jsonObject
            } else {
                model.answerAnnouncement("phone")
                jsonObject("phone_confirmed" to false, "phone_hint" to null, "discoverable" to false)
            }
            model.contactDiscoveryLoaded.value = true
            model.command("set_monkey", jsonObject("monkey" to "$mood.$fur.$hair", "extras" to "$head.$eyes.$mouth"))
            model.completedProfileSetup()
            onDone()
        }
    }

    when (step) {
        ProfileSetupStep.Details -> SetupDetailsStep(
            details = details, snapshot = snapshot, photo = photo, phoneProblem = phoneProblem,
            verificationCode = verificationCode, verificationSent = verificationSentTo == number,
            onName = { name = it.take(ProfileSetupPolicy.maxNameLength + 1) }, onGym = { gym = it },
            onCountry = {
                countryCode = it
                if (ProfileSetupPolicy.phoneNumber(it, phone) != verifiedPhone) { verificationSentTo = null; verificationCode = ""; phoneProblem = null }
            },
            onPhone = {
                phone = it
                if (ProfileSetupPolicy.phoneNumber(countryCode, it) != verifiedPhone) { verificationSentTo = null; verificationCode = ""; phoneProblem = null }
            },
            onCode = { verificationCode = it.filter(Char::isDigit).take(6) }, onSendCode = ::sendPhoneCode,
            onConfirmCode = ::confirmPhone, onBelt = { belt = it }, onPhoto = {
                picker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly))
            }, onRemovePhoto = { photo = null }, onSignOut = model::signOut,
            onNext = { go(ProfileSetupStep.Meet) }, globalBusy = busy,
        )
        ProfileSetupStep.Meet -> MonkeyMeetStep("$mood.$fur.$hair", { go(ProfileSetupStep.Details) }, { go(ProfileSetupStep.Build) }, { go(ProfileSetupStep.Reveal) })
        ProfileSetupStep.Build -> MonkeyBuildStep(
            name.trim(), mood, fur, hair, head, eyes, mouth,
            onMood = { mood = it }, onFur = { fur = it }, onHair = { hair = it },
            onHead = { head = it }, onEyes = { eyes = it }, onMouth = { mouth = it },
            onBack = { go(ProfileSetupStep.Meet) }, onSkip = { go(ProfileSetupStep.Reveal) }, onDone = { go(ProfileSetupStep.Reveal) },
        )
        ProfileSetupStep.Reveal -> MonkeyRevealStep(
            name.trim(), ProfileSetupPolicy.revealDetail(belt, gym), "$mood.$fur.$hair", "$head.$eyes.$mouth",
            busy, { go(ProfileSetupStep.Build) }, ::complete,
        )
    }
}

@Composable private fun SetupFrame(
    header: @Composable RowScope.() -> Unit,
    footer: @Composable RowScope.() -> Unit,
    content: @Composable ColumnScope.() -> Unit,
) {
    Column(Modifier.fillMaxSize().background(MMColor.bgApp)) {
        Row(Modifier.fillMaxWidth().heightIn(min = 54.dp).padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically, content = header)
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = 16.dp).padding(top = 8.dp, bottom = 24.dp).imePadding(),
            verticalArrangement = Arrangement.spacedBy(20.dp), content = content,
        )
        Row(Modifier.fillMaxWidth().background(MMColor.bgApp).padding(horizontal = 16.dp, vertical = 12.dp).navigationBarsPadding().imePadding(), horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically, content = footer)
    }
}

@Composable private fun StepDots(step: Int) {
    Row(Modifier.semantics { contentDescription = "Step $step of 4" }, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        (1..4).forEach { index -> Box(Modifier.width(if (index == step) 26.dp else 8.dp).height(6.dp).clip(CircleShape).background(if (index == step) MMColor.ink900 else MMColor.ink200)) }
    }
}

@Composable private fun RowScope.StepHeader(step: Int, back: () -> Unit, skip: (() -> Unit)? = null) {
    IconButton(back) { MMIcon("chevron-left", "Back") }
    StepDots(step)
    Spacer(Modifier.weight(1f))
    skip?.let { TextButton(it) { Text("Skip", color = MMColor.textTertiary) } }
}

@Composable private fun SetupDetailsStep(
    details: ProfileSetupDetails,
    snapshot: SocialSnapshot,
    photo: String?,
    phoneProblem: String?,
    verificationCode: String,
    verificationSent: Boolean,
    onName: (String) -> Unit,
    onGym: (String) -> Unit,
    onCountry: (String) -> Unit,
    onPhone: (String) -> Unit,
    onCode: (String) -> Unit,
    onSendCode: () -> Unit,
    onConfirmCode: () -> Unit,
    onBelt: (String) -> Unit,
    onPhoto: () -> Unit,
    onRemovePhoto: () -> Unit,
    onSignOut: () -> Unit,
    onNext: () -> Unit,
    globalBusy: Boolean,
) {
    var countryMenu by remember { mutableStateOf(false) }
    SetupFrame(header = {
        MMWordmark(Modifier.weight(1f), 28.dp)
        TextButton(onSignOut, enabled = !details.phoneBusy && !globalBusy) { Text("Sign out", color = MMColor.textSecondary) }
    }, footer = {
        MMButton("Next", onNext, Modifier.fillMaxWidth(), enabled = details.canContinue(globalBusy))
    }) {
        StepDots(1)
        Text("First, who's rolling?", style = MaterialTheme.typography.headlineMedium)
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(16.dp)) {
            Box(
                Modifier.size(96.dp).clip(CircleShape).background(MMColor.paper2).border(2.dp, MMColor.ink300, CircleShape)
                    .clickable(onClick = onPhoto).semantics { contentDescription = if (photo == null) "Add a profile photo" else "Change profile photo" },
                contentAlignment = Alignment.Center,
            ) {
                val bitmap = remember(photo) { photo?.let(BitmapFactory::decodeFile) }
                if (bitmap != null) Image(bitmap.asImageBitmap(), "Selected profile photo", Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
                else MMIcon("camera", null, Modifier.size(28.dp), MMColor.textSecondary)
            }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(if (photo == null) "Add a photo" else "Looking sharp", style = MaterialTheme.typography.titleSmall)
                Text("Optional. Helps your partners spot you on the mat.", style = MaterialTheme.typography.bodySmall, color = MMColor.textSecondary)
                if (photo != null) TextButton(onRemovePhoto, contentPadding = PaddingValues(0.dp)) { Text("Remove photo") }
            }
        }
        RequiredInput(details.name, onName, "Name", "What your partners call you")
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text("Phone number (optional)", style = MaterialTheme.typography.bodySmall)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Box {
                    Surface(
                        Modifier.height(56.dp).clickable { countryMenu = true }.border(1.5.dp, MMColor.controlBorder, RoundedCornerShape(MMRadius.radiusMd)),
                        color = MMColor.surfaceInput, shape = RoundedCornerShape(MMRadius.radiusMd),
                    ) { Row(Modifier.padding(horizontal = 12.dp), verticalAlignment = Alignment.CenterVertically) { Text(details.countryCode); MMIcon("chevron-down", null, Modifier.size(16.dp), MMColor.textTertiary) } }
                    DropdownMenu(countryMenu, { countryMenu = false }) {
                        setupCountries.forEach { country -> DropdownMenuItem({ Text("${country.name} ${country.code}") }, { onCountry(country.code); countryMenu = false }) }
                    }
                }
                OutlinedTextField(
                    details.phone, onPhone, Modifier.weight(1f), placeholder = { Text("(555) 000-0000") }, singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Phone), shape = RoundedCornerShape(MMRadius.radiusMd),
                )
            }
            Text("Optional for now. Confirm it by text if you want training partners to find you by number.", style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
            when {
                details.verifiedPhone == details.phoneNumber && ProfileSetupPolicy.validPhone(details.countryCode, details.phone) -> Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                    MMIcon("circle-check", null, Modifier.size(16.dp), MMColor.mint700); Text("Number confirmed", style = MaterialTheme.typography.bodySmall, color = MMColor.mint700)
                }
                verificationSent -> {
                    RequiredInput(verificationCode, onCode, "Verification code", "123456", KeyboardType.Number)
                    MMButton(if (details.phoneBusy) "Confirming…" else "Confirm number", onConfirmCode, Modifier.fillMaxWidth(), enabled = !details.phoneBusy && verificationCode.length == 6, primary = false)
                }
                else -> MMButton(if (details.phoneBusy) "Sending…" else "Text me a code", onSendCode, Modifier.fillMaxWidth(), enabled = !details.phoneBusy && ProfileSetupPolicy.validPhone(details.countryCode, details.phone), primary = false)
            }
            phoneProblem?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = MMColor.danger500) }
        }
        GymSearchField(details.gym, onGym, snapshot.profiles.map { it.text("gym") }.filter(String::isNotBlank).distinct(), label = "Home gym *")
        BeltPicker(details.belt, onBelt)
    }
}

@Composable private fun RequiredLabel(text: String) {
    Row(horizontalArrangement = Arrangement.spacedBy(3.dp)) { Text(text, style = MaterialTheme.typography.bodySmall); Text("*", style = MaterialTheme.typography.bodySmall, color = MMColor.accentPress) }
}

@Composable private fun RequiredInput(value: String, onChange: (String) -> Unit, label: String, placeholder: String, keyboard: KeyboardType = KeyboardType.Text) {
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        RequiredLabel(label)
        OutlinedTextField(
            value, onChange, Modifier.fillMaxWidth(), placeholder = { Text(placeholder) }, singleLine = true,
            keyboardOptions = KeyboardOptions(keyboardType = keyboard), shape = RoundedCornerShape(MMRadius.radiusMd),
        )
    }
}

@Composable private fun BeltPicker(selected: String?, onSelect: (String) -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        RequiredLabel("Belt")
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            ProfileSetupPolicy.adultBelts.forEach { rank ->
                val color = when (rank) { "white" -> MMColor.beltWhite; "blue" -> MMColor.beltBlue; "purple" -> MMColor.beltPurple; "brown" -> MMColor.beltBrown; else -> MMColor.beltBlack }
                val picked = rank == selected
                Column(
                    Modifier.weight(1f).heightIn(min = 64.dp).clip(RoundedCornerShape(MMRadius.radiusMd))
                        .background(if (picked) MMColor.paper2 else MMColor.surfaceCard)
                        .border(if (picked) 2.dp else 1.dp, if (picked) MMColor.ink900 else MMColor.controlBorder, RoundedCornerShape(MMRadius.radiusMd))
                        .clickable { onSelect(rank) }.padding(horizontal = 4.dp, vertical = 8.dp)
                        .semantics { role = Role.RadioButton; contentDescription = "${rank.replaceFirstChar { it.uppercase() }} belt" },
                    horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(7.dp),
                ) {
                    Row(Modifier.width(40.dp).height(10.dp).clip(RoundedCornerShape(3.dp)).background(color), horizontalArrangement = Arrangement.End) {
                        Box(Modifier.width(10.dp).fillMaxHeight().background(if (rank == "black") MMColor.beltBarRed else MMColor.beltBarBlack))
                    }
                    Text(rank.replaceFirstChar { it.uppercase() }, style = MaterialTheme.typography.labelMedium, textAlign = TextAlign.Center, maxLines = 1)
                }
            }
        }
    }
}

@Composable private fun MonkeyMeetStep(monkey: String, back: () -> Unit, build: () -> Unit, keep: () -> Unit) {
    val crew = listOf("side.ink-900.curls", "grin.coral-700.mohawk", "focused.ink-500.clean", "happy.ink-500.topknot", "tired.ink-900.fringe")
    SetupFrame(header = { StepHeader(2, back, keep) }, footer = {
        Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            MMButton("Build my monkey", build, Modifier.fillMaxWidth())
            TextButton(keep, Modifier.fillMaxWidth()) { Text("Keep this one", color = MMColor.textSecondary) }
        }
    }) {
        Spacer(Modifier.height(20.dp))
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.Center) { MMMonkey(monkey, 188.dp) }
        Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Text("Meet your monkey.", style = MaterialTheme.typography.headlineLarge, textAlign = TextAlign.Center)
            Text("It sits next to your name on posts, sessions and streaks. Make it look like you.", style = MaterialTheme.typography.bodyLarge, color = MMColor.textSecondary, textAlign = TextAlign.Center)
        }
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.Center) { crew.forEach { MMMonkey(it, 44.dp); Spacer(Modifier.width(8.dp)) } }
    }
}

@Composable private fun MonkeyBuildStep(
    name: String, mood: String, fur: String, hair: String, head: String, eyes: String, mouth: String,
    onMood: (String) -> Unit, onFur: (String) -> Unit, onHair: (String) -> Unit,
    onHead: (String) -> Unit, onEyes: (String) -> Unit, onMouth: (String) -> Unit,
    onBack: () -> Unit, onSkip: () -> Unit, onDone: () -> Unit,
) {
    var part by rememberSaveable { mutableStateOf("Mood") }
    val code = "$mood.$fur.$hair"
    val extras = "$head.$eyes.$mouth"
    val hasExtras = listOf(head, eyes, mouth).any { it != "none" }
    val hint = when (part) { "Mood" -> "How do you show up to class?"; "Fur" -> "Pick your fur."; "Haircut" -> "Fresh cut or post-roll chaos?"; else -> "Mix up to three: one per spot." }
    SetupFrame(header = { StepHeader(3, onBack, onSkip) }, footer = {
        if (part == "Extras" && hasExtras) TextButton({ onHead("none"); onEyes("none"); onMouth("none") }) { Text("Clear all", color = MMColor.textSecondary) }
        MMButton("Looks like me", onDone, Modifier.weight(1f))
    }) {
        Row(Modifier.fillMaxWidth().padding(top = 12.dp), horizontalArrangement = Arrangement.Center) { MMMonkey(code, 180.dp, extras) }
        Surface(shape = CircleShape, color = MMColor.white, shadowElevation = 2.dp, modifier = Modifier.align(Alignment.CenterHorizontally)) {
            Row(Modifier.padding(horizontal = 14.dp, vertical = 7.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(name.ifEmpty { "You" }, style = MaterialTheme.typography.bodyMedium); MMMonkey(code, 22.dp, extras)
            }
        }
        if (part == "Extras" && hasExtras) Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            listOf(head to setupHeads, eyes to setupEyes, mouth to setupMouths).forEach { (value, options) ->
                options.firstOrNull { it.first == value }?.let { item -> AssistChip({ when { value == head -> onHead("none"); value == eyes -> onEyes("none"); else -> onMouth("none") } }, { Text("${item.second} ×") }) }
            }
        } else Text(hint, Modifier.fillMaxWidth(), style = MaterialTheme.typography.bodyMedium, color = MMColor.textSecondary, textAlign = TextAlign.Center)
        SetupTabs(part) { part = it }
        when (part) {
            "Mood" -> MonkeyOptionGrid(setupMoods, mood, preview = { value -> "$value.ink-900.tuft" }, extras = { "" }, onSelect = onMood)
            "Fur" -> MonkeyOptionGrid(setupFurs, fur, preview = { value -> "happy.$value.tuft" }, extras = { "" }, onSelect = onFur)
            "Haircut" -> MonkeyOptionGrid(setupHaircuts, hair, preview = { value -> "happy.ink-900.$value" }, extras = { "" }, onSelect = onHair)
            else -> Column(verticalArrangement = Arrangement.spacedBy(22.dp)) {
                ExtraGroup("Head", "Mat gear", setupHeads, head, { value -> "$value.none.none" }, onHead)
                ExtraGroup("Eyes", "Eyewear and masks", setupEyes, eyes, { value -> "none.$value.none" }, onEyes)
                ExtraGroup("Mouth", "Mat gear", setupMouths, mouth, { value -> "none.none.$value" }, onMouth)
            }
        }
    }
}

@Composable private fun SetupTabs(selected: String, onSelect: (String) -> Unit) {
    Row(Modifier.fillMaxWidth().clip(CircleShape).background(MMColor.paper2).padding(3.dp), horizontalArrangement = Arrangement.spacedBy(2.dp)) {
        listOf("Mood", "Fur", "Haircut", "Extras").forEach { tab ->
            Surface(
                Modifier.weight(1f).heightIn(min = 40.dp).clickable { onSelect(tab) },
                color = if (selected == tab) MMColor.ink900 else Color.Transparent, shape = CircleShape,
            ) { Box(contentAlignment = Alignment.Center) { Text(tab, style = MaterialTheme.typography.labelMedium, color = if (selected == tab) MMColor.textInverse else MMColor.textSecondary) } }
        }
    }
}

@Composable private fun MonkeyOptionGrid(
    options: List<Pair<String, String>>, selected: String,
    preview: (String) -> String, extras: (String) -> String, onSelect: (String) -> Unit,
) {
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        options.chunked(3).forEach { row ->
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                row.forEach { item -> MonkeyOptionTile(item.second, preview(item.first), extras(item.first), item.first == selected, Modifier.weight(1f)) { onSelect(item.first) } }
                repeat(3 - row.size) { Spacer(Modifier.weight(1f)) }
            }
        }
    }
}

@Composable private fun ExtraGroup(title: String, note: String, options: List<Pair<String, String>>, selected: String, extras: (String) -> String, onSelect: (String) -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) { Text(title, style = MaterialTheme.typography.titleSmall); Text(note, style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary) }
        MonkeyOptionGrid(options, selected, { "happy.ink-900.tuft" }, extras) { onSelect(if (it == selected) "none" else it) }
    }
}

@Composable private fun MonkeyOptionTile(label: String, code: String, extras: String, selected: Boolean, modifier: Modifier = Modifier, onClick: () -> Unit) {
    Surface(
        modifier.heightIn(min = 104.dp).border(if (selected) 2.dp else 0.dp, MMColor.ink900, RoundedCornerShape(MMRadius.radiusLg)).clickable(onClick = onClick),
        color = MMColor.white, shape = RoundedCornerShape(MMRadius.radiusLg), shadowElevation = if (selected) 0.dp else 2.dp,
    ) {
        Box {
            Column(Modifier.fillMaxWidth().padding(top = 12.dp, bottom = 10.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
                MMMonkey(code, 64.dp, extras); Text(label, style = MaterialTheme.typography.bodySmall, textAlign = TextAlign.Center)
            }
            if (selected && extras.isNotBlank()) Box(Modifier.align(Alignment.TopEnd).padding(8.dp).size(22.dp).clip(CircleShape).background(MMColor.ink900), contentAlignment = Alignment.Center) { MMIcon("check", null, Modifier.size(13.dp), MMColor.white) }
        }
    }
}

@Composable private fun MonkeyRevealStep(name: String, detail: String, code: String, extras: String, busy: Boolean, back: () -> Unit, complete: () -> Unit) {
    val firstName = name.substringBefore(' ').ifEmpty { name }
    SetupFrame(header = { StepHeader(4, back) }, footer = { MMButton("Complete my profile", complete, Modifier.fillMaxWidth(), enabled = !busy) }) {
        Spacer(Modifier.height(12.dp))
        Surface(Modifier.align(Alignment.CenterHorizontally).rotate(-4f), color = MMColor.white, shape = RoundedCornerShape(MMRadius.radiusMd), shadowElevation = 10.dp) {
            Column(Modifier.padding(horizontal = 18.dp).padding(top = 18.dp, bottom = 20.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Box(Modifier.size(190.dp).clip(RoundedCornerShape(10.dp)).background(MMColor.paper2), contentAlignment = Alignment.Center) { MMMonkey(code, 160.dp, extras) }
                Text(if (detail.isEmpty()) firstName else "$firstName, ${detail.lowercase()}", style = MaterialTheme.typography.titleMedium)
            }
        }
        Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Text("Looking sharp, $firstName.", style = MaterialTheme.typography.headlineLarge, textAlign = TextAlign.Center)
            Text("Your monkey goes next to your name. Change it any time in Account.", style = MaterialTheme.typography.bodyLarge, color = MMColor.textSecondary, textAlign = TextAlign.Center)
        }
        MMCard {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                MMAvatar(name, Modifier.size(40.dp))
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) { Text(name, style = MaterialTheme.typography.bodyMedium); MMMonkey(code, 22.dp, extras) }
                    if (detail.isNotEmpty()) Text(detail, style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
                }
            }
        }
    }
}

/** Debug-only callers use this to inspect the same production step composables without an account. */
@Composable internal fun ProfileSetupPreview(step: ProfileSetupStep) {
    when (step) {
        ProfileSetupStep.Details -> SetupDetailsStep(
            details = ProfileSetupDetails("", "", "+1", "", null, null), snapshot = SocialSnapshot(),
            photo = null, phoneProblem = null, verificationCode = "", verificationSent = false,
            onName = {}, onGym = {}, onCountry = {}, onPhone = {}, onCode = {}, onSendCode = {}, onConfirmCode = {},
            onBelt = {}, onPhoto = {}, onRemovePhoto = {}, onSignOut = {}, onNext = {}, globalBusy = false,
        )
        ProfileSetupStep.Meet -> MonkeyMeetStep("happy.ink-900.tuft", {}, {}, {})
        ProfileSetupStep.Build -> MonkeyBuildStep(
            "Sam", "happy", "ink-900", "tuft", "none", "none", "none",
            {}, {}, {}, {}, {}, {}, {}, {}, {},
        )
        ProfileSetupStep.Reveal -> MonkeyRevealStep("Sam Lee", "Blue belt · Tidewater BJJ", "happy.ink-900.tuft", "none.none.none", false, {}, {})
    }
}
