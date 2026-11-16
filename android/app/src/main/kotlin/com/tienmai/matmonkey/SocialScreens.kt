package com.tienmai.matmonkey

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavHostController
import com.google.zxing.*
import com.google.zxing.common.HybridBinarizer
import com.google.zxing.qrcode.QRCodeWriter
import com.tienmai.matmonkey.design.*
import com.tienmai.matmonkey.model.*
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.*
import java.time.*
import java.time.temporal.TemporalAdjusters
import java.util.UUID
import kotlinx.coroutines.delay
import androidx.compose.ui.text.style.TextOverflow

private fun JsonObject.commentIdentity() = text("client_id").ifBlank { id }

@Composable fun PrivatePhoto(model: MatMonkeyViewModel, key: String, bucket: String = "session-photos", owner: String, modifier: Modifier = Modifier) {
    var bitmap by remember(owner, bucket, key) { mutableStateOf<Bitmap?>(null) }
    var failed by remember(owner, bucket, key) { mutableStateOf(false) }
    var retry by remember { mutableIntStateOf(0) }
    LaunchedEffect(owner, bucket, key, retry) {
        failed = false
        try {
            val bytes = model.repository.backend.image(key, bucket)
            val decoded = withContext(Dispatchers.Default) {
                val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
                var sample = 1
                while (maxOf(bounds.outWidth,bounds.outHeight)/sample > 1024) sample *= 2
                BitmapFactory.decodeByteArray(bytes, 0, bytes.size, BitmapFactory.Options().apply { inSampleSize = sample })
            }
            if (model.owner.value == owner) { bitmap = decoded; failed = decoded == null }
        } catch (e: kotlinx.coroutines.CancellationException) { throw e }
        catch (_: Exception) { failed = true }
    }
    if (bitmap != null) Image(bitmap!!.asImageBitmap(), "Training memory", modifier.fillMaxWidth().heightIn(max = 320.dp), contentScale = androidx.compose.ui.layout.ContentScale.Crop)
    else if (failed) TextButton({ retry++ }) { Text("Load photo again") }
    else LinearProgressIndicator(Modifier.fillMaxWidth())
}
@Composable fun PostCard(model: MatMonkeyViewModel, snapshot: SocialSnapshot, owner: String, post: JsonObject, showMedia: Boolean = true, openPerson: (String) -> Unit = {}, onOpen: () -> Unit) {
    val context = LocalContext.current
    var commentsExpanded by rememberSaveable(post.id) { mutableStateOf(false) }
    var expanded by rememberSaveable(post.id) { mutableStateOf(false) }
    MMCard {
        Row(Modifier.fillMaxWidth().clickable(onClick = onOpen), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            MMAvatar(snapshot.name(post.text("author")))
            Column(Modifier.weight(1f)) {
                snapshot.person(post.text("author"))?.let { MemberName(it) }
                Text(displayDate(post.text("occurred_at")), style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
            }
            MMIcon("chevron-right", "Open memory")
        }
        Text(post.text("title"), style = MaterialTheme.typography.titleLarge)
        Text(post.text("venue"), style = MaterialTheme.typography.bodySmall, color = MMColor.textSecondary)
        snapshot.gallery(post, post = true).takeIf { showMedia }.orEmpty().forEach { PrivateMedia(model, it, owner) }
        if (post.text("caption").isNotBlank()) {
            Text(post.text("caption"), maxLines = if (expanded) Int.MAX_VALUE else 3, overflow = TextOverflow.Ellipsis)
            if (post.text("caption").length > 120 || post.text("caption").count { it == '\n' } >= 3) TextButton({ expanded = !expanded }) { Text(if (expanded) "Show less" else "Read more") }
        }
        snapshot.session(post.text("session_id"))?.let { session ->
            val worked = SessionNoteCodec.decode(session.text("note")).focus.filter { it.isCompleted }
            if (worked.isNotEmpty()) {
                Text("Worked on", style = MaterialTheme.typography.titleSmall)
                worked.forEachIndexed { index, focus -> Text("${index + 1}. ${focus.title}") }
            }
        }
        val likes = snapshot.likes.filter { it.text("post_id") == post.id }
        val liked = likes.any { it.text("user_id") == owner }
        Row(verticalAlignment = Alignment.CenterVertically) {
            IconButton({ model.setLike(post.id, !liked) }) { MMIcon("heart", if (liked) "Unlike memory" else "Like memory", tint = if (liked) MMColor.accent else MMColor.ink700) }
            Text("${likes.size}", style = MaterialTheme.typography.bodySmall)
            TextButton({ commentsExpanded = !commentsExpanded }) { Text("${snapshot.comments.count { it.text("post_id") == post.id }} comments") }
            val attendees = snapshot.tags.filter { it.text("post_id") == post.id }.map { it.text("user_id") } + post.strings("participants") + post.text("author")
            if (owner in attendees) IconButton({ model.run { shareStory(context, model, snapshot, post, owner) } }) { MMIcon("share-2", "Share to your story") }
        }
        if (showMedia) {
            val comments = snapshot.comments.filter { it.text("post_id") == post.id }.sortedBy { it.text("created_at") }
            (if (commentsExpanded) comments else comments.take(1)).forEach { comment -> key(comment.commentIdentity()) {
                Text(androidx.compose.ui.text.buildAnnotatedString {
                    val author = comment.text("author")
                    pushLink(androidx.compose.ui.text.LinkAnnotation.Clickable("person:$author") { openPerson(author) })
                    pushStyle(androidx.compose.ui.text.SpanStyle(fontWeight = androidx.compose.ui.text.font.FontWeight.Bold))
                    append(snapshot.name(author)); pop(); pop(); append(" ")
                    pushLink(androidx.compose.ui.text.LinkAnnotation.Clickable("comments:${post.id}") { commentsExpanded = !commentsExpanded })
                    append(comment.text("body")); pop()
                }, Modifier.fillMaxWidth())
            } }
            if (commentsExpanded) InlineCommentComposer(model, owner, post.id)
        }
    }
}
@OptIn(ExperimentalFoundationApi::class)
@Composable fun PostScreen(model: MatMonkeyViewModel, snapshot: SocialSnapshot, owner: String, id: String, nav: NavHostController) {
    var body by rememberSaveable(id) { mutableStateOf("") }
    var commentKey by rememberSaveable(id) { mutableStateOf(UUID.randomUUID().toString()) }
    var report by remember { mutableStateOf(false) }
    var reason by rememberSaveable { mutableStateOf("") }
    var delete by remember { mutableStateOf(false) }
    var edit by remember { mutableStateOf(false) }
    var caption by rememberSaveable { mutableStateOf("") }
    val context = LocalContext.current
    val prefs = remember(owner) { context.getSharedPreferences("terms", Context.MODE_PRIVATE) }
    var accepted by remember(owner) { mutableStateOf(prefs.getBoolean("$owner:v1", false)) }
    val busy by model.busy.collectAsStateWithLifecycle()
    LaunchedEffect(id) { model.run { model.repository.hydratePost(id) } }
    var postedID by rememberSaveable(id) { mutableStateOf<String?>(null) }
    var sendingComment by rememberSaveable(id) { mutableStateOf(false) }
    ScreenContent("Training memory", { nav.popBackStack() }, footer = {
        if (snapshot.posts.any { it.id == id }) Column(Modifier.fillMaxWidth().padding(16.dp).imePadding(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            if (!accepted) TermsAcceptance { accepted = true; prefs.edit().putBoolean("$owner:v1", true).apply() }
            MMInput(body, { body = it; commentKey = UUID.randomUUID().toString() }, "Add a comment", singleLine = false)
            val query = MentionParser.query(body)
            if (query != null) snapshot.profiles.filter { it.text("username").startsWith(query, true) && it.text("username").isNotBlank() }.take(5).forEach { person ->
                TextButton({ body = MentionParser.insert(body, person.text("username")) }) { Text("@${person.text("username")} · ${person.text("name")}") }
            }
            MMButton("Send comment", {
                val sent = body.trim()
                val receipt = commentKey
                body = ""; commentKey = UUID.randomUUID().toString(); sendingComment = true
                model.addComment(id, sent, receipt) { result ->
                    sendingComment = false
                    result.onSuccess { postedID = it; model.message.value = "Comment posted" }
                        .onFailure { if (body.isBlank()) body = sent }
                }
            }, enabled = accepted && PhotoDiscussion.valid(body) && !sendingComment)
        }
    }) {
        val post = snapshot.posts.firstOrNull { it.id == id }
        if (post == null) { MMEmpty("Memory unavailable", "It may have been removed, or your connection needs a refresh.", action = "Refresh", onAction = model::refresh); return@ScreenContent }
        PostCard(model, snapshot, owner, post, showMedia = false) { }
        snapshot.gallery(post, post = true).forEach { photo ->
            if (snapshot.session_photo_comments_available == true) PhotoThread(model, snapshot, photo, post.text("author"), owner, id)
            PrivateMedia(model, photo, owner)
        }
        Row { TextButton({ report = true }) { Text("Report memory") }; if (post.text("author") == owner) TextButton({ caption = post.text("caption"); edit = true }) { Text("Edit caption") }; if (post.text("author") == owner) TextButton({ delete = true }) { Text("Delete memory", color = MMColor.danger500) } }
        val photoSession = snapshot.session(post.text("session_id")) ?: jsonObject("id" to post.text("session_id"), "organizer" to post.text("author"), "post_audience" to post.text("audience"), "status" to "completed", "starts_at" to post.text("occurred_at"))
        ParticipantPhotos(model, snapshot, photoSession, owner, publishedPost = id)
        Text("Mat chat", style = MaterialTheme.typography.titleLarge)
        val comments = snapshot.comments.filter { it.text("post_id") == id }.sortedBy { it.text("created_at") }
        comments.forEach { comment -> key(comment.commentIdentity()) {
            val reveal = remember(comment.id) { BringIntoViewRequester() }
            LaunchedEffect(postedID) { if (postedID == comment.id) { delay(250); reveal.bringIntoView() } }
            MMCard(Modifier.bringIntoViewRequester(reveal)) {
            snapshot.person(comment.text("author"))?.let { MemberName(it) }
            Text(comment.text("body"))
            if (comment.text("author") == owner) TextButton({ model.run { model.command("delete_comment", jsonObject("comment_id" to comment.id)) } }) { Text("Delete comment") }
            else TextButton({ model.run { model.command("report_comment", jsonObject("comment_id" to comment.id, "reason" to "Inappropriate content")); model.message.value = "Report sent. Thank you for looking out for your crew." } }) { Text("Report comment") }
        } } }
        if (comments.isEmpty()) Text("Say something kind about the rolls.", color = MMColor.textTertiary)

    }
    if (edit) AlertDialog(onDismissRequest = { edit = false }, title = { Text("Edit caption") }, text = { MMInput(caption, { caption = it }, "How were the rolls?", Modifier.heightIn(min = 180.dp), singleLine = false) }, confirmButton = { TextButton({ model.run { val post = snapshot.posts.first { it.id == id }; model.command("edit_post", jsonObject("post_id" to id, "version" to post.number("version"), "caption" to caption)); edit = false; model.message.value = "Caption saved" } }, enabled = caption.length <= 4000) { Text("Save caption") } }, dismissButton = { TextButton({ edit = false }) { Text("Cancel") } })
    if (report) AlertDialog(onDismissRequest = { report = false }, title = { Text("Report this memory") }, text = { MMInput(reason, { reason = it }, "What should be reviewed?", singleLine = false) }, confirmButton = { TextButton({ report = false; model.run { model.command("report_post", jsonObject("post_id" to id, "reason" to reason)); model.message.value = "Report sent. Thank you for looking out for your crew." } }, enabled = reason.isNotBlank() && reason.length <= 2000) { Text("Send report") } }, dismissButton = { TextButton({ report = false }) { Text("Cancel") } })
    if (delete) AlertDialog(onDismissRequest = { delete = false }, title = { Text("Delete this memory?") }, text = { Text("This removes it from Activity for everyone.") }, confirmButton = { TextButton({ delete = false; model.run { val post = snapshot.posts.first { it.id == id }; model.command("delete_post", jsonObject("post_id" to id, "version" to post.number("version"))); nav.popBackStack() } }) { Text("Delete memory") } }, dismissButton = { TextButton({ delete = false }) { Text("Keep memory") } })
}
@Composable fun FriendsScreen(model: MatMonkeyViewModel, snapshot: SocialSnapshot, owner: String, nav: NavHostController) {
    val context = LocalContext.current
    var link by rememberSaveable { mutableStateOf("") }
    var code by rememberSaveable { mutableStateOf("") }
    var search by rememberSaveable { mutableStateOf("") }
    var results by remember { mutableStateOf(emptyList<JsonObject>()) }
    LaunchedEffect(search, owner) {
        val term = search.trim().removePrefix("@")
        if (term.length < 3) { results = emptyList(); return@LaunchedEffect }
        delay(300)
        try {
            val found = model.repository.backend.rpc("search_usernames", jsonObject("query" to term)).jsonArray.map { it.jsonObject }
            if (model.owner.value == owner) results = found
        } catch (e: kotlinx.coroutines.CancellationException) { throw e }
        catch (_: Exception) { results = emptyList() }
    }
    val qrPicker = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri -> if (uri != null) model.run {
        val decoded = withContext(Dispatchers.IO) {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            context.contentResolver.openInputStream(uri).use { BitmapFactory.decodeStream(it, null, bounds) }
            var sample = 1; while (maxOf(bounds.outWidth, bounds.outHeight)/sample > 2048) sample *= 2
            val bitmap = context.contentResolver.openInputStream(uri).use { BitmapFactory.decodeStream(it, null, BitmapFactory.Options().apply { inSampleSize = sample }) } ?: error("Choose a QR code photo.")
            val pixels = IntArray(bitmap.width*bitmap.height); bitmap.getPixels(pixels, 0, bitmap.width, 0, 0, bitmap.width, bitmap.height)
            try { MultiFormatReader().decode(BinaryBitmap(HybridBinarizer(RGBLuminanceSource(bitmap.width, bitmap.height, pixels)))).text } finally { bitmap.recycle() }
        }
        require(InvitationLinks.parse(decoded, BuildConfig.APP_LINK_HOST) != null) { "That isn't a Mat Monkey invitation." }
        model.repository.receiveLink(decoded, BuildConfig.APP_LINK_HOST); model.repository.redeemPending(BuildConfig.APP_LINK_HOST); model.message.value = "You're connected. Time for a roll."
    } }
    ScreenContent("Training partners", { nav.popBackStack() }) {
        MMInput(search, { search = it }, "Find a partner by @username")
        results.forEach { person -> MMCard {
            MemberName(person); Text("@${person.text("username")}", fontFamily = MonoFont)
            MMButton(if (person.id in snapshot.connectionIDs(owner)) "Connected" else "Follow", { model.run {
                model.command("follow_username", jsonObject("username" to person.text("username"), "user_id" to person.id))
            } }, primary = false, enabled = person.id !in snapshot.connectionIDs(owner))
        } }
        MMEmpty("Bring your people", "Share your code or open a partner's invitation. No stranger matching. Just your crew.", "qr-code")
        if (code.isBlank()) MMButton("Show my QR code", { model.run {
            val token = model.command("friend_token", jsonObject(), refresh = false).text("token")
            code = InvitationLinks.make(Invitation("friend", token), BuildConfig.APP_LINK_HOST, BuildConfig.APP_LINKS_ENABLED)
        } }, Modifier.fillMaxWidth())
        else {
            val qr = remember(code) {
                val matrix = QRCodeWriter().encode(code, BarcodeFormat.QR_CODE, 600, 600)
                Bitmap.createBitmap(600, 600, Bitmap.Config.ARGB_8888).apply {
                    val pixels = IntArray(600*600) { i -> if (matrix[i%600, i/600]) android.graphics.Color.rgb(29,27,24) else android.graphics.Color.WHITE }
                    setPixels(pixels, 0, 600, 0, 0, 600, 600)
                }
            }
            Image(qr.asImageBitmap(), "Your Mat Monkey invitation QR code", Modifier.fillMaxWidth().height(260.dp))
            MMButton("Share my invitation", { share(context, code) }, Modifier.fillMaxWidth())
            Text("Your code stays the same. Share it with your training partners.", style = MaterialTheme.typography.bodySmall)
        }
        MMInput(link, { link = it }, "Paste an invitation link")
        MMButton("Open invitation", { model.run {
            require(InvitationLinks.parse(link.trim(), BuildConfig.APP_LINK_HOST) != null) { "Paste a valid Mat Monkey invitation." }
            model.repository.receiveLink(link.trim(), BuildConfig.APP_LINK_HOST); model.repository.redeemPending(BuildConfig.APP_LINK_HOST); link = ""
        } }, enabled = link.isNotBlank(), primary = false)
        MMButton("Scan a partner's code", {
            val options = com.google.mlkit.vision.codescanner.GmsBarcodeScannerOptions.Builder().setBarcodeFormats(com.google.mlkit.vision.barcode.common.Barcode.FORMAT_QR_CODE).build()
            com.google.mlkit.vision.codescanner.GmsBarcodeScanning.getClient(context, options).startScan()
                .addOnSuccessListener { barcode ->
                    val value = barcode.rawValue
                    if (value != null && InvitationLinks.parse(value, BuildConfig.APP_LINK_HOST) != null) { model.receiveLink(value); model.redeemPending() }
                    else model.error.value = "That isn't a Mat Monkey invitation."
                }.addOnFailureListener { model.error.value = "The scanner couldn't open. Try again, paste a link, or read a QR photo." }
        }, primary = false)
        MMButton("Read QR from a photo", { qrPicker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) }, primary = false)
        Text("Your partners", style = MaterialTheme.typography.titleLarge)
        snapshot.connectionIDs(owner).forEach { friend -> MMCard(Modifier.clickable { nav.navigate(FriendDetail(friend)) }) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) { MMAvatar(snapshot.name(friend)); snapshot.person(friend)?.let { MemberName(it) } }
        } }
    }
}
@Composable fun FriendScreen(model: MatMonkeyViewModel, snapshot: SocialSnapshot, owner: String, id: String, nav: NavHostController) {
    var block by remember { mutableStateOf(false) }
    var partners by remember { mutableStateOf<List<JsonObject>?>(null) }
    var showPartners by remember { mutableStateOf(false) }
    val gymMates by model.gymMates.collectAsStateWithLifecycle()
    val contacts by model.contactSuggestions.collectAsStateWithLifecycle()
    val person = snapshot.person(id) ?: (gymMates + contacts).firstOrNull { it.id == id }
    ScreenContent("Training partner", { nav.popBackStack() }) {
        if (person == null) { MMEmpty("Partner unavailable", "Try refreshing your training circle.", action = "Refresh", onAction = model::refresh); return@ScreenContent }
        MMCard {
            MMAvatar(person.text("name"), Modifier.size(80.dp)); MemberName(person, large = true)
            Text(person.text("gym")); Text("${person.text("belt")} belt · ${person.number("stripes")} stripes")
            val friendship = snapshot.friendships.firstOrNull { setOf(it.text("a"), it.text("b")) == setOf(owner, id) }
            if (friendship != null) {
                val credits = snapshot.credits.filter { it.text("friendship_id") == friendship.id }.map { it.text("week_start") }
                val clock = runCatching { Instant.parse(snapshot.server_time) }.getOrDefault(Instant.now())
                val result = StreakCalculator.calculate(credits, friendship.text("timezone"), clock)
                val zone = runCatching { ZoneId.of(friendship.text("timezone")) }.getOrDefault(ZoneId.of("UTC"))
                val monday = clock.atZone(zone).toLocalDate().with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY))
                MMStreak((7L downTo 0L).map { monday.minusWeeks(it).toString() in credits }, result.current, result.best)
            }
        }
        ProfileActivityCalendar(snapshot, id, own = false) { nav.navigate(PostDetail(it)) }
        MMButton("See training partners", { model.run {
            val rows = model.repository.backend.partners(id)
            partners = rows; showPartners = true
        } }, primary = false)
        if (showPartners) {
            if (partners == null) Text("This partner list is private.")
            else partners.orEmpty().forEach { partner -> Text(partner.text("name"), style = MaterialTheme.typography.titleMedium) }
        }
        if (id in snapshot.connectionIDs(owner)) TextButton({ model.run { model.command("set_follow", jsonObject("user_id" to id, "follow" to false)); nav.popBackStack() } }) { Text("Unfollow") }
        TextButton({ block = true }) { Text("Block ${person.text("name")}", color = MMColor.danger500) }
    }
    if (block) AlertDialog(onDismissRequest = { block = false }, title = { Text("Block this partner?") }, text = { Text("Their activity and invitations will be hidden from you. You can unblock them from Settings when you are ready.") }, confirmButton = { TextButton({ block = false; model.run { model.command("block_user", jsonObject("user_id" to id)); nav.popBackStack() } }) { Text("Block partner") } }, dismissButton = { TextButton({ block = false }) { Text("Cancel") } })
}
@Composable fun NotificationsScreen(model: MatMonkeyViewModel, snapshot: SocialSnapshot, nav: NavHostController) {
    var invitesOnly by rememberSaveable { mutableStateOf(false) }
    LaunchedEffect(Unit) { model.run { model.command("read_notifications", jsonObject()) } }
    ScreenContent("Notifications", { nav.popBackStack() }) {
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            FilterChip(!invitesOnly, { invitesOnly = false }, { Text("All") })
            FilterChip(invitesOnly, { invitesOnly = true }, { Text("Invites") })
        }
        if (snapshot.notifications.isEmpty()) MMEmpty("All quiet on the mat", "Invitations and good words from your crew will show up here.", "bell")
        snapshot.notifications.filter { !invitesOnly || it.text("kind") == "invite" || it.text("kind") == "goal_share" }.sortedByDescending { it.text("created_at") }.forEach { note -> MMCard(Modifier.clickable {
            val id = note.text("entity_id")
            when (note.text("kind")) {
                in NotificationPolicy.trainingKinds -> nav.navigate(TrainingDetail(id))
                "friend" -> nav.navigate(FriendDetail(id))
                "goal_share", "goal_update" -> nav.navigate(SharedGoal(id))
                "open_mat_review" -> nav.navigate(OpenMatReview)
                "open_mat_live", "open_mat_sent_back", "open_mat_nearby", "open_mat_cancelled" -> nav.navigate(OpenMatDetail(id))
                else -> nav.navigate(PostDetail(id))
            }
        }) {
            if (note.text("kind").startsWith("open_mat_")) { MMLogo(Modifier.size(32.dp)); Text("Mat Monkey", style = MaterialTheme.typography.titleMedium) }
            else Text(snapshot.name(note.text("actor")), style = MaterialTheme.typography.titleMedium)
            Text(note.text("message"), style = MaterialTheme.typography.bodyMedium.copy(lineHeight = androidx.compose.ui.unit.TextUnit.Unspecified)); Text(displayDate(note.text("created_at")), style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
        } }
    }
}

@Composable fun InlineCommentComposer(model: MatMonkeyViewModel, owner: String, post: String) {
    var body by rememberSaveable(owner, post) { mutableStateOf("") }
    var receipt by rememberSaveable(owner, post) { mutableStateOf(UUID.randomUUID().toString()) }
    var sending by rememberSaveable(owner, post) { mutableStateOf(false) }
    val context = LocalContext.current
    val prefs = remember(owner) { context.getSharedPreferences("terms", Context.MODE_PRIVATE) }
    var accepted by remember(owner) { mutableStateOf(prefs.getBoolean("$owner:v1", false)) }
    if (!accepted) TermsAcceptance { accepted = true; prefs.edit().putBoolean("$owner:v1", true).apply() }
    MMInput(body, { body = it; receipt = UUID.randomUUID().toString() }, "Add a comment", singleLine = false)
    MMButton("Send comment", {
        val sent = body.trim()
        val key = receipt
        body = ""; receipt = UUID.randomUUID().toString(); sending = true
        model.addComment(post, sent, key) { result ->
            sending = false
            result.onSuccess { model.message.value = "Comment posted" }.onFailure { if (body.isBlank()) body = sent }
        }
    }, enabled = accepted && !sending && PhotoDiscussion.valid(body))
}
