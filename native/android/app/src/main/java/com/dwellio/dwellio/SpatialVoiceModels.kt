package com.dwellio.dwellio

import kotlin.math.abs
import kotlinx.serialization.Serializable

val voiceLanguages =
    linkedMapOf(
        "auto" to "Auto detect",
        "en" to "English",
        "hi" to "हिन्दी · Hindi",
        "te" to "తెలుగు · Telugu",
        "ta" to "தமிழ் · Tamil",
        "kn" to "ಕನ್ನಡ · Kannada",
        "ml" to "മലയാളം · Malayalam",
        "mr" to "मराठी · Marathi",
        "bn" to "বাংলা · Bengali",
        "gu" to "ગુજરાતી · Gujarati",
        "ur" to "اردو · Urdu",
        "es" to "Español",
        "fr" to "Français",
        "de" to "Deutsch",
        "it" to "Italiano",
        "pt" to "Português",
        "ar" to "العربية",
        "ja" to "日本語",
        "ko" to "한국어",
        "zh" to "中文",
    )

@Serializable
data class ARPlacement(
    val itemId: String,
    val x: Double,
    val z: Double,
    val rotation: Double = 0.0,
    val visible: Boolean = true,
) {
    fun validate() {
        require(
            itemId.isNotBlank() &&
                itemId.length <= 100 &&
                listOf(x, z, rotation).all { it.isFinite() } &&
                abs(x) <= 100 &&
                abs(z) <= 100 &&
                rotation in listOf(0.0, 90.0, 180.0, 270.0),
        ) {
            "Invalid AR placement."
        }
    }

    companion object {
        fun from(item: SceneItem, spec: RoomSpec) =
            ARPlacement(
                    item.id,
                    (item.x + item.fw / 2 - spec.width / 2) / 1000,
                    (item.z + item.fd / 2 - spec.length / 2) / 1000,
                    ((item.rotation % 360) + 360) % 360,
                )
                .also { it.validate() }
    }
}

fun initialARPlacements(v: Version): List<ARPlacement> =
    v.items
        .filter { it.dimensionsVerified }
        .map { i ->
            v.arPlacements.firstOrNull { it.itemId == i.id } ?: ARPlacement.from(i, v.spec)
        }

@Serializable data class RoomPoint(val x: Double, val z: Double)

data class ScanPoint(val x: Double, val y: Double, val z: Double)

data class MeasuredRoom(
    val outline: List<RoomPoint>,
    val width: Double,
    val length: Double,
    val floorY: Double,
    val originX: Double,
    val originZ: Double,
    val yaw: Double,
) {
    val wallLengths: List<Double>
        get() =
            outline.indices.map { n ->
                val a = outline[n]
                val b = outline[(n + 1) % outline.size]
                kotlin.math.hypot(b.x - a.x, b.z - a.z)
            }

    val area: Double
        get() =
            kotlin.math.abs(
                outline.indices.sumOf { n ->
                    val a = outline[n]
                    val b = outline[(n + 1) % outline.size]
                    a.x * b.z - b.x * a.z
                },
            ) / 2 / 1_000_000

    fun spec(base: RoomSpec, ceilingY: Double): RoomSpec {
        val height = (ceilingY - floorY) * 1000
        require(height.isFinite() && height in 1800.0..6000.0) {
            "Aim at the ceiling edge, between 1.8 and 6 metres above the floor."
        }
        return base
            .copy(
                width = width,
                length = length,
                height = height,
                outline = outline,
                scanEstimated = true,
                doorMeasured = false,
            )
            .also { it.validate() }
    }
}

private fun cross(a: RoomPoint, b: RoomPoint, c: RoomPoint) =
    (b.x - a.x) * (c.z - a.z) - (b.z - a.z) * (c.x - a.x)

private fun properIntersection(a: RoomPoint, b: RoomPoint, c: RoomPoint, d: RoomPoint): Boolean =
    cross(a, b, c) * cross(a, b, d) < -0.0001 && cross(c, d, a) * cross(c, d, b) < -0.0001

fun validateOutline(points: List<RoomPoint>, width: Double, length: Double) {
    require(points.isEmpty() || points.size in 3..12) { "Mark between 3 and 12 floor corners." }
    if (points.isEmpty()) return
    require(
        points.all {
            it.x.isFinite() &&
                it.z.isFinite() &&
                it.x in -0.1..width + 0.1 &&
                it.z in -0.1..length + 0.1
        },
    ) {
        "The scanned corners must be inside the room bounds."
    }
    require(
        points.indices.all { n ->
            val a = points[n]
            val b = points[(n + 1) % points.size]
            kotlin.math.hypot(b.x - a.x, b.z - a.z) >= 200 &&
                points.indices.all { m ->
                    n == m ||
                        (n + 1) % points.size == m ||
                        (m + 1) % points.size == n ||
                        !properIntersection(a, b, points[m], points[(m + 1) % points.size]) &&
                            !(kotlin.math.abs(cross(a, b, points[m])) < .1 &&
                                points[m].x >= minOf(a.x, b.x) - .1 &&
                                points[m].x <= maxOf(a.x, b.x) + .1 &&
                                points[m].z >= minOf(a.z, b.z) - .1 &&
                                points[m].z <= maxOf(a.z, b.z) + .1)
                }
        },
    ) {
        "Walk around the room in order, without crossing edges or repeating corners."
    }
    val area =
        kotlin.math.abs(
            points.indices.sumOf { n ->
                val a = points[n]
                val b = points[(n + 1) % points.size]
                a.x * b.z - b.x * a.z
            },
        ) / 2
    require(area >= 500000) { "The scanned floor must cover at least 0.5 square metres." }
}

fun measureRoom(points: List<ScanPoint>): MeasuredRoom {
    require(points.size in 3..12 && points.all { listOf(it.x, it.y, it.z).all(Double::isFinite) }) {
        "Mark at least three floor corners."
    }
    val first = points[0]
    val second = points[1]
    val distance = kotlin.math.hypot(second.x - first.x, second.z - first.z)
    require(distance >= .2 && points.maxOf { it.y } - points.minOf { it.y } <= .15) {
        "Mark distinct corners on the same floor level. Undo the last point and try again."
    }
    val ux = (second.x - first.x) / distance
    val uz = (second.z - first.z) / distance
    val local = points.map {
        RoomPoint(
            (it.x - first.x) * ux + (it.z - first.z) * uz,
            -(it.x - first.x) * uz + (it.z - first.z) * ux,
        )
    }
    val minX = local.minOf { it.x }
    val minZ = local.minOf { it.z }
    val width = (local.maxOf { it.x } - minX) * 1000
    val length = (local.maxOf { it.z } - minZ) * 1000
    require(width in 500.0..25000.0 && length in 500.0..25000.0) {
        "Scan one room at a time, with sides between 0.5 and 25 metres."
    }
    val outline = local.map { RoomPoint((it.x - minX) * 1000, (it.z - minZ) * 1000) }
    validateOutline(outline, width, length)
    return MeasuredRoom(
        outline,
        width,
        length,
        points.map { it.y }.average(),
        first.x + ux * minX - uz * minZ,
        first.z + uz * minX + ux * minZ,
        kotlin.math.atan2(-uz, ux),
    )
}

fun footprintInsideOutline(i: SceneItem, outline: List<RoomPoint>): Boolean {
    if (outline.isEmpty()) return true
    fun inside(p: RoomPoint): Boolean {
        var yes = false
        for (n in outline.indices) {
            val a = outline[n]
            val b = outline[(n + 1) % outline.size]
            if (
                kotlin.math.abs(cross(a, b, p)) < .1 &&
                    p.x >= minOf(a.x, b.x) - .1 &&
                    p.x <= maxOf(a.x, b.x) + .1 &&
                    p.z >= minOf(a.z, b.z) - .1 &&
                    p.z <= maxOf(a.z, b.z) + .1
            )
                return true
            if ((a.z > p.z) != (b.z > p.z) && p.x < (b.x - a.x) * (p.z - a.z) / (b.z - a.z) + a.x)
                yes = !yes
        }
        return yes
    }
    val corners =
        listOf(
            RoomPoint(i.x, i.z),
            RoomPoint(i.x + i.fw, i.z),
            RoomPoint(i.x + i.fw, i.z + i.fd),
            RoomPoint(i.x, i.z + i.fd),
        )
    return corners.all(::inside) &&
        corners.indices.all { n ->
            outline.indices.all { m ->
                !properIntersection(
                    corners[n],
                    corners[(n + 1) % 4],
                    outline[m],
                    outline[(m + 1) % outline.size],
                )
            }
        } &&
        // Midpoints reject a footprint bridging the mouth of a concave alcove.
        corners.indices.all { n ->
            val a = corners[n]
            val b = corners[(n + 1) % 4]
            inside(RoomPoint((a.x + b.x) / 2, (a.z + b.z) / 2))
        }
}

/** Local live-camera draft. No photo or network request is needed to begin. */
fun liveCameraVersion(v: Version, catalog: List<Product>): Version =
    if (v.items.isEmpty()) v.copy(items = plan(v.spec, emptyList(), catalog)) else v

fun liveCameraPlacements(v: Version, selected: String?, wholeRoom: Boolean): List<ARPlacement> {
    val poses = initialARPlacements(v)
    if (!wholeRoom)
        return poses.map {
            if (it.itemId == selected) it.copy(x = 0.0, z = 0.0, visible = true)
            else it.copy(visible = false)
        }
    if (v.arPlacements.isNotEmpty() || poses.isEmpty()) return poses.map { it.copy(visible = true) }
    // Centre the occupied layout, rather than an empty corner of a large room.
    val cx = (poses.minOf { it.x } + poses.maxOf { it.x }) / 2
    val cz = (poses.minOf { it.z } + poses.maxOf { it.z }) / 2
    return poses.map { it.copy(x = it.x - cx, z = it.z - cz) }
}

/** Style previews are illustrative materials, never promises of a retailer's finish. */
fun liveStyleColors(style: String): List<Int> =
    when (style) {
        "Japandi" -> listOf(0xffb6ac93.toInt(), 0xff80654b.toInt(), 0xffe6dfcd.toInt())
        "Modern" -> listOf(0xff50676b.toInt(), 0xff403c39.toInt(), 0xffcbbca5.toInt())
        "Minimal" -> listOf(0xffdedbd3.toInt(), 0xffaaa493.toInt(), 0xfff4f0e8.toInt())
        "Industrial" -> listOf(0xff716960.toInt(), 0xff3f4244.toInt(), 0xffb77950.toInt())
        "Bohemian" -> listOf(0xffb16950.toInt(), 0xff96724f.toInt(), 0xffc9b47b.toInt())
        else -> listOf(0xffb4bfba.toInt(), 0xffb9956e.toInt(), 0xffeee3cf.toInt())
    }

fun liveCameraItems(design: Version, placements: List<ARPlacement>): List<SceneItem> =
    design.items.map { item ->
        val pose = placements.firstOrNull { it.itemId == item.id && it.visible }
        if (pose == null) item
        else {
            val rotated = item.copy(rotation = pose.rotation)
            rotated.copy(
                x = pose.x * 1000 + design.spec.width / 2 - rotated.fw / 2,
                z = pose.z * 1000 + design.spec.length / 2 - rotated.fd / 2,
            )
        }
    }

fun commitLiveCamera(
    base: Project,
    latest: Project?,
    design: Version,
    placements: List<ARPlacement>,
    style: String,
    photo: String? = null,
): Project {
    require(latest == null || latest.current.id == base.current.id) {
        "This room changed while the camera was open. Reopen Live camera before saving."
    }
    val v =
        design.copy(
            id = uid(),
            createdAt = now(),
            label = "Live camera · $style",
            items = liveCameraItems(design, placements),
            spec = design.spec.copy(style = style),
            arPlacements = placements,
            image = photo,
            imageKind = if (photo == null) null else "ar",
        )
    v.validate()
    return (latest?.commit(v) ?: base.copy(versions = listOf(v), path = listOf(v.id), cursor = 0))
        .also { it.validate() }
}

@Serializable
data class ChatTurn(
    val id: String,
    val role: String,
    val text: String,
    val createdAt: String = now(),
) {
    fun validate() {
        require(
            id.isNotBlank() &&
                id.length <= 128 &&
                role in listOf("user", "assistant", "note") &&
                text.length <= 6000 &&
                runCatching { parseInstant(createdAt) }.isSuccess,
        ) {
            "Invalid conversation turn."
        }
    }
}

@Serializable
data class Conversation(
    val id: String = uid(),
    val createdAt: String = now(),
    val language: String = "auto",
    val turns: List<ChatTurn> = emptyList(),
) {
    fun validate() {
        require(
            validId(id) &&
                language in voiceLanguages &&
                turns.size <= 200 &&
                turns.map { it.id }.distinct().size == turns.size &&
                runCatching { parseInstant(createdAt) }.isSuccess,
        ) {
            "Invalid local conversation."
        }
        turns.forEach { it.validate() }
    }
}

@Serializable
data class VoiceProposal(
    val id: String,
    val baseVersionId: String,
    val action: String,
    val itemId: String? = null,
    val productId: String? = null,
    val budget: Double? = null,
    val style: String? = null,
    val xCm: Double? = null,
    val zCm: Double? = null,
    val rotation: Double? = null,
) {
    fun description(p: Project, catalog: List<Product>): String {
        val name = p.current.items.firstOrNull { it.id == itemId }?.name ?: "selected piece"
        return when (action) {
            "set_budget" -> "Set the budget to ${money(budget,p.current.spec.country)}"
            "set_style" -> "Change the style to $style"
            "suggest_layout" -> "Suggest a layout within the budget. Unfixed pieces may change."
            "move_item" -> "Move $name to x $xCm cm, y $zCm cm in the plan"
            "rotate_item" -> "Rotate $name to ${rotation?.toInt()}°"
            "replace_item" ->
                "Replace $name with ${catalog.firstOrNull{it.id==productId}?.name ?: "a catalog piece"}"
            "remove_item" -> "Remove $name from the design"
            "undo" -> "Undo the latest design change"
            "redo" -> "Redo the next design change"
            else -> "Unsupported room action"
        }
    }
}

fun applyVoiceProposal(p: Project, proposal: VoiceProposal, catalog: List<Product>): Project {
    require(p.current.id == proposal.baseVersionId) {
        "The room changed since this suggestion. Ask for an updated suggestion."
    }
    require(proposal.id.isNotEmpty() && proposal.id.length <= 128)
    if (proposal.action == "undo") {
        require(p.cursor > 0) { "No earlier version." }
        return p.copy(cursor = p.cursor - 1)
    }
    if (proposal.action == "redo") {
        require(p.cursor < p.path.lastIndex) { "No later version." }
        return p.copy(cursor = p.cursor + 1)
    }
    val v = p.current
    var spec = v.spec
    var items = v.items
    when (proposal.action) {
        "set_budget" -> {
            spec = spec.copy(budget = proposal.budget ?: error("Missing budget."))
            spec.validate()
        }
        "set_style" -> {
            require(proposal.style in styles) { "Choose a supported style." }
            spec = spec.copy(style = proposal.style!!)
        }
        "suggest_layout" -> items = plan(spec, items, catalog)
        "move_item",
        "rotate_item",
        "replace_item",
        "remove_item" -> {
            val item =
                items.firstOrNull { it.id == proposal.itemId }
                    ?: error("That furniture is no longer in this room.")
            if (proposal.action in listOf("move_item", "rotate_item"))
                require(!item.locked) { "Unlock this piece in the editor before moving it." }
            items =
                when (proposal.action) {
                    "remove_item" -> items.filter { it.id != item.id }
                    "replace_item" -> {
                        val product =
                            catalog.firstOrNull {
                                it.id == proposal.productId && it.country == spec.country
                            } ?: error("Choose a catalog product for this region.")
                        items.map { if (it.id == item.id) it.replacing(product) else it }
                    }
                    "move_item" -> {
                        val x = proposal.xCm ?: error("Missing x position.")
                        val z = proposal.zCm ?: error("Missing y position.")
                        require(listOf(x, z).all { it.isFinite() && abs(it) <= 10000 }) {
                            "Invalid plan position."
                        }
                        items.map { if (it.id == item.id) it.copy(x = x * 10, z = z * 10) else it }
                    }
                    else -> {
                        val rotation = proposal.rotation ?: error("Missing rotation.")
                        require(rotation in listOf(0.0, 90.0, 180.0, 270.0)) {
                            "Use a quarter-turn rotation."
                        }
                        items.map { if (it.id == item.id) it.copy(rotation = rotation) else it }
                    }
                }
        }
        else -> error("This room action isn't supported.")
    }
    return p.commit(
        v.copy(
            id = uid(),
            createdAt = now(),
            label = "Conversation: ${proposal.action.replace('_',' ')}",
            spec = spec,
            items = items,
            image = null,
            imageKind = null,
            arPlacements = v.arPlacements.filter { a -> items.any { it.id == a.itemId } },
        ),
    )
}
