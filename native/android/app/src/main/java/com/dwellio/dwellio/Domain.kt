package com.dwellio.dwellio

import java.time.Instant
import java.util.UUID
import kotlin.math.*
import kotlinx.serialization.*
import kotlinx.serialization.json.Json

val codec = Json {
    ignoreUnknownKeys = true
    encodeDefaults = true
    explicitNulls = false
}

fun uid() = UUID.randomUUID().toString()

fun now() = Instant.now().toString()

// Android desugared Instant.parse rejects offset timestamps accepted on the JVM.
fun parseInstant(value: String): Instant = java.time.OffsetDateTime.parse(value).toInstant()

val styles = listOf("Scandinavian", "Japandi", "Modern", "Minimal", "Industrial", "Bohemian")
val roomTypes = listOf("Living room", "Bedroom", "Workspace", "Dining room")

fun money(n: Double?, country: String) =
    n?.let {
        (if (country == "IN") "₹" else "$") +
            if (it % 1.0 == 0.0) "%,.0f".format(it) else "%,.2f".format(it)
    } ?: "Check retailer"

fun validPhoto(s: String?) = s == null || Regex("^[a-zA-Z0-9_-]+\\.(jpg|jpeg|png|webp)$").matches(s)

fun validId(s: String) = runCatching {
    UUID.fromString(s).toString().equals(s, true)
}
    .getOrDefault(false)

@Serializable
data class Product(
    val id: String,
    val name: String,
    val category: String,
    val country: String,
    val color: String = "",
    val currency: String,
    val url: String,
    val retailer: String,
    val checkedAt: String,
    val width: Double? = null,
    val depth: Double? = null,
    val height: Double? = null,
    val price: Double? = null,
    val productKey: String = "",
) {
    val key
        get() = productKey.ifBlank { "$retailer:${id.replace(Regex("^(IN|US)-"), "")}" }

    val measured
        get() = listOf(width, depth, height).all { it != null && it > 0 && it.isFinite() }

    val sizeLabel
        get() =
            if (measured)
                "${(width!! / 10).roundToInt()} × ${(depth!! / 10).roundToInt()} × ${(height!! / 10).roundToInt()} cm"
            else "Dimensions not verified"
}

@Serializable
data class RoomSpec(
    val name: String = "My room",
    val type: String = "Living room",
    val country: String = "IN",
    val postal: String = "",
    val style: String = "Scandinavian",
    val notes: String = "",
    val photo: String? = null,
    val width: Double = 4500.0,
    val length: Double = 3600.0,
    val height: Double = 2700.0,
    val budget: Double = 50000.0,
    val outline: List<RoomPoint> = emptyList(),
    val scanEstimated: Boolean = false,
    val doorMeasured: Boolean = false,
    val doorX: Double = 0.0,
    val doorWidth: Double = 900.0,
    val doorClearance: Double = 900.0,
) {
    fun validate() {
        require(
            name.trim().isNotEmpty() &&
                name.length <= 120 &&
                country in listOf("IN", "US") &&
                type in roomTypes &&
                style in styles,
        ) {
            "Check the room name, type and country."
        }
        require(validPhoto(photo) && notes.length <= 3000 && postal.length <= 40) {
            "Invalid photo or room notes."
        }
        require(
            listOf(width, length, height).all { it.isFinite() && it in 100.0..100000.0 } &&
                budget.isFinite() &&
                budget > 0 &&
                budget <= 100000000,
        ) {
            "Enter positive measurements and budget."
        }
        validateOutline(outline, width, length)
        require(
            !doorMeasured ||
                listOf(doorX, doorWidth, doorClearance).all { it.isFinite() } &&
                    doorX >= 0 &&
                    doorWidth > 0 &&
                    doorX + doorWidth <= width &&
                    doorClearance > 0 &&
                    doorClearance <= length,
        ) {
            "Keep the door and its clearance inside the room."
        }
    }
}

@Serializable
data class SceneItem(
    val id: String = uid(),
    val name: String,
    val category: String,
    val country: String,
    val productId: String? = null,
    val width: Double,
    val depth: Double,
    val height: Double,
    val x: Double = 100.0,
    val z: Double = 100.0,
    val rotation: Double = 0.0,
    val hotspotX: Double = .5,
    val hotspotY: Double = .5,
    val dimensionsVerified: Boolean = true,
    val locked: Boolean = false,
    val tagged: Boolean = false,
) {
    val fw
        get() = if (rotation.roundToInt() % 180 == 0) width else depth

    val fd
        get() = if (rotation.roundToInt() % 180 == 0) depth else width

    fun validate() {
        require(
            id.isNotEmpty() &&
                id.length <= 100 &&
                name.length <= 200 &&
                listOf(width, depth, height).all { it.isFinite() && it > 0 && it <= 100000 } &&
                listOf(x, z, rotation, hotspotX, hotspotY).all { it.isFinite() } &&
                rotation % 90 == 0.0 &&
                hotspotX in 0.0..1.0 &&
                hotspotY in 0.0..1.0,
        ) {
            "Invalid furniture geometry."
        }
    }

    fun replacing(p: Product) =
        from(p)
            .copy(
                id = id,
                x = x,
                z = z,
                rotation = rotation,
                locked = locked,
                tagged = tagged,
                hotspotX = hotspotX,
                hotspotY = hotspotY,
            )

    companion object {
        fun from(p: Product) =
            SceneItem(
                name = p.name,
                category = p.category,
                country = p.country,
                productId = p.id,
                width = p.width ?: 600.0,
                depth = p.depth ?: 600.0,
                height = p.height ?: 600.0,
                dimensionsVerified = p.measured,
            )
    }
}

@Serializable
data class Version(
    val id: String = uid(),
    val label: String,
    val createdAt: String = now(),
    val notes: String = "",
    val spec: RoomSpec,
    val items: List<SceneItem> = emptyList(),
    val image: String? = null,
    val imageKind: String? = null,
    val arPlacements: List<ARPlacement> = emptyList(),
) {
    fun validate() {
        require(
            validId(id) &&
                runCatching { parseInstant(createdAt) }.isSuccess &&
                validPhoto(image) &&
                items.size <= 100 &&
                notes.length <= 12000 &&
                label.length <= 200 &&
                items.map { it.id }.distinct().size == items.size,
        ) {
            "Invalid design version."
        }
        spec.validate()
        items.forEach { it.validate() }
        require(imageKind == null || imageKind in listOf("ai", "ar")) { "Invalid image kind." }
        require(
            arPlacements.size <= 100 &&
                arPlacements.map { it.itemId }.distinct().size == arPlacements.size &&
                arPlacements.all { a -> items.any { it.id == a.itemId && it.dimensionsVerified } },
        ) {
            "Invalid AR furniture references."
        }
        arPlacements.forEach { it.validate() }
    }
}

@Serializable
data class Project(
    val id: String = uid(),
    val createdAt: String = now(),
    val versions: List<Version>,
    val path: List<String>,
    val cursor: Int = 0,
    val archived: Boolean = false,
    val conversations: List<Conversation> = emptyList(),
) {
    val current
        get() = versions.first { it.id == path[cursor] }

    fun commit(v: Version): Project {
        require(versions.size < 1000) {
            "This room has 1,000 versions. Duplicate the current design to continue."
        }
        v.validate()
        return copy(
            versions = versions + v,
            path = path.take(cursor + 1) + v.id,
            cursor = cursor + 1,
        )
    }

    fun restore(id: String): Project {
        require(versions.any { it.id == id })
        val at = path.indexOf(id)
        return if (at >= 0) copy(cursor = at)
        else copy(path = path.take(cursor + 1) + id, cursor = cursor + 1)
    }

    fun validate() {
        require(
            validId(id) &&
                runCatching { parseInstant(createdAt) }.isSuccess &&
                versions.size in 1..1000 &&
                versions.map { it.id }.distinct().size == versions.size &&
                path.isNotEmpty() &&
                cursor in path.indices &&
                path.all { p -> versions.any { it.id == p } },
        ) {
            "Invalid project history."
        }
        versions.forEach { it.validate() }
        require(
            conversations.size <= 20 &&
                conversations.map { it.id }.distinct().size == conversations.size,
        ) {
            "Too many local conversations. Export and remove an older transcript first."
        }
        conversations.forEach { it.validate() }
    }

    companion object {
        fun create(spec: RoomSpec, items: List<SceneItem> = emptyList()): Project {
            spec.validate()
            val v = Version(label = "Original brief", spec = spec, items = items)
            return Project(versions = listOf(v), path = listOf(v.id))
        }
    }
}

data class FitReport(val conflicts: List<String>, val unverified: List<String>) {
    val label
        get() =
            if (conflicts.isNotEmpty()) "${conflicts.size} fit issues"
            else if (unverified.isNotEmpty()) "Measurements to check" else "No measured conflicts"
}

fun overlap(a: SceneItem, b: SceneItem) =
    a.x < b.x + b.fw - .1 && a.x + a.fw > b.x + .1 && a.z < b.z + b.fd - .1 && a.z + a.fd > b.z + .1

fun fit(spec: RoomSpec, items: List<SceneItem>): FitReport {
    val errors = mutableListOf<String>()
    val unknown = mutableListOf<String>()
    if (!spec.doorMeasured) unknown += "Measure the door and its clearance."
    items.forEachIndexed { i, a ->
        if (!a.dimensionsVerified) unknown += "${a.name}: verify dimensions."
        if (
            a.x < 0 ||
                a.z < 0 ||
                a.x + a.fw > spec.width + .1 ||
                a.z + a.fd > spec.length + .1 ||
                a.height > spec.height ||
                !footprintInsideOutline(a, spec.outline)
        )
            errors += "${a.name} extends outside the room."
        if (
            spec.doorMeasured &&
                a.category != "rug" &&
                overlap(
                    a,
                    SceneItem(
                        name = "Door",
                        category = "obstacle",
                        country = spec.country,
                        width = spec.doorWidth,
                        depth = spec.doorClearance,
                        height = 1.0,
                        x = spec.doorX,
                        z = spec.length - spec.doorClearance,
                    ),
                )
        )
            errors += "${a.name} blocks the door clearance."
        items.drop(i + 1).forEach { b ->
            if (a.category != "rug" && b.category != "rug" && overlap(a, b))
                errors += "${a.name} overlaps ${b.name}."
        }
    }
    return FitReport(errors, unknown)
}

fun total(items: List<SceneItem>, catalog: List<Product>, country: String) = items.sumOf { i ->
    catalog.firstOrNull { it.id == i.productId && it.country == country }?.price ?: 0.0
}

fun plan(spec: RoomSpec, existing: List<SceneItem>, catalog: List<Product>): List<SceneItem> {
    val result = existing.filter { it.locked }.toMutableList()
    var remaining = spec.budget - total(result, catalog, spec.country)
    val categories =
        when (spec.type) {
            "Bedroom" -> listOf("bed", "shelf", "lamp", "rug")
            "Workspace" -> listOf("desk", "chair", "shelf", "lamp")
            "Dining room" -> listOf("dining_table", "chair", "lamp")
            else -> listOf("sofa", "table", "chair", "lamp", "rug")
        }
    val step = max(250.0, ceil(max(spec.width, spec.length) / 24 / 50) * 50)
    for (cat in categories) {
        if (result.any { it.category == cat }) continue
        val choices =
            catalog
                .filter {
                    it.country == spec.country &&
                        it.category == cat &&
                        it.measured &&
                        it.price != null &&
                        it.price > 0 &&
                        it.price <= remaining
                }
                .sortedBy { it.price }
        var placed = false
        for (p in choices) {
            for (rot in listOf(0.0, 90.0)) {
                var z = 100.0
                while (z < spec.length && !placed) {
                    var x = 100.0
                    while (x < spec.width) {
                        val item = SceneItem.from(p).copy(x = x, z = z, rotation = rot)
                        if (
                            fit(spec, result + item).conflicts.size ==
                                fit(spec, result).conflicts.size
                        ) {
                            result += item
                            remaining -= p.price!!
                            placed = true
                            break
                        }
                        x += step
                    }
                    z += step
                }
                if (placed) break
            }
            if (placed) break
        }
    }
    return result
}

@Serializable
data class ServiceSettings(
    val url: String = "",
    val token: String = "",
    val enabled: Boolean = false,
) {
    fun validated(): ServiceSettings {
        val u = url.trim().trimEnd('/')
        val t = token.trim()
        if (u.isNotEmpty()) {
            val uri = java.net.URI(u)
            val path = uri.rawPath.orEmpty()
            val safePath =
                path.length <= 240 &&
                    (path.isEmpty() ||
                        path == "/" ||
                        path.startsWith("/") &&
                            !path.contains("//") &&
                            path.drop(1).split('/').all { segment ->
                                segment !in listOf(".", "..") &&
                                    segment.matches(Regex("[A-Za-z0-9._~-]+"))
                            })
            require(
                uri.host != null &&
                    uri.userInfo == null &&
                    uri.query == null &&
                    uri.fragment == null &&
                    safePath &&
                    (uri.scheme == "https" ||
                        uri.scheme == "http" && uri.host in listOf("localhost", "127.0.0.1")),
            ) {
                "Use an HTTPS service URL, or localhost for USB testing."
            }
        }
        require(!t.startsWith("sk-") && !t.startsWith("sb_secret_")) {
            "Enter the service access code, not a provider API key."
        }
        require(!enabled || u.isNotEmpty() && t.length >= 24) {
            "Enter a service URL and access code of at least 24 characters."
        }
        return copy(url = u, token = t)
    }
}

@Serializable
data class Pending(
    val projectId: String,
    val version: Version,
    val baseVersionId: String,
    val jobId: String? = null,
)

@Serializable
data class LocalState(
    val projects: List<Project> = emptyList(),
    val country: String = if (java.util.Locale.getDefault().country == "US") "US" else "IN",
    val theme: String = "system",
    val service: ServiceSettings = ServiceSettings(),
    val pendingJob: Pending? = null,
)

@Serializable
data class Backup(
    val format: String = "dwellio-project",
    val version: Int = 1,
    val project: Project,
    val images: Map<String, String>,
)

@Serializable
data class Offer(
    val productKey: String,
    val country: String,
    val currency: String,
    val retailer: String,
    val url: String,
    val checkedAt: String,
    val price: Double,
    val stock: String = "unknown",
    val delivery: String = "unknown",
    val source: String = "catalog_snapshot",
)

fun rankedOffers(product: Product, rows: List<Offer>, epoch: Instant = Instant.now()): List<Offer> {
    val valid = rows.filter { o ->
        val uri = runCatching { java.net.URI(o.url) }.getOrNull()
        o.productKey == product.key &&
            o.country == product.country &&
            o.currency == product.currency &&
            o.price.isFinite() &&
            o.price > 0 &&
            o.price < 1e9 &&
            o.stock != "unavailable" &&
            o.delivery != "unavailable" &&
            uri?.scheme == "https" &&
            uri.host != null &&
            uri.userInfo == null &&
            uri.port in listOf(-1, 443)
    }
    fun fresh(o: Offer) = runCatching {
        java.time.Duration.between(parseInstant(o.checkedAt), epoch).seconds in 0..86400
    }
        .getOrDefault(false)
    val unique =
        valid
            .groupBy { it.url }
            .values
            .map { group ->
                group.maxBy {
                    runCatching { parseInstant(it.checkedAt) }.getOrDefault(Instant.EPOCH)
                }
            }
    val recent = unique.filter { fresh(it) }
    return (recent.ifEmpty { unique }).sortedBy { it.price }
}
