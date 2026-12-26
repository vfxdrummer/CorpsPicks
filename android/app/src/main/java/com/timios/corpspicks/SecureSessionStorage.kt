package com.timios.corpspicks

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import com.timios.corpspicks.core.Session
import com.timios.corpspicks.core.SessionStorage
import org.json.JSONObject
import java.security.KeyStore
import java.time.Instant
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** Saves the session encrypted with a key that never leaves the phone's Keystore. */
class SecureSessionStorage(context: Context) : SessionStorage {
    private val preferences = context.getSharedPreferences("session", Context.MODE_PRIVATE)

    override fun load(): Session? = try {
        preferences.getString(NAME, null)?.let { saved ->
            val bytes = Base64.decode(saved, Base64.NO_WRAP)
            val cipher = Cipher.getInstance(CIPHER)
            cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, bytes, 0, IV_SIZE))
            val json = JSONObject(String(cipher.doFinal(bytes, IV_SIZE, bytes.size - IV_SIZE)))
            Session(json.getString("access"), json.getString("refresh"), Instant.ofEpochSecond(json.getLong("expires")))
        }
    } catch (_: Exception) {
        // The key is gone or the data is damaged. Signing in again fixes both.
        null
    }

    override fun save(session: Session?) {
        if (session == null) {
            preferences.edit().remove(NAME).apply()
            return
        }
        try {
            val json = JSONObject().put("access", session.accessToken).put("refresh", session.refreshToken)
                .put("expires", session.expiresAt.epochSecond)
            val cipher = Cipher.getInstance(CIPHER).apply { init(Cipher.ENCRYPT_MODE, key()) }
            val bytes = cipher.iv + cipher.doFinal(json.toString().toByteArray())
            preferences.edit().putString(NAME, Base64.encodeToString(bytes, Base64.NO_WRAP)).apply()
        } catch (_: Exception) {
            // Signed in for now, but not after the app closes. Better than saving a token unprotected.
            preferences.edit().remove(NAME).apply()
        }
    }

    private fun key(): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (store.getKey(NAME, null) as? SecretKey)?.let { return it }
        val spec = KeyGenParameterSpec.Builder(NAME, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .build()
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").apply { init(spec) }.generateKey()
    }

    private companion object {
        const val NAME = "session"
        const val CIPHER = "AES/GCM/NoPadding"
        const val IV_SIZE = 12
    }
}
