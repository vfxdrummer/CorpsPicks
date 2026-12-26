# Corps Picks for Android

## Run it

1. Install the latest stable Android Studio (on this Mac, the "Mac with Intel chip" download) and open the `android/` folder, not the whole repo.
2. Let it finish syncing. It offers to install anything that's missing.
3. Plug in an Android phone with USB debugging on, or make a virtual phone in **Device Manager**, and press **Run**.

The phone needs Android 8 or later.

To see every screen with made-up events and leagues, set `USE_SAMPLE_DATA` to `true` in
`app/src/main/java/com/timios/corpspicks/CorpsPicksApp.kt`. Set it back to `false` before you release.

## Turn on Google sign-in (needed for leagues)

Until this is done, the Leagues tab says "Sign-in is coming soon." Events, picks and scores work without it.

1. In [Google Cloud Console](https://console.cloud.google.com), make a project called Corps Picks and fill in its sign-in (OAuth) consent screen. Ask only for the basic `openid`, `email` and `profile` access.
2. Create an OAuth client of type **Web application**. For the redirect address use
   `https://lxcuwkveoskqkvuknvsa.supabase.co/auth/v1/callback`.
3. Create a second OAuth client of type **Android**, with package name `com.timios.corpspicks` and your SHA-1 fingerprint. To get the fingerprint, run this in the `android/` folder:

   ```
   ./gradlew signingReport
   ```

   Once the app is in Google Play, create another Android client with the fingerprint shown in Play Console for Play's own signing key. Without it, sign-in fails in the copy people download.
4. In Supabase, under **Authentication > Sign In / Providers**, turn on **Google** and enter the web client's ID and secret. The secret goes only there, never in the app or this repo.
5. Put the web client's ID in `GOOGLE_WEB_CLIENT_ID` in `CorpsPicksApp.kt`.

Before releasing with sign-in on:

- Replace the plain "Continue with Google" button with Google's official button.
- Add Google sign-in to the privacy page (`web/index.html`). It only mentions Apple today.

## Release

1. In Android Studio, choose **Build > Generate Signed App Bundle** and create an upload key. Keep the key file and its password outside this repo, and back them up.
2. Upload the `.aab` file in Play Console.
3. For each later upload, raise `versionCode` in `app/build.gradle.kts`.

New personal Play accounts have to run a closed test before they can publish: 12 testers, opted in for 14 days in a row.

## Scoring

Points are worked out in three places that must stay the same: `ios/CorpsPicks/Core/Scoring.swift`,
`app/src/main/java/com/timios/corpspicks/core/Scoring.kt`, and `private.pick_points` in the database.

## Tests

```
./gradlew testDebugUnitTest
```
