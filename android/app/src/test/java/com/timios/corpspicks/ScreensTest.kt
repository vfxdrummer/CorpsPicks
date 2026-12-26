package com.timios.corpspicks

import android.app.Application
import android.provider.Settings
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.unit.dp
import androidx.test.core.app.ApplicationProvider
import com.github.takahirom.roborazzi.captureRoboImage
import com.timios.corpspicks.core.*
import com.timios.corpspicks.ui.CorpsPicksRoot
import com.timios.corpspicks.ui.CorpsPicksTheme
import com.timios.corpspicks.ui.SplashFrame
import kotlinx.coroutines.MainScope
import org.junit.Assert.*
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import java.nio.file.Files

/** Taps through the app with invented events, and draws each screen to build/screens. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [36], application = Application::class, qualifiers = "w411dp-h891dp-420dpi")
class ScreensTest {
    @get:Rule val compose = createComposeRule()
    private val service = SamplePlayerService()
    private val file = Files.createTempDirectory("app").resolve("picks.json").toFile()
    private lateinit var stores: Stores

    @Before fun stillness() {
        val context = ApplicationProvider.getApplicationContext<Application>()
        Settings.Global.putFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 0f)
    }

    private fun open(players: PlayerService = service, seed: List<Pick> = SampleData.picks) {
        stores = Stores(MainScope(), SampleEventService(), players, file, seed)
        compose.setContent { CorpsPicksRoot(stores, splash = false) }
        compose.waitForIdle()
    }

    private fun tap(text: String, index: Int = 0) {
        compose.onAllNodesWithText(text)[index].performClick()
        compose.waitForIdle()
    }
    private fun tapIcon(label: String) {
        compose.onNodeWithContentDescription(label).performClick()
        compose.waitForIdle()
    }
    private fun scrollTo(text: String) {
        compose.onAllNodes(hasScrollToNodeAction())[0].performScrollToNode(hasText(text))
        compose.waitForIdle()
    }
    private fun draw(name: String) = compose.onAllNodes(isRoot())[0].captureRoboImage("build/screens/$name.png")

    @Test fun browsingEventsAndScores() {
        open()
        draw("events")
        compose.onNodeWithText("Prairie Thunder").assertIsDisplayed()
        tap("All Shows")
        tap("WGI")
        compose.onNodeWithText("Prairie Thunder").assertDoesNotExist()
        draw("events-wgi")
        tap("Desert Regional")
        compose.onNodeWithText("Percussion").assertIsDisplayed()
        draw("event-wgi")
        tapIcon("Back")
        tap("WGI")
        tap("All Shows")
        tap("Scores")
        draw("scores")
        tap("River City Brass Classic")
        tap("World Class")
        compose.onNodeWithText("Pick to placement").assertIsDisplayed()
        draw("results")
        // Each tab keeps its place.
        tap("Events")
        compose.onNodeWithText("Corps Picks").assertIsDisplayed()
        tap("Scores")
        compose.onNodeWithText("Pick to placement").assertIsDisplayed()
    }

    @Test fun makingChangingAndClearingAPick() {
        open(seed = emptyList())
        tap("Prairie Thunder")
        tap("World Class")
        draw("pick-empty")
        assertTrue("opening isn't a change", stores.picks.state.value.picks.isEmpty())
        for (name in listOf("Iron Harbor", "Copper Canyon", "Northern Lanterns", "High Meridian", "River Sentinels")) tap(name)
        val contest = stores.events.state.value.contest("dci-prairie-world")!!
        fun saved() = stores.picks.state.value.picks[contest.id]
        assertEquals(listOf("iron-harbor", "copper-canyon", "northern-lanterns", "high-meridian", "river-sentinels"), saved()?.ranking)

        compose.onNodeWithContentDescription("Score for Iron Harbor").performTextInput("88.5")
        compose.onNodeWithContentDescription("Score for Copper Canyon").performTextInput("90.25")
        compose.onNodeWithContentDescription("Score for Northern Lanterns").performTextInput("101")
        compose.waitForIdle()
        compose.onNodeWithText("Scores go from 0 to 100.").assertExists()
        assertEquals(mapOf("iron-harbor" to 88.5, "copper-canyon" to 90.25), saved()?.scores)
        compose.onNodeWithContentDescription("Score for Northern Lanterns").performTextReplacement("87")
        compose.onNodeWithContentDescription("Score for Northern Lanterns").performImeAction()
        compose.onNodeWithContentDescription("Score for High Meridian").performImeAction()
        compose.onNodeWithContentDescription("Score for River Sentinels").performImeAction()
        compose.waitForIdle()
        draw("pick-contradiction")
        tap("Sort by score")
        assertEquals("copper-canyon", saved()?.ranking?.first())
        draw("pick-full")

        // Drag the first row down two places.
        compose.onNodeWithText("Copper Canyon").performTouchInput {
            down(center); advanceEventTime(900)
            repeat(12) { moveBy(Offset(0f, 60.dp.toPx() * 2 / 12)); advanceEventTime(16) }
            up()
        }
        compose.waitForIdle()
        assertEquals(listOf("iron-harbor", "northern-lanterns", "copper-canyon"), saved()?.ranking?.take(3))

        tapIcon("Remove Iron Harbor")
        assertEquals(4, saved()?.ranking?.size)
        for (name in listOf("Northern Lanterns", "Copper Canyon", "High Meridian", "River Sentinels")) tapIcon("Remove $name")
        assertNull("clearing removes the pick", saved())
        assertEquals("and survives a restart", emptyMap<String, Pick>(), PickStore(file, MainScope()).state.value.picks)
    }

    @Test fun myPicksAndRules() {
        open()
        tap("My Picks")
        draw("my-picks")
        tapIcon("How to Play")
        draw("rules")
        scrollTo("Artwork by Mike Krejci")
        draw("rules-end")
    }

    @Test fun nothingPickedYet() {
        open(FakeSignedOut(), emptyList())
        tap("My Picks")
        compose.onNodeWithText("No Picks Yet").assertIsDisplayed()
        draw("my-picks-empty")
        tap("Leagues")
        compose.onNodeWithText("Beat your old section").assertIsDisplayed()
        draw("signed-out")
    }

    @Test fun leaguesFromListToOnePlayersPicks() {
        open()
        tap("Leagues")
        draw("leagues")
        tap("Old Snareline")
        draw("league")
        tap("River City Brass Classic")
        draw("competition")
        tap("World Class")
        compose.onNodeWithText("Marcus T").assertIsDisplayed()
        draw("board")
    }

    @Test fun joiningAndStartingALeague() {
        open()
        tap("Leagues")
        tap("Join a League")
        compose.onNodeWithText("6-letter code").performTextInput("abc234")
        compose.waitForIdle()
        tap("Join League")
        compose.onNodeWithText("No league has that code").assertIsDisplayed()
        compose.onNodeWithText("Join League").captureRoboImage("build/screens/join-button.png")
    }

    @Test fun startingALeague() {
        open()
        tap("Leagues")
        tap("Start a League")
        compose.onNodeWithText("League name").performTextInput("Hornline Alumni")
        compose.waitForIdle()
        tap("Start League")
        compose.mainClock.advanceTimeBy(1000)
        compose.waitForIdle()
        compose.onNodeWithText("Hornline Alumni").assertIsDisplayed()
        assertEquals(3, stores.player.state.value.leagues.size)
    }

    @Test fun reportingBlockingAndUnblocking() {
        open()
        tap("Leagues")
        tap("Old Snareline")
        tapIcon("Options for Marcus T")
        tap("Report Name")
        compose.onNodeWithText("Thanks for telling us").assertIsDisplayed()
        tap("OK")
        tapIcon("Options for Marcus T")
        tap("Block Player")
        compose.onNodeWithText("Block Marcus T?").assertIsDisplayed()
        tap("Block Player")
        compose.onNodeWithText("Blocked player").assertIsDisplayed()
        tapIcon("Back")
        tapIcon("Your Account")
        compose.onNodeWithText("Marcus T").assertIsDisplayed()
        draw("account")
        tap("Unblock")
        compose.onNodeWithText("Marcus T").assertDoesNotExist()
    }

    @Test fun deletingTheAccountClosesThePage() {
        open()
        tap("Leagues")
        tapIcon("Your Account")
        tap("Delete Account")
        compose.onNodeWithText("Delete your account?").assertIsDisplayed()
        tap("Delete Account", 1)
        compose.onNodeWithText("Beat your old section").assertIsDisplayed()
        assertTrue(stores.picks.state.value.picks.isEmpty())
    }

    @Test @Config(qualifiers = "w800dp-h1280dp-240dpi") fun tablet() {
        open()
        draw("tablet-events")
        tap("Leagues")
        tap("Old Snareline")
        draw("tablet-league")
    }

    @Test @Config(fontScale = 1.6f, qualifiers = "w360dp-h720dp-320dpi") fun largeTextOnASmallPhone() {
        open()
        draw("large-events")
        tap("Leagues")
        tap("Old Snareline")
        draw("large-league")
        tap("Scores")
        tap("River City Brass Classic")
        tap("World Class")
        draw("large-results")
    }

    @Test fun opening() {
        var time by mutableDoubleStateOf(0.5)
        compose.setContent { CorpsPicksTheme { SplashFrame(time, 255f) } }
        for (moment in listOf(0.5, 0.9, 1.4, 2.1)) {
            time = moment
            compose.waitForIdle()
            draw("splash-$moment")
        }
    }
}

private class FakeSignedOut(inner: PlayerService = SamplePlayerService()) : PlayerService by inner {
    override val isSignedIn get() = false
}
