package com.timios.corpspicks

import android.content.Context
import androidx.credentials.ClearCredentialStateRequest
import androidx.credentials.CredentialManager
import androidx.credentials.CustomCredential
import androidx.credentials.GetCredentialRequest
import androidx.credentials.exceptions.GetCredentialCancellationException
import androidx.credentials.exceptions.GetCredentialException
import androidx.credentials.exceptions.NoCredentialException
import com.google.android.libraries.identity.googleid.GetSignInWithGoogleOption
import com.google.android.libraries.identity.googleid.GoogleIdTokenCredential
import com.google.android.libraries.identity.googleid.GoogleIdTokenParsingException
import com.timios.corpspicks.core.PlayerStore
import java.security.MessageDigest
import java.util.UUID

object GoogleSignIn {
    val isSetUp get() = AppConfig.GOOGLE_WEB_CLIENT_ID.isNotEmpty()

    /** Needs an activity, because Google shows its own sheet. */
    suspend fun signIn(activity: Context, player: PlayerStore) {
        // Google signs the hash and Supabase checks it against the original, so a stolen token can't be reused.
        val nonce = UUID.randomUUID().toString() + UUID.randomUUID()
        val hash = MessageDigest.getInstance("SHA-256").digest(nonce.toByteArray()).joinToString("") { "%02x".format(it) }
        val option = GetSignInWithGoogleOption.Builder(AppConfig.GOOGLE_WEB_CLIENT_ID).setNonce(hash).build()
        try {
            val reply = CredentialManager.create(activity)
                .getCredential(activity, GetCredentialRequest.Builder().addCredentialOption(option).build())
            val credential = reply.credential as? CustomCredential
            if (credential?.type != GoogleIdTokenCredential.TYPE_GOOGLE_ID_TOKEN_CREDENTIAL) {
                player.showError("Google didn't finish signing you in. Try again.")
                return
            }
            val google = GoogleIdTokenCredential.createFrom(credential.data)
            player.signIn("google", google.idToken, nonce, google.givenName)
        } catch (_: GetCredentialCancellationException) {
            // Closing Google's sheet isn't a problem worth mentioning.
        } catch (_: NoCredentialException) {
            player.showError("Add a Google account in your phone's settings, then try again.")
        } catch (_: GetCredentialException) {
            player.showError("Couldn't sign in with Google. Try again in a moment.")
        } catch (_: GoogleIdTokenParsingException) {
            player.showError("Google didn't finish signing you in. Try again.")
        }
    }

    /** So the next person is asked which account to use. */
    suspend fun forget(context: Context) {
        runCatching { CredentialManager.create(context).clearCredentialState(ClearCredentialStateRequest()) }
    }
}
