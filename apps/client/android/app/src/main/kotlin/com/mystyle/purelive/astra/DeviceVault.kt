package com.mystyle.purelive.astra

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

internal class DeviceVault(messenger: BinaryMessenger) {
    private val channel = MethodChannel(
        messenger, "astra/vault", StandardMethodCodec.INSTANCE, messenger.makeBackgroundTaskQueue()
    )
    private val alias = "purelive.astra.private.v1"

    init {
        channel.setMethodCallHandler { call, result ->
            val sealer = when (call.method) {
                "seal" -> true
                "open" -> false
                else -> return@setMethodCallHandler result.notImplemented()
            }
            try {
                val aad = requireNotNull(call.argument<ByteArray>("binding"))
                val input = requireNotNull(call.argument<ByteArray>("data"))
                require(aad.size in 1..4096 && input.size <= 1114112)
                val aes = Cipher.getInstance("AES/GCM/NoPadding")
                if (sealer) {
                    aes.init(Cipher.ENCRYPT_MODE, secret(true))
                    aes.updateAAD(aad)
                    require(aes.iv.size == 12)
                    result.success(aes.iv + aes.doFinal(input))
                } else {
                    require(input.size >= 28)
                    aes.init(Cipher.DECRYPT_MODE, secret(false), GCMParameterSpec(128, input, 0, 12))
                    aes.updateAAD(aad)
                    result.success(aes.doFinal(input, 12, input.size - 12))
                }
            } catch (_: Exception) {
                result.error("vault", "Device storage unavailable", null)
            }
        }
    }

    private fun secret(create: Boolean): SecretKey = synchronized(DeviceVault::class.java) {
        val vault = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (vault.getKey(alias, null) as? SecretKey) ?: run {
            check(create && !vault.containsAlias(alias))
            val spec = KeyGenParameterSpec.Builder(alias,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setKeySize(256)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .build()
            KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").run {
                init(spec)
                generateKey()
            }
        }
    }
    fun dispose() = channel.setMethodCallHandler(null)
}
