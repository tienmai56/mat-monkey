package com.tienmai.matmonkey

import android.app.Activity
import android.content.Intent
import android.graphics.Bitmap
import android.test.InstrumentationTestCase
import android.view.accessibility.AccessibilityNodeInfo
import java.io.File

@Suppress("DEPRECATION")
class ParityRuntimeTests : InstrumentationTestCase() {
    private var activity: Activity? = null
    private fun launch(fixture: String, fontScale: Float = 1f) {
        val intent = Intent(instrumentation.targetContext, ParityFixtureActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            .putExtra("fixture", fixture).putExtra("fontScale", fontScale)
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
        val directory = (additional?.let { File(it, "screenshots") }
            ?: File(instrumentation.targetContext.getExternalFilesDir(null), "parity-screenshots")).apply { mkdirs() }
        File(directory, "$name.png").outputStream().use { image.compress(Bitmap.CompressFormat.PNG, 100, it) }
        image.recycle()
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
    fun testWaitlistConfirmationCollapsesOnLaterVisit() {
        launch("waitlist")
        tap("Notify me when it's live")
        waitFor("You're on the list")
        screenshot("waitlist-confirmation")
        tap("End visit")
        waitFor("Free open mats are coming soon. You're on the list.")
        val settled = android.os.SystemClock.uptimeMillis() + 60_000
        while (find("You're on the list") != null && android.os.SystemClock.uptimeMillis() < settled) Thread.sleep(150)
        assertNull(find("You're on the list"))
        assertNull(find("Notify me when it's live"))
        screenshot("waitlist-later-visit")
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
