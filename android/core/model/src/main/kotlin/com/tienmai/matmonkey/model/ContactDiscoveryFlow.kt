package com.tienmai.matmonkey.model

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update

data class ContactDiscoveryStatus(val confirmed: Boolean, val discoverable: Boolean, val hint: String = "")

data class ContactDiscoveryUiState(
    val status: ContactDiscoveryStatus? = null,
    val confirming: Boolean = false,
    val sentTo: String? = null,
    val busy: Boolean = false,
    val problem: String? = null,
)

/** Account-bound confirmation transaction. Discovery changes only after server success. */
class ContactDiscoveryFlow(
    initial: ContactDiscoveryStatus?,
    private val isCurrentAccount: () -> Boolean,
    private val sendCode: suspend (String) -> Unit,
    private val confirmCode: suspend (String, String) -> Unit,
    private val saveDiscovery: suspend (Boolean) -> ContactDiscoveryStatus,
    private val onSaved: (ContactDiscoveryStatus, Boolean) -> Unit,
) {
    private val mutableState = MutableStateFlow(ContactDiscoveryUiState(status = initial))
    val state = mutableState.asStateFlow()
    private var verifiedNumber: String? = null

    fun refresh(status: ContactDiscoveryStatus?) {
        if (isCurrentAccount() && !state.value.busy) mutableState.update { it.copy(status = status) }
    }

    fun changeNumber() {
        if (isCurrentAccount() && !state.value.busy) {
            verifiedNumber = null
            mutableState.update { it.copy(confirming = true, sentTo = null, problem = null) }
        }
    }

    fun dismiss() {
        if (!state.value.busy) mutableState.update { it.copy(confirming = false, sentTo = null, problem = null) }
    }

    fun differentNumber() {
        if (!state.value.busy) {
            verifiedNumber = null
            mutableState.update { it.copy(sentTo = null, problem = null) }
        }
    }

    fun clearProblem() { mutableState.update { it.copy(problem = null) } }

    suspend fun toggle(enabled: Boolean) {
        val status = state.value.status ?: return
        if (enabled && !status.confirmed) { changeNumber(); return }
        perform {
            val saved = saveDiscovery(enabled)
            if (isCurrentAccount()) {
                mutableState.update { it.copy(status = saved) }
                check(saved.discoverable == enabled) { "Couldn't save that. Try again." }
                onSaved(saved, false)
            }
        }
    }

    suspend fun send(number: String?) {
        if (!state.value.confirming || state.value.busy || !isCurrentAccount()) return
        if (number == null || !Regex("\\+[1-9][0-9]{6,14}").matches(number)) {
            mutableState.update { it.copy(problem = "That doesn't look like a full mobile number.") }
            return
        }
        perform {
            sendCode(number)
            if (isCurrentAccount()) mutableState.update { it.copy(sentTo = number) }
        }
    }

    suspend fun confirm(code: String) {
        val number = state.value.sentTo ?: return
        val digits = code.filter { it in '0'..'9' }
        if (digits.length != 6) {
            mutableState.update { it.copy(problem = "Enter the 6-digit code.") }
            return
        }
        perform {
            if (verifiedNumber != number) {
                confirmCode(number, digits)
                verifiedNumber = number
            }
            // An account change during Auth must never enable the next account.
            if (!isCurrentAccount()) return@perform
            val saved = saveDiscovery(true)
            if (!isCurrentAccount()) return@perform
            check(saved.confirmed && saved.discoverable) { "Your number is confirmed, but finding you by it didn't switch on. Try again." }
            mutableState.update { it.copy(status = saved, confirming = false, sentTo = null) }
            onSaved(saved, true)
        }
    }

    private suspend fun perform(action: suspend () -> Unit) {
        if (!isCurrentAccount() || state.value.busy) return
        mutableState.update { it.copy(busy = true, problem = null) }
        try { action() }
        catch (e: CancellationException) { throw e }
        catch (e: Exception) {
            if (isCurrentAccount()) mutableState.update {
                it.copy(problem = e.message ?: "Couldn't save that. Try again.")
            }
        } finally { mutableState.update { it.copy(busy = false) } }
    }
}
