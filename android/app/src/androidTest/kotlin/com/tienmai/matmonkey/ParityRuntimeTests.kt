package com.tienmai.matmonkey

import android.app.Activity
import android.content.Intent
import android.graphics.Bitmap
import android.test.InstrumentationTestCase
import android.view.accessibility.AccessibilityNodeInfo
import android.view.ContextThemeWrapper
import android.view.LayoutInflater
import android.widget.NumberPicker
import android.widget.TextView
import android.widget.TimePicker
import androidx.core.view.descendants
import java.io.File

@Suppress("DEPRECATION")
class ParityRuntimeTests : InstrumentationTestCase() {
    private var activity: Activity? = null
    private fun launch(fixture: String, fontScale: Float = 1f, videoPath: String? = null) {
        activity?.let { previous -> instrumentation.runOnMainSync { previous.finish() }; instrumentation.waitForIdleSync() }
        val intent = Intent(instrumentation.targetContext, ParityFixtureActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            .putExtra("fixture", fixture).putExtra("fontScale", fontScale).putExtra("videoPath", videoPath)
        activity = instrumentation.startActivitySync(intent)
        instrumentation.waitForIdleSync()
    }
    private fun find(label: String): AccessibilityNodeInfo? {
        fun search(node: AccessibilityNodeInfo?): AccessibilityNodeInfo? {
            if (node == null) return null
            if (node.text?.toString() == label || node.contentDescription?.toString() == label) return node
            for (i in 0 until node.childCount) search(node.getChild(i))?.let { return it }
            return null
        }
        return search(instrumentation.uiAutomation.rootInActiveWindow)
    }
    private fun waitFor(label: String): AccessibilityNodeInfo {
        val deadline = System.currentTimeMillis() + 60_000
        while (System.currentTimeMillis() < deadline) {
            find(label)?.let { return it }
            Thread.sleep(150)
        }
        throw AssertionError("Missing accessibility node: $label")
    }
    private fun waitForVisible(label: String): AccessibilityNodeInfo {
        val deadline = System.currentTimeMillis() + 60_000
        while (System.currentTimeMillis() < deadline) {
            find(label)?.takeIf { it.isVisibleToUser }?.let { return it }
            Thread.sleep(150)
        }
        throw AssertionError("Accessibility node is not visible: $label")
    }
    private fun tap(label: String) {
        var node: AccessibilityNodeInfo? = waitFor(label)
        while (node != null && !node.isClickable) node = node.parent
        assertNotNull("No clickable ancestor for $label", node)
        assertTrue(node!!.performAction(AccessibilityNodeInfo.ACTION_CLICK))
        instrumentation.waitForIdleSync()
    }
    private fun screenshot(name: String) {
        Thread.sleep(300)
        val image = instrumentation.uiAutomation.takeScreenshot() ?: throw AssertionError("Screenshot failed")
        val additional = (instrumentation as? android.test.InstrumentationTestRunner)?.arguments?.getString("additionalTestOutputDir")
        val preferred = additional?.let { File(it, "screenshots") }
        val directory = preferred?.takeIf { (it.isDirectory || it.mkdirs()) && it.canWrite() }
            ?: File(instrumentation.targetContext.getExternalFilesDir(null) ?: instrumentation.targetContext.filesDir, "parity-screenshots").apply { check(isDirectory || mkdirs()) }
        try { File(directory, "$name.png").outputStream().use { image.compress(Bitmap.CompressFormat.PNG, 100, it) } }
        finally { image.recycle() }
    }
    fun testSheetDoesNotReopenWhenSavingChangesDismissalGuard() {
        launch("sheet-saving-transition")
        waitForVisible("Bad habits saving regression")
        Thread.sleep(600) // Let the initial opening animation finish.
        val fixture = activity as ParityFixtureActivity
        assertFalse(fixture.sheetTop.isNaN())
        instrumentation.runOnMainSync {
            fixture.sheetBaseline = fixture.sheetTop
            fixture.sheetMaxDrift = 0f
            fixture.sheetDismissAllowed = false
        }
        waitFor("Saving…")
        Thread.sleep(600)
        assertTrue("Sheet moved or reopened when saving started: ${fixture.sheetMaxDrift}px", fixture.sheetMaxDrift < 2f)
        instrumentation.sendKeyDownUpSync(android.view.KeyEvent.KEYCODE_BACK)
        instrumentation.waitForIdleSync()
        Thread.sleep(400)
        assertFalse("Saving must still block dismissal", fixture.sheetDismissed)
        instrumentation.runOnMainSync {
            fixture.sheetMaxDrift = 0f
            fixture.sheetDismissAllowed = true
        }
        waitFor("Ready")
        Thread.sleep(600)
        assertTrue("Sheet moved or reopened when saving finished: ${fixture.sheetMaxDrift}px", fixture.sheetMaxDrift < 2f)
        instrumentation.sendKeyDownUpSync(android.view.KeyEvent.KEYCODE_BACK)
        instrumentation.waitForIdleSync()
        val deadline = System.currentTimeMillis() + 5_000
        while (!fixture.sheetDismissed && System.currentTimeMillis() < deadline) Thread.sleep(50)
        assertTrue("Dismissal must use the latest enabled value", fixture.sheetDismissed)
    }
    fun testRetiredExtrasAnnouncementLeavesMonkeyEditorAvailable() {
        launch("retired-extras")
        waitForVisible("Retired announcement loaded")
        waitForVisible("Your monkey")
        assertNull(find("Your monkey got new gear"))
        assertNull(find("Try on extras"))
        tap("Extras")
        waitForVisible("Mix up to three: one per spot.")
        tap("Headband")
        waitForVisible("Take off Headband")
        screenshot("extras-editor-without-announcement")
        tap("Save my monkey")
        waitFor("Accessories saved: headband.none.none")
    }

    fun testPhoneDiscoveryIntroVerificationRetryAndCompletion() {
        fun enter(field: String, value: String) {
            tap(field)
            instrumentation.waitForIdleSync()
            val now = android.os.SystemClock.uptimeMillis()
            instrumentation.sendKeySync(android.view.KeyEvent(now, now, android.view.KeyEvent.ACTION_DOWN, android.view.KeyEvent.KEYCODE_A, 0, android.view.KeyEvent.META_CTRL_ON))
            instrumentation.sendKeySync(android.view.KeyEvent(now, now, android.view.KeyEvent.ACTION_UP, android.view.KeyEvent.KEYCODE_A, 0, android.view.KeyEvent.META_CTRL_ON))
            instrumentation.sendKeyDownUpSync(android.view.KeyEvent.KEYCODE_DEL)
            instrumentation.sendStringSync(value)
            waitFor(value)
        }
        launch("phone-discovery")
        waitForVisible("Let your crew find you.")
        waitForVisible("Mobile number")
        assertNull(find("Find me by number"))
        screenshot("phone-discovery-intro")
        enter("Mobile number", "1234567")
        tap("Text me a code")
        waitForVisible("That doesn't look like a full mobile number.")
        enter("Mobile number", "+14155552671")
        tap("Text me a code")
        waitForVisible("Check your texts.")
        waitFor("Enter the 6-digit code sent to +1 ••• ••• 2671.")
        enter("Verification code", "000000")
        tap("Confirm my number")
        waitForVisible("That code didn't work. Try again.")
        screenshot("phone-discovery-code-error")
        tap("Use a different number")
        waitForVisible("Mobile number")
        assertNull(find("That code didn't work. Try again."))
        tap("Text me a code")
        waitForVisible("Verification code")
        enter("Verification code", "123456")
        tap("Confirm my number")
        waitFor("Number confirmed. Teammates can find you")
    }

    fun testPhoneDiscoveryLargeTextCanPostponeWithoutVerification() {
        // Dialog windows read the system configuration rather than the fixture's local density.
        val previous = instrumentation.targetContext.resources.configuration.fontScale
        fun setFontScale(scale: Float) {
            android.os.ParcelFileDescriptor.AutoCloseInputStream(instrumentation.uiAutomation.executeShellCommand("settings put system font_scale $scale")).use { it.readBytes() }
            val deadline = System.currentTimeMillis() + 20_000
            while (instrumentation.targetContext.resources.configuration.fontScale != scale && System.currentTimeMillis() < deadline) Thread.sleep(100)
            assertEquals(scale, instrumentation.targetContext.resources.configuration.fontScale)
        }
        try {
            setFontScale(1.5f)
            launch("phone-discovery", 1.5f)
            waitForVisible("Let your crew find you.")
            waitForVisible("Maybe later")
            screenshot("phone-discovery-large-text")
            tap("Maybe later")
            waitFor("Phone introduction postponed")
        } finally { setFontScale(previous) }
    }

    fun testCreateGoalFromEmptyAndPopulatedGoalsTab() {
        fun saveButton() = generateSequence(waitFor("Add goal")) { it.parent }
            .first { it.className == "android.widget.Button" || it.isClickable }
        fun enter(field: String, value: String) {
            waitForVisible(field)
            instrumentation.waitForIdleSync()
            instrumentation.sendStringSync(value)
            waitFor(value)
        }
        launch("goal-creation")
        tap("Add a goal")
        waitForVisible("Close")
        assertFalse(saveButton().isEnabled)
        enter("Goal", "Single leg finish")
        waitForVisible("Add goal")
        screenshot("goal-create-name")
        tap("Add a part")
        enter("Objective", "Finish on top")
        waitForVisible("Add goal")
        screenshot("goal-create-objective")
        tap("Note 1")
        enter("Note 1", "Keep the knee close")
        tap("Add goal")
        waitFor("Single leg finish")
        waitFor("1 part")
        waitFor("Keep the knee close")

        tap("Add a goal")
        enter("Goal", "Discard this draft")
        tap("Close")
        waitFor("Working on")
        assertNull(find("Discard this draft"))
        tap("Add a goal")
        assertFalse(saveButton().isEnabled)
        enter("Goal", "Guard recovery")
        tap("Add goal")
        waitFor("Guard recovery")
        waitFor("0 parts")
        waitFor("Single leg finish")
    }
    private fun discoverySwitch(expected: Boolean? = null): AccessibilityNodeInfo {
        fun search(node: AccessibilityNodeInfo?): AccessibilityNodeInfo? {
            if (node == null) return null
            if (node.isCheckable && node.isEnabled && node.contentDescription?.toString() == "Find me by number" &&
                (expected == null || node.isChecked == expected)) return node
            for (i in 0 until node.childCount) search(node.getChild(i))?.let { return it }
            return null
        }
        val deadline = System.currentTimeMillis() + 60_000
        while (System.currentTimeMillis() < deadline) {
            search(instrumentation.uiAutomation.rootInActiveWindow)?.let { return it }
            Thread.sleep(150)
        }
        throw AssertionError("Missing ready discovery switch (expected=$expected)")
    }
    private fun enterPhoneText(label: String, value: String) {
        fun fields(node: AccessibilityNodeInfo?): List<AccessibilityNodeInfo> {
            if (node == null) return emptyList()
            if (node.isEditable && node.isEnabled && node.isVisibleToUser) return listOf(node)
            return (0 until node.childCount).flatMap { fields(node.getChild(it)) }
        }
        waitFor(label)
        val deadline = System.currentTimeMillis() + 60_000
        var field: AccessibilityNodeInfo? = null
        while (field == null && System.currentTimeMillis() < deadline) {
            // OutlinedTextField exposes the label on its parent semantics node;
            // each phone-confirmation step has exactly one visible editable field.
            field = fields(instrumentation.uiAutomation.rootInActiveWindow).singleOrNull()
            if (field == null) Thread.sleep(150)
        }
        checkNotNull(field) { "Missing editable $label" }
        val args = android.os.Bundle().apply { putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, value) }
        assertTrue(field.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, args))
        instrumentation.waitForIdleSync()
    }
    fun testPhoneDiscoveryConfirmsThenShowsEnabledSwitchAndSupportsChangingNumber() {
        launch("phone-discovery-setting")
        waitFor("Teammates with your number can see you in suggestions. Your number stays private.")
        assertFalse(discoverySwitch().isChecked)
        assertNull(find("Cancel"))
        screenshot("phone-discovery-settings-off")
        assertTrue(discoverySwitch().performAction(AccessibilityNodeInfo.ACTION_CLICK))
        waitFor("Add your number")
        waitFor("Step 1 of 2")
        screenshot("phone-discovery-number-sheet")
        enterPhoneText("Mobile number", "+14155552671")
        tap("Send code")
        waitFor("Check your texts")
        waitFor("Step 2 of 2")
        enterPhoneText("Code", "000000")
        tap("Confirm my number")
        waitFor("Invalid code. Try again.")
        enterPhoneText("Code", "123456")
        screenshot("phone-discovery-code-sheet")
        tap("Confirm my number")
        waitFor("Number ending 2671")
        assertTrue(discoverySwitch().isChecked)
        assertNull(find("Check your texts"))
        screenshot("phone-discovery-settings-on")
        assertTrue(discoverySwitch().performAction(AccessibilityNodeInfo.ACTION_CLICK))
        instrumentation.waitForIdleSync()
        assertFalse(discoverySwitch(expected = false).isChecked)
        assertTrue(discoverySwitch().performAction(AccessibilityNodeInfo.ACTION_CLICK))
        assertTrue(discoverySwitch(expected = true).isChecked)
        tap("Change")
        waitFor("Add your number")
        tap("Cancel")
        waitFor("Number ending 2671")
        assertTrue(discoverySwitch().isChecked)
    }
    private fun withPhoneFontScale(scale: Float, action: () -> Unit) {
        val previous = instrumentation.targetContext.resources.configuration.fontScale
        fun apply(value: Float) {
            android.os.ParcelFileDescriptor.AutoCloseInputStream(
                instrumentation.uiAutomation.executeShellCommand("settings put system font_scale $value"),
            ).use { it.readBytes() }
            val deadline = System.currentTimeMillis() + 20_000
            while (instrumentation.targetContext.resources.configuration.fontScale != value && System.currentTimeMillis() < deadline) Thread.sleep(100)
            assertEquals(value, instrumentation.targetContext.resources.configuration.fontScale)
        }
        try { apply(scale); action() } finally { apply(previous) }
    }
    fun testPhoneDiscoveryCancelPrivacyAndDifferentNumberAtLargeText() = withPhoneFontScale(1.3f) {
        launch("phone-discovery-setting", 1.3f)
        waitFor("Find me by number")
        tap("About finding you by number")
        waitFor("Teammates who have your number can see you in their Activity suggestions. They see your name, gym and belt, never your number.")
        screenshot("phone-discovery-privacy-large-text")
        tap("Done")
        waitFor("Find me by number")
        assertTrue(discoverySwitch().performAction(AccessibilityNodeInfo.ACTION_CLICK))
        waitFor("Add your number")
        tap("Cancel")
        waitFor("Find me by number")
        assertFalse(discoverySwitch().isChecked)
        assertNull(find("Mobile number"))
        assertTrue(discoverySwitch().performAction(AccessibilityNodeInfo.ACTION_CLICK))
        waitFor("Add your number")
        enterPhoneText("Mobile number", "+14155552671")
        tap("Send code")
        waitFor("Check your texts")
        tap("Use a different number")
        waitFor("Add your number")
        assertNull(find("Confirm my number"))
        screenshot("phone-discovery-number-large-text")
    }
    fun testPhoneDiscoverySaveFailureKeepsConfirmationOpenAndSwitchOff() {
        launch("phone-discovery-save-error")
        waitFor("Find me by number")
        assertTrue(discoverySwitch().performAction(AccessibilityNodeInfo.ACTION_CLICK))
        waitFor("Add your number")
        enterPhoneText("Mobile number", "+14155552671")
        tap("Send code")
        waitFor("Check your texts")
        enterPhoneText("Code", "123456")
        tap("Confirm my number")
        waitFor("Couldn't save that. Try again.")
        waitFor("Check your texts")
        assertNull(find("Number ending 2671"))
        screenshot("phone-discovery-save-error")
    }
    fun testContactSuggestionsSurviveSignOutButNotAccountDeletion() = kotlinx.coroutines.runBlocking {
        val app = instrumentation.targetContext.applicationContext as MatMonkeyApplication
        val dao = app.database.dao()
        val uid = "runtime-contact-persistence"
        val other = "runtime-contact-other"
        try {
            dao.saveDraft(com.tienmai.matmonkey.data.Draft(uid, "contact-suggestions", "contacts", 1))
            dao.saveDraft(com.tienmai.matmonkey.data.Draft(uid, "participant-photo:s", "private draft", 1))
            dao.saveDraft(com.tienmai.matmonkey.data.Draft(other, "contact-suggestions", "other contacts", 1))
            dao.clearAccount(uid)
            assertEquals("contacts", dao.draft(uid, "contact-suggestions")?.json)
            assertNull(dao.draft(uid, "participant-photo:s"))
            assertEquals("other contacts", dao.draft(other, "contact-suggestions")?.json)
            dao.clearPrivateData(uid)
            assertNull(dao.draft(uid, "contact-suggestions"))
            assertEquals("other contacts", dao.draft(other, "contact-suggestions")?.json)
        } finally { dao.clearAccount(uid); dao.clearPrivateData(uid); dao.clearAccount(other); dao.clearPrivateData(other) }
    }
    fun testMemberMonkeyEditorPreviewsCancelsAndSaves() {
        launch("monkey-editor")
        tap("Edit my monkey")
        waitForVisible("How do you show up to class?")
        waitForVisible("Preview: Sam with your monkey after the name")
        waitForVisible("Save my monkey")
        assertNull(find("Step 3 of 4"))
        screenshot("member-monkey-mood")
        tap("Good rolls")
        tap("Cancel")
        waitFor("Saved tapped.sky-700.clean / none.shades.none")

        tap("Try on extras")
        waitForVisible("Take off Shades")
        tap("Headband")
        waitForVisible("Take off Headband")
        screenshot("member-monkey-extras")
        tap("Take off Shades")
        tap("Mood")
        tap("Good rolls")
        tap("Fur")
        tap("Smoke")
        tap("Haircut")
        tap("Fringe")
        tap("Save my monkey")
        waitFor("Saved grin.ink-500.fringe / headband.none.none")
        tap("Try on extras")
        tap("Clear all")
        waitFor("Mix up to three: one per spot.")
        tap("Save my monkey")
        waitFor("Saved grin.ink-500.fringe / bare")
    }

    fun testProfileSetupMatchesTheFourStepIOSFlow() {
        launch("profile-setup")
        waitFor("Step 1 of 4")
        waitFor("First, who's rolling?")
        waitFor("Name")
        waitFor("Home gym")
        waitFor("Phone number (optional)")
        waitFor("Optional for now. Confirm it by text if you want training partners to find you by number.")
        assertNull(find("Number confirmed"))
        assertNull(find("Meet your crew"))
        assertNull(find("A face your partners know."))
        assertNull(find("Stripes"))
        screenshot("profile-setup-details-ios-parity")
        tap("Next")
        waitFor("Step 2 of 4")
        waitFor("Meet your monkey.")
        screenshot("profile-setup-meet-ios-parity")
        tap("Build my monkey")
        waitFor("Step 3 of 4")
        waitFor("How do you show up to class?")
        waitFor("Looks like me")
        screenshot("profile-setup-builder-ios-parity")
        tap("Looks like me")
        waitFor("Step 4 of 4")
        waitFor("Looking sharp, Sam.")
        waitFor("Complete my profile")
        screenshot("profile-setup-reveal-ios-parity")
    }
    fun testActivityEmptyStateMatchesIOSMemoryInvitation() {
        launch("activity-empty")
        waitFor("Good memories\nstart on the mat.")
        waitFor("Plan a training with your people.\nShare the photo after the rolls.")
        waitFor("Plan a training session")
        waitFor("Add your mat people")
        assertNull(find("Your crew's story starts here"))
        Thread.sleep(1_300)
        screenshot("activity-empty-memory-animation")
    }
    fun testTrainingEmptyStateMatchesIOSPlanInvitation() {
        launch("training-empty")
        waitFor("Summon\nyour crew")
        waitFor("Pick a day. Bring your people.\nThe rounds will follow.")
        waitFor("Plan a training session")
        waitFor("Already trained? Log it")
        waitFor("Plan a training")
        assertNull(find("Make room for a roll"))
        assertNull(find("Pick a time, invite your partners, and get something on the calendar."))
        Thread.sleep(1_300)
        screenshot("training-empty-plan-animation")
    }
    fun testGoalsEmptyStateMatchesIOSGoalTapes() {
        launch("goals-empty")
        waitFor("What are you\nchasing?")
        waitFor("Name it. Bring it to the mat.")
        waitFor("Add a goal")
        assertNull(find("A little focus for your next roll"))
        Thread.sleep(1_100)
        screenshot("goals-empty-tapes-animation")
    }
    fun testStatsUsesProfileLayoutAndIOSSectionTabs() {
        launch("stats-design")
        waitFor("Stats")
        waitFor("Settings")
        waitFor("Test member")
        waitFor("@test_member")
        waitFor("Ralph Gracie Jiu Jitsu")
        waitFor("Progress")
        waitFor("Activity")
        waitFor("Gallery")
        waitFor("Your rhythm")
        assertNull(find("Make time for your people"))
        assertNull(find("Edit your profile"))
        assertNull(find("Mat Monkey"))
        screenshot("stats-ios-profile-layout")
    }
    fun testPrivateBadHabitReflectionMatchesIOSCompletionFlow() {
        launch("bad-habit-reflection")
        waitFor("Bad habits")
        waitFor("Session complete")
        waitFor("Evening rounds")
        waitFor("Only you · Optional")
        waitFor("Looking away")
        waitFor("Repeated it")
        waitFor("Corrected it")
        waitFor("Add a bad habit")
        waitFor("Skip habit tracking")
        tap("Repeated it")
        waitFor("Save & continue")
        screenshot("bad-habit-private-reflection")
        tap("Add a bad habit")
        waitForVisible("Habit you want to fix")
    }
    fun testBadHabitProgressIsChronologicalAndPrivate() {
        launch("bad-habit-progress")
        waitFor("Bad habits")
        waitFor("Looking away")
        waitFor("1 of 1 session tracked")
        waitFor("Repeated it")
        waitFor("Corrected it")
        assertNull(find("Not tracked"))
        screenshot("bad-habit-stats-progress")
        tap("Looking away")
        waitFor("Bad habit")
        waitFor("SESSION HISTORY")
        waitFor("Open mat")
        waitFor("Corrected it")
        waitFor("Delete bad habit")
    }
    fun testCompletedComposerOffersOptionalSharingExit() {
        launch("completed-sharing")
        tap("Past")
        tap("Evening rounds")
        tap("Share a memory")
        waitFor("Share a memory")
        waitFor("How was Evening rounds?")
        waitFor("Skip sharing")
        assertNull(find("Complete & Share"))
        waitFor("Take photo")
        waitFor("Upload")
        waitFor("Optional")
        waitFor("Share a moment with your crew")
        screenshot("completed-session-skip-sharing")
        tap("Post audience: Friends")
        waitFor("Everyone")
        instrumentation.sendKeyDownUpSync(android.view.KeyEvent.KEYCODE_BACK)
        val field = waitFor("Share a moment with your crew")
        var editable: AccessibilityNodeInfo? = field
        while (editable != null && !editable.isEditable) editable = editable.parent
        assertNotNull("Missing caption editor", editable)
        assertTrue(editable!!.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, android.os.Bundle().apply {
            putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, "Great rounds")
        }))
        waitFor("Skip")
        tap("Skip sharing")
        waitFor("Share a memory")
        assertNull(find("How was Evening rounds?"))
    }
    fun testCompletedCardKeepsCheckedInAndViewMemoryActionsTappable() {
        launch("completed-actions")
        tap("Past")
        waitFor("Post training proof from Evening rounds")
        assertTrainingActionsOnOneRow(shared = false, checked = false)
        tap("Check in on bad habits for Evening rounds")
        waitFor("New check-in")
        tap("Save test check-in")
        waitFor("Post training proof from Evening rounds")
        assertTrainingActionsOnOneRow(shared = false, checked = true)
        tap("Checked in for Evening rounds. Review or edit check-in")
        waitFor("Saved check-in")
        tap("Save test check-in")
        tap("Post training proof from Evening rounds")
        tap("Publish test memory")
        waitFor("Checked in for Evening rounds. Review or edit check-in")
        waitFor("View memory from Evening rounds")
        assertTrainingActionsOnOneRow(shared = true, checked = true)
        screenshot("completed-training-persistent-actions")
        tap("View memory from Evening rounds")
        waitFor("Published memory opened")
    }
    private fun assertTrainingActionsOnOneRow(shared: Boolean, checked: Boolean) {
        val proof = android.graphics.Rect().also {
            waitForVisible(if (shared) "View memory from Evening rounds" else "Post training proof from Evening rounds").getBoundsInScreen(it)
        }
        val checkIn = android.graphics.Rect().also {
            waitForVisible(if (checked) "Checked in for Evening rounds. Review or edit check-in" else "Check in on bad habits for Evening rounds").getBoundsInScreen(it)
        }
        assertTrue("Both actions need nonempty bounds", proof.width() > 0 && checkIn.width() > 0)
        assertTrue("Actions must share a row", kotlin.math.abs(proof.centerY() - checkIn.centerY()) <= 2)
        assertTrue("Actions must not overlap", proof.right <= checkIn.left)
    }
    fun testCompletedCardActionsStayOnOneRowAt320dpWithLargerText() {
        launch("completed-actions-narrow", 1.5f)
        tap("Past")
        assertTrainingActionsOnOneRow(shared = false, checked = false)
        tap("Post training proof from Evening rounds")
        tap("Publish test memory")
        assertTrainingActionsOnOneRow(shared = true, checked = false)
        tap("Check in on bad habits for Evening rounds")
        tap("Save test check-in")
        assertTrainingActionsOnOneRow(shared = true, checked = true)
        screenshot("completed-training-actions-one-row-320dp")
    }
    fun testPastCardOpensUpdatedMemoryComposerDirectly() {
        launch("completed-sharing")
        tap("Past")
        tap("Post training proof from Evening rounds")
        waitFor("How was Evening rounds?")
        waitFor("Add a photo or video")
        waitFor("Take photo")
        waitFor("Upload")
        waitFor("Skip sharing")
        assertNull(find("Save the post-training moments"))
        assertNull(find("Caption · What happened on the mat? @tag a partner"))
    }
    fun testSavedDateIsRevealedAndCannotBeDeselected() {
        launch("calendar")
        waitFor("Selected: 2028-02-29")
        tap("Tuesday, February 29, 2028")
        waitFor("Selected: 2028-02-29")
        tap("Monday, February 28, 2028")
        waitFor("Selected: 2028-02-28")
        screenshot("editing-calendar")
    }
    fun testOpenMatListShowsScheduleAndRoutesThroughDetails() {
        launch("waitlist")
        waitFor("Test academy"); waitFor("11:00 AM · Gi and no-gi"); waitFor("Every Saturday")
        assertNull(find("Coming soon"))
        screenshot("open-mat-list")
        tap("Test academy"); waitFor("Open mat details opened")
    }
    fun testOpenMatEmptyStateUsesIOSMapCardAndReviewCopy() {
        launch("open-mats-empty")
        waitFor("Add the first one near you")
        waitFor("Your gym runs one?")
        waitFor("Add it. We'll check it and put it on the map.")
        waitFor("Add")
        screenshot("open-mats-empty-ios-parity")
    }
    fun testOpenMatFormMatchesIOSStructureAndControls() {
        launch("open-mat-form")
        waitFor("Close")
        waitFor("Add an open mat")
        waitFor("Location")
        waitFor("Gym or venue")
        waitFor("In San Francisco. Once it's live, members whose home gym is in San Francisco can see it and join.")
        waitFor("When")
        waitFor("Weekly")
        waitFor("One-off")
        waitFor("Every Saturday")
        listOf("10:00 AM", "11:00 AM", "2:00 PM", "5:00 PM", "Other").forEach { waitFor(it) }
        waitFor("Style")
        listOf("Gi", "No-gi", "Both").forEach { waitFor(it) }
        waitFor("What's available")
        listOf("Showers", "Gi loan", "No-gi loan", "In-house sandals", "Nail clippers", "Towels", "Parking").forEach { waitFor(it) }
        waitFor("Description")
        waitFor("Open mat description")
        waitFor("We check every open mat before it goes on the map.")
        waitFor("Send for review")
        assertNull(find("City"))
        assertNull(find("Every week"))
        assertNull(find("At the gym"))
        tap("One-off")
        waitFor("Choose one day.")
        screenshot("open-mat-form-ios-parity")
    }
    @android.test.UiThreadTest
    fun testTimeWheelUsesInkOnWhiteInLightAndDarkHosts() {
        val context = instrumentation.targetContext
        for (theme in listOf(android.R.style.Theme_Material_Light, android.R.style.Theme_Material)) {
            val host = ContextThemeWrapper(context, theme)
            val picker = LayoutInflater.from(host).inflate(R.layout.session_time_wheel, null) as TimePicker
            picker.setIs24HourView(false)
            val wheels = picker.descendants.filterIsInstance<NumberPicker>().toList()
            assertTrue("Expected hour and minute wheels", wheels.size >= 2)
            val ink = context.getColor(R.color.mm_ink)
            wheels.forEach { assertEquals("Scrolling wheel labels", ink, it.textColor) }
            picker.descendants.filterIsInstance<TextView>().forEach { assertEquals("Selected time and separator", ink, it.currentTextColor) }
            assertFalse(picker.isForceDarkAllowed)
        }
    }

    fun testUpcomingPhotoReminderClearsWhenMediaArrives() {
        launch("session-photo-reminder", 1.3f)
        waitFor("Photos & videos")
        waitFor("None yet")
        waitForVisible("Post-roll photos land here.")
        screenshot("session-photo-reminder-large-text")
        tap("Add fixture photo")
        waitFor("1 item")
        assertNull(find("Post-roll photos land here."))
        tap("Add fixture photo")
        waitFor("2 items")
    }
    fun testCustomTimeOpensWheelAndCommitsOnlyOnUse() {
        launch("session-time-wheel", 1.2f)
        tap("Other")
        waitFor("Choose a time")
        waitFor("Use this time")
        assertNull(find("OK"))
        screenshot("training-custom-time-wheel")
        tap("Close")
        waitFor("Selected time: 10:00")
        tap("Other")
        tap("Use this time")
        waitFor("Selected time: 10:00")
        assertNull(find("Use this time"))
    }
    fun testQuickLogImmediatelyCreatesPersonalStamp() {
        launch("quick-log-stamp")
        assertNull(find("Quick training log"))
        tap("Log training")
        waitFor("Quick training log")
        tap("Training history ticket: Quick training log")
        waitFor("Opened private training log")
        screenshot("stats-quick-log-stamp")
    }
    fun testStatsAccountSheetShowsEditableProfileAndDismisses() {
        launch("account")
        tap("Settings")
        waitFor("Account")
        waitFor("Build my monkey")
        waitFor("Profile photo")
        waitFor("Username")
        assertNull(find("Edit profile & monkey"))
        screenshot("stats-account-sheet")
        tap("Close account")
        waitFor("Settings")
        assertNull(find("Close account"))
    }
    fun testComingUpTicketOpensFocusSheetAndSeparateSessionEditor() {
        launch("coming-up-focus")
        waitFor("Coming up")
        tap("Practice rounds")
        tap("Add a focus")
        waitForVisible("Save focus plan")
        tap("Close focus editor")
        tap("Edit session focus")
        waitFor("What are we working on?")
        tap("Close focus editor")
        tap("Edit session")
        waitFor("Edit training")
        waitFor("Save training")
    }

    fun testUpcomingSessionFocusCanCancelRetrySaveAndReopenInPlace() {
        launch("session-detail-focus")
        tap("Add a focus")
        waitFor("What are we working on?")
        tap("Guard retention")
        tap("Close focus editor")
        waitFor("Add a focus")
        assertNull(find("Guard retention"))
        tap("Add a focus")
        waitFor("Focus title")
        tap("Add focus")
        instrumentation.sendStringSync("Half guard escapes")
        waitFor("Half guard escapes")
        tap("Save focus plan")
        waitFor("Couldn't save the focus plan. Try again.")
        waitFor("Half guard escapes")
        tap("Save focus plan")
        waitFor("Session details")
        waitFor("0 of 1 focuses completed")
        waitFor("Half guard escapes")
        tap("Edit session focus")
        waitFor("Half guard escapes")
        waitForVisible("Save focus plan")
        assertNull(find("Save training"))
        screenshot("upcoming-session-focus-sheet")
        tap("Close focus editor")
        waitFor("Session details")
    }

    fun testSessionDeleteUsesTheIOSConfirmationSheet() {
        launch("session-delete-confirmation", 1.2f)
        waitFor("Delete Jiu-Jitsu training?")
        waitFor("This planned session comes off everyone's schedule. Other sessions in a repeat schedule stay saved.")
        waitFor("Delete session")
        waitFor("Keep it")
        assertNull(find("Keep session"))
        val density = instrumentation.targetContext.resources.displayMetrics.density
        val sheet = android.graphics.Rect().also { waitFor("Delete Jiu-Jitsu training? confirmation").getBoundsInScreen(it) }
        val window = android.graphics.Rect().also { instrumentation.uiAutomation.rootInActiveWindow.getBoundsInScreen(it) }
        val destructive = android.graphics.Rect().also { waitFor("Delete session").getBoundsInScreen(it) }
        val safe = android.graphics.Rect().also { waitFor("Keep it").getBoundsInScreen(it) }
        assertTrue("Confirmation must be anchored in the lower half like iOS", sheet.top >= window.centerY())
        assertTrue("Confirmation must retain the mobile sheet gutters", sheet.width() >= window.width() - (48 * density).toInt())
        assertTrue("The destructive choice must precede the safe choice", destructive.bottom <= safe.top)
        screenshot("session-delete-confirmation-ios-parity")
        tap("Keep it")
        waitFor("Session kept")
        assertNull(find("Delete session"))
    }
    fun testCenteredModalUsesTheIOSPaperAndWidth() {
        launch("review-sent-modal", 1.2f)
        waitFor("Sent for review")
        waitFor("It usually takes less than 2 hours to approve. You'll get a notification once it's published.")
        waitFor("Close")
        waitFor("Done")
        val density = instrumentation.targetContext.resources.displayMetrics.density
        val dialog = android.graphics.Rect().also { waitFor("Sent for review dialog").getBoundsInScreen(it) }
        val window = android.graphics.Rect().also { instrumentation.uiAutomation.rootInActiveWindow.getBoundsInScreen(it) }
        assertTrue("Centered modals must keep the iOS 340dp maximum width", dialog.width() <= (340 * density).toInt())
        assertTrue("Centered modals must stay clear of screen edges", dialog.left > window.left && dialog.right < window.right)
        assertTrue("Centered modals must be vertically centered", dialog.centerY() in (window.height() * 35 / 100)..(window.height() * 65 / 100))
        screenshot("review-sent-modal-ios-parity")
        tap("Done")
        waitFor("Review confirmation closed")
    }
    fun testPlannerDescriptionUsesWhiteSurfaceAndRetainsMultilineText() {
        launch("training-planner")
        waitForVisible("Plan a training")
        waitForVisible("Create session")
        reveal("Session description")
        val field = waitForVisible("Session description")
        val bounds = android.graphics.Rect().also(field::getBoundsInScreen)
        val shot = checkNotNull(instrumentation.uiAutomation.takeScreenshot())
        try {
            assertEquals("The description uses the white iOS input surface", android.graphics.Color.WHITE,
                shot.getPixel(bounds.right - bounds.width() / 5, bounds.centerY()))
        } finally { shot.recycle() }
        screenshot("training-planner-description")
        val note = "Bring a gi.\nWork on entries."
        val args = android.os.Bundle().apply { putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, note) }
        assertTrue(field.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, args))
        waitFor(note)
        reveal("Who can join")
        tap("Anyone with link")
        waitFor("Friends can see this upcoming plan in Activity and join. Others can join using your invitation link.")
        screenshot("training-planner-invitations")
    }

    fun testTrainingFocusUsesOneCompactChecklistInsteadOfBreakItDownFields() {
        launch("training-focus")
        waitFor("What are we working on?")
        waitFor("Focus title")
        waitFor("Add a description")
        waitFor("Add focus")
        assertNull(find("Break it down…"))
        assertNull(find("+ Add detail"))
        screenshot("training-focus-ios-parity")
        tap("Focus options")
        waitFor("Add a detail")
        waitFor("Remove focus")
        screenshot("training-focus-menu-ios-parity")
    }
    fun testRepeatRowSwitchesWeeklyFortnightlyAndOff() {
        launch("repeat")
        tap("Repeat"); tap("Every week"); waitFor("Interval: 1")
        tap("Repeat"); tap("Every 2 weeks"); waitFor("Interval: 2")
        screenshot("repeat-row")
        tap("Repeat"); tap("Doesn't repeat"); waitFor("Interval: 0")
        assertNull(find("Add an end date (optional)"))
    }
    fun testQuickLogDaysToggleInCurrentAndOlderWeeks() {
        launch("quick-log")
        waitFor("Tap to track a day. Tap again to untrack.")
        val today = java.time.LocalDate.now()
        fun toggleDay(day: java.time.LocalDate) {
            val label = day.format(java.time.format.DateTimeFormatter.ofPattern("EEEE, MMMM d"))
            tap("$label, not tracked"); waitFor("Private logs: 1")
            waitFor("$label, tracked")
            waitFor("Track a bad habit")
            assertNull(find("Remove one quick log from ${day.format(java.time.format.DateTimeFormatter.ofPattern("MMMM d"))}"))
            tap("$label, tracked"); waitFor("Private logs: 0")
            waitFor("$label, not tracked")
            assertNull(find("Track a bad habit"))
            tap("$label, not tracked"); waitFor("Private logs: 1")
            tap("Undo"); waitFor("Private logs: 0")
        }
        toggleDay(today)
        tap("Previous week"); waitFor("Last week")
        toggleDay(com.tienmai.matmonkey.model.CalendarWindow.monday(today).minusWeeks(1))
        screenshot("older-week-toggle")
        tap("Today"); waitFor("This week")
    }
    fun testTechniqueLoggerMatchesIOSHierarchyAndImmediateCounters() {
        launch("technique-sheet")
        waitFor("What landed on Sunday?")
        waitFor("Subs, sweeps, passes. Optional, and it saves as you tap.")
        waitFor("One fewer Heel hook")
        waitFor("One more Heel hook")
        waitFor("Add technique")
        val done = waitForVisible("Done")
        val doneBounds = android.graphics.Rect().also { done.getBoundsInScreen(it) }
        val windowBounds = android.graphics.Rect().also { instrumentation.uiAutomation.rootInActiveWindow.getBoundsInScreen(it) }
        assertTrue("Done must be visible when the technique sheet opens", done.isVisibleToUser)
        assertTrue("Done must not be clipped below the window", doneBounds.bottom <= windowBounds.bottom)
        assertNull(find("Remove Heel hook"))
        tap("One more Heel hook"); tap("One more Heel hook")
        waitFor("Heel hook, 2 reps")
        waitFor("Saved to Stats")
        screenshot("technique-sheet-ios-parity")
        tap("Edit")
        waitFor("Remove Heel hook")
        assertNull(find("One more Heel hook"))
    }
    fun testEmptyProfileStillShowsStampCalendarAtLargeText() {
        launch("empty-calendar", 1.3f)
        waitFor(java.time.YearMonth.now().format(java.time.format.DateTimeFormatter.ofPattern("MMMM")))
        val calendarBounds = android.graphics.Rect().also { waitFor("Training activity calendar").getBoundsInScreen(it) }
        val commentaryBounds = android.graphics.Rect().also { waitFor("Training calendar commentary").getBoundsInScreen(it) }
        val minimumGap = (12 * instrumentation.targetContext.resources.displayMetrics.density).toInt()
        assertTrue(
            "Monkey commentary must clear the calendar card by at least 12dp",
            commentaryBounds.top >= calendarBounds.bottom + minimumGap,
        )
        screenshot("empty-stamp-calendar")
    }
    fun testProfileQuickLogUsesIOSSpacingAndTicketAtLargeText() {
        launch("quick-log-stamp", 1.3f)
        tap("Log training")
        waitFor("Quick training log")
        val calendar = android.graphics.Rect().also { waitFor("Training activity calendar").getBoundsInScreen(it) }
        val commentary = android.graphics.Rect().also { waitFor("Training calendar commentary").getBoundsInScreen(it) }
        val heading = android.graphics.Rect().also { waitFor("Selected training day heading").getBoundsInScreen(it) }
        val ticket = android.graphics.Rect().also { waitFor("Training history ticket: Quick training log").getBoundsInScreen(it) }
        val density = instrumentation.targetContext.resources.displayMetrics.density
        assertTrue("Five-week calendar must keep the compact iOS height", calendar.height() <= (380 * density).toInt())
        assertTrue("Selected-day heading must clear the monkey commentary", heading.top >= commentary.bottom + (16 * density).toInt())
        assertTrue("Training ticket must clear the selected-day heading", ticket.top >= heading.bottom + (8 * density).toInt())
        assertTrue("Quick training ticket must not contain phantom empty-field spacing", ticket.height() <= (120 * density).toInt())
        assertNull(find("Activity"))
        assertNull(find("View training log"))
        screenshot("profile-quick-log-ios-parity")
    }
    fun testTrainingPartnerProfileMatchesIOSHierarchyAtLargeText() {
        launch("friend-profile", 1.3f)
        waitFor("More options")
        waitFor("Tien Mai")
        waitFor("@tien · Ralph Gracie Jiu Jitsu")
        waitFor("Blue belt · 0 stripes")
        waitFor("No streak yet")
        waitFor("0 sessions together")
        waitFor("2 training partners")
        waitFor("Following")
        waitFor("Invite to train")
        waitFor("No sessions yet with you or your training partners.")
        waitFor("You see the sessions Tien trained in with you or your training partners.")
        assertNull(find("Training partner"))
        screenshot("training-partner-profile-ios-parity")
        tap("Gallery")
        waitFor("No photos yet from sessions with you or your training partners.")
    }
    fun testStampIntroductionOpensCalendarAtLargeText() {
        launch("stamps", 1.5f)
        waitForVisible("Track your training with a quick stamp everyday")
        assertNull(find("Your monkey. Every mat memory."))
        assertNull(find("Your training memories now wear your monkey. Browse each month in Stats → Activity, and tap a stamp to revisit that day's sessions."))
        waitForVisible("See my stamps")
        waitForVisible("Maybe later")
        screenshot("stamp-introduction")
        fun scroll(node: AccessibilityNodeInfo?): Boolean {
            if (node == null) return false
            if (node.isScrollable && node.performAction(AccessibilityNodeInfo.ACTION_SCROLL_FORWARD)) return true
            return (0 until node.childCount).any { scroll(node.getChild(it)) }
        }
        scroll(instrumentation.uiAutomation.rootInActiveWindow)
        instrumentation.waitForIdleSync()
        waitForVisible("See my stamps")
        waitForVisible("Maybe later")
        screenshot("stamp-introduction-actions")
        tap("See my stamps")
        waitFor("Stats Activity opened")
    }
    fun testStampOnboardingCanBeDismissedAtLargeText() {
        launch("stamps-onboarding", 1.5f)
        waitForVisible("Your training story")
        waitForVisible("Track your training with a quick stamp everyday")
        waitForVisible("See my stamps")
        waitForVisible("Maybe later")
        tap("Maybe later")
        waitFor("Stamp introduction dismissed")
    }
    fun testOnboardingHabitExampleCanBeCorrectedOrLeftUntracked() {
        launch("habit-onboarding")
        tap("Try a check-in")
        tap("Planned session")
        waitFor("Gi fundamentals")
        tap("Corrected it")
        tap("See my example")
        waitFor("5 of 6 sessions tracked")
        tap("Previous step")
        tap("Quick log")
        waitFor("This week")
        tap("Corrected it")
        tap("See my example")
        waitFor("4 of 6 sessions tracked")
        tap("Continue to stamps")
        waitFor("Stamp introduction")
    }

    fun testWidgetIntroductionProgressesToVisualAndroidStepsAtLargeText() {
        launch("widget-prompt", 1.3f)
        waitFor("The Your rhythm widget, with a Log training button")
        waitFor("Log training in one tap")
        assertNull(find("Step 1. Press and hold. An empty area on your home screen."))
        screenshot("widget-introduction")
        tap("Show me how")
        waitFor("Add Your rhythm")
        waitFor("Step 1. Press and hold. An empty area on your home screen.")
        waitFor("Step 2. Open Widgets. Then choose Mat Monkey.")
        waitFor("Step 3. Add Your rhythm. Place it where you want.")
        waitFor("Supported lock screens can add Mat Monkey too.")
        screenshot("widget-setup-steps-large-text")
    }
    fun testSuggestionFollowKeepsFollowingState() {
        launch("suggestions")
        tap("Follow Test partner")
        waitFor("Following Test partner")
        screenshot("follow-suggestion")
        tap("Following Test partner")
        waitFor("Follow Test partner")
    }
    fun testSuggestionCardUsesTheCompactIOSRail() {
        launch("suggestions-card")
        waitFor("Train with people you know")
        waitFor("Teammates at Ralph Gracie Jiu Jitsu you don't follow yet.")
        waitFor("At Ralph Gracie Jiu Jitsu")
        waitFor("Blue belt")
        waitFor("Follow tien")
        assertNull(find("A familiar face makes a good training partner."))
        assertNull(find("Trains at Ralph Gracie Jiu Jitsu"))
        val density = instrumentation.targetContext.resources.displayMetrics.density
        val card = android.graphics.Rect().also { waitFor("Follow suggestions card").getBoundsInScreen(it) }
        val tile = android.graphics.Rect().also { waitFor("Follow suggestion tien").getBoundsInScreen(it) }
        assertTrue("Suggestion card must stay compact", card.height() <= (400 * density).toInt())
        assertTrue("Suggestion tile must keep the iOS 148dp width", tile.width() in (140 * density).toInt()..(156 * density).toInt())
        screenshot("follow-suggestions-ios-parity")
    }
    fun testSessionTicketUsesTheIOSTearOffHierarchy() {
        launch("session-ticket")
        waitFor("Saturday open mat")
        waitFor("Ralph Gracie Jiu Jitsu")
        waitFor("You host")
        assertNull(find("Open training"))
        screenshot("session-ticket-ios-parity")
    }
    fun testRhythmIsReadOnly() {
        launch("rhythm")
        waitFor("Your rhythm")
        waitForVisible("Since Aug 10")
        for (label in listOf("Aug", "Sep", "Oct", "Nov", "M", "W", "F", "S", "Trained", "No entry")) {
            waitForVisible(label)
        }
        // December starts mid-week. That column is still headed by its November Monday.
        assertNull(find("Dec"))
        waitFor("Your rhythm, last 17 weeks, 28 trained days. Monday to Sunday, oldest week first. Coral means trained; paper means no entry; outlines are future days.")
        assertNull(find("Log training on this day"))
        assertNull(find("Remove"))
        screenshot("read-only-rhythm")
    }
    fun testPhotoAuthorAndCommentAreAboveThePhotograph() {
        launch("photo", 1.3f)
        val author = waitFor("Test photo author")
        val comment = waitFor("Great rounds together")
        val photo = waitFor("Test photograph")
        val a = android.graphics.Rect(); val c = android.graphics.Rect(); val p = android.graphics.Rect()
        author.getBoundsInScreen(a); comment.getBoundsInScreen(c); photo.getBoundsInScreen(p)
        assertTrue(a.bottom <= c.top); assertTrue(c.bottom <= p.top)
        screenshot("photo-discussion-order")
    }
    fun testVideoThumbnailDecodesARealClip() {
        val file = File(instrumentation.targetContext.cacheDir, "thumbnail-test.mp4")
        try {
            instrumentation.context.assets.open("goal-video.mp4").use { input -> file.outputStream().use { input.copyTo(it) } }
            launch("video", videoPath = file.absolutePath)
            waitFor("Video preview")
            screenshot("goal-video-thumbnail")
        } finally { file.delete() }
    }
    fun testUpcomingCarouselOffersAccessibleNextSession() {
        launch("upcoming")
        waitFor("Training 1")
        screenshot("upcoming-carousel")
        // Inject a real drag inside the rendered ticket using screen bounds, independent of density.
        val bounds = android.graphics.Rect()
        waitFor("Training 1").getBoundsInScreen(bounds)
        val screen = android.graphics.Rect()
        instrumentation.uiAutomation.rootInActiveWindow.getBoundsInScreen(screen)
        val startX = screen.right - 60f
        val endX = screen.left + 60f
        val y = bounds.centerY().toFloat()
        val down = android.os.SystemClock.uptimeMillis()
        fun event(action: Int, x: Float) {
            val input = android.view.MotionEvent.obtain(down, android.os.SystemClock.uptimeMillis(), action, x, y, 0)
            input.source = android.view.InputDevice.SOURCE_TOUCHSCREEN
            try { instrumentation.sendPointerSync(input) } finally { input.recycle() }
        }
        event(android.view.MotionEvent.ACTION_DOWN, startX)
        for (step in 1..20) { Thread.sleep(40); event(android.view.MotionEvent.ACTION_MOVE, startX + (endX - startX) * step / 20) }
        event(android.view.MotionEvent.ACTION_UP, endX)
        val deadline = android.os.SystemClock.uptimeMillis() + 60_000
        var position: Int? = null
        while (position == null && android.os.SystemClock.uptimeMillis() < deadline) {
            position = (2..3).firstOrNull { find("Session $it of 3") != null }
            if (position == null) Thread.sleep(150)
        }
        assertNotNull("The pager should announce its new position after a swipe", position)
        waitFor("Training $position")
        screenshot("upcoming-after-swipe")
    }
    private fun swipeVertical(forward: Boolean) {
        val display = instrumentation.targetContext.resources.displayMetrics
        val x = display.widthPixels / 2
        val high = display.heightPixels * 35 / 100
        val low = display.heightPixels * 80 / 100
        instrumentation.uiAutomation.executeShellCommand("input swipe $x ${if (forward) low else high} $x ${if (forward) high else low} 350").close()
        Thread.sleep(500)
    }
    private fun reveal(label: String) {
        repeat(6) { if (find(label)?.isVisibleToUser == true) return; swipeVertical(true) }
        waitFor(label)
    }
    fun testProfileMonthPagingAndLargeText() {
        launch("profile", 1.3f)
        val month = java.time.YearMonth.now()
        fun title(value: java.time.YearMonth) = value.format(java.time.format.DateTimeFormatter.ofPattern(if (value.year == month.year) "MMMM" else "MMMM yyyy"))
        waitFor(title(month))
        screenshot("profile-calendar-large-text")
        tap("Previous month")
        waitFor(title(month.minusMonths(1)))
        screenshot("profile-calendar-previous-month")
        reveal("Earlier memory")
        repeat(3) { swipeVertical(false) }
        tap("Next month")
        waitFor(title(month))
        reveal("Calendar memory")
    }
    fun testOversizedGoalVideoIsCompressedWithoutTruncation() = kotlinx.coroutines.runBlocking {
        val context = instrumentation.targetContext
        val source = File(context.cacheDir, "oversized-goal-test.mp4")
        val owner = "runtime-video-fixture"
        var output: File? = null
        try {
            instrumentation.context.assets.open("goal-video.mp4").use { input -> source.outputStream().use { input.copyTo(it) } }
            java.io.RandomAccessFile(source, "rw").use { it.setLength(51L * 1024 * 1024) }
            output = com.tienmai.matmonkey.data.GoalVideoPreparation.prepare(context, android.net.Uri.fromFile(source), owner) {}
            assertTrue(output.length() in 1..com.tienmai.matmonkey.model.SessionMedia.maxVideoBytes)
            assertEquals(51L * 1024 * 1024, source.length())
            val extractor = android.media.MediaExtractor()
            try {
                extractor.setDataSource(output.absolutePath)
                val track = (0 until extractor.trackCount).first { extractor.getTrackFormat(it).getString("mime")?.startsWith("video/") == true }
                extractor.selectTrack(track)
                var frames = 0
                while (extractor.sampleTime >= 0) { frames++; if (!extractor.advance()) break }
                assertTrue("Expected at most 30 fps across the full two-second clip, got $frames frames", frames in 58..62)
            } finally { extractor.release() }
            val reader = android.media.MediaMetadataRetriever()
            try {
                reader.setDataSource(output.absolutePath)
                assertTrue(kotlin.math.abs(reader.extractMetadata(android.media.MediaMetadataRetriever.METADATA_KEY_DURATION)!!.toLong() - 2000L) <= 100)
            } finally { reader.release() }
        } finally {
            source.delete(); output?.delete()
            File(context.noBackupFilesDir, "photos/$owner").deleteRecursively()
        }
    }
    override fun runTest() {
        try { super.runTest() } catch (error: Throwable) { runCatching { screenshot("failed-$name") }; throw error }
    }
    override fun tearDown() { activity?.let { instrumentation.runOnMainSync { it.finish() } }; super.tearDown() }
}
