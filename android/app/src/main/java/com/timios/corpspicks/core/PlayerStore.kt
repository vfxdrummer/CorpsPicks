package com.timios.corpspicks.core

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update

sealed interface Account {
    data object Unknown : Account
    data object SignedOut : Account
    data object NeedsName : Account
    data class Ready(val name: String) : Account
}

data class PlayerState(
    val account: Account = Account.Unknown,
    val leagues: List<League> = emptyList(),
    val isLoading: Boolean = false,
    val error: String? = null,
    /** From Google, offered as a starting point. */
    val suggestedName: String = "",
)

/** The signed-in player and their leagues. */
class PlayerStore(val service: PlayerService, private val pickStore: PickStore) {
    private val _state = MutableStateFlow(PlayerState())
    val state: StateFlow<PlayerState> = _state.asStateFlow()

    /** Safe to call often: at launch, when the app comes forward, and on pull to refresh. */
    suspend fun refresh() {
        if (!service.isSignedIn) {
            _state.update { it.copy(account = Account.SignedOut, leagues = emptyList()) }
            return
        }
        _state.update { it.copy(isLoading = true) }
        pickStore.connect(service)
        pickStore.sync()
        try {
            val name = service.displayName()
            _state.update { it.copy(account = if (name == null) Account.NeedsName else Account.Ready(name)) }
            val leagues = service.leagues()
            _state.update { it.copy(leagues = leagues, error = null) }
        } catch (error: CancellationException) {
            throw error
        } catch (error: Exception) {
            handle(error)
        } finally {
            _state.update { it.copy(isLoading = false) }
        }
    }

    suspend fun signIn(provider: String, idToken: String, nonce: String, givenName: String?) = attempt {
        _state.update { it.copy(suggestedName = givenName.orEmpty()) }
        service.signIn(provider, idToken, nonce)
        refresh()
    }

    suspend fun signOut() {
        pickStore.sync()
        service.signOut()
        pickStore.disconnectAndClear()
        refresh()
    }

    suspend fun deleteAccount() = attempt {
        service.deleteAccount()
        pickStore.disconnectAndClear()
        refresh()
    }

    suspend fun setName(name: String) = attempt {
        val saved = service.setDisplayName(name)
        _state.update { it.copy(account = Account.Ready(saved)) }
    }

    suspend fun createLeague(name: String, circuit: Circuit) = changeLeagues { service.createLeague(name, circuit) }
    suspend fun joinLeague(code: String) = changeLeagues { service.joinLeague(code) }
    suspend fun leave(league: League) = changeLeagues { service.leaveLeague(league.id) }
    suspend fun remove(row: SeasonRow, league: League) = changeLeagues { service.removeMember(row.userId, league.id) }

    /** Reports the league's own name when there's no player. */
    suspend fun report(row: SeasonRow?, league: League) = attempt { service.reportName(row?.userId, league.id) }
    suspend fun block(row: SeasonRow, league: League) = attempt { service.block(row.userId, league.id) }
    suspend fun unblock(player: BlockedPlayer) = attempt { service.unblock(player.userId) }

    fun showError(message: String?) = _state.update { it.copy(error = message) }

    private suspend fun changeLeagues(work: suspend () -> Unit) = attempt {
        work()
        val leagues = service.leagues()
        _state.update { it.copy(leagues = leagues) }
    }

    /** True when it worked. Otherwise `error` says why not. */
    private suspend fun attempt(work: suspend () -> Unit): Boolean {
        showError(null)
        return try {
            work()
            true
        } catch (error: CancellationException) {
            throw error
        } catch (error: Exception) {
            handle(error)
            false
        }
    }

    private fun handle(error: Exception) {
        _state.update {
            val signedOut = !service.isSignedIn
            it.copy(error = playerMessage(error), account = if (signedOut) Account.SignedOut else it.account,
                leagues = if (signedOut) emptyList() else it.leagues)
        }
    }
}
