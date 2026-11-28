package com.dwellio.dwellio

import android.content.Intent
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createEmptyComposeRule
import androidx.test.core.app.ActivityScenario
import androidx.test.platform.app.InstrumentationRegistry
import java.io.File
import java.io.FileOutputStream
import org.junit.*

class NativeJourneyTest {
    @get:Rule val rule = createEmptyComposeRule()

    @Test
    fun createPlanUndoAndReopenOffline() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        check(context.packageName.endsWith(".dev"))
        File(context.filesDir, "dwellio").deleteRecursively()
        var scenario =
            ActivityScenario.launch<MainActivity>(Intent(context, MainActivity::class.java))
        rule.onNodeWithText("Discover").performClick()
        rule.onNodeWithText("India").performClick()
        rule.waitUntil(5000) { Repository(context).load().country == "IN" }
        rule.onNodeWithText("Rooms", useUnmergedTree = true).performClick()
        rule.onNodeWithText("Enter room size").performClick()
        rule.onNodeWithText("Save room").performClick()
        rule.onNodeWithText("Suggest layout").performScrollTo().performClick()
        rule.waitForIdle()
        rule.onNodeWithText("Plan", useUnmergedTree = true).performClick()
        rule.onNodeWithContentDescription("Undo").performScrollTo().performClick()
        rule.onNodeWithContentDescription("Redo").performScrollTo().performClick()
        rule.onNodeWithContentDescription("Version history").performClick()
        rule.onNodeWithText("Original brief").assertExists()
        rule.onNodeWithText("Done").performClick()
        val out =
            File(
                InstrumentationRegistry.getArguments().getString("additionalTestOutputDir")
                    ?: context.getExternalFilesDir(null)!!.path,
                "native-editor.png",
            )
        FileOutputStream(out).use {
            rule
                .onRoot()
                .captureToImage()
                .asAndroidBitmap()
                .compress(android.graphics.Bitmap.CompressFormat.PNG, 100, it)
        }
        scenario.close()
        scenario = ActivityScenario.launch(Intent(context, MainActivity::class.java))
        rule.onNodeWithTag("roomsGrid").performScrollToNode(hasText("My room"))
        rule.onNodeWithText("My room").assertExists().performClick()
        rule.onRoot().printToLog("DwellioTest")
        FileOutputStream(
                File(
                    InstrumentationRegistry.getArguments().getString("additionalTestOutputDir")
                        ?: context.getExternalFilesDir(null)!!.path,
                    "native-reopened.png",
                ),
            )
            .use {
                rule
                    .onRoot()
                    .captureToImage()
                    .asAndroidBitmap()
                    .compress(android.graphics.Bitmap.CompressFormat.PNG, 100, it)
            }
        rule.onNodeWithTag("room-editor").performScrollToNode(hasText("Suggest layout"))
        rule.onNodeWithText("Suggest layout").assertExists()
        scenario.close()
    }
}
