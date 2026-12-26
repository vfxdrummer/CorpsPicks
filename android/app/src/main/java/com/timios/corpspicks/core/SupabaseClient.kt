package com.timios.corpspicks.core

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runInterruptible
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.json.*
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.time.Instant

data class Session(val accessToken: String, val refreshToken: String, val expiresAt: Instant)

/** Keeps the player signed in between launches. */
interface SessionStorage {
    fun load(): Session?
    fun save(session: Session?)
}

/** `message` is always written for players. */
data class ServerError(val status: Int, override val message: String) : Exception(message) {
    companion object {
        val signedOut get() = ServerError(401, "Sign in again to continue.")
        val unreachable get() = ServerError(0, "Couldn't reach the server. Check your connection and try again.")
    }
}

/** Sends one request to Supabase. */
interface Http {
    suspend fun send(method: String, path: String, body: String?, token: String?): String
}

class SupabaseHttp(private val baseUrl: String, private val publishableKey: String) : Http {
    override suspend fun send(method: String, path: String, body: String?, token: String?): String {
        val (status, reply) = try {
            runInterruptible(Dispatchers.IO) { request(method, path, body, token) }
        } catch (error: IOException) {
            throw ServerError.unreachable
        }
        if (status in 200..299) return reply
        throw ServerError(status, playerMessage(reply) ?: "Something went wrong. Try again in a moment.")
    }

    private fun request(method: String, path: String, body: String?, token: String?): Pair<Int, String> {
        val connection = URL(baseUrl + path).openConnection() as HttpURLConnection
        try {
            connection.requestMethod = method
            connection.connectTimeout = 20_000
            connection.readTimeout = 20_000
            connection.useCaches = false
            connection.setRequestProperty("apikey", publishableKey)
            connection.setRequestProperty("Content-Type", "application/json")
            if (token != null) connection.setRequestProperty("Authorization", "Bearer $token")
            if (body != null) {
                connection.doOutput = true
                connection.outputStream.use { it.write(body.toByteArray()) }
            }
            val status = connection.responseCode
            val stream = if (status in 200..299) connection.inputStream else connection.errorStream
            return status to (stream?.bufferedReader()?.use { it.readText() } ?: "")
        } finally {
            connection.disconnect()
        }
    }

    companion object {
        /** P0001 and PT… messages are written for players. Others are internal. */
        fun playerMessage(reply: String): String? {
            val json = runCatching { Json.parseToJsonElement(reply).jsonObject }.getOrNull() ?: return null
            val code = json.textOrNull("code") ?: return null
            return if (code == "P0001" || code == "42501" || code.startsWith("PT")) json.textOrNull("message") else null
        }
    }
}

/** Signs players in and calls the database functions in supabase/migrations. */
class SupabaseClient(private val http: Http, private val storage: SessionStorage) {
    @Volatile private var session: Session? = storage.load()
    private val refreshing = Mutex()

    val isSignedIn get() = session != null

    suspend fun signIn(provider: String, idToken: String, nonce: String) {
        store(token("id_token", arguments("provider" to provider, "id_token" to idToken, "nonce" to nonce)))
    }

    suspend fun signOut() {
        val token = session?.accessToken
        // Leaving works offline too.
        if (token != null) try {
            http.send("POST", "/auth/v1/logout?scope=local", "{}", token)
        } catch (_: ServerError) {
        }
        store(null)
    }

    /** Clears the session without telling the server, for when the account no longer exists. */
    fun forgetSession() = store(null)

    private fun store(new: Session?) {
        session = new
        storage.save(new)
    }

    private suspend fun token(grant: String, body: JsonObject): Session {
        val json = Json.parseToJsonElement(http.send("POST", "/auth/v1/token?grant_type=$grant", body.toString(), null)).jsonObject
        return Session(json.text("access_token"), json.text("refresh_token"),
            Instant.now().plusSeconds(json.getValue("expires_in").jsonPrimitive.double.toLong()))
    }

    /** Refresh tokens work once, so simultaneous calls share a single refresh. */
    private suspend fun validToken(replacing: String? = null): String {
        fun usable(session: Session) =
            session.accessToken != replacing && session.expiresAt > Instant.now().plusSeconds(60)

        session?.takeIf(::usable)?.let { return it.accessToken }
        return refreshing.withLock {
            val old = session ?: throw ServerError.signedOut
            if (usable(old)) return@withLock old.accessToken
            val fresh = try {
                token("refresh_token", arguments("refresh_token" to old.refreshToken))
            } catch (error: ServerError) {
                if (error.status !in 400..499 || error.status == 429) throw error
                if (session == old) store(null)
                throw ServerError.signedOut
            }
            // Signing out during the refresh wins.
            if (session != old) throw ServerError.signedOut
            store(fresh)
            fresh.accessToken
        }
    }

    /** Calls a database function. */
    suspend fun call(function: String, body: JsonObject = JsonObject(emptyMap())) = post("/rest/v1/rpc/$function", body)

    /** Calls a server function in supabase/functions. */
    suspend fun callServer(function: String, body: JsonObject) = post("/functions/v1/$function", body)

    private suspend fun post(path: String, body: JsonObject): JsonElement {
        val token = validToken()
        val reply = try {
            http.send("POST", path, body.toString(), token)
        } catch (error: ServerError) {
            if (error.status != 401) throw error
            http.send("POST", path, body.toString(), validToken(replacing = token))
        }
        return if (reply.isBlank()) JsonNull else Json.parseToJsonElement(reply)
    }
}
