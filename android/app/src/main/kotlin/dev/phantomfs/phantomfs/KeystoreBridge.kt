package dev.phantomfs.phantomfs

import android.os.Build
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyInfo
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.GCMParameterSpec

/**
 * Hardware-backed Android Keystore AES-256-GCM sealing bridge for PhantomFS.
 *
 * Wraps small ephemeral biometric unlock tokens as `[12B IV | ciphertext + 16B GCM tag]`
 * encoded in Base64. Raw master keys are never stored in Keystore or on disk.
 */
object KeystoreBridge {
    private const val ANDROID_KEYSTORE = "AndroidKeyStore"
    private const val KEY_ALIAS = "phantomfs_biometric_wrap_v1"
    private const val TRANSFORMATION = "AES/GCM/NoPadding"
    private const val GCM_IV_LENGTH = 12
    private const val GCM_TAG_LENGTH_BITS = 128
    private const val GCM_TAG_LENGTH_BYTES = GCM_TAG_LENGTH_BITS / 8

    private fun loadKeyStore(): KeyStore {
        return KeyStore.getInstance(ANDROID_KEYSTORE).apply {
            load(null)
        }
    }

    private fun getExistingKey(): SecretKey? {
        val keyStore = loadKeyStore()
        if (!keyStore.containsAlias(KEY_ALIAS)) {
            return null
        }
        val entry = keyStore.getEntry(KEY_ALIAS, null) as? KeyStore.SecretKeyEntry
        return entry?.secretKey
    }

    private fun getOrCreateKey(): SecretKey {
        getExistingKey()?.let { return it }

        val keyGenerator = KeyGenerator.getInstance(
            KeyProperties.KEY_ALGORITHM_AES,
            ANDROID_KEYSTORE
        )

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            try {
                keyGenerator.init(buildKeySpec(useStrongBox = true))
                return keyGenerator.generateKey()
            } catch (_: Exception) {
                // StrongBox hardware security module unavailable on this device;
                // fall back cleanly to TEE-backed AndroidKeyStore.
            }
        }

        keyGenerator.init(buildKeySpec(useStrongBox = false))
        return keyGenerator.generateKey()
    }

    private fun buildKeySpec(useStrongBox: Boolean): KeyGenParameterSpec {
        val builder = KeyGenParameterSpec.Builder(
            KEY_ALIAS,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .setRandomizedEncryptionRequired(true)

        if (useStrongBox && Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            builder.setIsStrongBoxBacked(true)
        }

        return builder.build()
    }

    /**
     * Encrypts Base64-encoded [plaintextBase64] with the hardware-backed AES-256-GCM key.
     * Returns Base64(`12-byte IV || ciphertext || 16-byte tag`).
     */
    @Synchronized
    fun seal(plaintextBase64: String): String {
        val plaintextBytes = Base64.decode(plaintextBase64, Base64.DEFAULT)
        try {
            val secretKey = getOrCreateKey()
            val cipher = Cipher.getInstance(TRANSFORMATION)
            cipher.init(Cipher.ENCRYPT_MODE, secretKey)

            val iv = cipher.iv
            require(iv.size == GCM_IV_LENGTH) {
                "Unexpected GCM IV length: ${iv.size}"
            }

            val ciphertextWithTag = cipher.doFinal(plaintextBytes)
            val combined = ByteArray(GCM_IV_LENGTH + ciphertextWithTag.size)
            System.arraycopy(iv, 0, combined, 0, GCM_IV_LENGTH)
            System.arraycopy(
                ciphertextWithTag,
                0,
                combined,
                GCM_IV_LENGTH,
                ciphertextWithTag.size
            )
            return Base64.encodeToString(combined, Base64.NO_WRAP)
        } finally {
            plaintextBytes.fill(0)
        }
    }

    /**
     * Decrypts a Base64(`[12B IV | ciphertext + tag]`) token sealed by [seal].
     * Returns Base64-encoded plaintext or `null` if the key is missing or authentication fails.
     */
    @Synchronized
    fun unseal(sealedBase64: String): String? {
        return try {
            val secretKey = getExistingKey() ?: return null
            val combined = Base64.decode(sealedBase64, Base64.DEFAULT)
            if (combined.size < GCM_IV_LENGTH + GCM_TAG_LENGTH_BYTES) {
                return null
            }

            val iv = combined.copyOfRange(0, GCM_IV_LENGTH)
            val ciphertextWithTag = combined.copyOfRange(GCM_IV_LENGTH, combined.size)

            val cipher = Cipher.getInstance(TRANSFORMATION)
            cipher.init(
                Cipher.DECRYPT_MODE,
                secretKey,
                GCMParameterSpec(GCM_TAG_LENGTH_BITS, iv)
            )
            val plaintextBytes = cipher.doFinal(ciphertextWithTag)
            try {
                Base64.encodeToString(plaintextBytes, Base64.NO_WRAP)
            } finally {
                plaintextBytes.fill(0)
            }
        } catch (_: Exception) {
            null
        }
    }

    /**
     * Permanently deletes the Keystore wrapping key (e.g., on panic wipe or duress reset).
     */
    @Synchronized
    fun deleteKey() {
        try {
            val keyStore = loadKeyStore()
            if (keyStore.containsAlias(KEY_ALIAS)) {
                keyStore.deleteEntry(KEY_ALIAS)
            }
        } catch (_: Exception) {
            // Ignore Keystore unavailability during wipe.
        }
    }

    /**
     * Reports whether the wrapping key is protected by hardware (TEE or StrongBox).
     */
    @Synchronized
    fun isHardwareBacked(): Boolean {
        return try {
            val secretKey = getOrCreateKey()
            val factory = SecretKeyFactory.getInstance(secretKey.algorithm, ANDROID_KEYSTORE)
            val keyInfo = factory.getKeySpec(secretKey, KeyInfo::class.java) as KeyInfo
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                keyInfo.securityLevel == KeyProperties.SECURITY_LEVEL_TRUSTED_ENVIRONMENT ||
                    keyInfo.securityLevel == KeyProperties.SECURITY_LEVEL_STRONGBOX
            } else {
                @Suppress("DEPRECATION")
                keyInfo.isInsideSecureHardware
            }
        } catch (_: Exception) {
            false
        }
    }
}
