package com.dwellio.dwellio

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.AtomicFile
import java.io.File
import java.security.KeyStore
import java.util.concurrent.TimeUnit
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.serialization.json.*
import okhttp3.*
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.RequestBody.Companion.toRequestBody

/** Session and address are encrypted separately from rooms and never enter project exports. */
class AccountVault(context: Context) {
    private val file = AtomicFile(File(context.filesDir, "dwellio/account.secure"))

    private fun key(): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (store.getKey("dwellio.account.v1", null) as? SecretKey)?.let {
            return it
        }
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
            .apply {
                init(
                    KeyGenParameterSpec.Builder(
                            "dwellio.account.v1",
                            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
                        )
                        .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                        .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                        .build(),
                )
            }
            .generateKey()
    }

    fun load(): AccountSession? {
        if (!file.baseFile.exists()) return null
        val bytes = file.readFully()
        require(bytes.size in 29..65536)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, bytes.copyOfRange(0, 12)))
        return codec
            .decodeFromString<AccountSession>(
                String(cipher.doFinal(bytes.copyOfRange(12, bytes.size)), Charsets.UTF_8),
            )
            .also { it.validate() }
    }

    fun save(session: AccountSession) {
        session.validate()
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key())
        val bytes =
            cipher.iv +
                cipher.doFinal(
                    codec
                        .encodeToString(AccountSession.serializer(), session)
                        .toByteArray(Charsets.UTF_8),
                )
        val stream = file.startWrite()
        try {
            stream.write(bytes)
            file.finishWrite(stream)
        } catch (e: Exception) {
            file.failWrite(stream)
            throw e
        }
    }

    fun clear() {
        file.delete()
    }
}

class AccountApiException(val status: Int, message: String) : Exception(message)

class AccountApi(config: AccountConfig, allowLocalTesting: Boolean = false) {
    val config = config.validated(allowLocalTesting)

    private val client =
        OkHttpClient.Builder()
            .connectTimeout(12, TimeUnit.SECONDS)
            .readTimeout(20, TimeUnit.SECONDS)
            .followRedirects(false)
            .retryOnConnectionFailure(false)
            .build()

    fun request(
        path: String,
        method: String = "GET",
        body: JsonElement? = null,
        token: String? = null,
        prefer: String? = null,
    ): JsonElement {
        val builder =
            Request.Builder()
                .url(config.url + path)
                .header("apikey", config.publishableKey)
                .header("Accept", "application/json")
                .header("Cache-Control", "no-store")
        token?.let { builder.header("Authorization", "Bearer $it") }
        prefer?.let { builder.header("Prefer", it) }
        val payload =
            if (method == "GET" || method == "DELETE") null
            else (body?.toString() ?: "{}").toRequestBody("application/json".toMediaType())
        builder.method(method, payload)
        return client.newCall(builder.build()).execute().use { response ->
            val source =
                response.body?.source()
                    ?: throw AccountApiException(response.code, "Empty account response.")
            source.request(65537)
            val bytes = source.buffer.readByteArray()
            require(bytes.size <= 65536) { "The account response was too large." }
            val text = String(bytes, Charsets.UTF_8)
            val json =
                if (text.isBlank()) JsonObject(emptyMap())
                else
                    runCatching { codec.parseToJsonElement(text) }
                        .getOrElse {
                            throw AccountApiException(
                                response.code,
                                "The account service returned an unreadable response.",
                            )
                        }
            if (!response.isSuccessful) {
                val code =
                    (json as? JsonObject)?.get("error_code")?.jsonPrimitive?.content.orEmpty()
                val message =
                    when {
                        response.code == 429 ->
                            "Too many attempts. Wait a little before trying again."
                        code == "email_not_confirmed" ->
                            "Verify your email before logging in. You can resend a code below."
                        code == "invalid_credentials" -> "Check your email and password."
                        code in listOf("otp_expired", "otp_disabled") ->
                            "This email code is invalid or expired. Request a new one."
                        code == "weak_password" ->
                            "Choose a stronger password with a mix of letters, numbers and symbols."
                        path.startsWith("/rest/") ->
                            "Your address could not be loaded or saved. Check your connection and account service setup."
                        path.startsWith("/functions/") ->
                            if (response.code == 401) "Check your password and try again."
                            else
                                "Account deletion is unavailable. Try again after the account service is connected."
                        response.code in listOf(400, 401, 403, 422) ->
                            "The account request could not finish. Check your details or request a new email code."
                        else ->
                            "The account service is unavailable. Your local rooms are still here."
                    }
                throw AccountApiException(response.code, message)
            }
            json
        }
    }

    fun session(json: JsonObject): AccountSession {
        val u = json["user"]!!.jsonObject
        val expires =
            json["expires_at"]?.jsonPrimitive?.longOrNull
                ?: (System.currentTimeMillis() / 1000 +
                    (json["expires_in"]?.jsonPrimitive?.longOrNull ?: 3600))
        return AccountSession(
                u["id"]!!.jsonPrimitive.content,
                u["email"]!!.jsonPrimitive.content,
                (u["user_metadata"] as? JsonObject)
                    ?.get("display_name")
                    ?.jsonPrimitive
                    ?.content
                    .orEmpty(),
                json["access_token"]!!.jsonPrimitive.content,
                json["refresh_token"]!!.jsonPrimitive.content,
                expires,
                issuer = config.url,
            )
            .also { it.validate() }
    }

    fun profile(s: AccountSession): DeliveryProfile? {
        val rows =
            request(
                    "/rest/v1/delivery_profiles?id=eq.${s.userId}&select=*&limit=1",
                    token = s.accessToken,
                )
                .jsonArray
        return rows.firstOrNull()?.let {
            codec.decodeFromJsonElement<DeliveryProfile>(it).also { p ->
                p.validate()
                require(p.id == s.userId)
            }
        }
    }
}

class AccountStore(
    context: Context,
    overrideConfig: AccountConfig? = null,
    allowLocalTesting: Boolean = false,
) {
    val config =
        overrideConfig
            ?: runCatching {
                    context.assets.open("account-config.json").bufferedReader().use {
                        codec.decodeFromString<AccountConfig>(it.readText())
                    }
                }
                .getOrDefault(AccountConfig())
    private val api =
        if (config.configured) runCatching { AccountApi(config, allowLocalTesting) }.getOrNull()
        else null
    val configured
        get() = api != null

    private val vault = AccountVault(context)
    val state = MutableStateFlow(AccountState())
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    init {
        try {
            val saved = vault.load()
            if (saved != null && (!configured || saved.issuer != config.url.trimEnd('/'))) {
                vault.clear()
                state.value = AccountState()
            } else state.value = AccountState(session = saved)
        } catch (_: Exception) {
            vault.clear()
            state.value =
                AccountState(
                    error = "Sign in again to restore your account. Local rooms were kept.",
                )
        }
        if (configured && state.value.session != null) refresh()
    }

    fun clearNotice() {
        state.value = state.value.copy(error = null, message = null)
    }

    private fun service() =
        api ?: error("Accounts are not connected yet. You can keep using local rooms.")

    private suspend fun persist(s: AccountSession) {
        withContext(Dispatchers.IO) { vault.save(s) }
        state.value = state.value.copy(session = s)
    }

    private suspend fun finishLogin(s: AccountSession) {
        state.value = state.value.copy(profileLoaded = false)
        persist(s)
        try {
            val profile = withContext(Dispatchers.IO) { service().profile(s) }
            persist(s.copy(profile = profile))
            state.value = state.value.copy(profileLoaded = true)
        } catch (_: Exception) {
            state.value =
                state.value.copy(
                    error =
                        "You're signed in. Your address could not be loaded; retry before editing it.",
                )
        }
    }

    fun run(action: suspend AccountStore.() -> Unit, onSuccess: () -> Unit = {}) {
        if (state.value.busy) return
        state.value = state.value.copy(busy = true, error = null, message = null)
        scope.launch {
            try {
                action()
                onSuccess()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                state.value =
                    state.value.copy(
                        error =
                            if (e is java.io.IOException)
                                "Could not reach your account. Check the network and retry."
                            else e.message ?: "The account request could not finish.",
                    )
            } finally {
                state.value = state.value.copy(busy = false)
            }
        }
    }

    suspend fun login(email: String, password: String) {
        require(validEmail(email.trim())) { "Enter a valid email address." }
        require(password.isNotEmpty() && password.length <= 128) { "Enter your password." }
        val s =
            withContext(Dispatchers.IO) {
                service()
                    .session(
                        service()
                            .request(
                                "/auth/v1/token?grant_type=password",
                                "POST",
                                buildJsonObject {
                                    put("email", email.trim())
                                    put("password", password)
                                },
                            )
                            .jsonObject,
                    )
            }
        finishLogin(s)
    }

    suspend fun signup(name: String, email: String, password: String): Boolean {
        require(name.trim().length in 1..80) { "Enter your name (up to 80 characters)." }
        require(validEmail(email.trim())) { "Enter a valid email address." }
        validatePassword(password)
        val result =
            withContext(Dispatchers.IO) {
                service()
                    .request(
                        "/auth/v1/signup",
                        "POST",
                        buildJsonObject {
                            put("email", email.trim())
                            put("password", password)
                            putJsonObject("data") { put("display_name", name.trim()) }
                        },
                    )
                    .jsonObject
            }
        return if (result["access_token"] != null && result["access_token"] != JsonNull) {
            finishLogin(service().session(result))
            false
        } else {
            state.value =
                state.value.copy(
                    message = "Check your email for a verification code or link, then return here.",
                )
            true
        }
    }

    suspend fun verify(email: String, code: String, type: String = "signup"): AccountSession {
        require(validEmail(email.trim()) && Regex("^[0-9]{6,8}$").matches(code.trim())) {
            "Enter your email address and the code from your email."
        }
        return withContext(Dispatchers.IO) {
            service()
                .session(
                    service()
                        .request(
                            "/auth/v1/verify",
                            "POST",
                            buildJsonObject {
                                put("email", email.trim())
                                put("token", code.trim())
                                put("type", type)
                            },
                        )
                        .jsonObject,
                )
        }
    }

    suspend fun confirmEmail(email: String, code: String) {
        finishLogin(verify(email, code))
    }

    suspend fun resend(email: String, recovery: Boolean = false) {
        require(validEmail(email.trim())) { "Enter a valid email address." }
        withContext(Dispatchers.IO) {
            service()
                .request(
                    if (recovery) "/auth/v1/recover" else "/auth/v1/resend",
                    "POST",
                    buildJsonObject {
                        put("email", email.trim())
                        if (!recovery) put("type", "signup")
                    },
                )
        }
        state.value =
            state.value.copy(message = "If this email is eligible, a new code will arrive shortly.")
    }

    suspend fun resetPassword(email: String, code: String, password: String) {
        validatePassword(password)
        val s = verify(email, code, "recovery")
        withContext(Dispatchers.IO) {
            service()
                .request(
                    "/auth/v1/user",
                    "PUT",
                    buildJsonObject { put("password", password) },
                    s.accessToken,
                )
        }
        finishLogin(s)
        state.value = state.value.copy(message = "Password updated.")
    }

    private suspend fun current(): AccountSession {
        val s = state.value.session ?: error("Sign in to save an address.")
        if (s.expiresAt > System.currentTimeMillis() / 1000 + 60) return s
        try {
            val updated =
                withContext(Dispatchers.IO) {
                        service()
                            .session(
                                service()
                                    .request(
                                        "/auth/v1/token?grant_type=refresh_token",
                                        "POST",
                                        buildJsonObject { put("refresh_token", s.refreshToken) },
                                    )
                                    .jsonObject,
                            )
                    }
                    .copy(profile = s.profile)
            require(updated.userId == s.userId)
            persist(updated)
            return updated
        } catch (e: AccountApiException) {
            if (e.status in listOf(400, 401, 403)) {
                vault.clear()
                state.value = state.value.copy(session = null)
            }
            throw e
        }
    }

    fun refresh() {
        if (state.value.busy || state.value.session == null) return
        run({
            val s = current()
            val profile = withContext(Dispatchers.IO) { service().profile(s) }
            persist(s.copy(profile = profile))
            state.value = state.value.copy(profileLoaded = true)
        })
    }

    suspend fun saveProfile(value: DeliveryProfile) {
        val p = value.cleaned()
        p.validate()
        val s = current()
        require(p.id == s.userId)
        val rows =
            withContext(Dispatchers.IO) {
                service()
                    .request(
                        "/rest/v1/delivery_profiles?on_conflict=id",
                        "POST",
                        codec.encodeToJsonElement(p),
                        s.accessToken,
                        "resolution=merge-duplicates,return=representation",
                    )
                    .jsonArray
            }
        val saved = codec.decodeFromJsonElement<DeliveryProfile>(rows.single())
        saved.validate()
        require(saved.id == s.userId)
        persist(s.copy(profile = saved))
        state.value =
            state.value.copy(
                message = "Address saved. Discover now uses your country and postal code.",
            )
    }

    suspend fun logout() {
        val s = state.value.session
        withContext(Dispatchers.IO) {
            if (s != null)
                runCatching {
                    service().request("/auth/v1/logout?scope=local", "POST", token = s.accessToken)
                }
            vault.clear()
        }
        state.value = AccountState(message = "Signed out on this phone. Local rooms were kept.")
    }

    suspend fun deleteAccount(password: String) {
        require(password.isNotEmpty() && password.length <= 128) {
            "Enter your password to confirm deletion."
        }
        val s = current()
        val result =
            withContext(Dispatchers.IO) {
                service()
                    .request(
                        "/functions/v1/delete-account",
                        "POST",
                        buildJsonObject { put("password", password) },
                        s.accessToken,
                    )
                    .jsonObject
            }
        require(result["deleted"]?.jsonPrimitive?.booleanOrNull == true) {
            "Account deletion was not confirmed. Try again."
        }
        withContext(Dispatchers.IO) { vault.clear() }
        state.value =
            AccountState(message = "Account and saved address deleted. Local rooms were kept.")
    }

    fun close() {
        scope.cancel()
    }
}
