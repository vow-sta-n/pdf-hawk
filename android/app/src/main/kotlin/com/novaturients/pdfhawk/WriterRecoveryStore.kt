package com.novaturients.pdfhawk

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.AtomicFile
import io.flutter.plugin.common.MethodCall
import java.io.File
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** Accessed on MainActivity's single-threaded document executor. */
internal class WriterRecoveryStore(private val directory: File) {
    private val alias = "pdfhawk.writer.recovery.v1"
    private val record = Regex("[0-9]{1,20}")

    private fun key(): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        val existing = store.getKey(alias, null)
        if (existing is SecretKey) return existing
        val spec = KeyGenParameterSpec.Builder(
            alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
        ).setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .build()
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
            .apply { init(spec) }.generateKey()
    }

    fun handle(call: MethodCall): Any? {
        if (call.method == "list") {
            // Earlier Android releases use a backup during atomic replacement.
            return directory.list().orEmpty().map { it.removeSuffix(".bak") }
                .filter { record.matches(it) }.distinct()
        }
        val id = requireNotNull(call.argument<String>("id"))
        require(record.matches(id))
        val file = AtomicFile(File(directory, id))
        if (call.method == "delete") {
            file.delete()
            check(!file.baseFile.exists())
            return null
        }
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        val context = id.toByteArray(Charsets.UTF_8)
        when (call.method) {
            "write" -> {
                val bytes = requireNotNull(call.argument<ByteArray>("bytes"))
                cipher.init(Cipher.ENCRYPT_MODE, key())
                cipher.updateAAD(context)
                val iv = cipher.iv
                check(iv.size == 12)
                val encrypted = cipher.doFinal(bytes)
                check(directory.isDirectory || directory.mkdirs())
                val output = file.startWrite()
                try {
                    output.write(iv)
                    output.write(encrypted)
                    output.fd.sync()
                    file.finishWrite(output)
                } catch (e: Exception) {
                    file.failWrite(output)
                    throw e
                }
                return null
            }
            "read" -> {
                val bytes = file.readFully()
                require(bytes.size >= 28)
                cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, bytes, 0, 12))
                cipher.updateAAD(context)
                return cipher.doFinal(bytes, 12, bytes.size - 12)
            }
            else -> throw IllegalArgumentException("Unknown recovery operation")
        }
    }
}
