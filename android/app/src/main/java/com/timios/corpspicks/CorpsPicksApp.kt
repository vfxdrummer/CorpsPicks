package com.timios.corpspicks

import android.app.Application
import com.timios.corpspicks.core.*
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.MainScope
import java.io.File

/** The publishable key is meant to ship in apps. Never put the secret key here. */
object AppConfig {
    const val SUPABASE_URL = "https://lxcuwkveoskqkvuknvsa.supabase.co"
    const val SUPABASE_PUBLISHABLE_KEY = "sb_publishable_wXUWq_GC3_MfbnZjmsVC4A_-NfK00_i"

    /** The "Web application" client ID from Google Cloud. Sign-in stays off until this is filled in. See android/SETUP.md. */
    const val GOOGLE_WEB_CLIENT_ID = ""

    const val HELP_URL = "https://claude.ai/artifact/D3VAspTFu4fa9fMPWEaivN"
    const val PRIVACY_URL = "$HELP_URL#privacy"

    /** Set to true to see every screen with made-up events. Release builds ignore it. */
    const val USE_SAMPLE_DATA = false
}

/** Everything the screens share. */
class Stores(val scope: CoroutineScope, events: EventService, players: PlayerService, picksFile: File, seed: List<Pick> = emptyList()) {
    val events = EventStore(events)
    val picks = PickStore(picksFile, scope, seed)
    val player = PlayerStore(players, picks)
}

class CorpsPicksApp : Application() {
    val stores by lazy {
        if (BuildConfig.DEBUG && AppConfig.USE_SAMPLE_DATA) {
            // A separate file, so sample picks never mix with real ones.
            Stores(MainScope(), SampleEventService(), SamplePlayerService(), File(filesDir, "sample-picks.json"), SampleData.picks)
        } else {
            val http = SupabaseHttp(AppConfig.SUPABASE_URL, AppConfig.SUPABASE_PUBLISHABLE_KEY)
            val client = SupabaseClient(http, SecureSessionStorage(this))
            Stores(MainScope(), SupabaseEventService(http), SupabasePlayerService(client), File(filesDir, "picks.json"))
        }
    }
}
