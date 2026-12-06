package com.tienmai.matmonkey

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavHostController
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

@Composable fun PrivatePhoto(model: MatMonkeyViewModel, key: String, bucket: String = "session-photos", owner: String, modifier: Modifier = Modifier,
    description: String? = "Training memory", placeholder: (@Composable () -> Unit)? = null,
) {
    var bitmap by remember(owner, bucket, key) { mutableStateOf<Bitmap?>(null) }
    var failed by remember(owner, bucket, key) { mutableStateOf(false) }
    var retry by remember { mutableIntStateOf(0) }
    LaunchedEffect(owner, bucket, key, retry) {
        failed = false
        try {
            val decoded = model.trainingPhotos.photo(owner, bucket, key)
            if (model.owner.value == owner) { bitmap = decoded; failed = decoded == null }
        } catch (e: kotlinx.coroutines.CancellationException) { throw e }
        catch (_: Exception) { failed = true }
    }
    if (bitmap != null) Image(bitmap!!.asImageBitmap(), description, modifier.fillMaxWidth().heightIn(max = 320.dp), contentScale = androidx.compose.ui.layout.ContentScale.Crop)
    else if (placeholder != null) placeholder()
    else if (failed) TextButton({ retry++ }) { Text("Load photo again") }
    else LinearProgressIndicator(Modifier.fillMaxWidth())
}
class FeedInteractions(snapshot: SocialSnapshot) {
    val likes = snapshot.likes.groupBy { it.text("post_id") }
    val comments = snapshot.comments.groupBy { it.text("post_id") }
    val tags = snapshot.tags.groupBy { it.text("post_id") }
}

@Composable fun PostCard(model: MatMonkeyViewModel, snapshot: SocialSnapshot, owner: String, post: JsonObject, showMedia: Boolean = true, interactions: FeedInteractions? = null, openPerson: (String) -> Unit = {}, onOpen: () -> Unit) {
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
        val gallery = if (showMedia) snapshot.gallery(post, post = true) else emptyList()
        if (gallery.isNotEmpty()) {
            val pager = rememberPagerState(pageCount = { gallery.size })
            val first = gallery.first()
            val width = first.text("pixel_width").toFloatOrNull()
            val height = first.text("pixel_height").toFloatOrNull()
            val aspect = if (width != null && height != null && height > 0) (width / height).coerceIn(1f, 2f) else 1.4f
            HorizontalPager(state = pager, key = { gallery[it].id }, modifier = Modifier.fillMaxWidth().aspectRatio(aspect)) { index ->
                val asset = gallery[index]
                Box(Modifier.fillMaxSize().clickable(onClick = onOpen), contentAlignment = Alignment.Center) {
                    val key = asset.text("object_key")
                    if (asset.flag("preview_ready")) PrivatePhoto(model, "$key.preview.jpg", owner = owner, modifier = Modifier.fillMaxSize())
                    else if (!SessionMedia.isVideo(key)) PrivatePhoto(model, key, owner = owner, modifier = Modifier.fillMaxSize())
                    if (SessionMedia.isVideo(key)) MMIcon("play", "Open video")
                }
            }
            if (gallery.size > 1) Text("${pager.currentPage + 1} / ${gallery.size}", style = MaterialTheme.typography.bodySmall)
        }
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
        val likes = interactions?.likes?.get(post.id) ?: if (interactions == null) snapshot.likes.filter { it.text("post_id") == post.id } else emptyList()
        val postComments = interactions?.comments?.get(post.id) ?: if (interactions == null) snapshot.comments.filter { it.text("post_id") == post.id } else emptyList()
        val tags = interactions?.tags?.get(post.id) ?: if (interactions == null) snapshot.tags.filter { it.text("post_id") == post.id } else emptyList()
        val liked = likes.any { it.text("user_id") == owner }
        Row(verticalAlignment = Alignment.CenterVertically) {
            IconButton({ model.setLike(post.id, !liked) }) { MMIcon("heart", if (liked) "Unlike memory" else "Like memory", tint = if (liked) MMColor.accent else MMColor.ink700) }
            Text("${likes.size + post.number("other_likes")}", style = MaterialTheme.typography.bodySmall)
            TextButton({
                commentsExpanded = !commentsExpanded
                if (commentsExpanded && post.number("extra_comments") > 0) model.background { model.repository.hydratePost(post.id) }
            }) { Text("${postComments.size + post.number("extra_comments")} comments") }
            val attendees = tags.map { it.text("user_id") } + post.strings("participants") + post.text("author")
            if (owner in attendees) IconButton({ model.run { shareStory(context, model, snapshot, post, owner) } }) { MMIcon("share-2", "Share to your story") }
        }
        if (showMedia) {
            val comments = postComments.sortedBy { it.text("created_at") }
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
    if (edit) MMSheet(onDismissRequest = { if (!busy) edit = false }) {
        Column(Modifier.fillMaxWidth().padding(horizontal = 20.dp).padding(bottom = 34.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            MMDialogHeader("Edit caption", onClose = { if (!busy) edit = false })
            MMInput(caption, { caption = it }, "How were the rolls?", Modifier.heightIn(min = 180.dp), singleLine = false)
            MMDialogAction("Save caption", {
                model.run(onSuccess = { edit = false; model.message.value = "Caption saved" }) {
                    val post = snapshot.posts.first { it.id == id }
                    model.command("edit_post", jsonObject("post_id" to id, "version" to post.number("version"), "caption" to caption))
                }
            }, Modifier.fillMaxWidth(), MMDialogActionStyle.Primary, caption.length <= 4000 && !busy)
        }
    }
    if (report) MMSheet(onDismissRequest = { if (!busy) report = false }) {
        Column(Modifier.fillMaxWidth().padding(horizontal = 20.dp).padding(bottom = 34.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            MMDialogHeader("Report this memory", onClose = { if (!busy) report = false })
            MMInput(reason, { reason = it }, "What should be reviewed?", singleLine = false)
            MMDialogAction("Send report", {
                model.run(onSuccess = { report = false; model.message.value = "Report sent. Thank you for looking out for your crew." }) {
                    model.command("report_post", jsonObject("post_id" to id, "reason" to reason))
                }
            }, Modifier.fillMaxWidth(), MMDialogActionStyle.Primary, reason.isNotBlank() && reason.length <= 2000 && !busy)
        }
    }
    if (delete) MMConfirmationSheet(
        title = "Delete this memory?",
        message = "It disappears from every profile. Training attendance and streak credit remain.",
        confirmTitle = "Delete memory",
        dismissTitle = "Keep memory",
        onConfirm = {
            model.run(onSuccess = { delete = false; nav.popBackStack() }) {
                val post = snapshot.posts.first { it.id == id }
                model.command("delete_post", jsonObject("post_id" to id, "version" to post.number("version")))
            }
        },
        onDismissRequest = { if (!busy) delete = false },
        confirmEnabled = !busy,
    )
}
@OptIn(ExperimentalMaterial3Api::class)
@Composable fun FriendScreen(model: MatMonkeyViewModel, snapshot: SocialSnapshot, owner: String, id: String, nav: NavHostController) {
    var section by rememberSaveable(id) { mutableIntStateOf(0) }
    var block by rememberSaveable(id) { mutableStateOf(false) }
    var confirmUnfollow by rememberSaveable(id) { mutableStateOf(false) }
    var menu by remember { mutableStateOf(false) }
    var partners by remember(id) { mutableStateOf<List<JsonObject>?>(null) }
    val gymMates by model.gymMates.collectAsStateWithLifecycle()
    val contacts by model.contactSuggestions.collectAsStateWithLifecycle()
    val busy by model.busy.collectAsStateWithLifecycle()
    val person = snapshot.person(id) ?: (gymMates + contacts).firstOrNull { it.id == id }
    val following = id in snapshot.inviteeIDs(owner)
    LaunchedEffect(id) {
        try {
            partners = model.repository.backend.partners(id)
        } catch (cancelled: kotlinx.coroutines.CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            partners = null
        }
    }
    ScreenContent(
        "",
        { nav.popBackStack() },
        action = {
            Box {
                HeaderIconButton("ellipsis", "More options", filled = true) { menu = true }
                MMDropdownMenu(menu, { menu = false }) {
                    MMMenuItem("Block ${person?.text("name")?.substringBefore(' ').orEmpty().ifBlank { "partner" }}", {
                        menu = false
                        block = true
                    }, destructive = true)
                }
            }
        },
        horizontalPadding = 0.dp,
    ) {
        if (person == null) { MMEmpty("Partner unavailable", "Try refreshing your training circle.", action = "Refresh", onAction = model::refresh); return@ScreenContent }
        FriendProfileHeader(
            snapshot = snapshot,
            owner = owner,
            person = person,
            partners = partners,
            following = following,
            busy = busy,
            onPartners = { nav.navigate(PartnerList(id)) },
            onFollow = {
                if (following) confirmUnfollow = true
                else model.run { model.command("follow_username", jsonObject("username" to person.text("username"), "user_id" to id)) }
            },
            onInvite = { nav.navigate(Create(friendID = id)) },
        )
        MMSectionTabs(
            listOf(MMSectionTab("Activity", "activity"), MMSectionTab("Gallery", "images")),
            section,
            { section = it },
            Modifier.padding(top = 12.dp),
        )
        if (section == 0) {
            Column(Modifier.padding(horizontal = MMSpacing.gutterScreen, vertical = 12.dp)) {
                ProfileActivityCalendar(
                    snapshot,
                    id,
                    own = false,
                    showTitle = false,
                    emptyText = "No sessions yet with you or your training partners.",
                ) { nav.navigate(PostDetail(it)) }
            }
        } else {
            Column(Modifier.padding(top = 12.dp)) {
                StatsGallery(
                    model,
                    snapshot,
                    id,
                    emptyText = "No photos yet from sessions with you or your training partners.",
                ) { nav.navigate(PostDetail(it)) }
            }
        }
        Text(
            "You see the sessions ${person.text("name").substringBefore(' ')} trained in with you or your training partners.",
            Modifier.fillMaxWidth().padding(start = 32.dp, end = 32.dp, top = 18.dp, bottom = 16.dp),
            style = MaterialTheme.typography.bodySmall,
            color = MMColor.textTertiary,
            textAlign = TextAlign.Center,
        )
    }
    if (confirmUnfollow) MMConfirmationSheet(
        title = "Unfollow ${person?.text("name")?.substringBefore(' ').orEmpty()}?",
        message = "This removes your training-partner connection for both of you. You can connect again through your partners or a QR code.",
        confirmTitle = "Unfollow",
        dismissTitle = "Keep following",
        onConfirm = {
            model.run(onSuccess = { confirmUnfollow = false }) {
                model.command("set_follow", jsonObject("user_id" to id, "follow" to false))
            }
        },
        onDismissRequest = { if (!busy) confirmUnfollow = false },
        confirmEnabled = !busy,
    )
    if (block) MMConfirmationSheet(
        title = "Block ${person?.text("name")?.substringBefore(' ').orEmpty()}?",
        confirmTitle = "Block user",
        dismissTitle = "Cancel",
        onConfirm = {
            model.run(onSuccess = { block = false; nav.popBackStack() }) {
                model.command("block_user", jsonObject("user_id" to id))
            }
        },
        onDismissRequest = { if (!busy) block = false },
        confirmEnabled = !busy,
    )
}

@Composable
internal fun FriendProfileHeader(
    snapshot: SocialSnapshot,
    owner: String,
    person: JsonObject,
    partners: List<JsonObject>?,
    following: Boolean,
    busy: Boolean,
    onPartners: () -> Unit,
    onFollow: () -> Unit,
    onInvite: () -> Unit,
) {
    val id = person.id
    val friendship = snapshot.friendships.firstOrNull { it.flag("active") && setOf(it.text("a"), it.text("b")) == setOf(owner, id) }
    val credits = friendship?.let { row -> snapshot.credits.filter { it.text("friendship_id") == row.id }.map { it.text("week_start") } }.orEmpty()
    val current = friendship?.let { row ->
        StreakCalculator.calculate(credits, row.text("timezone"), runCatching { Instant.parse(snapshot.server_time) }.getOrDefault(Instant.now())).current
    } ?: 0
    val together = remember(snapshot, owner, id) { snapshot.profileHistory(id).count { owner in it.partners } }
    Column(
        Modifier.fillMaxWidth().padding(horizontal = MMSpacing.gutterScreen, vertical = 4.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        Row(horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
            Box(
                Modifier.size(80.dp).border(3.dp, MMBeltColor(person.text("belt")), CircleShape).padding(3.dp),
                contentAlignment = Alignment.Center,
            ) { MMAvatar(person.text("name"), Modifier.fillMaxSize()) }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                MemberName(person, large = true)
                val handle = listOf(
                    person.text("username").takeIf(String::isNotBlank)?.let { "@$it" },
                    person.text("gym").takeIf(String::isNotBlank),
                ).filterNotNull()
                if (handle.isNotEmpty()) Text(handle.joinToString(" · "), style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
                MMBelt(person.text("belt").ifBlank { "white" }, person.number("stripes"))
            }
        }
        if (friendship != null) Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            MMIcon("flame", null, Modifier.size(20.dp), tint = if (current > 0) MMColor.flame500 else MMColor.ink300)
            Text(if (current > 0) "$current-week streak together" else "No streak yet", style = MaterialTheme.typography.bodyMedium.copy(fontWeight = FontWeight.Bold))
            Text("·", color = MMColor.textTertiary)
            Text(if (together == 1) "1 session together" else "$together sessions together", color = MMColor.textSecondary)
        }
        if (partners != null) Row(
            Modifier.fillMaxWidth().clickable(enabled = partners.isNotEmpty(), onClick = onPartners),
            horizontalArrangement = Arrangement.spacedBy(10.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            if (partners.isNotEmpty()) PartnerAvatarStack(partners)
            Text(
                if (partners.size == 1) "1 training partner" else "${partners.size} training partners",
                Modifier.weight(1f),
                style = MaterialTheme.typography.bodyMedium.copy(fontWeight = FontWeight.SemiBold),
            )
            if (partners.isNotEmpty()) MMIcon("chevron-right", "Open training partners", Modifier.size(18.dp), tint = MMColor.ink500)
        }
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            MMButton(if (following) "Following" else "Follow ${person.text("name").substringBefore(' ')}", onFollow, Modifier.weight(1f), enabled = !busy, primary = !following)
            if (following) MMButton("Invite to train", onInvite, Modifier.weight(1f), enabled = !busy, primary = false)
        }
    }
}

@Composable
private fun PartnerAvatarStack(people: List<JsonObject>) {
    Row(horizontalArrangement = Arrangement.spacedBy((-8).dp)) {
        people.take(3).forEach { person ->
            MMAvatar(person.text("name"), Modifier.size(30.dp).border(2.dp, MMColor.bgApp, CircleShape))
        }
    }
}

@Composable
fun PartnerListScreen(model: MatMonkeyViewModel, snapshot: SocialSnapshot, owner: String, id: String, nav: NavHostController) {
    var partners by remember(id) { mutableStateOf<List<JsonObject>?>(null) }
    var loaded by remember(id) { mutableStateOf(false) }
    val busy by model.busy.collectAsStateWithLifecycle()
    val profile = snapshot.person(id)
    val firstName = profile?.text("name")?.substringBefore(' ').orEmpty().ifBlank { "Partner" }
    LaunchedEffect(id) {
        try {
            partners = model.repository.backend.partners(id)
        } catch (cancelled: kotlinx.coroutines.CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            partners = null
        } finally {
            loaded = true
        }
    }
    ScreenContent("$firstName's training partners", { nav.popBackStack() }, horizontalPadding = 0.dp) {
        if (!loaded) {
            Box(Modifier.fillMaxWidth().padding(top = 40.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
            return@ScreenContent
        }
        val list = partners
        if (list == null) {
            Text("This partner list is private.", Modifier.fillMaxWidth().padding(top = 40.dp), color = MMColor.textSecondary, textAlign = TextAlign.Center)
            return@ScreenContent
        }
        if (list.isEmpty()) {
            Text("No training partners yet.", Modifier.fillMaxWidth().padding(top = 40.dp), color = MMColor.textSecondary, textAlign = TextAlign.Center)
            return@ScreenContent
        }
        val yours = list.filter { it.id == owner || it.id in snapshot.friendIDs(owner) }
        val others = list.filterNot { row -> yours.any { it.id == row.id } }
        if (yours.isNotEmpty()) {
            PartnerListHeading("Your training partners", yours.size)
            yours.forEach { person -> PartnerListRow(model, snapshot, owner, person, busy, nav) }
        }
        if (others.isNotEmpty()) {
            PartnerListHeading(if (yours.isEmpty()) "Training partners" else "Others", others.size)
            others.forEach { person -> PartnerListRow(model, snapshot, owner, person, busy, nav) }
        }
    }
}

@Composable
private fun PartnerListHeading(title: String, count: Int) {
    Row(
        Modifier.fillMaxWidth().padding(start = 20.dp, end = 20.dp, top = 18.dp, bottom = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(title, Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
        Text(count.toString(), style = MaterialTheme.typography.bodySmall, color = MMColor.textTertiary)
    }
}

@Composable
private fun PartnerListRow(
    model: MatMonkeyViewModel,
    snapshot: SocialSnapshot,
    owner: String,
    listed: JsonObject,
    busy: Boolean,
    nav: NavHostController,
) {
    val person = snapshot.person(listed.id) ?: listed
    val following = person.id in snapshot.inviteeIDs(owner)
    val friend = person.id in snapshot.friendIDs(owner)
    Row(
        Modifier.fillMaxWidth().clickable {
            if (person.id == owner) {
                model.showStatsProgress.value = true
                nav.navigate(Home) { popUpTo<Home>() }
            } else nav.navigate(FriendDetail(person.id))
        }.padding(horizontal = 16.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        MMAvatar(person.text("name"), Modifier.size(48.dp).border(2.dp, MMBeltColor(person.text("belt")), CircleShape))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            MemberName(person)
            if (person.text("username").isNotBlank()) Text("@${person.text("username")}", style = MaterialTheme.typography.bodySmall, color = MMColor.textSecondary)
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Box(Modifier.width(30.dp).height(8.dp).background(MMBeltColor(person.text("belt")), RoundedCornerShape(2.dp)))
                Text(
                    listOf(person.text("belt").takeIf(String::isNotBlank)?.replaceFirstChar { it.uppercase() }, person.text("gym").takeIf(String::isNotBlank)).filterNotNull().joinToString(" · "),
                    style = MaterialTheme.typography.bodySmall,
                    color = MMColor.textTertiary,
                    maxLines = 1,
                )
            }
            when {
                person.id == owner -> Text("You", style = MaterialTheme.typography.bodySmall, color = MMColor.textSecondary, fontWeight = FontWeight.SemiBold)
                following || friend -> Text("Your training partner", style = MaterialTheme.typography.bodySmall, color = MMColor.textSecondary, fontWeight = FontWeight.SemiBold)
            }
        }
        if (person.id != owner) MMButton(if (following) "Following" else "Follow", {
            model.run { model.command("set_follow", jsonObject("user_id" to person.id, "follow" to !following)) }
        }, enabled = !busy, primary = !following)
    }
    HorizontalDivider(color = MMColor.ink100)
}
@Composable fun NotificationsScreen(model: MatMonkeyViewModel, snapshot: SocialSnapshot, nav: NavHostController) {
    var invitesOnly by rememberSaveable { mutableStateOf(false) }
    LaunchedEffect(Unit) { model.background { model.repository.readInbox() } }
    ScreenContent("Notifications", { nav.popBackStack() }) {
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            MMChoiceChip(!invitesOnly, { invitesOnly = false }, "All")
            MMChoiceChip(invitesOnly, { invitesOnly = true }, "Invites")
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
