package com.tienmai.matmonkey.data

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.AtomicFile
import com.tienmai.matmonkey.model.wireJson
import com.tienmai.matmonkey.network.CloudCredential
import com.tienmai.matmonkey.network.CredentialStore
import java.io.File
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** AES-GCM, with a non-exportable device key. No tokens enter preferences or backups. */
interface PendingLinkStore { fun put(name: String, value: String); fun get(name: String): String?; fun remove(name: String) }

class SecureStore(context: Context) : CredentialStore, PendingLinkStore {
    private val root = File(context.noBackupFilesDir, "secure").apply { mkdirs() }
    private val alias = "matmonkey.session.v1"
    private fun key(): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (store.getKey(alias, null) as? SecretKey)?.let { return it }
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").apply {
            init(KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build())
        }.generateKey()
    }
    @Synchronized override fun put(name: String, value: String) {
        require(Regex("[a-z-]+").matches(name))
        val cipher = Cipher.getInstance("AES/GCM/NoPadding").apply { init(Cipher.ENCRYPT_MODE, key()) }
        cipher.updateAAD(name.toByteArray())
        val file = AtomicFile(File(root, name))
        val stream = file.startWrite()
        try { stream.write(cipher.iv + cipher.doFinal(value.toByteArray())); file.finishWrite(stream) }
        catch (error: Exception) { file.failWrite(stream); throw error }
    }
    @Synchronized override fun get(name: String): String? {
        val file = AtomicFile(File(root, name))
        if (!file.baseFile.exists()) return null
        return try {
            val bytes = file.readFully()
            require(bytes.size >= 28)
            val cipher = Cipher.getInstance("AES/GCM/NoPadding").apply { init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, bytes.copyOfRange(0, 12))) }
            cipher.updateAAD(name.toByteArray())
            cipher.doFinal(bytes.copyOfRange(12, bytes.size)).decodeToString()
        } catch (_: Exception) { file.delete(); null }
    }
    @Synchronized override fun remove(name: String) { AtomicFile(File(root, name)).delete() }
    override fun load(): CloudCredential? = get("credential")?.let { runCatching { wireJson.decodeFromString<CloudCredential>(it) }.getOrNull() }
    override fun save(value: CloudCredential) = put("credential", wireJson.encodeToString(CloudCredential.serializer(), value))
    override fun clear() = remove("credential")
}
