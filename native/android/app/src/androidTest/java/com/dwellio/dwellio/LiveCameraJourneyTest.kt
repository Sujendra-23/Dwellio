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

class LiveCameraJourneyTest {
    @get:Rule val rule = createEmptyComposeRule()

    @Test
    fun liveCameraStartsWithoutPhotoAndDiscardLeavesNoProject() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val context = instrumentation.targetContext
        check(context.packageName.endsWith(".dev"))
        File(context.filesDir, "dwellio").deleteRecursively()
        context.getSharedPreferences("live-camera", 0).edit().clear().commit()
        val repo = Repository(context)
        repo.save(
            LocalState(
                theme = InstrumentationRegistry.getArguments().getString("theme") ?: "light",
            ),
        )
        fun capture(name: String) {
            val folder =
                InstrumentationRegistry.getArguments().getString("additionalTestOutputDir")
                    ?: return
            rule.waitForIdle()
            instrumentation.uiAutomation.waitForIdle(500, 5000)
            FileOutputStream(File(folder, name)).use {
                instrumentation.uiAutomation
                    .takeScreenshot()
                    .compress(android.graphics.Bitmap.CompressFormat.PNG, 100, it)
            }
        }
        ActivityScenario.launch<MainActivity>(Intent(context, MainActivity::class.java)).use {
            rule.onNodeWithTag("liveCamera").assertExists()
            rule.onNodeWithTag("createAccount").assertDoesNotExist()
            capture("live-camera-home.png")
            rule.onNodeWithTag("liveCamera").performClick()
            rule.onNodeWithText("Scan your room").assertExists()
            rule.onNodeWithText("Open live camera").assertExists()
            assertTrue(repo.load().projects.isEmpty())
            capture("live-camera-first-use.png")
            rule.onNodeWithContentDescription("Close live camera").performClick()
            rule.onNodeWithTag("liveCamera").assertExists()
            assertTrue(repo.load().projects.isEmpty())
        }
    }
}
