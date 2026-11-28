package com.dwellio.dwellio

import androidx.compose.material3.MaterialTheme
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.test.platform.app.InstrumentationRegistry
import java.io.File
import java.io.FileOutputStream
import org.junit.*
import org.junit.Assert.*

class FriendlySetupTest {
    @get:Rule val rule = createComposeRule()

    @Test
    fun collapsedRoomOptionsRetainEditsWithoutRequiringExtraInformation() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        check(context.packageName.endsWith(".dev"))
        val initial =
            RoomSpec(
                name = "Reading room",
                country = "IN",
                budget = 12000.0,
                notes = "Keep the bookcase",
            )
        var saved: RoomSpec? = null
        rule.setContent {
            MaterialTheme { RoomForm(initial, Repository(context), {}, {}, {}) { saved = it } }
        }
        rule.onNodeWithText("Width (cm)").assertExists()
        rule.onNodeWithText("Room name").assertDoesNotExist()
        rule.onNodeWithText("Budget (INR)").assertDoesNotExist()
        InstrumentationRegistry.getArguments().getString("additionalTestOutputDir")?.let { folder ->
            rule.waitForIdle()
            InstrumentationRegistry.getInstrumentation().uiAutomation.waitForIdle(500, 5000)
            FileOutputStream(File(folder, "simple-room-size.png")).use {
                InstrumentationRegistry.getInstrumentation()
                    .uiAutomation
                    .takeScreenshot()
                    .compress(android.graphics.Bitmap.CompressFormat.PNG, 100, it)
            }
        }
        rule.onNodeWithTag("roomMoreOptions").performClick()
        rule.onNodeWithText("Budget (INR)").performScrollTo().performTextReplacement("25000")
        rule.onNodeWithTag("roomMoreOptions").performScrollTo().performClick()
        rule.onNodeWithText("Budget (INR)").assertDoesNotExist()
        rule.onNodeWithText("Save room").performClick()
        rule.runOnIdle {
            assertNotNull(saved)
            assertEquals(25000.0, saved!!.budget, 0.0)
            assertEquals(initial.name, saved!!.name)
            assertEquals(initial.notes, saved!!.notes)
            assertEquals(initial.width, saved!!.width, 0.0)
            assertEquals(initial.length, saved!!.length, 0.0)
            assertEquals(initial.height, saved!!.height, 0.0)
        }
    }
}
