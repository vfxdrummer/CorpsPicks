package com.timios.corpspicks.ui

import androidx.activity.compose.LocalActivity
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.ui.unit.dp
import com.timios.corpspicks.GoogleSignIn
import com.timios.corpspicks.R
import com.timios.corpspicks.core.*
import kotlinx.coroutines.launch

@Composable
fun SignInCard() {
    val player = LocalStores.current.player
    val activity = LocalActivity.current
    Column(Modifier.clip(RoundedCornerShape(18.dp)).background(Palette.chalk)) {
        Box(Modifier.fillMaxWidth().height(200.dp)) {
            DrillField(Circuit.DCI, Modifier.matchParentSize())
            Image(painterResource(R.drawable.figures), null, Modifier.align(Alignment.BottomStart).height(172.dp))
        }
        Column(Modifier.padding(16.dp), Arrangement.spacedBy(10.dp)) {
            Text("Beat your old section", style = Type.large, color = Palette.night)
            Text("Sign in to start a private league, share the code, and see who really knows drum corps. Picks you've already made come with you.",
                color = Palette.night)
            if (GoogleSignIn.isSetUp) BigButton("Continue with Google") { if (activity != null) GoogleSignIn.signIn(activity, player) }
            else Text("Sign-in is coming soon.", style = Type.headline, color = Palette.night)
            Text("Leagues are for players 13 and up. Keep names friendly: anyone in your league can report one.", style = Type.sub, color = Palette.night)
            HelpLinks(color = Palette.night)
        }
    }
}

private fun isValidName(name: String) = name.trim().length in 2..24

@Composable
fun NameCard(suggestion: String) {
    val player = LocalStores.current.player
    var name by rememberSaveable { mutableStateOf(suggestion) }
    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Text("What should your leagues call you?", style = Type.title)
        EntryField(name, { name = it }, "Your name")
        BigButton("Continue", enabled = isValidName(name)) { player.setName(name) }
    }
}

@Composable
fun EntryField(text: String, onChange: (String) -> Unit, prompt: String, capitalization: KeyboardCapitalization = KeyboardCapitalization.Words) {
    TextField(text, onChange, Modifier.fillMaxWidth(), textStyle = Type.title, singleLine = true,
        placeholder = { Text(prompt, style = Type.title, color = Palette.haze) },
        keyboardOptions = KeyboardOptions(capitalization, autoCorrectEnabled = false),
        shape = RoundedCornerShape(12.dp),
        colors = TextFieldDefaults.colors(focusedContainerColor = Palette.panel, unfocusedContainerColor = Palette.panel,
            focusedIndicatorColor = Color.Transparent, unfocusedIndicatorColor = Color.Transparent, cursorColor = Palette.brass))
}

/** Asks before doing something that can't easily be undone. */
@Composable
fun Confirm(title: String, message: String, action: String, onDismiss: () -> Unit, onConfirm: () -> Unit) {
    AlertDialog(onDismiss, title = { Text(title, style = Type.title2) }, text = { Text(message) }, containerColor = Palette.panel,
        confirmButton = { TextButton({ onDismiss(); onConfirm() }) { Text(action, color = Palette.flare) } },
        dismissButton = { TextButton(onDismiss) { Text("Cancel") } })
}

@Composable
fun AccountScreen(go: Go) {
    val stores = LocalStores.current
    val player = stores.player
    val state = playerState()
    val context = LocalContext.current
    val current = (state.account as? Account.Ready)?.name.orEmpty()
    var name by rememberSaveable { mutableStateOf(current) }
    var isConfirming by remember { mutableStateOf(false) }
    var isDeleting by remember { mutableStateOf(false) }
    var blocked by remember { mutableStateOf(emptyList<BlockedPlayer>()) }

    LaunchedEffect(Unit) {
        player.showError(null)
        blocked = try { player.service.blockedPlayers() } catch (_: ServerError) { emptyList() }
    }
    // Signing out or deleting the account closes this page.
    LaunchedEffect(state.account) { if (state.account == Account.SignedOut) { GoogleSignIn.forget(context); go.back() } }

    Screen("Your Account", go, spacing = 14) {
        item { Dim("Other players in your leagues see this name.", style = Type.body) }
        item { EntryField(name, { name = it }, "Your name") }
        if (name.trim() != current && isValidName(name)) item { BigButton("Save Name") { if (player.setName(name)) go.back() } }
        if (state.error != null) item { Notice(state.error) }
        if (blocked.isNotEmpty()) item { SectionTitle("Blocked players") }
        for (person in blocked) item(person.userId) {
            val scope = rememberCoroutineScope()
            Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(Palette.panel).padding(start = 14.dp, end = 6.dp),
                verticalAlignment = Alignment.CenterVertically) {
                Text(person.displayName, Modifier.weight(1f), style = Type.title3)
                TextButton({ scope.launch { if (player.unblock(person)) blocked = blocked - person } }) { Text("Unblock") }
            }
        }
        item { BigButton("Sign Out", Modifier.padding(top = 20.dp), Flag.WHITE, !isDeleting) { player.signOut() } }
        item {
            TextButton({ isConfirming = true }, Modifier.fillMaxWidth(), !isDeleting) {
                Text(if (isDeleting) "Deleting…" else "Delete Account", color = Palette.flare)
            }
        }
        item { HelpLinks(Modifier.fillMaxWidth().wrapContentWidth()) }
    }
    if (isConfirming) Confirm("Delete your account?",
        "Your picks, points and league memberships are erased. This can't be undone. Leagues you own pass to another player.",
        "Delete Account", { isConfirming = false }) {
        isDeleting = true
        // Outlives this page, so leaving can't stop it halfway.
        stores.scope.launch { try { player.deleteAccount() } finally { isDeleting = false } }
    }
}
