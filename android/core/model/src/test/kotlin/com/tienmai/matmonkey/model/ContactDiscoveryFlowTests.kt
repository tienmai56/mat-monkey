package com.tienmai.matmonkey.model

import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.runTest
import org.junit.Assert.*
import org.junit.Test

class ContactDiscoveryFlowTests {
    private val off = ContactDiscoveryStatus(false, false)
    private val on = ContactDiscoveryStatus(true, true, "2671")

    @Test fun unconfirmedToggleOpensConfirmationAndCancelDoesNotEnableDiscovery() = runTest {
        var saves = 0
        val flow = ContactDiscoveryFlow(off, { true }, {}, { _, _ -> }, { saves++; on }, { _, _ -> })
        flow.toggle(true)
        assertTrue(flow.state.value.confirming)
        assertFalse(flow.state.value.status!!.discoverable)
        flow.dismiss()
        assertFalse(flow.state.value.confirming)
        assertNull(flow.state.value.sentTo)
        assertEquals(0, saves)
    }

    @Test fun confirmationUsesTheSentDestinationThenPublishesEnabledState() = runTest {
        val requests = mutableListOf<String>()
        var published: ContactDiscoveryStatus? = null
        val flow = ContactDiscoveryFlow(off, { true }, { requests += "send:$it" },
            { number, code -> requests += "confirm:$number:$code" }, { enabled -> assertTrue(enabled); requests += "enable"; on },
            { status, confirmed -> assertTrue(confirmed); published = status })
        flow.toggle(true)
        flow.send("+14155552671")
        assertEquals("+14155552671", flow.state.value.sentTo)
        assertFalse(flow.state.value.status!!.discoverable)
        flow.confirm("123 456")
        assertEquals(listOf("send:+14155552671", "confirm:+14155552671:123456", "enable"), requests)
        assertEquals(on, published)
        assertTrue(flow.state.value.status!!.discoverable)
        assertFalse(flow.state.value.confirming)
    }

    @Test fun failedSendAndWrongCodeKeepTheCorrectStepRetryable() = runTest {
        var failSend = true
        var failCode = true
        val flow = ContactDiscoveryFlow(off, { true }, { if (failSend) error("Try again later") },
            { _, _ -> if (failCode) error("Invalid code") }, { on }, { _, _ -> })
        flow.toggle(true)
        flow.send("+14155552671")
        assertNull(flow.state.value.sentTo)
        assertEquals("Try again later", flow.state.value.problem)
        failSend = false
        flow.send("+14155552671")
        flow.confirm("123456")
        assertEquals("Invalid code", flow.state.value.problem)
        assertEquals("+14155552671", flow.state.value.sentTo)
        assertFalse(flow.state.value.status!!.discoverable)
        failCode = false
        flow.confirm("123456")
        assertTrue(flow.state.value.status!!.discoverable)
    }

    @Test fun failedSaveDoesNotLieAboutTheSwitchAndCanBeRetried() = runTest {
        var fail = true
        val flow = ContactDiscoveryFlow(on, { true }, {}, { _, _ -> },
            { enabled -> if (fail) error("Couldn't save that. Try again."); on.copy(discoverable = enabled) }, { _, _ -> })
        flow.toggle(false)
        assertTrue(flow.state.value.status!!.discoverable)
        assertFalse(flow.state.value.busy)
        assertNotNull(flow.state.value.problem)
        fail = false
        flow.toggle(false)
        assertFalse(flow.state.value.status!!.discoverable)
        flow.toggle(true)
        assertTrue(flow.state.value.status!!.discoverable)
        assertFalse(flow.state.value.confirming)
    }

    @Test fun changingNumberResetsCodeDestinationWithoutChangingExistingOptIn() = runTest {
        val flow = ContactDiscoveryFlow(on, { true }, {}, { _, _ -> }, { on }, { _, _ -> })
        flow.changeNumber()
        flow.send("+14155550000")
        flow.differentNumber()
        assertNull(flow.state.value.sentTo)
        assertTrue(flow.state.value.confirming)
        flow.dismiss()
        assertEquals(on, flow.state.value.status)
    }

    @Test fun accountChangeDuringVerificationCannotEnableOrPublishForAnotherAccount() = runTest {
        val gate = CompletableDeferred<Unit>()
        var current = true
        var saved = false
        var published = false
        val flow = ContactDiscoveryFlow(off, { current }, {}, { _, _ -> gate.await() },
            { saved = true; on }, { _, _ -> published = true })
        flow.toggle(true)
        flow.send("+14155552671")
        val job = launch { flow.confirm("123456") }
        testScheduler.runCurrent()
        current = false
        gate.complete(Unit)
        job.join()
        assertFalse(saved)
        assertFalse(published)
    }

    @Test fun duplicateSubmissionsAndDismissalAreBlockedWhileSaving() = runTest {
        val gate = CompletableDeferred<Unit>()
        var sends = 0
        val flow = ContactDiscoveryFlow(off, { true }, { sends++; gate.await() }, { _, _ -> }, { on }, { _, _ -> })
        flow.toggle(true)
        val job = launch { flow.send("+14155552671") }
        testScheduler.runCurrent()
        assertTrue(flow.state.value.busy)
        flow.send("+14155550000")
        flow.dismiss()
        assertTrue(flow.state.value.confirming)
        gate.complete(Unit)
        job.join()
        assertEquals(1, sends)
        assertEquals("+14155552671", flow.state.value.sentTo)
    }

    @Test fun malformedInputsNeverReachAuth() = runTest {
        var requests = 0
        val flow = ContactDiscoveryFlow(off, { true }, { requests++ }, { _, _ -> requests++ }, { on }, { _, _ -> })
        flow.toggle(true)
        flow.send("4155552671")
        flow.send(null)
        assertEquals(0, requests)
        flow.send("+14155552671")
        flow.confirm("12345")
        assertEquals(1, requests)
        assertFalse(flow.state.value.status!!.discoverable)
    }

    @Test fun enableFailureAfterAuthCanRetryWithoutReusingTheConsumedOtp() = runTest {
        var confirms = 0
        var fail = true
        val flow = ContactDiscoveryFlow(off, { true }, {}, { _, _ -> confirms++ },
            { if (fail) error("Offline"); on }, { _, _ -> })
        flow.toggle(true)
        flow.send("+14155552671")
        flow.confirm("123456")
        assertTrue(flow.state.value.confirming)
        assertFalse(flow.state.value.status!!.discoverable)
        fail = false
        flow.confirm("123456")
        assertEquals(1, confirms)
        assertTrue(flow.state.value.status!!.discoverable)
    }

    @Test fun refusedEnableIsNotReportedAsConfirmationSuccess() = runTest {
        var published = false
        val flow = ContactDiscoveryFlow(off, { true }, {}, { _, _ -> }, { off.copy(confirmed = true) }, { _, _ -> published = true })
        flow.toggle(true)
        flow.send("+14155552671")
        flow.confirm("123456")
        assertFalse(published)
        assertTrue(flow.state.value.confirming)
        assertNotNull(flow.state.value.problem)
    }
}
