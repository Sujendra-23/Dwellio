package com.dwellio.dwellio

import android.content.Intent
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createEmptyComposeRule
import androidx.test.core.app.ActivityScenario
import androidx.test.platform.app.InstrumentationRegistry
import java.io.File
import java.util.concurrent.CopyOnWriteArrayList
import kotlinx.serialization.json.*
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.*
import org.junit.Assert.*

class SpatialVoiceJourneyTest {
    @get:Rule val rule = createEmptyComposeRule()

    @Test
    fun liveTextStreamsReviewsAppliesAndReopensLocalHistory() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        check(context.packageName.endsWith(".dev"))
        File(context.filesDir, "dwellio").deleteRecursively()
        val server = MockWebServer()
        val received = CopyOnWriteArrayList<JsonObject>()
        server.enqueue(
            MockResponse()
                .withWebSocketUpgrade(
                    object : WebSocketListener() {
                        override fun onClosing(webSocket: WebSocket, code: Int, reason: String) {
                            webSocket.close(code, reason)
                        }

                        var version = ""

                        override fun onMessage(webSocket: WebSocket, text: String) {
                            val e = codec.parseToJsonElement(text).jsonObject
                            received += e
                            when (e["type"]?.jsonPrimitive?.content) {
                                "dwellio.start" -> {
                                    version =
                                        e["version"]!!.jsonObject["id"]!!.jsonPrimitive.content
                                    webSocket.send("""{"type":"dwellio.ready"}""")
                                }
                                "dwellio.text" -> {
                                    webSocket.send(
                                        """{"type":"dwellio.user_transcript","id":"msg_1","text":"నా బడ్జెట్ మార్చండి"}""",
                                    )
                                    webSocket.send(
                                        """{"type":"dwellio.assistant_delta","id":"reply_1","delta":"Please review."}""",
                                    )
                                    webSocket.send(
                                        """{"type":"dwellio.proposal","proposal":{"id":"call_budget","baseVersionId":"$version","action":"set_budget","budget":25000}}""",
                                    )
                                    webSocket.send(
                                        """{"type":"dwellio.assistant_done","id":"reply_1","text":"Please review."}""",
                                    )
                                }
                            }
                        }
                    },
                ),
        )
        server.start()
        val repo = Repository(context)
        val item =
            SceneItem(
                name = "Measured chair",
                category = "chair",
                country = "IN",
                width = 600.0,
                depth = 600.0,
                height = 800.0,
            )
        val p = Project.create(RoomSpec(name = "Voice test", budget = 50000.0), listOf(item))
        repo.save(
            LocalState(
                projects = listOf(p),
                service =
                    ServiceSettings(
                        "http://127.0.0.1:${server.port}",
                        "test-private-access-code-32-characters",
                        true,
                    ),
            ),
        )
        val scenario =
            ActivityScenario.launch<MainActivity>(Intent(context, MainActivity::class.java))
        try {
            rule.onNodeWithText("Voice test").performClick()
            rule.onNodeWithTag("liveConversation").performScrollTo().performClick()
            rule.onNodeWithText("Text only").performClick()
            rule.waitUntil(10000) {
                rule.onAllNodesWithText("Message").fetchSemanticsNodes().isNotEmpty()
            }
            rule.onNodeWithText("Message").performTextInput("నా బడ్జెట్ మార్చండి")
            rule.onNodeWithContentDescription("Send message").performClick()
            rule.waitUntil(10000) {
                rule.onAllNodesWithText("Apply").fetchSemanticsNodes().isNotEmpty()
            }
            assertEquals(
                50000.0,
                Repository(context).load().projects.single().current.spec.budget,
                0.0,
            )
            rule.onNodeWithText("Apply").performScrollTo().performClick()
            rule.waitUntil(5000) {
                Repository(context).load().projects.single().current.spec.budget == 25000.0
            }
            assertEquals(2, Repository(context).load().projects.single().versions.size)
            rule.onNodeWithText("End").performClick()
            rule.onNodeWithContentDescription("Saved conversations").performClick()
            rule.onNodeWithText("Open").performClick()
            rule.onNodeWithText("You: నా బడ్జెట్ మార్చండి").assertExists()
            assertEquals(
                "నా బడ్జెట్ మార్చండి",
                Repository(context)
                    .load()
                    .projects
                    .single()
                    .conversations
                    .single()
                    .turns
                    .first()
                    .text,
            )
            assertTrue(
                received.any {
                    it["type"]?.jsonPrimitive?.content == "dwellio.start" &&
                        it["voice"]?.jsonPrimitive?.boolean == false
                },
            )
            assertFalse(received.any { it["type"]?.jsonPrimitive?.content == "dwellio.audio" })
        } finally {
            scenario.close()
            server.shutdown()
        }
    }

    @Test
    fun arAndLiveScreensAreReachableWithoutServiceAndReturnToLocalRoom() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        check(context.packageName.endsWith(".dev"))
        File(context.filesDir, "dwellio").deleteRecursively()
        val p = Project.create(RoomSpec(name = "Local fallback"))
        Repository(context).save(LocalState(projects = listOf(p)))
        val scenario =
            ActivityScenario.launch<MainActivity>(Intent(context, MainActivity::class.java))
        try {
            rule.onNodeWithText("Local fallback").performClick()
            rule.onNodeWithTag("arCamera").performScrollTo().performClick()
            rule
                .onNodeWithText("Add a piece with verified dimensions before using AR.")
                .assertExists()
            rule.onNodeWithText("Use Plan and 3D").performClick()
            rule.onNodeWithTag("liveConversation").performScrollTo().performClick()
            rule.onNodeWithText("Connect the optional AI processor").assertExists()
            rule.onNodeWithText("Text only").performClick()
            rule
                .onNodeWithText("Enable your optional AI processor in Settings first.")
                .assertExists()
            rule.onNodeWithContentDescription("Close").performClick()
            rule.onNodeWithContentDescription("Version history").assertExists()
        } finally {
            scenario.close()
        }
    }

    @Test
    fun arRuntimeSupportCheckOffersInstallOrFallbackWithoutBlankScreen() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        context.getSharedPreferences("live-camera", 0).edit().clear().commit()
        check(context.packageName.endsWith(".dev"))
        val hasARService = runCatching {
            context.packageManager.getPackageInfo("com.google.ar.core", 0)
        }
            .isSuccess
        Assume.assumeFalse(
            "This fallback check targets devices without the optional AR service",
            hasARService,
        )
        File(context.filesDir, "dwellio").deleteRecursively()
        val item =
            SceneItem(
                name = "Measured chair",
                category = "chair",
                country = "IN",
                width = 600.0,
                depth = 600.0,
                height = 800.0,
            )
        Repository(context)
            .save(
                LocalState(
                    projects =
                        listOf(Project.create(RoomSpec(name = "AR support check"), listOf(item))),
                ),
            )
        ActivityScenario.launch<MainActivity>(Intent(context, MainActivity::class.java)).use {
            rule.onNodeWithText("AR support check").performClick()
            rule.onNodeWithTag("arCamera").performScrollTo().performClick()
            rule.onNodeWithText("Continue to AR camera").performScrollTo().performClick()
            rule.waitUntil(12000) {
                rule
                    .onAllNodesWithText("Install / update AR service")
                    .fetchSemanticsNodes()
                    .isNotEmpty() ||
                    rule
                        .onAllNodesWithText(
                            "AR tracking isn't available on this device. Use the interactive 3D view instead.",
                        )
                        .fetchSemanticsNodes()
                        .isNotEmpty() ||
                    rule
                        .onAllNodesWithText(
                            "The AR camera could not start. Check camera permission and Google Play Services for AR, then retry.",
                        )
                        .fetchSemanticsNodes()
                        .isNotEmpty()
            }
            rule.onNodeWithText("Use Plan and 3D").performScrollTo().performClick()
            rule.onNodeWithContentDescription("Version history").assertExists()
        }
    }
}
