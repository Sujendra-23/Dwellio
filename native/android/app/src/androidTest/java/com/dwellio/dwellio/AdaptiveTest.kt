package com.dwellio.dwellio

import android.content.Intent
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createEmptyComposeRule
import androidx.test.core.app.ActivityScenario
import androidx.test.platform.app.InstrumentationRegistry
import java.io.File
import java.io.FileOutputStream
import org.junit.*

class AdaptiveTest {
    @get:Rule val rule = createEmptyComposeRule()

    fun capture(name: String) {
        val folder = InstrumentationRegistry.getArguments().getString("additionalTestOutputDir")!!
        rule.waitForIdle()
        val automation = InstrumentationRegistry.getInstrumentation().uiAutomation
        automation.waitForIdle(350, 3000)
        FileOutputStream(File(folder, name)).use {
            automation
                .takeScreenshot()
                .compress(android.graphics.Bitmap.CompressFormat.PNG, 100, it)
        }
    }

    @Test
    fun nativeScreensAdaptToDevice() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        check(context.packageName.endsWith(".dev"))
        val repo = Repository(context)
        val p = Project.create(demoSpec.copy(name = "Reading room"), demoItems)
        repo.save(
            LocalState(
                projects = listOf(p),
                theme = InstrumentationRegistry.getArguments().getString("theme") ?: "dark",
            ),
        )
        ActivityScenario.launch<MainActivity>(Intent(context, MainActivity::class.java)).use {
            rule.onNodeWithText("Enter room size").assertExists()
            capture("native-dark-home.png")
            rule.onNodeWithText("Discover").performClick()
            rule.onNodeWithText("LACK Coffee table").assertExists()
            capture("native-dark-catalog.png")
            rule.onNodeWithText("Settings").performClick()
            capture("native-dark-settings.png")
            rule.onNodeWithText("Rooms", useUnmergedTree = true).performClick()
            rule.onNodeWithText("Reading room").performScrollTo().performClick()
            capture("native-dark-editor.png")
            rule.onNodeWithTag("arCamera").performScrollTo().performClick()
            capture("native-dark-ar-intro.png")
            rule.onNodeWithContentDescription("Close live camera").performClick()
            rule.onNodeWithTag("liveConversation").performScrollTo().performClick()
            capture("native-dark-live-intro.png")
            rule.onNodeWithContentDescription("Close").performClick()
        }
    }
}
