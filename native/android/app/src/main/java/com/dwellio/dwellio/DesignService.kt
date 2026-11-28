package com.dwellio.dwellio

import java.util.concurrent.TimeUnit
import kotlinx.serialization.json.*
import okhttp3.*
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.RequestBody.Companion.asRequestBody

class DesignService(private val settings: ServiceSettings) {
    private val client =
        OkHttpClient.Builder()
            .connectTimeout(12, TimeUnit.SECONDS)
            .readTimeout(35, TimeUnit.SECONDS)
            .retryOnConnectionFailure(false)
            .followRedirects(false)
            .build()

    private fun request(path: String) =
        Request.Builder()
            .url(settings.url + path)
            .header("Authorization", "Bearer ${settings.token}")

    private fun call(req: Request): ByteArray =
        client.newCall(req).execute().use { r ->
            val body = r.body ?: error("Empty service response.")
            require(body.contentLength() <= 16 * 1024 * 1024) {
                "The service response is too large."
            }
            val buffer = okio.Buffer()
            var count = 0L
            while (true) {
                val read = body.source().read(buffer, minOf(32768L, 16L * 1024 * 1024 + 1 - count))
                if (read == -1L) break
                count += read
                require(count <= 16L * 1024 * 1024) { "The service response is too large." }
            }
            val bytes = buffer.readByteArray()
            if (!r.isSuccessful)
                error(
                    if (r.code == 401) "Check the service access code."
                    else "The service could not complete the request (${r.code}).",
                )
            require(bytes.size <= 16 * 1024 * 1024) { "The service response is too large." }
            bytes
        }

    private fun json(req: Request) =
        codec.parseToJsonElement(call(req).toString(Charsets.UTF_8)).jsonObject

    fun check(): String {
        val j = json(request("/api/session").build())
        return if (j["aiConfigured"]?.jsonPrimitive?.booleanOrNull == true)
            "Connected. Photos are sent only when you request an AI preview."
        else "Connected. Add the OpenAI key on the server to enable previews."
    }

    fun submit(p: Pending, repo: Repository): String {
        val body =
            MultipartBody.Builder()
                .setType(MultipartBody.FORM)
                .addFormDataPart(
                    "payload",
                    buildJsonObject {
                        put("projectId", p.projectId)
                        put("version", codec.encodeToJsonElement(p.version))
                    }
                        .toString(),
                )
                .addFormDataPart("idempotencyKey", p.version.id)
                .addFormDataPart(
                    "image",
                    "room.jpg",
                    repo.image(p.version.spec.photo!!).asRequestBody("image/jpeg".toMediaType()),
                )
                .build()
        val id =
            json(request("/api/generate").post(body).build())["id"]?.jsonPrimitive?.content
                ?: error("Missing preview ID.")
        require(validId(id)) { "Invalid preview ID." }
        return id
    }

    fun poll(id: String) =
        json(request("/api/generate/$id").build())["status"]?.jsonPrimitive?.content
            ?: error("Missing preview status.")

    fun download(id: String) = call(request("/api/generate/$id/image").build())

    fun recommendations(country: String, postal: String): RecommendationResult {
        val url =
            (settings.url + "/api/recommendations")
                .toHttpUrlOrNullSafe()
                .newBuilder()
                .addQueryParameter("country", country)
                .addQueryParameter("postal", postal)
                .build()
        val value =
            codec.decodeFromJsonElement<RecommendationResult>(
                json(Request.Builder().url(url).build()),
            )
        require(
            value.country == country &&
                value.postalCode == postal &&
                value.items.size <= 100 &&
                value.items.map { it.productId }.distinct().size == value.items.size,
        ) {
            "Invalid regional recommendations."
        }
        return value
    }

    fun offers(product: Product, postal: String): List<Offer> {
        if (settings.url.isBlank()) return emptyList()
        val url =
            (settings.url + "/api/offers/${product.id}")
                .toHttpUrlOrNullSafe()
                .newBuilder()
                .addQueryParameter("country", product.country)
                .addQueryParameter("postal", postal)
                .build()
        val j = json(Request.Builder().url(url).build())
        require(j["productKey"]?.jsonPrimitive?.content == product.key) {
            "The service returned a different product."
        }
        return codec.decodeFromJsonElement(j["offers"] ?: JsonArray(emptyList()))
    }
}

private fun String.toHttpUrlOrNullSafe(): HttpUrl =
    HttpUrl.Builder()
        .apply {
            val uri = java.net.URI(this@toHttpUrlOrNullSafe)
            scheme(uri.scheme)
            host(uri.host)
            if (uri.port > 0) port(uri.port)
            encodedPath(uri.rawPath)
        }
        .build()
