package com.dwellio.dwellio

import android.content.Context
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.test.platform.app.InstrumentationRegistry
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.CopyOnWriteArrayList
import kotlinx.coroutines.*
import kotlinx.serialization.json.*
import okhttp3.mockwebserver.*
import org.junit.*
import org.junit.Assert.*

class AccountJourneyTest {
    @get:Rule val rule = createComposeRule()
    private val user = "11111111-1111-4111-8111-111111111111"
    private val requests = CopyOnWriteArrayList<Pair<String, String>>()
    private lateinit var context: Context
    private lateinit var server: MockWebServer
    private var profile: JsonObject? = null
    private var store: AccountStore? = null

    private fun session(refresh: String = "test-refresh") =
        """{"access_token":"test-access","refresh_token":"$refresh","expires_in":3600,"user":{"id":"$user","email":"resident@example.com","user_metadata":{"display_name":"Test resident"}}}"""

    @Before
    fun setup() {
        context = InstrumentationRegistry.getInstrumentation().targetContext
        check(context.packageName.endsWith(".dev"))
        File(context.filesDir, "dwellio").mkdirs()
        AccountVault(context).clear()
        server = MockWebServer()
        server.dispatcher =
            object : Dispatcher() {
                override fun dispatch(request: RecordedRequest): MockResponse {
                    val path = request.path.orEmpty()
                    val body = request.body.readUtf8()
                    requests += path to body
                    if (
                        !path.startsWith("/api/recommendations?") &&
                            request.getHeader("apikey") != "test-public-key"
                    )
                        return MockResponse().setResponseCode(401).setBody("{}")
                    return when {
                        path == "/auth/v1/signup" ->
                            MockResponse().setBody("""{"user":{"id":"$user"}}""")
                        path == "/auth/v1/verify" ->
                            if (body.contains("123456")) MockResponse().setBody(session())
                            else
                                MockResponse()
                                    .setResponseCode(403)
                                    .setBody("""{"error_code":"otp_expired"}""")
                        path.startsWith("/auth/v1/token?") ->
                            MockResponse().setBody(session("rotated-refresh"))
                        path.startsWith("/rest/v1/delivery_profiles") -> {
                            if (request.getHeader("Authorization") != "Bearer test-access")
                                return MockResponse().setResponseCode(401).setBody("{}")
                            if (request.method == "POST")
                                profile = codec.parseToJsonElement(body).jsonObject
                            MockResponse().setBody(profile?.let { "[$it]" } ?: "[]")
                        }
                        path.startsWith("/api/recommendations?") -> {
                            val country = request.requestUrl!!.queryParameter("country").orEmpty()
                            val postal = request.requestUrl!!.queryParameter("postal").orEmpty()
                            val catalog =
                                codec.decodeFromString<List<Product>>(
                                    context.assets.open("catalog.json").bufferedReader().use {
                                        it.readText()
                                    },
                                )
                            val rows =
                                catalog
                                    .filter { it.country == country }
                                    .asReversed()
                                    .map {
                                        ProductRecommendation(
                                            it.id,
                                            "Delivery area: $postal",
                                            "postcode_match",
                                        )
                                    }
                            MockResponse()
                                .setBody(
                                    codec.encodeToString(
                                        RecommendationResult.serializer(),
                                        RecommendationResult(country, postal, rows),
                                    ),
                                )
                        }
                        path == "/functions/v1/delete-account" ->
                            if (body.contains("correct-password"))
                                MockResponse().setBody("""{"deleted":true}""")
                            else MockResponse().setResponseCode(401).setBody("{}")
                        else -> MockResponse().setBody("{}")
                    }
                }
            }
        server.start()
    }

    private fun createStore(): AccountStore {
        val s =
            AccountStore(
                context,
                AccountConfig("http://127.0.0.1:${server.port}", "test-public-key"),
                true,
            )
        store = s
        return s
    }

    private fun action(s: AccountStore, block: suspend AccountStore.() -> Unit) {
        rule.runOnIdle { s.run(block) }
        rule.waitUntil(10000) { !s.state.value.busy }
        assertNull(s.state.value.error)
    }

    @After
    fun cleanup() {
        store?.close()
        AccountVault(context).clear()
        server.shutdown()
    }

    private fun capture(name: String) {
        rule.waitForIdle()
        val automation = InstrumentationRegistry.getInstrumentation().uiAutomation
        automation.waitForIdle(350, 3000)
        val folder =
            InstrumentationRegistry.getArguments().getString("additionalTestOutputDir")
                ?: context.getExternalFilesDir(null)!!.path
        FileOutputStream(File(folder, name)).use {
            automation
                .takeScreenshot()
                .compress(android.graphics.Bitmap.CompressFormat.PNG, 100, it)
        }
    }

    @Test
    fun signupVerificationAddressAndLogoutUseSecureLocalSession() {
        val s = createStore()
        rule.setContent { MaterialTheme { AccountScreen(s, "Create account") {} } }
        capture("account-signup.png")
        rule.onNodeWithTag("accountName").assertDoesNotExist()
        rule.onNodeWithTag("accountEmail").performTextInput("resident@example.com")
        rule.onNodeWithTag("accountPassword").performTextInput("correct-password")
        rule.onNodeWithTag("submitAccount").performScrollTo().performClick()
        rule.waitUntil(5000) {
            rule.onAllNodesWithText("Check your inbox").fetchSemanticsNodes().isNotEmpty()
        }
        assertNull(s.state.value.session)
        rule.onNodeWithTag("accountCode").performScrollTo().performTextInput("123456")
        rule.onNodeWithTag("submitAccount").performScrollTo().performClick()
        rule.waitUntil(5000) { s.state.value.profileLoaded && !s.state.value.busy }
        rule.onNodeWithTag("addressLine1").assertDoesNotExist()
        capture("account-no-address.png")
        rule.onNodeWithTag("addAddress").assertExists().performClick()
        capture("account-address-form.png")
        rule.onNodeWithTag("addressLine1").performScrollTo().performTextInput("12 Example Street")
        rule.onNodeWithTag("addressCity").performScrollTo().performTextInput("Bengaluru")
        rule.onNodeWithTag("addressRegion").performScrollTo().performTextInput("Karnataka")
        rule.onNodeWithTag("addressPostal").performScrollTo().performTextInput("560001")
        rule.onNodeWithTag("saveAddress").performScrollTo().performClick()
        rule.waitUntil(5000) {
            s.state.value.profile?.postalCode == "560001" && !s.state.value.busy
        }
        capture("account-saved-profile.png")
        assertEquals("560001", AccountVault(context).load()?.profile?.postalCode)
        val encrypted =
            File(context.filesDir, "dwellio/account.secure").readBytes().toString(Charsets.UTF_8)
        listOf("test-access", "correct-password", "12 Example Street", "resident@example.com")
            .forEach { assertFalse(encrypted.contains(it)) }
        val p = Project.create(RoomSpec())
        val export = Repository(context).export(p).readText()
        assertFalse(export.contains("test-access"))
        assertFalse(export.contains("12 Example Street"))
        rule.onNodeWithText("Log out").performScrollTo().performClick()
        rule.onAllNodesWithText("Log out").onLast().performClick()
        rule.waitUntil(5000) { s.state.value.session == null && !s.state.value.busy }
        assertNull(AccountVault(context).load())
        assertTrue(requests.any { it.first == "/auth/v1/logout?scope=local" })
        assertTrue(requests.first { it.first == "/auth/v1/signup" }.second.contains("display_name"))
        assertFalse(
            requests.first { it.first == "/auth/v1/signup" }.second.contains("address_line1"),
        )
    }

    @Test
    fun expiredSessionRefreshesAndDeletionNeedsPassword() {
        val original =
            AccountSession(
                user,
                "resident@example.com",
                "Test resident",
                "old-access",
                "old-refresh",
                1,
                issuer = "http://127.0.0.1:${server.port}",
            )
        AccountVault(context).save(original)
        val s = createStore()
        rule.setContent { MaterialTheme { AccountScreen(s) {} } }
        rule.waitUntil(5000) { s.state.value.profileLoaded && !s.state.value.busy }
        assertTrue(requests.any { it.first.contains("grant_type=refresh_token") })
        assertEquals("rotated-refresh", AccountVault(context).load()?.refreshToken)
        rule.runOnIdle { s.run({ deleteAccount("wrong-password") }) }
        rule.waitUntil(5000) { !s.state.value.busy }
        assertNotNull(s.state.value.error)
        assertNotNull(s.state.value.session)
        action(s) { deleteAccount("correct-password") }
        assertNull(s.state.value.session)
        assertNull(AccountVault(context).load())
    }

    @Test
    fun recoveryUsesEmailCodeAndKeepsPasswordsOutOfSession() {
        val s = createStore()
        rule.setContent { MaterialTheme { AccountScreen(s) {} } }
        action(s) { resend("resident@example.com", true) }
        action(s) { resetPassword("resident@example.com", "123456", "a-new-password") }
        assertNotNull(s.state.value.session)
        assertTrue(requests.any { it.first == "/auth/v1/recover" })
        assertTrue(
            requests.any { it.first == "/auth/v1/user" && it.second.contains("a-new-password") },
        )
        assertFalse(
            codec
                .encodeToString(AccountSession.serializer(), AccountVault(context).load()!!)
                .contains("a-new-password"),
        )
    }

    @Test
    fun savedCountryAndPostcodeUpdateDiscoverAndCoverageOrder() {
        val s = createStore()
        val catalog =
            codec.decodeFromString<List<Product>>(
                context.assets.open("catalog.json").bufferedReader().use { it.readText() },
            )
        rule.setContent {
            val state by s.state.collectAsState()
            MaterialTheme {
                CatalogScreen(
                    catalog,
                    "IN",
                    false,
                    {},
                    state.profile,
                    ServiceSettings("http://127.0.0.1:${server.port}"),
                ) {}
            }
        }
        action(s) { login("resident@example.com", "correct-password") }
        action(s) {
            saveProfile(
                DeliveryProfile(
                    user,
                    "Test resident",
                    "US",
                    "12 Example Street",
                    "",
                    "Los Angeles",
                    "CA",
                    "90210",
                ),
            )
        }
        rule.waitUntil(5000) {
            requests.any { it.first.contains("/api/recommendations?country=US&postal=90210") }
        }
        rule.onNodeWithText("For Los Angeles, United States").assertExists()
        rule.waitUntil(5000) {
            rule.onAllNodesWithText("Delivery area: 90210").fetchSemanticsNodes().isNotEmpty()
        }
        rule.onNodeWithText(catalog.last { it.country == "US" }.name).assertIsDisplayed()
        action(s) {
            saveProfile(
                DeliveryProfile(
                    user,
                    "Test resident",
                    "CA",
                    "12 Example Street",
                    "",
                    "Vancouver",
                    "BC",
                    "V5K 0A1",
                ),
            )
        }
        rule.waitUntil(5000) {
            rule.onAllNodesWithText("For Vancouver, Canada").fetchSemanticsNodes().isNotEmpty()
        }
        rule
            .onNodeWithText(
                "Your address is saved. Our catalog currently covers India and the United States.",
            )
            .assertExists()
        rule.onNodeWithText(catalog.last { it.country == "US" }.name).assertDoesNotExist()
    }
}
