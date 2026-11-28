package com.dwellio.dwellio

import android.app.Activity
import android.content.Intent
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createEmptyComposeRule
import androidx.test.core.app.ActivityScenario
import androidx.test.espresso.intent.Intents
import androidx.test.espresso.intent.matcher.IntentMatchers.*
import androidx.test.platform.app.InstrumentationRegistry
import org.hamcrest.CoreMatchers.allOf
import org.junit.*

class ShoppingTest {
    @get:Rule val rule = createEmptyComposeRule()

    @Test
    fun tappingProductOpensExactSellerListing() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        check(context.packageName.endsWith(".dev"))
        Repository(context).save(LocalState(country = "IN"))
        Intents.init()
        try {
            Intents.intending(hasAction(Intent.ACTION_VIEW))
                .respondWith(
                    android.app.Instrumentation.ActivityResult(Activity.RESULT_CANCELED, null),
                )
            ActivityScenario.launch<MainActivity>(Intent(context, MainActivity::class.java)).use {
                rule.onNodeWithText("Discover").performClick()
                rule.onNodeWithText("LACK Coffee table").performScrollTo().performClick()
                val expected =
                    "https://www.ikea.com/in/en/p/lack-coffee-table-black-brown-20352987/"
                rule.waitUntil(5000) {
                    Intents.getIntents().any {
                        it.action == Intent.ACTION_VIEW && it.dataString == expected
                    }
                }
                Intents.intended(allOf(hasAction(Intent.ACTION_VIEW), hasData(expected)))
                rule
                    .onNodeWithText("Recorded price. Confirm today's price at checkout.")
                    .assertExists()
            }
        } finally {
            Intents.release()
        }
    }
}
