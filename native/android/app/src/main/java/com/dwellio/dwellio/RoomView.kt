package com.dwellio.dwellio

import android.graphics.BitmapFactory
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.detectTransformGestures
import androidx.compose.foundation.layout.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import kotlin.math.*
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

val plum = Color(0xff685585)
val clay = Color(0xffd4a48d)

private fun itemColor(i: SceneItem): Color =
    when (i.category) {
        "sofa",
        "chair" -> Color(0xff90849d)
        "rug" -> Color(0xffd3b6a0)
        "obstacle" -> Color(0xffb5a09d)
        "bed" -> Color(0xffb6b8aa)
        else -> Color(0xffc39a77)
    }

val demoSpec = RoomSpec(name = "A little more room to imagine")
val demoItems =
    listOf(
        SceneItem(
            name = "Sofa",
            category = "sofa",
            country = "IN",
            width = 1800.0,
            depth = 800.0,
            height = 750.0,
            x = 220.0,
            z = 180.0,
        ),
        SceneItem(
            name = "Rug",
            category = "rug",
            country = "IN",
            width = 2100.0,
            depth = 1700.0,
            height = 15.0,
            x = 350.0,
            z = 1200.0,
        ),
        SceneItem(
            name = "Coffee table",
            category = "table",
            country = "IN",
            width = 1000.0,
            depth = 550.0,
            height = 420.0,
            x = 750.0,
            z = 1500.0,
        ),
        SceneItem(
            name = "Chair",
            category = "chair",
            country = "IN",
            width = 650.0,
            depth = 700.0,
            height = 850.0,
            x = 3000.0,
            z = 1250.0,
        ),
        SceneItem(
            name = "Shelf",
            category = "shelf",
            country = "IN",
            width = 1000.0,
            depth = 350.0,
            height = 1600.0,
            x = 2900.0,
            z = 200.0,
        ),
    )

@Composable
fun LocalPhoto(repo: Repository, name: String, modifier: Modifier = Modifier) {
    val bitmap by
        produceState<ImageBitmap?>(null, name) {
            value =
                withContext(Dispatchers.IO) {
                    runCatching {
                        BitmapFactory.decodeFile(
                                repo.image(name).path,
                                BitmapFactory.Options().apply { inSampleSize = 2 },
                            )
                            .asImageBitmap()
                    }
                        .getOrNull()
                }
        }
    bitmap?.let { Image(it, "Room photo", modifier, contentScale = ContentScale.Fit) }
        ?: Box(modifier.background(MaterialTheme.colorScheme.surfaceVariant)) {
            Text("Photo unavailable", Modifier.padding(24.dp))
        }
}

@Composable
fun RoomVisual(
    spec: RoomSpec,
    items: List<SceneItem>,
    modifier: Modifier = Modifier,
    mode: String = "3D",
    selected: String? = null,
    onTap: (SceneItem) -> Unit = {},
    interactive: Boolean = true,
    onMove: ((SceneItem) -> Unit)? = null,
) {
    if (mode == "Plan") PlanCanvas(spec, items, modifier, selected, onTap, onMove)
    else Room3D(spec, items, modifier, selected, onTap, interactive)
}

private data class Viewport(val origin: Offset, val scale: Float)

private fun viewport(size: Size, s: RoomSpec): Viewport {
    val scale = min((size.width - 48) / s.width.toFloat(), (size.height - 48) / s.length.toFloat())
    return Viewport(
        Offset(
            (size.width - s.width.toFloat() * scale) / 2,
            (size.height - s.length.toFloat() * scale) / 2,
        ),
        scale,
    )
}

@Composable
private fun PlanCanvas(
    spec: RoomSpec,
    items: List<SceneItem>,
    modifier: Modifier,
    selected: String?,
    onTap: (SceneItem) -> Unit,
    onMove: ((SceneItem) -> Unit)?,
) {
    var drag by remember { mutableStateOf<SceneItem?>(null) }
    val textColor = MaterialTheme.colorScheme.onSurface.toArgb()
    val floor = MaterialTheme.colorScheme.surfaceVariant
    Canvas(
        modifier
            .semantics {
                contentDescription =
                    "Measured room plan. Select furniture from the list to edit. Drag furniture to move in 5 cm steps."
            }
            .pointerInput(spec, items) {
                detectTapGestures { p ->
                    val v =
                        viewport(size.let { Size(it.width.toFloat(), it.height.toFloat()) }, spec)
                    val x = (p.x - v.origin.x) / v.scale
                    val z = (p.y - v.origin.y) / v.scale
                    items
                        .asReversed()
                        .firstOrNull {
                            x >= it.x && x <= it.x + it.fw && z >= it.z && z <= it.z + it.fd
                        }
                        ?.let(onTap)
                }
            }
            .pointerInput(spec, items, onMove != null) {
                if (onMove != null)
                    detectDragGestures(
                        onDragStart = { p ->
                            val v =
                                viewport(Size(size.width.toFloat(), size.height.toFloat()), spec)
                            val x = (p.x - v.origin.x) / v.scale
                            val z = (p.y - v.origin.y) / v.scale
                            drag =
                                items.asReversed().firstOrNull {
                                    !it.locked &&
                                        x >= it.x &&
                                        x <= it.x + it.fw &&
                                        z >= it.z &&
                                        z <= it.z + it.fd
                                }
                        },
                        onDragEnd = {
                            drag?.let {
                                onMove(
                                    it.copy(x = round(it.x / 50) * 50, z = round(it.z / 50) * 50),
                                )
                            }
                            drag = null
                        },
                        onDragCancel = { drag = null },
                    ) { change, amount ->
                        drag?.let {
                            val v =
                                viewport(Size(size.width.toFloat(), size.height.toFloat()), spec)
                            drag =
                                it.copy(
                                    x = it.x + amount.x / v.scale,
                                    z = it.z + amount.y / v.scale,
                                )
                            change.consume()
                        }
                    }
            },
    ) {
        val v = viewport(size, spec)
        val w = spec.width.toFloat() * v.scale
        val h = spec.length.toFloat() * v.scale
        if (spec.outline.isEmpty()) {
            drawRect(floor, v.origin, Size(w, h))
            drawRect(plum, v.origin, Size(w, h), style = Stroke(3f))
        } else {
            val outline =
                Path().apply {
                    spec.outline.forEachIndexed { index, point ->
                        val x = v.origin.x + (point.x * v.scale).toFloat()
                        val y = v.origin.y + (point.z * v.scale).toFloat()
                        if (index == 0) moveTo(x, y) else lineTo(x, y)
                    }
                    close()
                }
            drawPath(outline, floor)
            drawPath(outline, plum, style = Stroke(3f))
        }
        if (spec.doorMeasured)
            drawRect(
                clay.copy(alpha = .35f),
                v.origin +
                    Offset(
                        (spec.doorX * v.scale).toFloat(),
                        ((spec.length - spec.doorClearance) * v.scale).toFloat(),
                    ),
                Size(
                    (spec.doorWidth * v.scale).toFloat(),
                    (spec.doorClearance * v.scale).toFloat(),
                ),
            )
        items
            .sortedBy { if (it.category == "rug") 0 else 1 }
            .forEach { original ->
                val i = drag?.takeIf { it.id == original.id } ?: original
                val p = v.origin + Offset((i.x * v.scale).toFloat(), (i.z * v.scale).toFloat())
                val d = Size((i.fw * v.scale).toFloat(), (i.fd * v.scale).toFloat())
                drawRect(itemColor(i), p, d)
                drawRect(
                    if (i.id == selected) plum else Color.White.copy(alpha = .6f),
                    p,
                    d,
                    style = Stroke(if (i.id == selected) 4f else 1f),
                )
                drawContext.canvas.nativeCanvas.drawText(
                    i.name.take(16),
                    p.x + 5,
                    p.y + min(16f, d.height - 2),
                    android.graphics.Paint().apply {
                        color = textColor
                        textSize = 12f
                        isAntiAlias = true
                    },
                )
            }
        drawContext.canvas.nativeCanvas.drawText(
            "${(spec.width/1000)} × ${(spec.length/1000)} m · 5 cm snap",
            v.origin.x,
            v.origin.y + h + 22,
            android.graphics.Paint().apply {
                color = textColor
                textSize = 14f
                isAntiAlias = true
            },
        )
    }
}

private data class P3(val x: Double, val y: Double, val z: Double)

private data class Face(
    val points: List<Offset>,
    val depth: Double,
    val color: Color,
    val item: SceneItem?,
)

@Composable
private fun Room3D(
    spec: RoomSpec,
    items: List<SceneItem>,
    modifier: Modifier,
    selected: String?,
    onTap: (SceneItem) -> Unit,
    interactive: Boolean,
) {
    var yaw by remember { mutableFloatStateOf(-.55f) }
    var zoom by remember { mutableFloatStateOf(1f) }
    var faces by remember { mutableStateOf<List<Face>>(emptyList()) }
    val floorColor = MaterialTheme.colorScheme.surfaceVariant
    Canvas(
        if (!interactive) modifier
        else
            modifier
                .semantics {
                    contentDescription =
                        "Interactive 3D room. Drag to orbit, pinch to zoom. Approximate furniture models; use measured plan for fit."
                }
                .pointerInput(Unit) {
                    detectTransformGestures { _, pan, z, _ ->
                        yaw += pan.x * .008f
                        zoom = (zoom * z).coerceIn(.65f, 2.1f)
                    }
                }
                .pointerInput(faces) {
                    detectTapGestures { p ->
                        faces
                            .asReversed()
                            .firstOrNull { it.item != null && inside(p, it.points) }
                            ?.item
                            ?.let(onTap)
                    }
                },
    ) {
        val c = cos(yaw.toDouble())
        val s = sin(yaw.toDouble())
        val scale =
            min(
                size.width / (spec.width + spec.length * .7).toFloat(),
                size.height / (spec.length * .6 + spec.height * .65).toFloat(),
            ) * zoom * .92f
        fun project(p: P3): Offset {
            val x = p.x - spec.width / 2
            val z = p.z - spec.length / 2
            val a = x * c - z * s
            val b = x * s + z * c
            return Offset(
                size.width / 2 + (a * scale).toFloat(),
                size.height * .66f + (b * .48 * scale - p.y * .8 * scale).toFloat(),
            )
        }
        val result = mutableListOf<Face>()
        fun quad(ps: List<P3>, color: Color, item: SceneItem? = null) {
            result +=
                Face(
                    ps.map(::project),
                    ps.sumOf { (it.x - spec.width / 2) * s + (it.z - spec.length / 2) * c } /
                        ps.size + ps.sumOf { it.y } / ps.size * .001,
                    color,
                    item,
                )
        }
        // Floor is painted separately, never over furniture faces.
        val floor =
            if (spec.outline.isNotEmpty()) spec.outline.map { P3(it.x, 0.0, it.z) }
            else
                listOf(
                    P3(0.0, 0.0, 0.0),
                    P3(spec.width, 0.0, 0.0),
                    P3(spec.width, 0.0, spec.length),
                    P3(0.0, 0.0, spec.length),
                )
        drawPath(path(floor.map(::project)), floorColor)
        drawPath(path(floor.map(::project)), plum.copy(alpha = .3f), style = Stroke(2f))
        fun box(
            i: SceneItem,
            ox: Double,
            oz: Double,
            w: Double,
            d: Double,
            y: Double,
            h: Double,
            color: Color,
        ) {
            fun local(x: Double, z: Double): Pair<Double, Double> =
                when (((i.rotation.toInt() % 360) + 360) % 360) {
                    90 -> Pair(i.depth - z, x)
                    180 -> Pair(i.width - x, i.depth - z)
                    270 -> Pair(z, i.width - x)
                    else -> Pair(x, z)
                }
            fun p(x: Double, yy: Double, z: Double): P3 {
                val (a, b) = local(x, z)
                return P3(i.x + a, yy, i.z + b)
            }
            val a = p(ox, y, oz)
            val b = p(ox + w, y, oz)
            val cc = p(ox + w, y, oz + d)
            val dd = p(ox, y, oz + d)
            val e = p(ox, y + h, oz)
            val f = p(ox + w, y + h, oz)
            val g = p(ox + w, y + h, oz + d)
            val j = p(ox, y + h, oz + d)
            quad(listOf(a, b, f, e), color.copyShade(.78f), i)
            quad(listOf(b, cc, g, f), color.copyShade(.9f), i)
            quad(listOf(cc, dd, j, g), color.copyShade(.84f), i)
            quad(listOf(dd, a, e, j), color.copyShade(.75f), i)
            quad(listOf(e, f, g, j), color, i)
        }
        items.forEach { i ->
            val color = if (i.id == selected) plum else itemColor(i)
            val w = i.width
            val d = i.depth
            val h = i.height
            when (i.category) {
                "sofa",
                "chair" -> {
                    box(i, 0.0, 0.0, w, d, 0.0, h * .45, color)
                    box(i, 0.0, 0.0, w, d * .16, h * .45, h * .55, color)
                    box(i, 0.0, d * .16, w * .1, d * .84, h * .45, h * .3, color)
                    box(i, w * .9, d * .16, w * .1, d * .84, h * .45, h * .3, color)
                }
                "table",
                "desk",
                "dining_table" -> {
                    box(i, 0.0, 0.0, w, d, h * .88, h * .12, color)
                    for (x in listOf(w * .07, w * .86)) for (z in listOf(d * .07, d * .86)) box(
                        i,
                        x,
                        z,
                        w * .07,
                        d * .07,
                        0.0,
                        h * .88,
                        color,
                    )
                }
                "bed" -> {
                    box(i, 0.0, 0.0, w, d, 0.0, h * .55, color)
                    box(i, 0.0, 0.0, w, d * .08, h * .55, h * .45, color)
                    box(i, w * .1, d * .14, w * .8, d * .25, h * .55, h * .07, Color(0xffe8e2d7))
                }
                "lamp" -> {
                    box(i, w * .1, d * .1, w * .8, d * .8, 0.0, h * .04, color)
                    box(i, w * .46, d * .46, w * .08, d * .08, h * .04, h * .7, color)
                    box(i, 0.0, 0.0, w, d, h * .74, h * .26, Color(0xffe1cda6))
                }
                else -> box(i, 0.0, 0.0, w, d, 0.0, h, color)
            }
        }
        val ordered =
            result.sortedWith(
                compareBy<Face> { if (it.item?.category == "rug") 0 else 1 }.thenBy { it.depth },
            )
        faces = ordered
        ordered.forEach { f ->
            drawPath(path(f.points), f.color)
            drawPath(path(f.points), Color.Black.copy(alpha = .08f), style = Stroke(.8f))
        }
    }
}

private fun Color.copyShade(s: Float) = Color(red * s, green * s, blue * s, alpha)

private fun path(ps: List<Offset>) =
    Path().apply {
        moveTo(ps[0].x, ps[0].y)
        ps.drop(1).forEach { lineTo(it.x, it.y) }
        close()
    }

private fun inside(p: Offset, ps: List<Offset>): Boolean {
    var c = false
    var j = ps.size - 1
    for (i in ps.indices) {
        val a = ps[i]
        val b = ps[j]
        if ((a.y > p.y) != (b.y > p.y) && p.x < (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x)
            c = !c
        j = i
    }
    return c
}
