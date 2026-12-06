package com.tienmai.matmonkey.network

import com.tienmai.matmonkey.model.*
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.*
import okhttp3.*
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.RequestBody.Companion.asRequestBody
import okhttp3.RequestBody.Companion.toRequestBody
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.io.IOException
import okhttp3.HttpUrl.Companion.toHttpUrl
import java.util.Base64
import java.util.UUID
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicLong

@Serializable data class CloudUser(
    val id: String,
    val email: String? = null,
    val phone: String? = null,
    val phone_confirmed_at: String? = null,
    val created_at: String? = null,
) {
    val confirmedPhone: String? get() = phone?.filter(Char::isDigit)?.takeIf { !phone_confirmed_at.isNullOrBlank() && it.isNotEmpty() }?.let { "+$it" }
    val createdAt: Instant? get() = created_at?.let { runCatching { Instant.parse(it) }.getOrNull() }
}
@Serializable data class CloudCredential(val access_token: String, val refresh_token: String, val user: CloudUser, val expires_at: Double? = null) {
    val accountEmail: String? get() = user.email ?: runCatching {
        wireJson.parseToJsonElement(String(Base64.getUrlDecoder().decode(access_token.split('.')[1]))).jsonObject.text("email").ifBlank { null }
    }.getOrNull()
    fun needsRefresh(now: Instant = Instant.now()): Boolean {
        val expiry = expires_at ?: runCatching {
            val claims = String(Base64.getUrlDecoder().decode(access_token.split('.')[1]))
            wireJson.parseToJsonElement(claims).jsonObject["exp"]?.jsonPrimitive?.doubleOrNull
        }.getOrNull()
        return expiry != null && expiry <= now.epochSecond + 60
    }
}
interface CredentialStore {
    fun load(): CloudCredential?
    fun save(value: CloudCredential)
    fun clear()
}
class MemoryCredentialStore(private var value: CloudCredential? = null) : CredentialStore {
    override fun load() = value
    override fun save(value: CloudCredential) { this.value = value }
    override fun clear() { value = null }
}
data class BackendConfiguration(val url: String, val publishableKey: String) {
    val configured get() = url.startsWith("https://") && publishableKey.isNotBlank()
}
class CloudError(override val message: String, val status: Int? = null, val code: String? = null, val sessionExpired: Boolean = false) : Exception(message) {
    companion object { fun expired() = CloudError("Your sign-in expired. Sign in again to keep going.", sessionExpired = true) }
}
class BackendClient(
    private val configuration: BackendConfiguration,
    private val store: CredentialStore,
    private val http: OkHttpClient = OkHttpClient.Builder().callTimeout(30, TimeUnit.SECONDS).followRedirects(false).build(),
) {
    @Volatile private var credential = store.load()
    private val refreshLock = Mutex()
    private val generation = AtomicLong()
    val identity: String? get() = credential?.user?.id
    val accountEmail: String? get() = credential?.accountEmail
    val accountCreatedAt: Instant? get() = credential?.user?.createdAt
    suspend fun confirmedPhone(): String? = wireJson.decodeFromString<CloudUser>(request("auth/v1/user").decodeToString()).confirmedPhone
    suspend fun sendPhoneCode(phone: String) { request("auth/v1/user", jsonObject("phone" to phone), method = "PUT") }
    suspend fun confirmPhoneCode(phone: String, code: String) {
        val owner = identity ?: throw CloudError.expired()
        val epoch = generation.get()
        val data = request("auth/v1/verify", jsonObject("phone" to phone, "token" to code, "type" to "phone_change"))
        val fresh = runCatching { wireJson.decodeFromString<CloudCredential>(data.decodeToString()) }.getOrNull()
        if (fresh != null) refreshLock.withLock {
            if (generation.get() != epoch || identity != owner || fresh.user.id != owner) throw CloudError.expired()
            store.save(fresh); credential = fresh
        }
    }
    /** Resume after an accepted SMS even when enabling discovery failed or the UI was recreated. */
    suspend fun confirmPhoneDiscovery(phone: String, code: String, expectedOwner: String): JsonObject {
        val epoch = generation.get()
        fun requireOwner() {
            if (identity != expectedOwner || generation.get() != epoch) throw CloudError.expired()
        }
        requireOwner()
        val confirmed = confirmedPhone()
        requireOwner()
        if (confirmed != phone) { confirmPhoneCode(phone, code); requireOwner() }
        val status = rpc("set_contact_discovery", jsonObject("enabled" to true), expectedOwner).jsonObject
        requireOwner()
        if (!status.flag("discoverable")) throw CloudError("Your number is confirmed, but finding you by it didn't switch on. Try again.")
        return status
    }
    suspend fun requireGoogleSignIn() {
        val settings = request("auth/v1/settings", authenticated = false).objectValue()
        if ((settings["external"] as? JsonObject)?.flag("google") != true) throw CloudError("Google sign-in is currently unavailable. Please try again later.")
    }
    suspend fun signIn(idToken: String, nonce: String) {
        val epoch = generation.incrementAndGet()
        val data = request("auth/v1/token?grant_type=id_token", jsonObject("provider" to "google", "id_token" to idToken, "nonce" to nonce), authenticated = false)
        val candidate = wireJson.decodeFromString<CloudCredential>(data.decodeToString())
        // Verify with Auth before persisting or exposing this account to repositories.
        val verified = wireJson.decodeFromString<CloudUser>(raw("auth/v1/user", null, candidate.access_token).checked().decodeToString())
        if (verified.id != candidate.user.id) throw CloudError("Identity verification failed.")
        refreshLock.withLock {
            if (generation.get() != epoch) throw CloudError("Sign-in changed. Please try again.")
            val accepted = candidate.copy(user = verified)
            store.save(accepted); credential = accepted
        }
    }
    private data class SyncBaseline(val owner: String, val sections: JsonObject, val versions: JsonObject)
    private val syncBaseline = java.util.concurrent.atomic.AtomicReference<SyncBaseline?>()
    suspend fun snapshot(): SocialSnapshot = withContext(Dispatchers.Default) {
        val uid = identity ?: throw CloudError.expired()
        val epoch = generation.get()
        val previous = syncBaseline.get()
        var sections: JsonObject? = null
        var versions: JsonObject? = null
        if (previous?.owner == uid) {
            val knownRows = JsonObject(listOf("posts", "sessions", "profiles", "media").associateWith { name ->
                JsonArray((previous.sections[name] as? JsonArray).orEmpty().take(128).mapNotNull { (it as? JsonObject)?.get("id") })
            })
            try {
                val delta = rpc("mobile_sync", jsonObject("known" to previous.versions, "known_rows" to knownRows), uid).jsonObject
                val changed = delta["changed"] as? JsonObject
                val dropped = delta["dropped"] as? JsonArray
                versions = delta["versions"] as? JsonObject
                if (changed != null && dropped != null && versions != null) {
                    sections = JsonObject(previous.sections.minus(dropped.map { it.jsonPrimitive.content }.toSet()) + changed)
                }
            } catch (error: CloudError) { if (error.status != 404) throw error }
        }
        val core = sections ?: run {
            val full = rpc("snapshot", jsonObject(), uid).jsonObject
            versions = full["mobile_versions"] as? JsonObject
            JsonObject(full - "mobile_versions")
        }
        if (uid != identity || epoch != generation.get()) throw CloudError.expired()
        val result = wireJson.decodeFromJsonElement<SocialSnapshot>(core)
        syncBaseline.compareAndSet(previous, versions?.let { SyncBaseline(uid, core, it) })
        result
    }
    suspend fun rhythmHistory(owner: String): List<JsonObject> {
        val now = Instant.now()
        val first = CalendarWindow.monday(LocalDate.now()).minusWeeks(16).atStartOfDay(ZoneId.systemDefault()).toInstant()
        val rows = mutableListOf<JsonObject>()
        while (true) {
            val page = wireJson.parseToJsonElement(request(rhythmPath(owner, first, now, rows.size), expectedOwner = owner).decodeToString()).jsonArray
            rows += page.map { it.jsonObject }
            if (page.size < 200) return rows
        }
    }
    suspend fun rpc(name: String, body: JsonObject, expectedOwner: String? = identity): JsonElement =
        wireJson.parseToJsonElement(request("rest/v1/rpc/$name", body, expectedOwner = expectedOwner).decodeToString())
    suspend fun command(operation: String, payload: JsonObject, key: String = UUID.randomUUID().toString(), expectedOwner: String? = identity, trainingReceipt: Boolean = false): JsonObject {
        if (identity == null || identity != expectedOwner) throw CloudError.expired()
        val body = jsonObject("operation" to operation, "payload" to payload, "idempotency_key" to key)
        var attempt = 0
        while (true) {
            try {
                return wireJson.parseToJsonElement(request(if (trainingReceipt) "rest/v1/rpc/training_write" else "rest/v1/rpc/command", body, expectedOwner = expectedOwner).decodeToString()).jsonObject
            } catch (error: CancellationException) {
                throw error
            } catch (error: Exception) {
                if (!transientCommandFailure(error) || attempt >= 2 || identity != expectedOwner) throw error
                delay(150L * (1L shl attempt))
                attempt++
            }
        }
    }
    suspend fun feed(before: JsonObject): List<JsonObject> = rpc("feed_page", jsonObject("before_time" to before.text("published_at"), "before_id" to before.id)).jsonArray.map { it.jsonObject }
    suspend fun gymMates(): List<JsonObject> = rpc("gym_mates", jsonObject()).jsonArray.map { it.jsonObject }
    suspend fun photoComments(media: String, before: JsonObject? = null): List<JsonObject> = rpc("session_photo_comment_page", jsonObject("target_media" to media, "before_id" to before?.id)).jsonArray.map { it.jsonObject }
    suspend fun postDetails(id: String) = rpc("post_details", jsonObject("post_id" to id)).jsonObject
    suspend fun trainingMemoryPostID(sessionID: String): String? {
        val id = UUID.fromString(sessionID).toString()
        return wireJson.parseToJsonElement(request("rest/v1/posts?session_id=eq.$id&select=id&limit=1").decodeToString())
            .jsonArray.firstOrNull()?.jsonObject?.id
    }
    suspend fun comments(post: String, before: JsonObject) = rpc("comment_page", jsonObject("target_post" to post, "before_time" to before.text("created_at"), "before_id" to before.id)).jsonArray.map { it.jsonObject }
    suspend fun partners(person: String): List<JsonObject>? = rpc("partners_of", jsonObject("person" to person)).let { if (it == JsonNull) null else it.jsonArray.map { row -> row.jsonObject } }
    /** Names the one new topic in a month; null is a valid "nothing new" answer. */
    suspend fun monthReviewTopic(entries: List<MonthReviewTopicEntry>): String? {
        require(entries.isNotEmpty() && entries.size <= MonthReviewTopicEntry.maxEntries)
        val body = jsonObject("entries" to JsonArray(entries.map(MonthReviewTopicEntry::payload)))
        val value = request("functions/v1/month-review-topic", body).objectValue()["topic"]
        return (value as? JsonPrimitive)?.contentOrNull
    }
    private fun storagePath(bucket: String, key: String): String {
        require(bucket in setOf("session-photos", "avatars", "goal-media"))
        require(key.split('/').all { it.isNotBlank() && it != "." && it != ".." && Regex("[A-Za-z0-9._-]+").matches(it) })
        return "$bucket/$key"
    }
    suspend fun upload(bytes: ByteArray, key: String, bucket: String = "session-photos", contentType: String = "image/jpeg") {
        request("storage/v1/object/${storagePath(bucket, key)}", bytes = bytes, contentType = contentType)
    }
    suspend fun download(key: String, bucket: String, owner: String, target: java.io.File) {
        request("storage/v1/object/authenticated/${storagePath(bucket, key)}", expectedOwner = owner, destination = target)
    }
    suspend fun uploadVerified(file: java.io.File, key: String, contentType: String, owner: String, scratch: java.io.File) {
        val largeVideo = file.length() > resumableChunk && contentType.startsWith("video/")
        var usingResumable = largeVideo
        try {
            if (largeVideo && resumableUpload(file, key, contentType, owner, scratch)) return
            usingResumable = false
            upload(file, key, contentType, owner)
        }
        catch (e: CancellationException) { throw e }
        catch (e: Exception) {
            if (identity != owner) throw CloudError.expired()
            if (usingResumable && (e as? CloudError)?.status !in setOf(400, 409)) throw e
            withContext(Dispatchers.IO) {
                val remote = java.io.File.createTempFile("verify-", null, scratch)
                try {
                    try { download(key, "session-photos", owner, remote) }
                    catch (cancelled: CancellationException) { throw cancelled }
                    catch (_: Exception) { throw e }
                    suspend fun checksum(source: java.io.File): ByteArray {
                        val digest = java.security.MessageDigest.getInstance("SHA-256")
                        java.security.DigestInputStream(source.inputStream(), digest).use { stream ->
                            val buffer = ByteArray(32768)
                            while (stream.read(buffer) != -1) { kotlinx.coroutines.currentCoroutineContext().ensureActive() }
                        }
                        return digest.digest()
                    }
                    if (file.length() != remote.length() || !checksum(file).contentEquals(checksum(remote))) throw e
                } finally { remote.delete() }
            }
        }
    }
    suspend fun upload(file: java.io.File, key: String, contentType: String, owner: String, metadata: JsonObject? = null) {
        request("storage/v1/object/${storagePath("session-photos", key)}", contentType = contentType,
            method = "POST", expectedOwner = owner, file = file, storageMetadata = metadata?.let { Base64.getEncoder().encodeToString(it.toString().toByteArray()) })
    }
    suspend fun image(key: String, bucket: String = "session-photos"): ByteArray = request("storage/v1/object/authenticated/${storagePath(bucket, key)}")
    suspend fun signOut() {
        syncBaseline.set(null)
        val sent = refreshLock.withLock { generation.incrementAndGet(); credential.also { credential = null; store.clear() } }
        if (sent != null) runCatching { withContext(Dispatchers.IO) { raw("auth/v1/logout", jsonObject().toString().toByteArray(), sent.access_token).checked() } }
    }
    suspend fun deleteAccount() {
        syncBaseline.set(null)
        request("functions/v1/delete-account", jsonObject())
        refreshLock.withLock { generation.incrementAndGet(); credential = null; store.clear() }
    }
    private suspend fun refresh(rejected: CloudCredential) = refreshLock.withLock {
        if (credential != rejected) {
            if (credential?.user?.id != rejected.user.id) throw CloudError.expired()
            return@withLock
        }
        val epoch = generation.get()
        val data = try {
            raw("auth/v1/token?grant_type=refresh_token", jsonObject("refresh_token" to rejected.refresh_token).toString().toByteArray(), null).checked()
        } catch (error: CloudError) {
            if (error.code in setOf("refresh_token_not_found", "refresh_token_already_used", "session_not_found", "session_expired")) {
                credential = null; store.clear(); generation.incrementAndGet(); throw CloudError.expired()
            }
            throw error
        }
        val next = wireJson.decodeFromString<CloudCredential>(data.decodeToString())
        if (generation.get() != epoch) throw CloudError.expired()
        if (next.user.id != rejected.user.id) { credential = null; store.clear(); generation.incrementAndGet(); throw CloudError.expired() }
        store.save(next); credential = next
    }
    private suspend fun request(path: String, body: JsonObject? = null, authenticated: Boolean = true, bytes: ByteArray? = null, contentType: String = "application/json", retry: Boolean = true, expectedOwner: String? = identity, method: String? = null, file: java.io.File? = null, destination: java.io.File? = null, storageMetadata: String? = null): ByteArray = withContext(Dispatchers.IO) {
        val epoch = generation.get()
        if (authenticated && identity != expectedOwner) throw CloudError.expired()
        val before = credential
        if (authenticated && retry && before?.needsRefresh() == true) refresh(before)
        if (authenticated && generation.get() != epoch) throw CloudError.expired()
        val sent = if (authenticated) credential ?: throw CloudError.expired() else null
        val response = raw(path, bytes ?: body?.toString()?.toByteArray(), sent?.access_token, contentType, method, file, destination, extraHeaders = storageMetadata?.let { mapOf("x-metadata" to it) }.orEmpty())
        if (authenticated && (generation.get() != epoch || credential?.user?.id != sent?.user?.id)) throw CloudError.expired()
        if (authenticated && retry && sent != null && needsAuthRetry(response.status, path, response.bytes)) {
            refresh(sent)
            if (credential?.user?.id != sent.user.id) throw CloudError.expired()
            return@withContext request(path, body, authenticated, bytes, contentType, false, expectedOwner, method, file, destination, storageMetadata)
        }
        response.checked()
    }
    private data class ResponseData(val status: Int, val bytes: ByteArray, val headers: Headers) {
        fun checked(): ByteArray {
            if (status in 200..299) return bytes
            val error = runCatching { bytes.objectValue() }.getOrDefault(jsonObject())
            val message = listOf("message", "msg", "error_description").firstNotNullOfOrNull { error.text(it).ifBlank { null } }
            val code = listOf("error_code", "code", "error").firstNotNullOfOrNull { error.text(it).ifBlank { null } }
            throw CloudError(message ?: "Request failed ($status). Try again.", status, code)
        }
    }
    private val resumableChunk = 6 * 1024 * 1024

    private suspend fun resumableUpload(file: java.io.File, key: String, type: String, owner: String, scratch: java.io.File): Boolean = withContext(Dispatchers.IO) {
        val endpoint = (configuration.url.trimEnd('/') + "/storage/v1/upload/resumable").toHttpUrl()
        fun trusted(link: String): HttpUrl? = endpoint.resolve(link)?.takeIf { url ->
            val storageHost = endpoint.host.takeIf { it.endsWith(".supabase.co") }?.removeSuffix(".supabase.co")?.plus(".storage.supabase.co")
            url.scheme == endpoint.scheme && url.port == endpoint.port && (url.host == endpoint.host || url.host == storageHost) &&
                url.username.isEmpty() && url.password.isEmpty() && url.encodedPath.startsWith(endpoint.encodedPath + "/")
        }
        val length = file.length()
        val hash = java.security.MessageDigest.getInstance("SHA-256")
        hash.update(key.toByteArray())
        file.inputStream().use { input ->
            val buffer = ByteArray(65536)
            while (true) {
                ensureActive()
                val count = input.read(buffer)
                if (count < 0) break
                hash.update(buffer, 0, count)
            }
        }
        val folder = java.io.File(scratch, "resumable/$owner").apply { mkdirs() }
        val record = java.io.File(folder, hash.digest().joinToString("") { "%02x".format(it) })
        suspend fun send(method: String, url: HttpUrl, fields: Map<String,String> = emptyMap(), data: ByteArray? = null): ResponseData {
            var sent = credential?.takeIf { it.user.id == owner } ?: throw CloudError.expired()
            if (sent.needsRefresh()) refresh(sent)
            suspend fun attempt(): ResponseData {
                sent = credential?.takeIf { it.user.id == owner } ?: throw CloudError.expired()
                val contentType = if (method == "PATCH") "application/offset+octet-stream" else "application/octet-stream"
                val result = raw("storage/v1/upload/resumable", data, sent.access_token, contentType, method,
                    uploadURL = url, extraHeaders = fields + ("Tus-Resumable" to "1.0.0"))
                if (identity != owner) throw CloudError.expired()
                return result
            }
            val response = attempt()
            if (!needsAuthRetry(response.status, "storage/v1/upload/resumable", response.bytes)) return response
            refresh(sent)
            return attempt()
        }
        var upload = if (record.isFile) trusted(record.readText()) else null
        var offset = 0L
        if (upload != null) {
            val head = send("HEAD", upload)
            if (head.status in setOf(404, 410)) { record.delete(); upload = null }
            else {
                head.checked()
                offset = head.headers["Upload-Offset"]?.toLongOrNull() ?: throw IOException("Missing upload offset")
                if (offset !in 0..length || head.headers["Upload-Length"]?.let { it.toLongOrNull() != length } == true) throw IOException("Invalid upload offset or length")
            }
        }
        if (upload == null) {
            val metadata = mapOf("bucketName" to "session-photos","objectName" to key,"contentType" to type).entries.joinToString(",") {
                it.key + " " + Base64.getEncoder().encodeToString(it.value.toByteArray())
            }
            val opened = send("POST", endpoint, mapOf("Upload-Length" to length.toString(), "Upload-Metadata" to metadata), byteArrayOf())
            if (opened.status in setOf(404,405,501)) return@withContext false
            opened.checked()
            upload = opened.headers["Location"]?.let(::trusted) ?: throw IOException("Invalid upload location")
            val tmp = java.io.File.createTempFile("receipt-", null, folder)
            try { tmp.writeText(upload.toString()); check(tmp.renameTo(record)) } finally { tmp.delete() }
        }
        val target = requireNotNull(upload)
        java.io.RandomAccessFile(file, "r").use { input ->
            input.seek(offset)
            while (offset < length) {
                val chunk = ByteArray(minOf(resumableChunk.toLong(), length-offset).toInt())
                input.readFully(chunk)
                val response = send("PATCH", target, mapOf("Upload-Offset" to offset.toString()), chunk)
                response.checked()
                offset += chunk.size
                if (response.headers["Upload-Offset"]?.toLongOrNull() != offset) throw IOException("Unexpected upload offset")
            }
        }
        record.delete()
        true
    }

    private suspend fun raw(path: String, body: ByteArray?, token: String?, type: String = "application/json", method: String? = null, file: java.io.File? = null, destination: java.io.File? = null, uploadURL: HttpUrl? = null, extraHeaders: Map<String,String> = emptyMap()): ResponseData = withContext(Dispatchers.IO) {
        if (configuration.url.isBlank() || configuration.publishableKey.isBlank()) throw CloudError("Cloud services are not configured for this build.")
        val req = Request.Builder().url(uploadURL?.toString() ?: (configuration.url.trimEnd('/') + "/" + path)).header("apikey", configuration.publishableKey)
        if (path == "rest/v1/rpc/snapshot" || path == "rest/v1/rpc/mobile_sync") req.header("x-matmonkey-feed", "cards-v1")
        token?.let { req.header("Authorization", "Bearer $it") }
        extraHeaders.forEach { (key, value) -> req.header(key, value) }
        val requestBody = file?.asRequestBody(type.toMediaType()) ?: body?.toRequestBody(type.toMediaType())
        if (requestBody != null) req.method(method ?: "POST", requestBody) else req.method(method ?: "GET", null)
        suspendCancellableCoroutine { continuation ->
            val transport = if (uploadURL == null) http else http.newBuilder().followRedirects(false).followSslRedirects(false).build()
            val call = transport.newCall(req.build())
            continuation.invokeOnCancellation { call.cancel() }
            call.enqueue(object : Callback {
                override fun onFailure(call: Call, e: IOException) = continuation.resumeWithException(e)
                override fun onResponse(call: Call, response: Response) {
                    try {
                        val result = response.use {
                            val bytes = if (destination != null && it.isSuccessful) {
                                if (call.isCanceled()) throw IOException("Cancelled")
                                destination.outputStream().use { out -> it.body?.byteStream()?.copyTo(out) }
                                byteArrayOf()
                            } else it.body?.bytes() ?: byteArrayOf()
                            ResponseData(it.code, bytes, it.headers)
                        }
                        continuation.resume(result)
                    } catch (error: IOException) { continuation.resumeWithException(error) }
                }
            })
        }
    }
    companion object {
        fun rhythmPath(owner: String, from: Instant, through: Instant, offset: Int, pageSize: Int = 200): String {
            val url = "https://local/rest/v1/sessions".toHttpUrl().newBuilder()
                .addQueryParameter("select", "id,starts_at,status,organizer,session_participants!inner(user_id,rsvp,attended)")
                .addQueryParameter("session_participants.user_id", "eq.$owner")
                .addQueryParameter("session_participants.rsvp", "eq.going")
                .addQueryParameter("status", "in.(planned,completed)")
                .addQueryParameter("starts_at", "gte.$from").addQueryParameter("starts_at", "lte.$through")
                .addQueryParameter("order", "starts_at.asc,id.asc").addQueryParameter("limit", pageSize.toString()).addQueryParameter("offset", offset.toString()).build()
            return url.encodedPath.removePrefix("/") + "?" + url.encodedQuery
        }
        fun needsAuthRetry(status: Int, path: String, bytes: ByteArray): Boolean {
            if (status == 401) return true
            if (!path.startsWith("storage/v1/") || status !in setOf(400, 403)) return false
            val error = runCatching { bytes.objectValue() }.getOrDefault(jsonObject())
            val message = error.text("message").lowercase()
            return error.text("code") == "InvalidJWT" || error.text("error") == "InvalidJWT" || message.contains("jwt expired") || message.contains("\"exp\" claim timestamp check failed")
        }
        fun transientCommandFailure(error: Exception): Boolean =
            error is IOException || (error is CloudError && error.status in setOf(408, 409, 503, 504))
    }
}
private fun ByteArray.objectValue(): JsonObject = wireJson.parseToJsonElement(decodeToString()).jsonObject
