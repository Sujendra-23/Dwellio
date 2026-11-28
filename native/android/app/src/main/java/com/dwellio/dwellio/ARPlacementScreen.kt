@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)

package com.dwellio.dwellio

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.net.Uri
import android.opengl.GLES11Ext
import android.opengl.GLES30 as GL
import android.opengl.GLSurfaceView
import android.opengl.Matrix
import android.view.MotionEvent
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.core.content.ContextCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.google.ar.core.*
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer
import java.util.concurrent.atomic.AtomicReference
import javax.microedition.khronos.egl.EGLConfig
import javax.microedition.khronos.opengles.GL10
import kotlin.math.*
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext

@Composable
fun ARPlacementScreen(
    store: AppStore,
    p: Project,
    onSaved: (Project) -> Unit = {},
    onDismiss: () -> Unit,
) {
    val appState by store.state.collectAsStateWithLifecycle()
    val context = LocalContext.current
    val activity = context.arActivity()
    val lifecycle = LocalLifecycleOwner.current
    val base = remember(p.id) { p }
    val draft = remember { appState.projects.none { it.id == p.id } }
    var design by remember {
        mutableStateOf(
            if (draft && !base.current.spec.scanEstimated) base.current
            else liveCameraVersion(base.current, store.catalog),
        )
    }
    val eligible = remember(design.items) { design.items.filter { it.dimensionsVerified } }
    val preferences = remember { context.getSharedPreferences("live-camera", 0) }
    var agreed by remember { mutableStateOf(preferences.getBoolean("ar-disclosure", false)) }
    var attempt by remember { mutableIntStateOf(0) }
    var session by remember { mutableStateOf<Session?>(null) }
    var install by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var notice by remember { mutableStateOf<String?>(null) }
    var tracking by remember { mutableStateOf("Move the phone slowly in a well-lit room.") }
    var anchored by remember { mutableStateOf(false) }
    var goodTracking by remember { mutableStateOf(false) }
    var canPlace by remember { mutableStateOf(false) }
    var selected by remember { mutableStateOf(eligible.firstOrNull()?.id) }
    var wholeRoom by remember { mutableStateOf(true) }
    var style by remember { mutableStateOf(design.spec.style) }
    var roomType by remember { mutableStateOf(design.spec.type) }
    var budgetText by remember { mutableStateOf(design.spec.budget.toInt().toString()) }
    var scanPreferences by remember { mutableStateOf(false) }
    var reviewDetails by remember { mutableStateOf(false) }
    var poses by remember { mutableStateOf(liveCameraPlacements(design, selected, true)) }
    var scanStage by remember {
        mutableIntStateOf(if (draft && !design.spec.scanEstimated) 0 else 3)
    }
    var corners by remember { mutableStateOf(emptyList<ScanPoint>()) }
    var measured by remember { mutableStateOf<MeasuredRoom?>(null) }
    var ceilingY by remember { mutableStateOf<Double?>(null) }
    var dirty by remember { mutableStateOf(false) }
    var leaving by remember { mutableStateOf(false) }
    var capturing by remember { mutableStateOf(false) }
    var shopping by remember { mutableStateOf<Product?>(null) }
    val rendererRef = remember(session) { arrayOfNulls<ARSceneRenderer>(1) }
    val surfaceRef = remember(session) { arrayOfNulls<GLSurfaceView>(1) }
    fun close() {
        if (dirty) leaving = true else onDismiss()
    }
    fun save(photo: ByteArray? = null) {
        store.run {
            try {
                val name =
                    if (photo == null) null
                    else withContext(Dispatchers.IO) { store.repo.photo(photo) }
                val saved = store.saveLiveCamera(base, design, poses, style, name)
                dirty = false
                onSaved(saved)
                onDismiss()
            } catch (e: Exception) {
                notice = "Could not save: ${e.message}"
            } finally {
                capturing = false
            }
        }
    }
    fun updatePoses(next: List<ARPlacement>) {
        poses = next
        rendererRef[0]?.placements?.set(next)
        dirty = anchored
    }
    val permission =
        rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
            if (granted) attempt++
            else error = "Allow camera access in Android Settings, then retry Live camera."
        }
    LaunchedEffect(attempt, agreed) {
        if (!agreed || activity == null || session != null) return@LaunchedEffect
        error = null
        install = false
        try {
            var availability = ArCoreApk.getInstance().checkAvailability(context)
            repeat(10) {
                if (availability.isTransient) {
                    delay(400)
                    availability = ArCoreApk.getInstance().checkAvailability(context)
                }
            }
            if (!availability.isSupported) {
                error =
                    "AR tracking isn't available on this device. Use the interactive 3D view instead."
                return@LaunchedEffect
            }
            if (availability != ArCoreApk.Availability.SUPPORTED_INSTALLED) {
                install = true
                return@LaunchedEffect
            }
            if (
                ContextCompat.checkSelfPermission(context, Manifest.permission.CAMERA) !=
                    PackageManager.PERMISSION_GRANTED
            ) {
                permission.launch(Manifest.permission.CAMERA)
                return@LaunchedEffect
            }
            val created = Session(context)
            created.configure(
                Config(created).apply {
                    planeFindingMode = Config.PlaneFindingMode.HORIZONTAL_AND_VERTICAL
                    lightEstimationMode = Config.LightEstimationMode.AMBIENT_INTENSITY
                    updateMode = Config.UpdateMode.LATEST_CAMERA_IMAGE
                },
            )
            session = created
        } catch (_: Exception) {
            error =
                "The AR camera could not start. Check camera permission and Google Play Services for AR, then retry."
        }
    }
    val boundSession = session
    DisposableEffect(lifecycle, boundSession) {
        var resumed = false
        fun resume() {
            if (boundSession != null && !resumed)
                try {
                    boundSession.resume()
                    surfaceRef[0]?.onResume()
                    resumed = true
                } catch (_: Exception) {
                    error = "Camera unavailable. Close other camera apps and retry."
                }
            else if (agreed && boundSession == null) attempt++
        }
        val observer = LifecycleEventObserver { _, event ->
            when (event) {
                Lifecycle.Event.ON_RESUME -> resume()
                Lifecycle.Event.ON_PAUSE -> {
                    surfaceRef[0]?.onPause()
                    if (resumed) boundSession?.pause()
                    resumed = false
                    goodTracking = false
                }
                else -> {}
            }
        }
        lifecycle.lifecycle.addObserver(observer)
        if (lifecycle.lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED)) resume()
        onDispose {
            lifecycle.lifecycle.removeObserver(observer)
            surfaceRef[0]?.onPause()
            runCatching { boundSession?.pause() }
            rendererRef[0]?.detach()
            runCatching { boundSession?.close() }
            surfaceRef[0] = null
            rendererRef[0] = null
        }
    }
    BackHandler { close() }
    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("Live camera") },
                navigationIcon = {
                    IconButton({ close() }) { Icon(Icons.Default.Close, "Close live camera") }
                },
                actions = {
                    if (scanStage == 3)
                        TextButton({
                            rendererRef[0]?.scanCommand?.set("restart")
                            scanStage = 0
                            anchored = false
                            notice = null
                        }) {
                            Text("Scan room")
                        }
                },
            )
        },
    ) { padding ->
        Column(Modifier.fillMaxSize().padding(padding)) {
            if (!agreed || error != null || install) {
                Column(
                    Modifier.fillMaxHeight()
                        .widthIn(max = 640.dp)
                        .fillMaxWidth()
                        .align(Alignment.CenterHorizontally)
                        .verticalScroll(rememberScrollState())
                        .padding(24.dp),
                    verticalArrangement = Arrangement.spacedBy(16.dp),
                ) {
                    Icon(
                        Icons.Default.ViewInAr,
                        null,
                        Modifier.size(48.dp),
                        tint = MaterialTheme.colorScheme.primary,
                    )
                    Text(
                        "Scan your room",
                        style = MaterialTheme.typography.headlineMedium,
                    )
                    Text(
                        "Mark the floor corners and ceiling edge. Review the size, then try furniture live.",
                    )
                    Text(
                        "No photo or account needed. Camera frames stay on this phone. Sizes are estimates; check clearances before buying.",
                    )
                    Text(
                        "This application runs on Google Play Services for AR (ARCore), which is provided by Google and governed by the Google Privacy Policy.",
                        style = MaterialTheme.typography.bodySmall,
                    )
                    TextButton({
                        context.startActivity(
                            Intent(
                                Intent.ACTION_VIEW,
                                Uri.parse("https://policies.google.com/privacy"),
                            ),
                        )
                    }) {
                        Text("Google Privacy Policy")
                    }
                    error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
                    when {
                        install ->
                            Button({
                                try {
                                    if (
                                        ArCoreApk.getInstance().requestInstall(activity!!, true) ==
                                            ArCoreApk.InstallStatus.INSTALLED
                                    )
                                        attempt++
                                } catch (_: Exception) {
                                    error =
                                        "AR service installation was not completed. Plan and 3D remain available."
                                }
                            }) {
                                Text("Install / update AR service")
                            }
                        !agreed ->
                            Button({
                                preferences.edit().putBoolean("ar-disclosure", true).apply()
                                agreed = true
                                attempt++
                            }) {
                                Text("Open live camera")
                            }
                        else ->
                            Button({
                                session = null
                                attempt++
                            }) {
                                Text("Retry live camera")
                            }
                    }
                    OutlinedButton(onDismiss) { Text("Use Plan and 3D") }
                }
            } else if (session == null) {
                Box(Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.Center) {
                    Column(horizontalAlignment = Alignment.CenterHorizontally) {
                        CircularProgressIndicator()
                        Text("Opening live camera…", Modifier.padding(20.dp))
                    }
                }
            } else {
                Box(Modifier.weight(1f).fillMaxWidth()) {
                    AndroidView(
                        factory = { ctx ->
                            GLSurfaceView(ctx).apply {
                                setEGLContextClientVersion(3)
                                preserveEGLContextOnPause = true
                                keepScreenOn = true
                                val renderer =
                                    ARSceneRenderer(
                                        session!!,
                                        eligible,
                                        poses,
                                        selected,
                                        style,
                                        scanStage,
                                        {
                                            activity?.windowManager?.defaultDisplay?.rotation
                                                ?: android.view.Surface.ROTATION_0
                                        },
                                        { message, placed, normal, ready ->
                                            activity?.runOnUiThread {
                                                tracking = message
                                                anchored = placed
                                                goodTracking = normal
                                                canPlace = ready
                                            }
                                        },
                                        { next ->
                                            activity?.runOnUiThread {
                                                poses = next
                                                dirty = true
                                            }
                                        },
                                        { id ->
                                            activity?.runOnUiThread {
                                                selected = id
                                                rendererRef[0]?.selected?.set(id)
                                                store.catalog
                                                    .firstOrNull { product ->
                                                        product.id ==
                                                            eligible
                                                                .firstOrNull { it.id == id }
                                                                ?.productId
                                                    }
                                                    ?.let { shopping = it }
                                            }
                                        },
                                        { bytes ->
                                            activity?.runOnUiThread {
                                                if (bytes == null) {
                                                    capturing = false
                                                    notice =
                                                        "Wait for stable tracking, then try Save snapshot again."
                                                } else save(bytes)
                                            }
                                        },
                                        { points, room, ceiling, stage, message ->
                                            activity?.runOnUiThread {
                                                corners = points
                                                measured = room
                                                ceilingY = ceiling
                                                scanStage = stage
                                                notice = message
                                                if (points.isNotEmpty()) dirty = true
                                            }
                                        },
                                    )
                                rendererRef[0] = renderer
                                surfaceRef[0] = this
                                setRenderer(renderer)
                                setOnTouchListener { _, event ->
                                    if (event.action == MotionEvent.ACTION_UP && scanStage == 3) {
                                        renderer.tap.set(Pair(event.x, event.y))
                                        performClick()
                                    }
                                    true
                                }
                            }
                        },
                        modifier = Modifier.fillMaxSize(),
                    )
                    Icon(
                        Icons.Default.CenterFocusStrong,
                        "Aim at a room corner",
                        Modifier.align(Alignment.Center).size(36.dp),
                        tint = if (canPlace) Color(0xffbde3c6) else Color.White,
                    )
                    Text(
                        tracking,
                        Modifier.align(Alignment.TopCenter)
                            .padding(16.dp)
                            .background(
                                MaterialTheme.colorScheme.surface.copy(alpha = .95f),
                                MaterialTheme.shapes.medium,
                            )
                            .padding(12.dp),
                        style = MaterialTheme.typography.bodyMedium,
                    )
                }
                Column(
                    Modifier.fillMaxWidth()
                        .heightIn(max = 340.dp)
                        .verticalScroll(rememberScrollState())
                        .padding(horizontal = 16.dp, vertical = 8.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    if (scanStage < 3) {
                        Text(
                            when (scanStage) {
                                0 -> "Floor outline · ${corners.size} corners"
                                1 -> "Measure the ceiling height"
                                else -> "Review your measured room"
                            },
                            style = MaterialTheme.typography.titleMedium,
                        )
                        when (scanStage) {
                            0 -> {
                                Text(
                                    "Mark each floor corner in order, including alcoves. Tap Next when you have finished.",
                                    style = MaterialTheme.typography.bodySmall,
                                )
                                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                    Button(
                                        { rendererRef[0]?.scanCommand?.set("corner") },
                                        enabled = canPlace && corners.size < 12,
                                        modifier = Modifier.weight(1f),
                                    ) {
                                        Text("Mark corner")
                                    }
                                    OutlinedButton(
                                        { rendererRef[0]?.scanCommand?.set("undo") },
                                        enabled = corners.isNotEmpty(),
                                    ) {
                                        Text("Undo")
                                    }
                                    OutlinedButton(
                                        { rendererRef[0]?.scanCommand?.set("finish") },
                                        enabled = corners.size >= 3,
                                    ) {
                                        Text("Next")
                                    }
                                }
                            }
                            1 -> {
                                Text(
                                    "Mark where a wall meets the ceiling. This scan uses a level floor and one ceiling height.",
                                    style = MaterialTheme.typography.bodySmall,
                                )
                                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                    Button(
                                        { rendererRef[0]?.scanCommand?.set("height") },
                                        enabled = canPlace,
                                        modifier = Modifier.weight(1f),
                                    ) {
                                        Text("Mark ceiling edge")
                                    }
                                    OutlinedButton({
                                        rendererRef[0]?.scanCommand?.set("restart")
                                    }) {
                                        Text("Rescan")
                                    }
                                }
                            }
                            else ->
                                measured?.let { room ->
                                    val height = ((ceilingY ?: room.floorY) - room.floorY)
                                    Text(
                                        "${"%.2f".format(room.width/1000)} × ${"%.2f".format(room.length/1000)} m · ${"%.2f".format(height)} m high · ${"%.1f".format(room.area)} m²",
                                    )
                                    Text(
                                        "Floor + ceiling + ${room.outline.size} wall faces. Camera estimates; confirm corners and clearances.",
                                        style = MaterialTheme.typography.bodySmall,
                                    )
                                    TextButton({ reviewDetails = !reviewDetails }) {
                                        Text(
                                            if (reviewDetails) "Hide wall measurements"
                                            else "Wall measurements",
                                        )
                                    }
                                    if (reviewDetails)
                                        Text(
                                            room.wallLengths
                                                .mapIndexed { n, length ->
                                                    "Wall ${n+1}: ${"%.2f".format(length/1000)} × ${"%.2f".format(height)} m"
                                                }
                                                .joinToString("  ·  "),
                                            style = MaterialTheme.typography.bodySmall,
                                        )
                                    Row(
                                        Modifier.fillMaxWidth(),
                                        verticalAlignment = Alignment.CenterVertically,
                                    ) {
                                        Text(
                                            "$roomType · ${countryName(design.spec.country)}",
                                            Modifier.weight(1f),
                                            style = MaterialTheme.typography.bodyMedium,
                                        )
                                        TextButton({ scanPreferences = !scanPreferences }) {
                                            Text(if (scanPreferences) "Done" else "Change")
                                        }
                                    }
                                    Text(
                                        "Budget limit: ${money(budgetText.toDoubleOrNull(),design.spec.country)}",
                                        style = MaterialTheme.typography.bodySmall,
                                    )
                                    if (scanPreferences) {
                                        Choice("Room type", roomType, roomTypes) { roomType = it }
                                        CountryControl(design.spec.country) { country ->
                                            design =
                                                design.copy(
                                                    spec =
                                                        design.spec.copy(
                                                            country = country,
                                                            postal = "",
                                                        ),
                                                )
                                            budgetText = if (country == "IN") "50000" else "1500"
                                        }
                                        Field(
                                            "Budget (${if(design.spec.country=="IN") "INR" else "USD"})",
                                            budgetText,
                                            true,
                                        ) {
                                            budgetText = it
                                        }
                                    }
                                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                        Button(
                                            {
                                                runCatching {
                                                    val spec =
                                                        room.spec(
                                                            design.spec.copy(
                                                                type = roomType,
                                                                budget = budgetText.toDouble(),
                                                            ),
                                                            ceilingY!!,
                                                        )
                                                    design =
                                                        design.copy(
                                                            spec = spec,
                                                            items =
                                                                plan(
                                                                    spec,
                                                                    design.items.filter {
                                                                        it.locked
                                                                    },
                                                                    store.catalog,
                                                                ),
                                                            arPlacements = emptyList(),
                                                        )
                                                    selected = design.items.firstOrNull()?.id
                                                    wholeRoom = true
                                                    poses = initialARPlacements(design)
                                                    rendererRef[0]
                                                        ?.sceneItems
                                                        ?.set(
                                                            design.items.filter {
                                                                it.dimensionsVerified
                                                            },
                                                        )
                                                    rendererRef[0]?.placements?.set(poses)
                                                    rendererRef[0]?.selected?.set(selected)
                                                    rendererRef[0]?.scanCommand?.set("accept")
                                                    scanStage = 3
                                                    dirty = true
                                                }
                                                    .onFailure { notice = it.message }
                                            },
                                            modifier = Modifier.weight(1f),
                                        ) {
                                            Text("Try furniture")
                                        }
                                        OutlinedButton({
                                            rendererRef[0]?.scanCommand?.set("restart")
                                        }) {
                                            Text("Rescan")
                                        }
                                    }
                                }
                        }
                    } else {
                        if (eligible.isEmpty())
                            Text(
                                "No catalog pieces fit this scan and budget. Save the room, then adjust the budget or add measured furniture.",
                                style = MaterialTheme.typography.bodySmall,
                            )
                        Row(
                            Modifier.horizontalScroll(rememberScrollState()),
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                        ) {
                            styles.forEach { value ->
                                FilterChip(
                                    selected = style == value,
                                    onClick = {
                                        style = value
                                        rendererRef[0]?.style?.set(value)
                                        dirty = anchored
                                    },
                                    label = { Text(value) },
                                )
                            }
                        }
                        Row(
                            Modifier.horizontalScroll(rememberScrollState()),
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                        ) {
                            FilterChip(
                                selected = wholeRoom,
                                onClick = {
                                    wholeRoom = !wholeRoom
                                    updatePoses(liveCameraPlacements(design, selected, wholeRoom))
                                },
                                label = { Text(if (wholeRoom) "Full layout" else "One piece") },
                            )
                            eligible.forEach { item ->
                                FilterChip(
                                    selected = selected == item.id,
                                    onClick = {
                                        selected = item.id
                                        rendererRef[0]?.selected?.set(item.id)
                                        if (!wholeRoom)
                                            updatePoses(
                                                liveCameraPlacements(design, item.id, false),
                                            )
                                    },
                                    label = { Text(item.name.take(28)) },
                                )
                            }
                        }
                        Row(
                            Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                        ) {
                            Button(
                                {
                                    if (anchored) save() else rendererRef[0]?.placeCentre?.set(true)
                                },
                                enabled =
                                    (anchored && goodTracking || !anchored && canPlace) &&
                                        !capturing,
                                modifier = Modifier.weight(1f),
                            ) {
                                Text(if (anchored) "Save room" else "Place here")
                            }
                            OutlinedButton(
                                {
                                    capturing = true
                                    rendererRef[0]?.capture?.set(true)
                                },
                                enabled = anchored && goodTracking && !capturing,
                            ) {
                                Icon(Icons.Default.PhotoCamera, null)
                                Text("Snapshot")
                            }
                        }
                        Row(
                            Modifier.horizontalScroll(rememberScrollState()),
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                        ) {
                            TextButton(
                                {
                                    updatePoses(
                                        poses.map {
                                            if (it.itemId == selected)
                                                it.copy(rotation = (it.rotation + 90) % 360)
                                            else it
                                        },
                                    )
                                },
                                enabled = selected != null,
                            ) {
                                Text("Rotate piece")
                            }
                            TextButton(
                                {
                                    rendererRef[0]?.resetOrigin?.set(true)
                                    anchored = false
                                },
                                enabled = anchored,
                            ) {
                                Text("Reposition layout")
                            }
                            val product =
                                store.catalog.firstOrNull {
                                    it.id == eligible.firstOrNull { it.id == selected }?.productId
                                }
                            if (product != null)
                                TextButton({ shopping = product }) { Text("Shop selected") }
                        }
                        val report = fit(design.spec, liveCameraItems(design, poses))
                        if (report.conflicts.isNotEmpty())
                            Text(
                                "${report.conflicts.size} fit issues: ${report.conflicts.first()}",
                                color = MaterialTheme.colorScheme.error,
                                style = MaterialTheme.typography.bodySmall,
                            )
                        Text(
                            "Live dimension models · illustrative style colors · frames stay on this phone",
                            style = MaterialTheme.typography.bodySmall,
                        )
                    }
                    notice?.let {
                        Text(
                            it,
                            color = MaterialTheme.colorScheme.error,
                            style = MaterialTheme.typography.bodySmall,
                        )
                    }
                }
            }
        }
    }
    if (leaving)
        AlertDialog(
            onDismissRequest = { leaving = false },
            title = { Text("Save this live design?") },
            text = {
                Text(
                    "The measured layout stays on this phone. Re-align the furniture next time you open the camera.",
                )
            },
            confirmButton = {
                TextButton(
                    {
                        leaving = false
                        save()
                    },
                    enabled = anchored && scanStage == 3,
                ) {
                    Text("Save")
                }
            },
            dismissButton = {
                Row {
                    TextButton(onDismiss) { Text("Discard") }
                    TextButton({ leaving = false }) { Text("Keep editing") }
                }
            },
        )
    shopping?.let { product ->
        Dialog(
            onDismissRequest = { shopping = null },
            properties = DialogProperties(usePlatformDefaultWidth = false),
        ) {
            Surface(Modifier.fillMaxSize()) {
                ShoppingScreen(product, design.spec.postal, appState.service, { shopping = null }) {
                    notice = it
                }
            }
        }
    }
}

/** Continuous local AR camera, guided room measurement and measured furniture. */
private class ARSceneRenderer(
    private val session: Session,
    items: List<SceneItem>,
    initial: List<ARPlacement>,
    selectedId: String?,
    initialStyle: String,
    initialScanStage: Int,
    private val displayRotation: () -> Int,
    private val status: (String, Boolean, Boolean, Boolean) -> Unit,
    private val changed: (List<ARPlacement>) -> Unit,
    private val productTap: (String) -> Unit,
    private val snapshot: (ByteArray?) -> Unit,
    private val scanChanged: (List<ScanPoint>, MeasuredRoom?, Double?, Int, String?) -> Unit,
) : GLSurfaceView.Renderer {
    val sceneItems = AtomicReference(items)
    private val items
        get() = sceneItems.get()

    val style = AtomicReference(initialStyle)
    val placeCentre = AtomicReference(false)
    val scanCommand = AtomicReference<String?>(null)
    private var scanStage = initialScanStage
    private val cornerAnchors = mutableListOf<Anchor>()
    private var measuredRoom: MeasuredRoom? = null
    private var ceilingY: Double? = null
    val placements = AtomicReference(initial)
    val selected = AtomicReference(selectedId)
    val tap = AtomicReference<Pair<Float, Float>?>(null)
    val capture = AtomicReference(false)
    val resetOrigin = AtomicReference(false)
    private var origin: Anchor? = null
    private var texture = 0
    private var backgroundProgram = 0
    private var boxProgram = 0
    private var width = 1
    private var height = 1
    private val projection = FloatArray(16)
    private val view = FloatArray(16)
    private val vp = FloatArray(16)
    private val anchorMatrix = FloatArray(16)
    private val quad = buffer(floatArrayOf(-1f, -1f, 1f, -1f, -1f, 1f, 1f, 1f))
    private val uv = buffer(FloatArray(8))
    private val cube = buffer(cubeVertices())
    private var lastStatus = ""
    private var lastUpdate = 0L
    private var geometryChanged = true

    override fun onSurfaceCreated(gl: GL10?, config: EGLConfig?) {
        try {
            val textures = IntArray(1)
            GL.glGenTextures(1, textures, 0)
            texture = textures[0]
            GL.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, texture)
            GL.glTexParameteri(
                GLES11Ext.GL_TEXTURE_EXTERNAL_OES,
                GL.GL_TEXTURE_MIN_FILTER,
                GL.GL_LINEAR,
            )
            GL.glTexParameteri(
                GLES11Ext.GL_TEXTURE_EXTERNAL_OES,
                GL.GL_TEXTURE_MAG_FILTER,
                GL.GL_LINEAR,
            )
            backgroundProgram =
                program(
                    "#version 300 es\nlayout(location=0) in vec2 p;layout(location=1) in vec2 uv;out vec2 t;void main(){gl_Position=vec4(p,0.0,1.0);t=uv;}",
                    "#version 300 es\n#extension GL_OES_EGL_image_external_essl3 : require\nprecision mediump float;in vec2 t;uniform samplerExternalOES camera;out vec4 c;void main(){c=texture(camera,t);}",
                )
            boxProgram =
                program(
                    "#version 300 es\nlayout(location=0) in vec3 p;layout(location=1) in vec3 n;uniform mat4 mvp;uniform mat4 model;out float light;void main(){gl_Position=mvp*vec4(p,1.0);vec3 normal=normalize(mat3(model)*n);light=.55+.45*max(dot(normal,normalize(vec3(.3,1.0,.5))),0.0);}",
                    "#version 300 es\nprecision mediump float;in float light;uniform vec3 color;out vec4 c;void main(){c=vec4(color*light,1.0);}",
                )
            GL.glClearColor(0f, 0f, 0f, 1f)
        } catch (_: Exception) {
            status("The AR renderer could not start. Return to 3D and retry.", false, false, false)
        }
    }

    override fun onSurfaceChanged(gl: GL10?, w: Int, h: Int) {
        width = w
        height = h
        GL.glViewport(0, 0, w, h)
        geometryChanged = true
    }

    override fun onDrawFrame(gl: GL10?) {
        try {
            GL.glClear(GL.GL_COLOR_BUFFER_BIT or GL.GL_DEPTH_BUFFER_BIT)
            if (texture == 0 || backgroundProgram == 0 || boxProgram == 0) return
            session.setDisplayGeometry(displayRotation(), width, height)
            session.setCameraTextureName(texture)
            val frame = session.update()
            if (frame.timestamp == 0L) return
            if (frame.hasDisplayGeometryChanged() || geometryChanged) {
                quad.position(0)
                uv.position(0)
                frame.transformCoordinates2d(
                    Coordinates2d.OPENGL_NORMALIZED_DEVICE_COORDINATES,
                    quad,
                    Coordinates2d.TEXTURE_NORMALIZED,
                    uv,
                )
                geometryChanged = false
            }
            GL.glDisable(GL.GL_DEPTH_TEST)
            GL.glDepthMask(false)
            GL.glUseProgram(backgroundProgram)
            GL.glActiveTexture(GL.GL_TEXTURE0)
            GL.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, texture)
            GL.glUniform1i(GL.glGetUniformLocation(backgroundProgram, "camera"), 0)
            quad.position(0)
            uv.position(0)
            GL.glVertexAttribPointer(0, 2, GL.GL_FLOAT, false, 0, quad)
            GL.glEnableVertexAttribArray(0)
            GL.glVertexAttribPointer(1, 2, GL.GL_FLOAT, false, 0, uv)
            GL.glEnableVertexAttribArray(1)
            GL.glDrawArrays(GL.GL_TRIANGLE_STRIP, 0, 4)
            GL.glDisableVertexAttribArray(0)
            GL.glDisableVertexAttribArray(1)
            GL.glDepthMask(true)
            val camera = frame.camera
            val stable = camera.trackingState == TrackingState.TRACKING
            camera.getProjectionMatrix(projection, 0, .05f, 150f)
            camera.getViewMatrix(view, 0)
            Matrix.multiplyMM(vp, 0, projection, 0, view, 0)
            GL.glEnable(GL.GL_DEPTH_TEST)
            GL.glUseProgram(boxProgram)
            val floorHit = if (stable) surfaceHit(frame, width / 2f, height / 2f) else null
            val heightHit =
                if (stable && measuredRoom != null)
                    frame.hitTest(width / 2f, height / 2f).firstOrNull {
                        val plane = it.trackable as? Plane
                        plane != null &&
                            plane.trackingState == TrackingState.TRACKING &&
                            plane.isPoseInPolygon(it.hitPose) &&
                            plane.type != Plane.Type.HORIZONTAL_UPWARD_FACING &&
                            (it.hitPose.ty() - measuredRoom!!.floorY) in 1.8..6.0
                    }
                else null
            scanCommand.getAndSet(null)?.let { command ->
                try {
                    when (command) {
                        "restart" -> {
                            origin?.detach()
                            origin = null
                            cornerAnchors.forEach { it.detach() }
                            cornerAnchors.clear()
                            measuredRoom = null
                            ceilingY = null
                            scanStage = 0
                        }
                        "corner" -> {
                            require(stable && floorHit != null) {
                                "Aim at a detected floor corner and wait for steady tracking."
                            }
                            require(cornerAnchors.size < 12) { "A scan supports up to 12 corners." }
                            require(
                                cornerAnchors.all {
                                    hypot(
                                        (it.pose.tx() - floorHit.hitPose.tx()).toDouble(),
                                        (it.pose.tz() - floorHit.hitPose.tz()).toDouble(),
                                    ) >= .2
                                },
                            ) {
                                "That corner is already marked. Aim at the next corner or tap Next to close the outline."
                            }
                            cornerAnchors += floorHit.createAnchor()
                        }
                        "undo" ->
                            if (cornerAnchors.isNotEmpty())
                                cornerAnchors.removeAt(cornerAnchors.lastIndex).detach()
                        "finish" -> {
                            require(
                                cornerAnchors.all { it.trackingState == TrackingState.TRACKING },
                            ) {
                                "Move back toward the marked corners to restore tracking."
                            }
                            measuredRoom = measureRoom(scanPoints())
                            scanStage = 1
                        }
                        "height" -> {
                            require(
                                cornerAnchors.all { it.trackingState == TrackingState.TRACKING },
                            ) {
                                "Return toward the marked floor corners to restore tracking, or rescan."
                            }
                            require(heightHit != null) {
                                "Aim at a tracked wall's ceiling edge. Move slowly so the wall is detected."
                            }
                            measuredRoom = measureRoom(scanPoints())
                            ceilingY = heightHit.hitPose.ty().toDouble()
                            measuredRoom!!.spec(RoomSpec(), ceilingY!!)
                            scanStage = 2
                        }
                        "accept" -> {
                            val room = measuredRoom ?: error("Finish the room scan first.")
                            require(stable) {
                                "Wait for steady tracking before placing the design."
                            }
                            val angle = room.yaw
                            val c = cos(angle)
                            val sn = sin(angle)
                            val x = room.originX + c * room.width / 2000 + sn * room.length / 2000
                            val z = room.originZ - sn * room.width / 2000 + c * room.length / 2000
                            origin?.detach()
                            origin =
                                session.createAnchor(
                                    Pose(
                                        floatArrayOf(
                                            x.toFloat(),
                                            room.floorY.toFloat(),
                                            z.toFloat(),
                                        ),
                                        floatArrayOf(
                                            0f,
                                            sin(angle / 2).toFloat(),
                                            0f,
                                            cos(angle / 2).toFloat(),
                                        ),
                                    ),
                                )
                            scanStage = 3
                            changed(placements.get())
                        }
                    }
                    scanChanged(scanPoints(), measuredRoom, ceilingY, scanStage, null)
                } catch (e: Exception) {
                    scanChanged(
                        scanPoints(),
                        measuredRoom,
                        ceilingY,
                        scanStage,
                        e.message ?: "Try this scan point again.",
                    )
                }
            }
            if (resetOrigin.getAndSet(false)) {
                origin?.detach()
                origin = null
            }
            if (scanStage < 3) {
                tap.set(null)
                drawScan()
            } else {
                if (stable) {
                    val touch =
                        tap.getAndSet(null)
                            ?: if (placeCentre.getAndSet(false)) Pair(width / 2f, height / 2f)
                            else null
                    touch?.let { (x, y) ->
                        val picked =
                            origin
                                ?.takeIf { it.trackingState == TrackingState.TRACKING }
                                ?.let { hitModel(x, y, it.pose) }
                        if (picked != null) productTap(picked)
                        else
                            surfaceHit(frame, x, y)?.let { hit ->
                                if (origin == null) {
                                    origin =
                                        hit.trackable.createAnchor(
                                            levelPose(hit.hitPose, camera.pose),
                                        )
                                    changed(placements.get())
                                } else {
                                    val local = origin!!.pose.inverse().compose(hit.hitPose)
                                    if (abs(local.ty()) < .15) {
                                        val next =
                                            placements.get().map {
                                                if (it.itemId == selected.get())
                                                    it.copy(
                                                        x = round(local.tx() * 100.0) / 100,
                                                        z = round(local.tz() * 100.0) / 100,
                                                        visible = true,
                                                    )
                                                else it
                                            }
                                        placements.set(next)
                                        changed(next)
                                    }
                                }
                            }
                    }
                }
                if (stable) {
                    val pose =
                        origin?.takeIf { it.trackingState == TrackingState.TRACKING }?.pose
                            ?: if (origin == null) {
                                floorHit?.let { levelPose(it.hitPose, camera.pose) }
                                    ?: run {
                                        val estimated =
                                            camera.pose.transformPoint(floatArrayOf(0f, -.7f, -2f))
                                        levelPose(Pose.makeTranslation(estimated), camera.pose)
                                    }
                            } else null
                    pose?.let {
                        it.toMatrix(anchorMatrix, 0)
                        for (p in placements.get().filter { it.visible }) {
                            val item = items.firstOrNull { it.id == p.itemId } ?: continue
                            drawFurniture(item, p, itemMatrix(anchorMatrix, p))
                        }
                    }
                }
            }
            val root = origin
            val ready = stable && if (scanStage == 1) heightHit != null else floorHit != null
            val locked = stable && root?.trackingState == TrackingState.TRACKING && scanStage == 3
            val now = System.currentTimeMillis()
            if (now - lastUpdate > 250) {
                lastUpdate = now
                val message =
                    when {
                        !stable -> "Move slowly in a well-lit room to restore tracking."
                        scanStage == 0 && floorHit == null ->
                            "Aim at the floor and move sideways to find its surface."
                        scanStage == 0 -> "Floor found. Aim at a corner and tap Mark corner."
                        scanStage == 1 && heightHit == null ->
                            "Move toward a wall, then aim at its ceiling edge."
                        scanStage == 1 -> "Wall found. Mark the edge where it meets the ceiling."
                        scanStage == 2 -> "Review the scan before furniture is suggested."
                        root != null && !locked ->
                            "Return toward the scanned room to restore tracking."
                        root != null -> "Walk around your live design. Tap furniture to shop."
                        floorHit != null ->
                            "Floor found. Tap Place here to keep the furniture in this spot."
                        else -> "Approximate preview. Aim at the floor to place at measured scale."
                    }
                status(message, root != null && scanStage == 3, locked, ready)
            }
            if (capture.getAndSet(false)) snapshot(if (locked) captureFrame() else null)
        } catch (_: Exception) {
            if (capture.getAndSet(false)) snapshot(null)
            status(
                "Waiting for the camera. Move slowly, or close Live camera and retry.",
                origin != null,
                false,
                false,
            )
        }
    }

    private fun scanPoints() = cornerAnchors.map {
        ScanPoint(it.pose.tx().toDouble(), it.pose.ty().toDouble(), it.pose.tz().toDouble())
    }

    private fun levelPose(at: Pose, camera: Pose): Pose {
        val back = camera.getTransformedAxis(2, 1f)
        val yaw = atan2(back[0], back[2])
        return Pose(at.translation, floatArrayOf(0f, sin(yaw / 2), 0f, cos(yaw / 2)))
    }

    private fun drawScan() {
        val points = scanPoints()
        val color = floatArrayOf(.74f, .89f, .78f)
        for (p in points) {
            val matrix = FloatArray(16)
            Matrix.setIdentityM(matrix, 0)
            Matrix.translateM(matrix, 0, p.x.toFloat(), p.y.toFloat() + .025f, p.z.toFloat())
            Matrix.scaleM(matrix, 0, .055f, .05f, .055f)
            drawBox(matrix, color)
        }
        val count = if (scanStage > 0) points.size else points.size - 1
        for (n in 0 until count) {
            val a = points[n]
            val b = points[(n + 1) % points.size]
            val distance = hypot(b.x - a.x, b.z - a.z)
            val matrix = FloatArray(16)
            Matrix.setIdentityM(matrix, 0)
            Matrix.translateM(
                matrix,
                0,
                ((a.x + b.x) / 2).toFloat(),
                ((a.y + b.y) / 2 + .01).toFloat(),
                ((a.z + b.z) / 2).toFloat(),
            )
            Matrix.rotateM(
                matrix,
                0,
                (-atan2(b.z - a.z, b.x - a.x) * 180 / PI).toFloat(),
                0f,
                1f,
                0f,
            )
            Matrix.scaleM(matrix, 0, distance.toFloat(), .015f, .02f)
            drawBox(matrix, color)
        }
    }

    private fun drawBox(matrix: FloatArray, color: FloatArray) {
        val mvp = FloatArray(16)
        Matrix.multiplyMM(mvp, 0, vp, 0, matrix, 0)
        GL.glUniformMatrix4fv(GL.glGetUniformLocation(boxProgram, "mvp"), 1, false, mvp, 0)
        GL.glUniformMatrix4fv(GL.glGetUniformLocation(boxProgram, "model"), 1, false, matrix, 0)
        GL.glUniform3fv(GL.glGetUniformLocation(boxProgram, "color"), 1, color, 0)
        cube.position(0)
        GL.glVertexAttribPointer(0, 3, GL.GL_FLOAT, false, 24, cube)
        GL.glEnableVertexAttribArray(0)
        cube.position(3)
        GL.glVertexAttribPointer(1, 3, GL.GL_FLOAT, false, 24, cube)
        GL.glEnableVertexAttribArray(1)
        GL.glDrawArrays(GL.GL_TRIANGLES, 0, 36)
    }

    private fun surfaceHit(frame: Frame, x: Float, y: Float) =
        frame.hitTest(x, y).firstOrNull { hit ->
            val plane = hit.trackable as? Plane
            plane != null &&
                plane.type == Plane.Type.HORIZONTAL_UPWARD_FACING &&
                plane.trackingState == TrackingState.TRACKING &&
                plane.isPoseInPolygon(hit.hitPose)
        }

    private fun itemMatrix(root: FloatArray, p: ARPlacement) =
        root.copyOf().also {
            Matrix.translateM(it, 0, p.x.toFloat(), 0f, p.z.toFloat())
            Matrix.rotateM(it, 0, -p.rotation.toFloat(), 0f, 1f, 0f)
        }

    private fun drawFurniture(i: SceneItem, p: ARPlacement, root: FloatArray) {
        val w = i.width.toFloat() / 1000
        val d = i.depth.toFloat() / 1000
        val h = i.height.toFloat() / 1000
        val palette = liveStyleColors(style.get())
        fun rgb(hex: Int) =
            floatArrayOf(
                ((hex shr 16) and 255) / 255f,
                ((hex shr 8) and 255) / 255f,
                (hex and 255) / 255f,
            )
        val fabric = rgb(palette[0])
        val wood = rgb(palette[1])
        val accent = rgb(palette[2])
        fun box(
            x: Float,
            y: Float,
            z: Float,
            bw: Float,
            bh: Float,
            bd: Float,
            color: FloatArray = fabric,
        ) {
            val m = root.copyOf()
            Matrix.translateM(m, 0, x + bw / 2 - w / 2, y + bh / 2, z + bd / 2 - d / 2)
            Matrix.scaleM(m, 0, bw, bh, bd)
            drawBox(m, color)
        }
        when (i.category) {
            "sofa",
            "chair" -> {
                for (x in listOf(w * .08f, w * .86f)) for (z in listOf(d * .1f, d * .84f)) box(
                    x,
                    0f,
                    z,
                    w * .06f,
                    h * .18f,
                    d * .06f,
                    wood,
                )
                box(w * .03f, h * .16f, d * .03f, w * .94f, h * .25f, d * .94f, wood)
                val seats = if (i.category == "sofa") 3 else 1
                for (n in 0 until seats) box(
                    w * .11f + n * w * .78f / seats,
                    h * .4f,
                    d * .17f,
                    w * .78f / seats - .008f,
                    h * .15f,
                    d * .77f,
                )
                box(w * .06f, h * .41f, 0f, w * .88f, h * .59f, d * .17f)
                box(0f, h * .35f, d * .08f, w * .1f, h * .42f, d * .92f)
                box(w * .9f, h * .35f, d * .08f, w * .1f, h * .42f, d * .92f)
                if (i.category == "sofa")
                    box(w * .15f, h * .55f, d * .15f, w * .16f, h * .3f, d * .16f, accent)
            }
            "table",
            "desk",
            "dining_table" -> {
                box(0f, h * .91f, 0f, w, h * .09f, d, wood)
                for (x in listOf(w * .06f, w * .88f)) for (z in listOf(d * .07f, d * .86f)) box(
                    x,
                    0f,
                    z,
                    w * .06f,
                    h * .91f,
                    d * .07f,
                    wood,
                )
            }
            "bed" -> {
                box(0f, h * .12f, 0f, w, h * .3f, d, wood)
                box(w * .02f, h * .42f, d * .03f, w * .96f, h * .2f, d * .94f, accent)
                box(0f, h * .42f, 0f, w, h * .58f, d * .06f, wood)
                box(w * .03f, h * .62f, d * .33f, w * .94f, h * .03f, d * .62f)
                for (x in listOf(w * .08f, w * .54f)) box(
                    x,
                    h * .62f,
                    d * .1f,
                    w * .36f,
                    h * .07f,
                    d * .18f,
                    accent,
                )
            }
            "rug" -> {
                box(0f, 0f, 0f, w, h, d, accent)
                box(w * .05f, h, d * .06f, w * .9f, .003f, d * .88f, fabric)
            }
            "shelf",
            "wardrobe",
            "storage" -> {
                box(0f, 0f, 0f, w * .055f, h, d, wood)
                box(w * .945f, 0f, 0f, w * .055f, h, d, wood)
                box(0f, 0f, 0f, w, h, d * .04f, wood)
                for (n in 0..4) box(0f, n * h * .24f, 0f, w, h * .035f, d, wood)
            }
            "lamp" -> {
                box(w * .12f, 0f, d * .12f, w * .76f, h * .035f, d * .76f, wood)
                box(w * .47f, h * .035f, d * .47f, w * .06f, h * .7f, d * .06f, wood)
                box(0f, h * .735f, 0f, w, h * .265f, d, accent)
            }
            else -> box(0f, 0f, 0f, w, h, d, wood)
        }
    }

    private fun hitModel(x: Float, y: Float, pose: Pose): String? {
        val inverse = FloatArray(16)
        if (!Matrix.invertM(inverse, 0, vp, 0)) return null
        fun point(z: Float): FloatArray {
            val out = FloatArray(4)
            Matrix.multiplyMV(
                out,
                0,
                inverse,
                0,
                floatArrayOf(x / width * 2 - 1, 1 - y / height * 2, z, 1f),
                0,
            )
            for (i in 0..2) out[i] /= out[3]
            out[3] = 1f
            return out
        }
        val a = point(-1f)
        val b = point(1f)
        val root = FloatArray(16)
        pose.toMatrix(root, 0)
        var nearest = Float.POSITIVE_INFINITY
        var found: String? = null
        for (p in placements.get().filter { it.visible }) {
            val item = items.firstOrNull { it.id == p.itemId } ?: continue
            val inv = FloatArray(16)
            if (!Matrix.invertM(inv, 0, itemMatrix(root, p), 0)) continue
            val aa = FloatArray(4)
            val bb = FloatArray(4)
            Matrix.multiplyMV(aa, 0, inv, 0, a, 0)
            Matrix.multiplyMV(bb, 0, inv, 0, b, 0)
            val lo = floatArrayOf(-item.width.toFloat() / 2000, 0f, -item.depth.toFloat() / 2000)
            val hi =
                floatArrayOf(
                    item.width.toFloat() / 2000,
                    item.height.toFloat() / 1000,
                    item.depth.toFloat() / 2000,
                )
            var near = 0f
            var far = 1f
            var hit = true
            for (k in 0..2) {
                val delta = bb[k] - aa[k]
                if (abs(delta) < 1e-6) {
                    if (aa[k] < lo[k] || aa[k] > hi[k]) hit = false
                } else {
                    val t0 = (lo[k] - aa[k]) / delta
                    val t1 = (hi[k] - aa[k]) / delta
                    near = max(near, min(t0, t1))
                    far = min(far, max(t0, t1))
                    if (near > far) hit = false
                }
            }
            if (hit && near < nearest) {
                nearest = near
                found = item.id
            }
        }
        return found
    }

    private fun captureFrame(): ByteArray {
        val rgba = ByteBuffer.allocateDirect(width * height * 4)
        GL.glReadPixels(0, 0, width, height, GL.GL_RGBA, GL.GL_UNSIGNED_BYTE, rgba)
        val pixels = IntArray(width * height)
        for (y in 0 until height) for (x in 0 until width) {
            val at = (y * width + x) * 4
            pixels[(height - y - 1) * width + x] =
                android.graphics.Color.argb(
                    255,
                    rgba.get(at).toInt() and 255,
                    rgba.get(at + 1).toInt() and 255,
                    rgba.get(at + 2).toInt() and 255,
                )
        }
        val image = Bitmap.createBitmap(pixels, width, height, Bitmap.Config.ARGB_8888)
        val out = ByteArrayOutputStream()
        image.compress(Bitmap.CompressFormat.JPEG, 88, out)
        image.recycle()
        return out.toByteArray()
    }

    fun detach() {
        origin?.detach()
        origin = null
        cornerAnchors.forEach { it.detach() }
        cornerAnchors.clear()
    }

    companion object {
        private fun buffer(values: FloatArray): FloatBuffer =
            ByteBuffer.allocateDirect(values.size * 4)
                .order(ByteOrder.nativeOrder())
                .asFloatBuffer()
                .apply {
                    put(values)
                    position(0)
                }

        private fun program(vertex: String, fragment: String): Int {
            fun shader(type: Int, code: String): Int {
                val id = GL.glCreateShader(type)
                GL.glShaderSource(id, code)
                GL.glCompileShader(id)
                val status = IntArray(1)
                GL.glGetShaderiv(id, GL.GL_COMPILE_STATUS, status, 0)
                check(status[0] != 0) { "AR shader compilation failed" }
                return id
            }
            val p = GL.glCreateProgram()
            val v = shader(GL.GL_VERTEX_SHADER, vertex)
            val f = shader(GL.GL_FRAGMENT_SHADER, fragment)
            GL.glAttachShader(p, v)
            GL.glAttachShader(p, f)
            GL.glLinkProgram(p)
            val status = IntArray(1)
            GL.glGetProgramiv(p, GL.GL_LINK_STATUS, status, 0)
            GL.glDeleteShader(v)
            GL.glDeleteShader(f)
            check(status[0] != 0)
            return p
        }

        private fun cubeVertices(): FloatArray {
            val result = mutableListOf<Float>()
            val corners =
                arrayOf(
                    floatArrayOf(-.5f, -.5f, -.5f),
                    floatArrayOf(.5f, -.5f, -.5f),
                    floatArrayOf(.5f, .5f, -.5f),
                    floatArrayOf(-.5f, .5f, -.5f),
                    floatArrayOf(-.5f, -.5f, .5f),
                    floatArrayOf(.5f, -.5f, .5f),
                    floatArrayOf(.5f, .5f, .5f),
                    floatArrayOf(-.5f, .5f, .5f),
                )
            val faces =
                listOf(
                    intArrayOf(0, 3, 2, 1),
                    intArrayOf(4, 5, 6, 7),
                    intArrayOf(0, 4, 7, 3),
                    intArrayOf(1, 2, 6, 5),
                    intArrayOf(3, 7, 6, 2),
                    intArrayOf(0, 1, 5, 4),
                )
            val normals =
                listOf(
                    floatArrayOf(0f, 0f, -1f),
                    floatArrayOf(0f, 0f, 1f),
                    floatArrayOf(-1f, 0f, 0f),
                    floatArrayOf(1f, 0f, 0f),
                    floatArrayOf(0f, 1f, 0f),
                    floatArrayOf(0f, -1f, 0f),
                )
            faces.forEachIndexed { i, face ->
                for (j in listOf(0, 1, 2, 0, 2, 3)) {
                    result.addAll(corners[face[j]].toList())
                    result.addAll(normals[i].toList())
                }
            }
            return result.toFloatArray()
        }
    }
}

private tailrec fun android.content.Context.arActivity(): Activity? =
    when (this) {
        is Activity -> this
        is android.content.ContextWrapper -> baseContext.arActivity()
        else -> null
    }
