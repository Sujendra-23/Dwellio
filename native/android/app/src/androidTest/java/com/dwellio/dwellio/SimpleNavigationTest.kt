package com.dwellio.dwellio

import android.content.Intent
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createEmptyComposeRule
import androidx.test.core.app.ActivityScenario
import androidx.test.platform.app.InstrumentationRegistry
import java.io.File
import java.io.FileOutputStream
import org.junit.*
import org.junit.Assert.*

class SimpleNavigationTest {
    @get:Rule val rule = createEmptyComposeRule()

    private val instrumentation
        get() = InstrumentationRegistry.getInstrumentation()

    private val context
        get() = instrumentation.targetContext

    private fun reset() {
        check(context.packageName.endsWith(".dev"))
        File(context.filesDir, "dwellio").deleteRecursively()
        Repository(context)
            .save(
                LocalState(
                    country = "IN",
                    theme = InstrumentationRegistry.getArguments().getString("theme") ?: "light",
                ),
            )
    }

    private fun capture(name: String) {
        val folder =
            InstrumentationRegistry.getArguments().getString("additionalTestOutputDir") ?: return
        rule.waitForIdle()
        instrumentation.uiAutomation.waitForIdle(500, 5000)
        FileOutputStream(File(folder, name)).use {
            instrumentation.uiAutomation
                .takeScreenshot()
                .compress(android.graphics.Bitmap.CompressFormat.PNG, 100, it)
        }
    }

    @Test
    fun sampleRoomStartsWithoutFormsAndReopensOffline() {
        reset()
        ActivityScenario.launch<MainActivity>(Intent(context, MainActivity::class.java)).use {
            rule.onNodeWithTag("liveCamera").assertExists()
            capture("home.png")
            rule.onNodeWithTag("trySample").performScrollTo().performClick()
            rule.onNodeWithTag("room-editor").assertExists()
            val sample = Repository(context).load().projects.single()
            assertEquals("Sample room", sample.current.spec.name)
            assertEquals(5, sample.current.items.size)
            assertEquals("IN", sample.current.spec.country)
        }
        ActivityScenario.launch<MainActivity>(Intent(context, MainActivity::class.java)).use {
            capture("saved-rooms.png")
            rule.onNodeWithTag("roomsGrid").performScrollToNode(hasText("Sample room"))
            rule.onNodeWithText("Sample room").performClick()
            rule.onNodeWithTag("room-editor").assertExists()
        }
    }

    @Test
    fun emptySearchCanRecoverToBrowseFurniture() {
        reset()
        ActivityScenario.launch<MainActivity>(Intent(context, MainActivity::class.java)).use {
            rule.onNodeWithText("Discover").performClick()
            capture("discover.png")
            rule.onNodeWithText("Search furniture").performTextInput("no-such-furniture-421")
            rule.onNodeWithTag("catalogGrid").performScrollToNode(hasText("Clear filters"))
            rule.onNodeWithText("Clear filters").performClick()
            rule.onNodeWithTag("catalogGrid").performScrollToNode(hasText("LACK Coffee table"))
            rule.onNodeWithText("LACK Coffee table").assertExists()
            rule.onAllNodesWithText("View price").onFirst().assertExists()
        }
    }
}
