package com.dwellio.dwellio

import java.net.URI
import java.util.Locale
import kotlinx.serialization.*
import kotlinx.serialization.json.*

val deliveryCountries = Locale.getISOCountries().toList().sortedBy { countryName(it) }

fun countryName(code: String): String =
    Locale("", code).getDisplayCountry(Locale.ENGLISH).ifBlank { code }

fun validEmail(value: String): Boolean =
    value.length in 3..254 && Regex("^[^\\s@]+@[^\\s@]+\\.[^\\s@]+$").matches(value)

fun validatePassword(value: String) {
    require(value.length in 8..128) { "Use a password of 8 to 128 characters." }
}

@Serializable
data class AccountConfig(val url: String = "", val publishableKey: String = "") {
    val configured
        get() = url.isNotBlank() && publishableKey.isNotBlank()

    fun validated(allowLocalTesting: Boolean = false): AccountConfig {
        val u = URI(url)
        require(
            u.host != null &&
                u.userInfo == null &&
                u.rawQuery == null &&
                u.rawFragment == null &&
                (u.path.isNullOrEmpty() || u.path == "/") &&
                (u.scheme == "https" ||
                    allowLocalTesting && u.scheme == "http" && u.host == "127.0.0.1"),
        ) {
            "Account service is not configured correctly."
        }
        val anon = runCatching {
            codec
                .parseToJsonElement(
                    String(java.util.Base64.getUrlDecoder().decode(publishableKey.split('.')[1])),
                )
                .jsonObject["role"]
                ?.jsonPrimitive
                ?.content == "anon"
        }
            .getOrDefault(false)
        require(
            publishableKey.length <= 4096 &&
                (publishableKey.startsWith("sb_publishable_") ||
                    anon ||
                    allowLocalTesting && publishableKey == "test-public-key"),
        ) {
            "Use a Supabase publishable key, never a secret or service-role key."
        }
        return copy(url = url.trimEnd('/'))
    }
}

@Serializable
data class DeliveryProfile(
    val id: String,
    @SerialName("display_name") val displayName: String,
    val country: String = "IN",
    @SerialName("address_line1") val addressLine1: String = "",
    @SerialName("address_line2") val addressLine2: String = "",
    val city: String = "",
    val region: String = "",
    @SerialName("postal_code") val postalCode: String = "",
) {
    fun cleaned() =
        copy(
            displayName = displayName.trim(),
            country = country.uppercase(Locale.ROOT),
            addressLine1 = addressLine1.trim(),
            addressLine2 = addressLine2.trim(),
            city = city.trim(),
            region = region.trim(),
            postalCode = postalCode.trim().uppercase(Locale.ROOT),
        )

    fun validate() {
        require(validId(id) && displayName.length in 1..80 && country in deliveryCountries) {
            "Enter your name and country."
        }
        require(
            addressLine1.length in 3..160 &&
                addressLine2.length <= 160 &&
                city.length in 1..100 &&
                region.length <= 100 &&
                postalCode.length <= 20,
        ) {
            "Enter a street address and city within the field limits."
        }
        require(
            listOf(displayName, addressLine1, addressLine2, city, region, postalCode).none { v ->
                v.any { it.isISOControl() }
            },
        ) {
            "Remove line breaks or control characters from your address."
        }
        require(Regex("^[A-Z0-9 -]*$").matches(postalCode)) { "Check your postal code." }
        require(country != "IN" || Regex("^[1-9][0-9]{5}$").matches(postalCode)) {
            "Enter a 6-digit Indian PIN code."
        }
        require(country != "US" || Regex("^[0-9]{5}(-[0-9]{4})?$").matches(postalCode)) {
            "Enter a 5-digit ZIP code or ZIP+4."
        }
    }

    val summary
        get() =
            listOf(city, region, postalCode, countryName(country))
                .filter { it.isNotBlank() }
                .joinToString(", ")
}

@Serializable
data class AccountSession(
    val userId: String,
    val email: String,
    val displayName: String,
    val accessToken: String,
    val refreshToken: String,
    val expiresAt: Long,
    val profile: DeliveryProfile? = null,
    val issuer: String = "",
) {
    fun validate() {
        require(
            validId(userId) &&
                validEmail(email) &&
                accessToken.length in 1..10000 &&
                refreshToken.length in 1..10000 &&
                expiresAt > 0,
        )
        profile?.let {
            require(it.id == userId)
            it.validate()
        }
    }
}

data class AccountState(
    val session: AccountSession? = null,
    val busy: Boolean = false,
    val profileLoaded: Boolean = false,
    val message: String? = null,
    val error: String? = null,
) {
    val profile
        get() = session?.profile
}

@Serializable
data class ProductRecommendation(
    val productId: String,
    val reason: String,
    val deliveryStatus: String = "unconfirmed",
)

@Serializable
data class RecommendationResult(
    val country: String,
    val postalCode: String,
    val items: List<ProductRecommendation>,
)

fun defaultRoomSpec(country: String, profile: DeliveryProfile?): RoomSpec {
    val selected = profile?.country?.takeIf { it in listOf("IN", "US") } ?: country
    return RoomSpec(
        country = selected,
        postal = profile?.takeIf { it.country == selected }?.postalCode.orEmpty(),
        budget = if (selected == "IN") 50000.0 else 1500.0,
    )
}

fun countryRecommendations(catalog: List<Product>, country: String) =
    catalog
        .filter { it.country == country }
        .map { ProductRecommendation(it.id, "Country catalog · delivery unconfirmed") }
