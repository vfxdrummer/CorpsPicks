# Corps Picks and Supabase

The iPhone and iPad app is in `ios/` (open `ios/CorpsPicks.xcodeproj`). The Android app is in `android/` (see `android/SETUP.md`). They share `supabase/`, `admin/`, `web/` and `art/`.

The "Corps Picks" project is created, the database is installed, and the app and admin page are connected to it.

Left to do:

1. In the Supabase dashboard, under **Authentication**, add yourself as a user.
2. In **SQL Editor**, make yourself an admin (use your email). It should report one row inserted:

   ```sql
   insert into private.admins select id from auth.users where email = 'you@example.com';
   ```
3. Double-click `admin/index.html`, sign in, and add an event. Tick **Show in the app** and save.

To see every screen with made-up events, set `useSampleData` to `true` in `AppConfig`
(`ios/CorpsPicks/Core/SupabaseEventService.swift`). Release builds ignore it.

Never put the secret key in the app or the admin page. The publishable key is fine.

## Sign in with Apple (needed for leagues)

In Supabase, under **Authentication > Sign In / Providers**:

1. Turn on **Allow new users to sign up**. Players need it. New accounts can only play, because admins are listed separately.
2. Turn on **Apple** and enter `com.TimIos.CorpsPicks` under **Client IDs**. The app doesn't need the secret key field.

### Deleting an account

`supabase/functions/delete-account` deletes the player's account and disconnects Sign in with Apple. It's deployed with JWT verification off because it checks the session itself. Until these secrets are set, it still deletes accounts, but tells the player to remove the app in their Apple Account settings themselves.

1. In the Apple Developer site, go to Certificates, Identifiers & Profiles, then Keys, and add a key with Sign in with Apple turned on. Pick `com.TimIos.CorpsPicks` as the primary App ID. Download the `.p8` file (Apple only lets you download it once) and note the Key ID.
2. In Supabase, go to Edge Functions, then Secrets, and add:
   - `APPLE_TEAM_ID`: `CC8YN337SX`
   - `APPLE_KEY_ID`: the Key ID
   - `APPLE_PRIVATE_KEY`: everything in the `.p8` file, including the BEGIN and END lines

Keep the `.p8` file out of this project folder and out of git. Admin accounts can't be deleted from the app.

## Scoring rules

The rules live in two places that must match: `ios/CorpsPicks/Core/Scoring.swift` and `private.pick_points` in the leagues migration.
