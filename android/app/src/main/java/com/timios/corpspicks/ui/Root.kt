package com.timios.corpspicks.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material3.*
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.res.vectorResource
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import androidx.navigation.NavGraph.Companion.findStartDestination
import androidx.navigation.NavGraphBuilder
import androidx.navigation.NavHostController
import androidx.navigation.compose.*
import com.timios.corpspicks.R
import com.timios.corpspicks.Stores
import com.timios.corpspicks.core.PlayerState
import com.timios.corpspicks.core.SavedPicks
import com.timios.corpspicks.core.Schedule
import kotlinx.coroutines.launch

val LocalStores = staticCompositionLocalOf<Stores> { error("Stores are provided by CorpsPicksRoot") }

@Composable fun schedule(): Schedule = LocalStores.current.events.state.collectAsStateWithLifecycle().value
@Composable fun savedPicks(): SavedPicks = LocalStores.current.picks.state.collectAsStateWithLifecycle().value
@Composable fun playerState(): PlayerState = LocalStores.current.player.state.collectAsStateWithLifecycle().value

private enum class Tab(val title: String) { EVENTS("Events"), SCORES("Scores"), PICKS("My Picks"), LEAGUES("Leagues") }

@Composable
fun CorpsPicksRoot(stores: Stores, splash: Boolean = true) {
    var showsSplash by rememberSaveable { mutableStateOf(splash) }
    val owner = LocalLifecycleOwner.current
    // Loads at launch and again whenever the app comes back to the front.
    LaunchedEffect(owner) {
        owner.repeatOnLifecycle(Lifecycle.State.STARTED) {
            launch { stores.events.load() }
            launch { stores.player.refresh() }
        }
    }
    CorpsPicksTheme {
        CompositionLocalProvider(LocalStores provides stores) {
            Box(Modifier.fillMaxSize().background(Palette.night)) {
                // The app loads underneath while the opening plays. Shown once per launch; a tap skips it.
                Main()
                if (showsSplash) Splash { showsSplash = false }
            }
        }
    }
}

@Composable
private fun Main() {
    val controller = rememberNavController()
    val route = controller.currentBackStackEntryAsState().value?.destination?.route.orEmpty()
    Scaffold(containerColor = Palette.night, contentWindowInsets = WindowInsets(0), bottomBar = {
        NavigationBar(containerColor = Palette.panel) {
            for (tab in Tab.entries) NavigationBarItem(
                selected = route.startsWith(tab.name),
                onClick = {
                    // Tapping the open tab goes back to its first screen.
                    if (route.startsWith(tab.name)) controller.popBackStack("${tab.name}/home", inclusive = false)
                    else controller.navigate("${tab.name}/home") {
                        popUpTo(controller.graph.findStartDestination().id) { saveState = true }
                        launchSingleTop = true
                        restoreState = true
                    }
                },
                icon = { Icon(tab.icon(), null) },
                label = { Text(tab.title, maxLines = 1) },
                colors = NavigationBarItemDefaults.colors(selectedIconColor = Palette.night, indicatorColor = Palette.leaf,
                    selectedTextColor = Palette.leaf, unselectedIconColor = Palette.haze, unselectedTextColor = Palette.haze),
            )
        }
    }) { padding ->
        NavHost(controller, "${Tab.EVENTS.name}/home", Modifier.padding(padding).consumeWindowInsets(padding)) {
            for (tab in Tab.entries) {
                composable("${tab.name}/home") {
                    val go = remember { Go(controller, tab.name) }
                    when (tab) {
                        Tab.EVENTS -> EventListScreen(isUpcoming = true, go)
                        Tab.SCORES -> EventListScreen(isUpcoming = false, go)
                        Tab.PICKS -> MyPicksScreen(go)
                        Tab.LEAGUES -> LeaguesScreen(go)
                    }
                }
                details(tab.name, controller)
            }
        }
    }
}

/** Opens a screen inside the current tab, so each tab keeps its own place. */
class Go(private val controller: NavHostController, private val tab: String) {
    private fun open(path: String) = controller.navigate("$tab/$path") { launchSingleTop = true }
    fun back() { controller.popBackStack() }
    fun event(id: String) = open("event/$id")
    fun contest(id: String) = open("contest/$id")
    fun rules() = open("rules")
    fun account() = open("account")
    fun league(id: String) = open("league/$id")
    fun competition(league: String, event: String) = open("league/$league/event/$event")
    fun board(league: String, contest: String) = open("league/$league/contest/$contest")
}

private fun NavGraphBuilder.details(tab: String, controller: NavHostController) {
    fun screen(path: String, content: @Composable (Go, (String) -> String) -> Unit) = composable("$tab/$path") { entry ->
        content(remember { Go(controller, tab) }) { entry.arguments?.getString(it).orEmpty() }
    }
    screen("event/{event}") { go, value -> EventScreen(value("event"), go) }
    screen("contest/{contest}") { go, value -> ContestScreen(value("contest"), go) }
    screen("rules") { go, _ -> RulesScreen(go) }
    screen("account") { go, _ -> AccountScreen(go) }
    screen("league/{league}") { go, value -> LeagueScreen(value("league"), go) }
    screen("league/{league}/event/{event}") { go, value -> CompetitionScreen(value("league"), value("event"), go) }
    screen("league/{league}/contest/{contest}") { go, value -> BoardScreen(value("league"), value("contest"), go) }
}

@Composable
private fun Tab.icon(): ImageVector = when (this) {
    Tab.EVENTS -> ImageVector.vectorResource(R.drawable.ic_flag)
    Tab.SCORES -> ImageVector.vectorResource(R.drawable.ic_scores)
    Tab.PICKS -> Icons.Default.CheckCircle
    Tab.LEAGUES -> ImageVector.vectorResource(R.drawable.ic_trophy)
}

/** A titled, scrolling screen. On tablets the content stays in a centered column that's comfortable to read. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun Screen(
    title: String,
    go: Go? = null,
    isHome: Boolean = false,
    navigation: @Composable () -> Unit = { if (!isHome) IconButton({ go?.back() }) { Icon(Icons.AutoMirrored.Default.ArrowBack, "Back") } },
    actions: @Composable RowScope.() -> Unit = {},
    onRefresh: (suspend () -> Unit)? = null,
    spacing: Int = 12,
    overlay: @Composable BoxScope.() -> Unit = {},
    content: LazyListScope.() -> Unit,
) {
    val scope = rememberCoroutineScope()
    var isRefreshing by remember { mutableStateOf(false) }
    Column(Modifier.fillMaxSize().imePadding()) {
        TopAppBar(
            title = { Text(title, style = if (isHome) Type.large else Type.title3, maxLines = 1, overflow = TextOverflow.Ellipsis) },
            navigationIcon = navigation, actions = actions,
            colors = TopAppBarDefaults.topAppBarColors(containerColor = Palette.night, titleContentColor = Palette.chalk,
                navigationIconContentColor = Palette.leaf, actionIconContentColor = Palette.leaf),
        )
        val list = @Composable {
            BoxWithConstraints(Modifier.fillMaxSize()) {
                val side = maxOf(16.dp, (maxWidth - 720.dp) / 2)
                LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(side, 8.dp, side, 28.dp),
                    verticalArrangement = Arrangement.spacedBy(spacing.dp), content = content)
                overlay()
            }
        }
        if (onRefresh == null) list()
        else PullToRefreshBox(isRefreshing, { isRefreshing = true; scope.launch { try { onRefresh() } finally { isRefreshing = false } } }) { list() }
    }
}

@Composable
fun RulesButton(go: Go) = IconButton(go::rules) { Icon(Icons.Outlined.Info, "How to Play") }

@Composable
fun EmptyMessage(title: String, text: String, icon: ImageVector) {
    Column(Modifier.fillMaxSize().padding(32.dp), Arrangement.spacedBy(8.dp, Alignment.CenterVertically), Alignment.CenterHorizontally) {
        Icon(icon, null, Modifier.size(52.dp), Palette.haze)
        Text(title, style = Type.title)
        Dim(text, style = Type.body)
    }
}

@Composable
fun Loading() = Box(Modifier.fillMaxWidth().padding(32.dp), Alignment.Center) { CircularProgressIndicator() }
