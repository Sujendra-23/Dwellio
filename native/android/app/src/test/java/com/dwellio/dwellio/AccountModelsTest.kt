package com.dwellio.dwellio

import org.junit.Assert.*
import org.junit.Test

class AccountModelsTest {
    private fun profile(country: String = "IN", postal: String = "560001") =
        DeliveryProfile(
            uid(),
            "Test resident",
            country,
            "12 Example Street",
            "",
            "Bengaluru",
            "Karnataka",
            postal,
        )

    @Test
    fun validatesRegionalPostalCodesAndInternationalAddresses() {
        profile().validate()
        profile("US", "90210-1234").validate()
        profile("GB", "SW1A 1AA").validate()
        profile("HK", "").validate()
        assertTrue(runCatching { profile("IN", "000000").validate() }.isFailure)
        assertTrue(runCatching { profile("US", "560001").validate() }.isFailure)
        assertTrue(runCatching { profile("ZZ", "123").validate() }.isFailure)
        assertTrue(runCatching { profile().copy(addressLine1 = "line\nnext").validate() }.isFailure)
    }

    @Test
    fun cleanedProfileRetainsUnicodeAndDoesNotMixCountries() {
        val p =
            profile()
                .copy(displayName = "  సుజేంద్ర  ", country = "in", postalCode = " 560001 ")
                .cleaned()
        p.validate()
        assertEquals("సుజేంద్ర", p.displayName)
        assertEquals("560001", p.postalCode)
        val room = defaultRoomSpec("US", p)
        assertEquals("IN", room.country)
        assertEquals("560001", room.postal)
        assertEquals("US", defaultRoomSpec("US", profile("CA", "V5K 0A1")).country)
        assertEquals("", defaultRoomSpec("US", profile("CA", "V5K 0A1")).postal)
    }

    @Test
    fun refusesSecretKeysAndNonHttpsAuthConfig() {
        assertTrue(
            runCatching {
                AccountConfig("https://example.supabase.co", "sb_secret_private").validated()
            }
                .isFailure,
        )
        assertTrue(
            runCatching { AccountConfig("http://example.com", "sb_publishable_public").validated() }
                .isFailure,
        )
        assertTrue(
            runCatching {
                AccountConfig("https://user:pass@example.com", "sb_publishable_public").validated()
            }
                .isFailure,
        )
        AccountConfig("https://example.supabase.co", "sb_publishable_public").validated()
    }

    @Test
    fun emailPasswordAndProfileSerialization() {
        assertTrue(validEmail("resident@example.com"))
        assertFalse(validEmail("invalid"))
        assertTrue(runCatching { validatePassword("short") }.isFailure)
        validatePassword("long unique password")
        val p = profile()
        assertEquals(
            p,
            codec.decodeFromString<DeliveryProfile>(
                codec.encodeToString(DeliveryProfile.serializer(), p),
            ),
        )
        assertTrue(codec.encodeToString(DeliveryProfile.serializer(), p).contains("address_line1"))
    }
}
