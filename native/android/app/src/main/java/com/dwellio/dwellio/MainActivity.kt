@file:OptIn(
    androidx.compose.material3.ExperimentalMaterial3Api::class,
    androidx.compose.foundation.layout.ExperimentalLayoutApi::class,
)

package com.dwellio.dwellio

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Bundle
import android.speech.RecognizerIntent
import android.speech.tts.TextToSpeech
import androidx.activity.ComponentActivity
import androidx.activity.compose.*
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.viewModels
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.grid.*
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.*
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.Saver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.*
import androidx.compose.ui.unit.dp
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import java.io.File
import java.util.Locale
import kotlinx.coroutines.*

class MainActivity : ComponentActivity() {
    private val store: AppStore by viewModels()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        setContent { Dwellio(store) }
    }
}

@Composable
fun Dwellio(store: AppStore) {
    val lifecycleOwner = LocalLifecycleOwner.current
    DisposableEffect(lifecycleOwner, store.account) {
        val observer = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_RESUME) store.account.refresh()
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose { lifecycleOwner.lifecycle.removeObserver(observer) }
    }
    val state by store.state.collectAsStateWithLifecycle()
    val message by store.message.collectAsStateWithLifecycle()
    val loaded by store.loaded.collectAsStateWithLifecycle()
    val loadError by store.loadError.collectAsStateWithLifecycle()
    val dark =
        when (state.theme) {
            "dark" -> true
            "light" -> false
            else -> isSystemInDarkTheme()
        }
    val colors =
        if (dark)
            darkColorScheme(
                primary = Color(0xffd3bce9),
                onPrimary = Color(0xff352344),
                primaryContainer = Color(0xff4f3e64),
                onPrimaryContainer = Color(0xffeedcff),
                onSurface = Color(0xffe8e1e7),
                onSurfaceVariant = Color(0xffcec4cf),
                surfaceVariant = Color(0xff49414b),
                surfaceContainer = Color(0xff211d24),
                surfaceContainerLow = Color(0xff1d1920),
                surfaceContainerHigh = Color(0xff2c2730),
                outlineVariant = Color(0xff4d4551),
                surface = Color(0xff171519),
                background = Color(0xff171519),
                secondaryContainer = Color(0xff3d3449),
            )
        else
            lightColorScheme(
                primary = plum,
                onPrimary = Color.White,
                primaryContainer = Color(0xffeadeef),
                onPrimaryContainer = Color(0xff30203f),
                onSurface = Color(0xff211d23),
                onSurfaceVariant = Color(0xff625966),
                surfaceContainer = Color(0xfff0ebe9),
                surfaceContainerLow = Color(0xfff6f1ee),
                surfaceContainerHigh = Color(0xffeae4e4),
                outlineVariant = Color(0xffd5ccd6),
                surface = Color(0xfffaf8f5),
                background = Color(0xfffaf8f5),
                secondaryContainer = Color(0xffeadeef),
                surfaceVariant = Color(0xffeee9e2),
            )
    MaterialTheme(colorScheme = colors) {
        val context = LocalContext.current
        SideEffect {
            (context as? Activity)?.window?.let { window ->
                androidx.core.view.WindowCompat.getInsetsController(window, window.decorView)
                    .apply {
                        isAppearanceLightStatusBars = !dark
                        isAppearanceLightNavigationBars = !dark
                    }
            }
        }
        var tab by rememberSaveable { mutableIntStateOf(0) }
        var roomId by rememberSaveable { mutableStateOf<String?>(null) }
        var liveDraft by remember { mutableStateOf<Project?>(null) }
        var form by
            rememberSaveable(
                stateSaver =
                    Saver<RoomSpec?, String>(
                        save = { value ->
                            value?.let { codec.encodeToString(RoomSpec.serializer(), it) } ?: ""
                        },
                        restore = {
                            if (it.isEmpty()) null
                            else codec.decodeFromString(RoomSpec.serializer(), it)
                        },
                    ),
            ) {
                mutableStateOf<RoomSpec?>(null)
            }
        var editing by rememberSaveable { mutableStateOf(false) }
        var catalogFor by rememberSaveable { mutableStateOf<String?>(null) }
        var replacing by rememberSaveable { mutableStateOf<String?>(null) }
        var shop by remember { mutableStateOf<Product?>(null) }
        var shopPostal by remember { mutableStateOf("") }
        var cameraUri by rememberSaveable { mutableStateOf<String?>(null) }
        var exportPath by rememberSaveable { mutableStateOf<String?>(null) }
        val snackbar = remember { SnackbarHostState() }
        LaunchedEffect(message) {
            message?.let {
                snackbar.showSnackbar(it)
                store.message.value = null
            }
        }
        val camera =
            rememberLauncherForActivityResult(ActivityResultContracts.TakePicture()) { success ->
                val uri = cameraUri?.let(android.net.Uri::parse)
                cameraUri = null
                if (uri != null)
                    store.run {
                        try {
                            if (success) {
                                val name =
                                    withContext(Dispatchers.IO) {
                                        store.repo.photo(
                                            store.repo.readBounded(uri, 15 * 1024 * 1024),
                                        )
                                    }
                                form =
                                    (form
                                            ?: RoomSpec(
                                                country = state.country,
                                                budget =
                                                    if (state.country == "IN") 50000.0 else 1500.0,
                                            ))
                                        .copy(photo = name)
                            }
                        } finally {
                            runCatching { context.contentResolver.delete(uri, null, null) }
                        }
                    }
            }
        val picker =
            rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
                uri?.let {
                    store.run {
                        val photo =
                            withContext(Dispatchers.IO) {
                                store.repo.photo(store.repo.readBounded(it, 15 * 1024 * 1024))
                            }
                        form =
                            (form
                                    ?: RoomSpec(
                                        country = state.country,
                                        budget = if (state.country == "IN") 50000.0 else 1500.0,
                                    ))
                                .copy(photo = photo)
                    }
                }
            }
        val importer =
            rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
                uri?.let {
                    store.run {
                        val p =
                            withContext(Dispatchers.IO) {
                                store.repo.import(store.repo.readBounded(it, 36 * 1024 * 1024))
                            }
                        store.set(
                            store.state.value.copy(
                                projects = listOf(p) + store.state.value.projects,
                            ),
                        )
                        roomId = p.id
                        store.message.value = "Room imported to this phone."
                    }
                }
            }
        val exporter =
            rememberLauncherForActivityResult(
                ActivityResultContracts.CreateDocument("application/octet-stream"),
            ) { uri ->
                val path = exportPath
                exportPath = null
                if (uri != null && path != null)
                    store.run {
                        withContext(Dispatchers.IO) {
                            context.contentResolver.openOutputStream(uri)!!.use { out ->
                                File(path).inputStream().use { it.copyTo(out) }
                            }
                        }
                        File(path).delete()
                        store.message.value = "Project backup exported."
                    }
            }
        fun launchCamera() {
            try {
                val dir = File(context.cacheDir, "camera").apply { mkdirs() }
                dir.listFiles()?.forEach { it.delete() }
                val uri =
                    FileProvider.getUriForFile(
                        context,
                        "${context.packageName}.files",
                        File(dir, "room.jpg"),
                    )
                cameraUri = uri.toString()
                camera.launch(uri)
            } catch (_: Exception) {
                cameraUri = null
                store.message.value = "The camera could not open. Choose a room photo or try again."
            }
        }
        val capturePermission =
            rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted
                ->
                if (granted) launchCamera()
                else
                    store.message.value =
                        "Allow camera access in Android settings to take a photo, or choose an existing photo."
            }
        fun capture() {
            if (
                ContextCompat.checkSelfPermission(context, Manifest.permission.CAMERA) ==
                    PackageManager.PERMISSION_GRANTED
            )
                launchCamera()
            else capturePermission.launch(Manifest.permission.CAMERA)
        }
        fun openShop(p: Product, postal: String = "") {
            shopPostal = postal
            shop = p
        }
        fun export(p: Project) {
            store.run {
                val file = withContext(Dispatchers.IO) { store.repo.export(p) }
                exportPath = file.path
                exporter.launch(
                    "${p.current.spec.name.replace(Regex("[^a-zA-Z0-9 _-]"),"").take(60).ifBlank{"Room"}}.dwellio",
                )
            }
        }
        val project = state.projects.firstOrNull { it.id == roomId }
        BackHandler(enabled = shop != null || catalogFor != null || project != null) {
            when {
                shop != null -> shop = null
                catalogFor != null -> {
                    catalogFor = null
                    replacing = null
                }
                else -> roomId = null
            }
        }
        Surface(Modifier.fillMaxSize()) {
            BoxWithConstraints {
                val wide = maxWidth >= 720.dp
                Scaffold(
                    snackbarHost = { SnackbarHost(snackbar) },
                    bottomBar = {
                        if (!wide && project == null && catalogFor == null && shop == null)
                            NavigationBar {
                                listOf(
                                        "Rooms" to Icons.Default.Home,
                                        "Discover" to Icons.Default.Chair,
                                        "Settings" to Icons.Default.Settings,
                                    )
                                    .forEachIndexed { i, pair ->
                                        NavigationBarItem(
                                            selected = tab == i,
                                            onClick = { tab = i },
                                            icon = { Icon(pair.second, null) },
                                            label = { Text(pair.first) },
                                        )
                                    }
                            }
                    },
                ) { padding ->
                    Row(Modifier.fillMaxSize().padding(padding)) {
                        if (wide && project == null && catalogFor == null && shop == null)
                            NavigationRail {
                                Spacer(Modifier.height(20.dp))
                                listOf(
                                        "Rooms" to Icons.Default.Home,
                                        "Discover" to Icons.Default.Chair,
                                        "Settings" to Icons.Default.Settings,
                                    )
                                    .forEachIndexed { i, pair ->
                                        NavigationRailItem(
                                            selected = tab == i,
                                            onClick = { tab = i },
                                            icon = { Icon(pair.second, null) },
                                            label = { Text(pair.first) },
                                        )
                                    }
                            }
                        if (!loaded)
                            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                                    if (loadError != null) {
                                        Text(
                                            "Couldn't open saved rooms",
                                            style = MaterialTheme.typography.titleLarge,
                                        )
                                        Text(loadError!!, Modifier.padding(20.dp))
                                        Text(
                                            "Keep the app installed. Your saved files are still on this phone.",
                                            Modifier.padding(20.dp),
                                        )
                                        Button({ store.retryLoad() }) { Text("Retry") }
                                    } else {
                                        CircularProgressIndicator()
                                        Text("Opening your saved rooms…", Modifier.padding(20.dp))
                                    }
                                }
                            }
                        else
                            when {
                                shop != null ->
                                    ShoppingScreen(
                                        shop!!,
                                        shopPostal,
                                        state.service,
                                        { shop = null },
                                        { store.message.value = it },
                                    )
                                catalogFor != null ->
                                    CatalogScreen(
                                        store.catalog,
                                        store.find(catalogFor!!).current.spec.country,
                                        true,
                                        {
                                            catalogFor = null
                                            replacing = null
                                        },
                                    ) { p ->
                                        store.run {
                                            val id = catalogFor!!
                                            val replace = replacing
                                            store.change(
                                                id,
                                                if (replace == null) "Added ${p.name}"
                                                else "Replaced furniture",
                                            ) { v ->
                                                require(v.items.size < 100 || replace != null) {
                                                    "A room can contain up to 100 items."
                                                }
                                                v.copy(
                                                    items =
                                                        if (replace == null)
                                                            v.items + SceneItem.from(p)
                                                        else
                                                            v.items.map {
                                                                if (it.id == replace)
                                                                    it.replacing(p)
                                                                else it
                                                            },
                                                )
                                            }
                                            catalogFor = null
                                            replacing = null
                                        }
                                    }
                                project != null ->
                                    EditorScreen(
                                        store,
                                        project,
                                        { roomId = null },
                                        {
                                            editing = true
                                            form = project.current.spec
                                        },
                                        {
                                            catalogFor = project.id
                                            replacing = it
                                        },
                                        { openShop(it, project.current.spec.postal) },
                                        { export(project) },
                                    )
                                tab == 0 ->
                                    RoomsScreen(
                                        store,
                                        state,
                                        { roomId = it.id },
                                        {
                                            editing = false
                                            form =
                                                defaultRoomSpec(
                                                    state.country,
                                                    store.account.state.value.profile,
                                                )
                                        },
                                        { importer.launch(arrayOf("*/*")) },
                                        {
                                            liveDraft =
                                                Project.create(
                                                    defaultRoomSpec(
                                                            state.country,
                                                            store.account.state.value.profile,
                                                        )
                                                        .copy(name = "My live room", photo = null),
                                                )
                                        },
                                    )
                                tab == 1 ->
                                    CatalogScreen(
                                        store.catalog,
                                        state.country,
                                        false,
                                        {},
                                        profile =
                                            store.account.state
                                                .collectAsStateWithLifecycle()
                                                .value
                                                .profile,
                                        service = state.service,
                                        onCountryChange = { country ->
                                            store.run {
                                                store.set(store.state.value.copy(country = country))
                                            }
                                        },
                                        onChoose = { product ->
                                            openShop(
                                                product,
                                                store.account.state.value.profile
                                                    ?.takeIf { it.country == product.country }
                                                    ?.postalCode
                                                    .orEmpty(),
                                            )
                                        },
                                    )
                                else ->
                                    SettingsScreen(
                                        store,
                                        state,
                                        { importer.launch(arrayOf("*/*")) },
                                        { roomId = it.id },
                                    )
                            }
                    }
                }
            }
        }
        liveDraft?.let { draft ->
            androidx.compose.ui.window.Dialog(
                onDismissRequest = {},
                properties =
                    androidx.compose.ui.window.DialogProperties(
                        usePlatformDefaultWidth = false,
                        dismissOnBackPress = false,
                    ),
            ) {
                Surface(Modifier.fillMaxSize()) {
                    ARPlacementScreen(store, draft, onSaved = { roomId = it.id }) {
                        liveDraft = null
                    }
                }
            }
        }
        form?.let { spec ->
            RoomForm(
                spec,
                store.repo,
                onDismiss = {
                    form = null
                    editing = false
                },
                onPhoto = {
                    picker.launch(
                        androidx.activity.result.PickVisualMediaRequest(
                            ActivityResultContracts.PickVisualMedia.ImageOnly,
                        ),
                    )
                },
                onCamera = { capture() },
                onSave = { s ->
                    store.run {
                        if (editing && project != null)
                            store.change(project.id, "Updated room brief") { it.copy(spec = s) }
                        else roomId = store.create(s).id
                        form = null
                        editing = false
                    }
                },
            )
        }
    }
}

@Composable
private fun RoomsScreen(
    store: AppStore,
    state: LocalState,
    onOpen: (Project) -> Unit,
    onNew: () -> Unit,
    onImport: () -> Unit,
    onLive: () -> Unit,
) {
    val rooms = state.projects.filter { !it.archived }
    var accountOpen by remember { mutableStateOf(false) }
    var roomOptions by remember { mutableStateOf(false) }
    LazyVerticalGrid(
        modifier = Modifier.testTag("roomsGrid"),
        columns = GridCells.Adaptive(300.dp),
        contentPadding = PaddingValues(20.dp),
        horizontalArrangement = Arrangement.spacedBy(16.dp),
        verticalArrangement = Arrangement.spacedBy(20.dp),
    ) {
        item(span = { GridItemSpan(maxLineSpan) }) {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Text(
                    "Dwellio",
                    style = MaterialTheme.typography.headlineSmall,
                    fontWeight = FontWeight.SemiBold,
                    color = MaterialTheme.colorScheme.primary,
                )
                Spacer(Modifier.weight(1f))
                IconButton({ accountOpen = true }) {
                    Icon(Icons.Default.AccountCircle, "Account (optional)")
                }
                Box {
                    IconButton({ roomOptions = true }) {
                        Icon(Icons.Default.MoreVert, "Room options")
                    }
                    DropdownMenu(roomOptions, { roomOptions = false }) {
                        DropdownMenuItem(
                            text = { Text("Import backup") },
                            onClick = {
                                roomOptions = false
                                onImport()
                            },
                        )
                    }
                }
            }
        }
        item(span = { GridItemSpan(maxLineSpan) }) {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(
                    "See furniture in your room",
                    style = MaterialTheme.typography.headlineLarge,
                    fontWeight = FontWeight.SemiBold,
                )
                Text(
                    "Start with your camera. No account needed.",
                    style = MaterialTheme.typography.bodyLarge,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
        item(span = { GridItemSpan(maxLineSpan) }) {
            RoomStartPanel(onLive, compact = rooms.isNotEmpty())
        }
        item(span = { GridItemSpan(maxLineSpan) }) {
            Column {
                HomeActionRow(
                    "Enter room size",
                    "Already measured? Start with three sizes.",
                    Icons.Default.Straighten,
                    onNew,
                )
                if (rooms.isEmpty()) {
                    HorizontalDivider(color = MaterialTheme.colorScheme.outlineVariant)
                    HomeActionRow(
                        "Try a sample room",
                        "Move furniture around before scanning your space.",
                        Icons.Default.TouchApp,
                        {
                            store.run {
                                val spec =
                                    demoSpec.copy(
                                        name = "Sample room",
                                        country = state.country,
                                        budget = if (state.country == "IN") 50000.0 else 1500.0,
                                    )
                                val sample =
                                    Project.create(
                                        spec,
                                        demoItems.map {
                                            it.copy(id = uid(), country = state.country)
                                        },
                                    )
                                store.set(
                                    store.state.value.copy(
                                        projects = listOf(sample) + store.state.value.projects,
                                    ),
                                )
                                onOpen(sample)
                            }
                        },
                        "trySample",
                    )
                }
            }
        }
        if (rooms.isNotEmpty())
            item(span = { GridItemSpan(maxLineSpan) }) {
                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(
                        "Your rooms",
                        style = MaterialTheme.typography.titleLarge,
                        fontWeight = FontWeight.SemiBold,
                    )
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        Icon(Icons.Default.PhonelinkLock, null, Modifier.size(16.dp))
                        Text(
                            "Saved on this phone",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                }
            }
        items(rooms, key = { it.id }) { p ->
            Card(
                onClick = { onOpen(p) },
                shape = RoundedCornerShape(16.dp),
                colors =
                    CardDefaults.cardColors(
                        containerColor = MaterialTheme.colorScheme.surfaceContainerLow,
                    ),
            ) {
                val v = p.current
                Box(
                    Modifier.fillMaxWidth()
                        .height(200.dp)
                        .background(MaterialTheme.colorScheme.surfaceContainer),
                ) {
                    if (v.image != null || v.spec.photo != null)
                        LocalPhoto(store.repo, v.image ?: v.spec.photo!!, Modifier.fillMaxSize())
                    else RoomVisual(v.spec, v.items, Modifier.fillMaxSize(), interactive = false)
                }
                Row(Modifier.padding(18.dp), verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(5.dp)) {
                        Text(v.spec.name, style = MaterialTheme.typography.titleLarge)
                        Text(
                            "${v.spec.type} · ${v.spec.style}",
                            style = MaterialTheme.typography.bodyMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        Text(
                            "${v.items.size} pieces · ${p.versions.size} ${if(p.versions.size == 1) "version" else "versions"}",
                            style = MaterialTheme.typography.labelMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                    Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null)
                }
            }
        }
    }
    if (accountOpen)
        androidx.compose.ui.window.Dialog(
            onDismissRequest = { accountOpen = false },
            properties =
                androidx.compose.ui.window.DialogProperties(usePlatformDefaultWidth = false),
        ) {
            Surface(Modifier.fillMaxSize()) { AccountScreen(store.account) { accountOpen = false } }
        }
}

@Composable
private fun HomeActionRow(
    title: String,
    detail: String,
    icon: androidx.compose.ui.graphics.vector.ImageVector,
    onClick: () -> Unit,
    tag: String = "",
) {
    Row(
        Modifier.fillMaxWidth()
            .then(if (tag.isEmpty()) Modifier else Modifier.testTag(tag))
            .clickable(role = androidx.compose.ui.semantics.Role.Button, onClick = onClick)
            .padding(vertical = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        Icon(icon, null, Modifier.size(24.dp), tint = MaterialTheme.colorScheme.primary)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text(title, style = MaterialTheme.typography.titleMedium)
            Text(
                detail,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
        Icon(
            Icons.AutoMirrored.Filled.KeyboardArrowRight,
            null,
            tint = MaterialTheme.colorScheme.onSurfaceVariant,
        )
    }
}

@Composable
private fun RoomStartPanel(onLive: () -> Unit, compact: Boolean = false) {
    val largeText = LocalDensity.current.fontScale > 1.3f
    Surface(
        shape = RoundedCornerShape(16.dp),
        color = MaterialTheme.colorScheme.surfaceContainerLow,
    ) {
        BoxWithConstraints {
            val wide = maxWidth >= 620.dp
            @Composable
            fun Preview(modifier: Modifier) {
                Column(modifier.background(MaterialTheme.colorScheme.surfaceContainer)) {
                    RoomVisual(
                        demoSpec,
                        demoItems,
                        Modifier.fillMaxWidth().height(if (wide) 248.dp else 190.dp),
                    )
                    Text(
                        "Sample layout · drag to look around",
                        Modifier.padding(horizontal = 18.dp, vertical = 10.dp),
                        style = MaterialTheme.typography.labelMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
            }
            @Composable
            fun Actions(modifier: Modifier) {
                Column(modifier.padding(20.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    if (!compact && !largeText)
                        Text(
                            "Try it in your space",
                            style = MaterialTheme.typography.titleLarge,
                            fontWeight = FontWeight.SemiBold,
                        )
                    if (!compact)
                        Text(
                            "Scan your room, then place furniture live.",
                            style = MaterialTheme.typography.bodyMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    Button(
                        onLive,
                        Modifier.fillMaxWidth().heightIn(min = 56.dp).testTag("liveCamera"),
                        shape = RoundedCornerShape(12.dp),
                    ) {
                        Icon(Icons.Default.ViewInAr, null)
                        Text("Live camera", Modifier.weight(1f).padding(horizontal = 12.dp))
                        Icon(Icons.AutoMirrored.Filled.ArrowForward, null)
                    }
                }
            }
            if (compact || largeText) Actions(Modifier.fillMaxWidth())
            else if (wide)
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Preview(Modifier.weight(1.1f))
                    Actions(Modifier.weight(1f))
                }
            else
                Column {
                    Preview(Modifier.fillMaxWidth())
                    Actions(Modifier.fillMaxWidth())
                }
        }
    }
}

@Composable
fun CatalogScreen(
    catalog: List<Product>,
    initialCountry: String,
    selecting: Boolean,
    onBack: () -> Unit,
    profile: DeliveryProfile? = null,
    service: ServiceSettings = ServiceSettings(),
    onCountryChange: (String) -> Unit = {},
    onChoose: (Product) -> Unit,
) {
    var query by rememberSaveable { mutableStateOf("") }
    var country by rememberSaveable { mutableStateOf(initialCountry) }
    var category by rememberSaveable { mutableStateOf("All") }
    val gridState = rememberLazyGridState()
    var recommendations by remember { mutableStateOf<List<ProductRecommendation>>(emptyList()) }
    var recommendationNotice by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(profile) { if (!selecting && profile != null) country = profile.country }
    val postal = profile?.takeIf { it.country == country }?.postalCode.orEmpty()
    LaunchedEffect(country, postal, service.url) {
        recommendations = countryRecommendations(catalog, country)
        recommendationNotice = null
        if (service.url.isNotBlank())
            try {
                val result =
                    withContext(Dispatchers.IO) {
                        DesignService(service).recommendations(country, postal)
                    }
                recommendations =
                    result.items.filter { row ->
                        catalog.any { it.id == row.productId && it.country == country } &&
                            row.reason.length <= 200 &&
                            row.deliveryStatus in listOf("postcode_match", "unconfirmed")
                    }
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                recommendationNotice =
                    "Using the country catalog. Delivery to this postal code could not be checked."
            }
    }
    val order = recommendations.mapIndexed { index, row -> row.productId to index }.toMap()
    LaunchedEffect(country, order.keys.toList()) { gridState.scrollToItem(0) }
    val choices =
        catalog
            .filter {
                it.country == country &&
                    (category == "All" || it.category == category) &&
                    ("${it.name} ${it.color} ${it.category}").contains(query, true)
            }
            .sortedBy { order[it.id] ?: Int.MAX_VALUE }
    Column {
        TopAppBar(
            title = { Text(if (selecting) "Choose a piece" else "Discover") },
            navigationIcon = {
                if (selecting)
                    IconButton(onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back") }
            },
        )
        LazyVerticalGrid(
            modifier = Modifier.weight(1f).testTag("catalogGrid"),
            state = gridState,
            columns =
                GridCells.Adaptive(if (LocalDensity.current.fontScale > 1.3f) 240.dp else 168.dp),
            contentPadding = PaddingValues(start = 20.dp, end = 20.dp, bottom = 24.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            item(span = { GridItemSpan(maxLineSpan) }) {
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    if (!selecting) {
                        Text(
                            profile
                                ?.takeIf { it.country == country }
                                ?.let { "For ${it.city}, ${countryName(country)}" }
                                ?: "Find your next piece",
                            style = MaterialTheme.typography.headlineSmall,
                            fontWeight = FontWeight.SemiBold,
                        )
                        CountryControl(country) {
                            country = it
                            category = "All"
                            onCountryChange(it)
                        }
                    }
                    OutlinedTextField(
                        query,
                        { query = it },
                        Modifier.fillMaxWidth(),
                        placeholder = { Text("Search furniture") },
                        leadingIcon = { Icon(Icons.Default.Search, null) },
                        trailingIcon = {
                            if (query.isNotEmpty())
                                IconButton({ query = "" }) {
                                    Icon(Icons.Default.Close, "Clear search")
                                }
                        },
                        shape = RoundedCornerShape(12.dp),
                        singleLine = true,
                    )
                    Row(
                        Modifier.horizontalScroll(rememberScrollState()),
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        (listOf("All") +
                                catalog
                                    .filter { it.country == country }
                                    .map { it.category }
                                    .distinct())
                            .forEach { c ->
                                FilterChip(
                                    selected = category == c,
                                    onClick = { category = c },
                                    label = { Text(c.replace('_', ' ')) },
                                    leadingIcon = {
                                        if (category == c)
                                            Icon(Icons.Default.Check, null, Modifier.size(18.dp))
                                    },
                                )
                            }
                    }
                    Text(
                        "${choices.size} pieces · ${countryName(country)}",
                        style = MaterialTheme.typography.titleSmall,
                    )
                    Text(
                        if (country !in listOf("IN", "US"))
                            "Our catalog currently covers India and the United States."
                        else if (postal.isNotBlank())
                            "Postal code $postal · confirm delivery with the seller"
                        else
                            "Approximate 3D models. Tap a piece to ${if(selecting) "add it" else "open its lowest listed price"}.",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    recommendationNotice?.let {
                        Text(
                            it,
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                }
            }
            if (choices.isEmpty())
                item(span = { GridItemSpan(maxLineSpan) }) {
                    Column(
                        Modifier.padding(vertical = 24.dp),
                        verticalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        Icon(
                            Icons.Default.SearchOff,
                            null,
                            Modifier.size(32.dp),
                            tint = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        Text("No matching pieces", style = MaterialTheme.typography.titleLarge)
                        Text(
                            "Try another search or browse all furniture.",
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        OutlinedButton({
                            query = ""
                            category = "All"
                        }) {
                            Text("Clear filters")
                        }
                    }
                }
            items(choices, key = { it.id }) { p ->
                Card(
                    onClick = { onChoose(p) },
                    shape = RoundedCornerShape(16.dp),
                    colors =
                        CardDefaults.cardColors(
                            containerColor = MaterialTheme.colorScheme.surfaceContainerLow,
                        ),
                ) {
                    val model = remember(p) { SceneItem.from(p).copy(x = 300.0, z = 300.0) }
                    RoomVisual(
                        RoomSpec(
                            width = maxOf(1800.0, model.width + 600),
                            length = maxOf(1500.0, model.depth + 600),
                            height = maxOf(1800.0, model.height),
                        ),
                        listOf(model),
                        Modifier.fillMaxWidth()
                            .height(145.dp)
                            .background(MaterialTheme.colorScheme.surfaceContainer),
                        onTap = { onChoose(p) },
                        interactive = false,
                    )
                    Column(
                        Modifier.padding(14.dp),
                        verticalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        Text(p.name, style = MaterialTheme.typography.titleSmall)
                        Text(
                            p.sizeLabel,
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        Text(
                            money(p.price, p.country),
                            style = MaterialTheme.typography.titleLarge,
                            fontWeight = FontWeight.SemiBold,
                        )
                        Text(
                            "${p.retailer} · recorded price",
                            style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                        recommendations
                            .firstOrNull { it.productId == p.id }
                            ?.takeIf { it.deliveryStatus == "postcode_match" }
                            ?.let {
                                Text(
                                    it.reason,
                                    style = MaterialTheme.typography.labelSmall,
                                    color = MaterialTheme.colorScheme.primary,
                                )
                            }
                        Row(
                            Modifier.padding(top = 4.dp),
                            horizontalArrangement = Arrangement.spacedBy(6.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Text(
                                if (selecting) "Add piece" else "View price",
                                style = MaterialTheme.typography.labelLarge,
                                color = MaterialTheme.colorScheme.primary,
                            )
                            Icon(
                                if (selecting) Icons.Default.Add else Icons.Default.OpenInNew,
                                null,
                                Modifier.size(16.dp),
                                tint = MaterialTheme.colorScheme.primary,
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
fun CountryControl(country: String, onChange: (String) -> Unit) {
    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        listOf("IN" to "India", "US" to "US").forEach { (c, label) ->
            FilterChip(selected = c == country, onClick = { onChange(c) }, label = { Text(label) })
        }
    }
}

@Composable
fun RoomForm(
    initial: RoomSpec,
    repo: Repository,
    onDismiss: () -> Unit,
    onPhoto: () -> Unit,
    onCamera: () -> Unit,
    onSave: (RoomSpec) -> Unit,
) {
    var name by rememberSaveable { mutableStateOf(initial.name) }
    var type by rememberSaveable { mutableStateOf(initial.type) }
    var country by rememberSaveable { mutableStateOf(initial.country) }
    var style by rememberSaveable { mutableStateOf(initial.style) }
    var width by rememberSaveable { mutableStateOf((initial.width / 10).toString()) }
    var length by rememberSaveable { mutableStateOf((initial.length / 10).toString()) }
    var height by rememberSaveable { mutableStateOf((initial.height / 10).toString()) }
    var budget by rememberSaveable { mutableStateOf(initial.budget.toString()) }
    var postal by rememberSaveable { mutableStateOf(initial.postal) }
    var notes by rememberSaveable { mutableStateOf(initial.notes) }
    var door by rememberSaveable { mutableStateOf(initial.doorMeasured) }
    var doorX by rememberSaveable { mutableStateOf((initial.doorX / 10).toString()) }
    var doorW by rememberSaveable { mutableStateOf((initial.doorWidth / 10).toString()) }
    var clear by rememberSaveable { mutableStateOf((initial.doorClearance / 10).toString()) }
    var error by rememberSaveable { mutableStateOf<String?>(null) }
    var details by rememberSaveable { mutableStateOf(false) }
    var photoOptions by rememberSaveable { mutableStateOf(initial.photo != null) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Room size") },
        text = {
            Column(
                Modifier.verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Text(
                    "Check the dimensions below. Everything else can be changed later.",
                    style = MaterialTheme.typography.bodyMedium,
                )
                Field("Width (cm)", width, true) { width = it }
                Field("Length (cm)", length, true) { length = it }
                Field("Height (cm)", height, true) { height = it }
                TextButton({ details = !details }, Modifier.testTag("roomMoreOptions")) {
                    Text(if (details) "Hide room options" else "More room options")
                    Icon(if (details) Icons.Default.ExpandLess else Icons.Default.ExpandMore, null)
                }
                if (details) {
                    Field("Room name", name) { name = it }
                    Choice("Room type", type, roomTypes) { type = it }
                    Choice("Style", style, styles) { style = it }
                    Text("Shopping region", style = MaterialTheme.typography.titleSmall)
                    CountryControl(country) {
                        if (country != it) postal = ""
                        country = it
                        budget = if (it == "IN") "50000" else "1500"
                    }
                    Field("Budget (${if(country=="IN") "INR" else "USD"})", budget, true) {
                        budget = it
                    }
                    Field("Postal code (optional)", postal) { postal = it }
                    OutlinedTextField(
                        notes,
                        { notes = it },
                        Modifier.fillMaxWidth(),
                        label = { Text("Notes (optional)") },
                        minLines = 2,
                    )
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Checkbox(door, { door = it })
                        Text("Add measured door clearance")
                    }
                    if (door) {
                        Text(
                            "Door is on the bottom edge of the plan.",
                            style = MaterialTheme.typography.bodySmall,
                        )
                        Field("Door left offset (cm)", doorX, true) { doorX = it }
                        Field("Door width (cm)", doorW, true) { doorW = it }
                        Field("Keep-clear depth (cm)", clear, true) { clear = it }
                    }
                }
                TextButton({ photoOptions = !photoOptions }) {
                    Text(if (photoOptions) "Hide photo options" else "Add a photo (optional)")
                }
                if (photoOptions) {
                    initial.photo?.let {
                        LocalPhoto(repo, it, Modifier.fillMaxWidth().height(120.dp))
                    }
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        OutlinedButton(onCamera) { Text("Take photo") }
                        OutlinedButton(onPhoto) { Text("Choose photo") }
                    }
                }
                Text(
                    "Use measured sizes for fit checks. Your room stays on this phone.",
                    style = MaterialTheme.typography.bodySmall,
                )
                error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
            }
        },
        confirmButton = {
            TextButton({
                try {
                    val s =
                        initial.copy(
                            name = name.trim(),
                            type = type,
                            country = country,
                            style = style,
                            outline =
                                if (
                                    width.toDouble() * 10 != initial.width ||
                                        length.toDouble() * 10 != initial.length
                                )
                                    emptyList()
                                else initial.outline,
                            scanEstimated =
                                initial.scanEstimated &&
                                    width.toDouble() * 10 == initial.width &&
                                    length.toDouble() * 10 == initial.length &&
                                    height.toDouble() * 10 == initial.height,
                            width = width.toDouble() * 10,
                            length = length.toDouble() * 10,
                            height = height.toDouble() * 10,
                            budget = budget.toDouble(),
                            postal = postal.trim(),
                            notes = notes,
                            doorMeasured = door,
                            doorX = if (door) doorX.toDouble() * 10 else initial.doorX,
                            doorWidth = if (door) doorW.toDouble() * 10 else initial.doorWidth,
                            doorClearance =
                                if (door) clear.toDouble() * 10 else initial.doorClearance,
                        )
                    s.validate()
                    onSave(s)
                } catch (e: Exception) {
                    val sizes = listOf(width, length, height).map { it.toDoubleOrNull() }
                    error =
                        if (sizes.any { it == null || !it.isFinite() || it !in 10.0..10000.0 })
                            "Enter width, length and height in centimetres, from 10 to 10,000."
                        else {
                            details = true
                            if (budget.toDoubleOrNull()?.let { it.isFinite() && it > 0 } != true)
                                "Enter a budget greater than zero."
                            else e.message ?: "Check the room options and try again."
                        }
                }
            }) {
                Text("Save room")
            }
        },
        dismissButton = { TextButton(onDismiss) { Text("Cancel") } },
    )
}

@Composable
fun Field(label: String, value: String, numeric: Boolean = false, onChange: (String) -> Unit) {
    OutlinedTextField(
        value,
        onChange,
        Modifier.fillMaxWidth(),
        label = { Text(label) },
        singleLine = true,
        keyboardOptions =
            androidx.compose.foundation.text.KeyboardOptions(
                keyboardType = if (numeric) KeyboardType.Decimal else KeyboardType.Text,
            ),
    )
}

@Composable
fun Choice(label: String, value: String, options: List<String>, onChange: (String) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Box {
        OutlinedButton({ open = true }, Modifier.fillMaxWidth()) {
            Text("$label: $value")
            Spacer(Modifier.weight(1f))
            Icon(Icons.Default.ArrowDropDown, null)
        }
        DropdownMenu(open, { open = false }) {
            options.forEach {
                DropdownMenuItem(
                    text = { Text(it) },
                    onClick = {
                        onChange(it)
                        open = false
                    },
                )
            }
        }
    }
}

@Composable
fun EditorScreen(
    store: AppStore,
    p: Project,
    onBack: () -> Unit,
    onBrief: () -> Unit,
    onCatalog: (String?) -> Unit,
    onShop: (Product) -> Unit,
    onExport: () -> Unit,
) {
    val v = p.current
    val largeText = LocalDensity.current.fontScale > 1.3f
    var originalPhoto by rememberSaveable(p.id) { mutableStateOf(false) }
    var mode by
        rememberSaveable(p.id) { mutableStateOf(if (v.spec.photo != null) "Photo" else "3D") }
    var selected by rememberSaveable(p.id) { mutableStateOf<String?>(null) }
    var history by remember { mutableStateOf(false) }
    var fitDialog by remember { mutableStateOf(false) }
    var existing by remember { mutableStateOf(false) }
    var editItem by remember { mutableStateOf<SceneItem?>(null) }
    var ai by remember { mutableStateOf(false) }
    var voice by remember { mutableStateOf(false) }
    var arCamera by remember { mutableStateOf(false) }
    var liveConversation by remember { mutableStateOf(false) }
    var menu by remember { mutableStateOf(false) }
    val report = remember(v) { fit(v.spec, v.items) }
    fun tap(i: SceneItem) {
        selected = i.id
        store.catalog.firstOrNull { it.id == i.productId }?.let(onShop) ?: run { editItem = i }
    }
    Column {
        TopAppBar(
            title = {
                Column {
                    Text(v.spec.name, maxLines = 1)
                    Text(v.spec.style, style = MaterialTheme.typography.labelSmall)
                }
            },
            navigationIcon = {
                IconButton(onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back") }
            },
            actions = {
                IconButton({ arCamera = true }) { Icon(Icons.Default.ViewInAr, "Open live camera") }
                IconButton({ history = true }) { Icon(Icons.Default.History, "Version history") }
                Box {
                    IconButton({ menu = true }) { Icon(Icons.Default.MoreVert, "Room actions") }
                    DropdownMenu(menu, { menu = false }) {
                        DropdownMenuItem(
                            text = { Text("Edit room brief") },
                            onClick = {
                                menu = false
                                onBrief()
                            },
                        )
                        DropdownMenuItem(
                            text = { Text("Export project backup") },
                            onClick = {
                                menu = false
                                onExport()
                            },
                        )
                        DropdownMenuItem(
                            text = { Text("Duplicate current design") },
                            onClick = {
                                menu = false
                                store.run {
                                    store.duplicate(p)
                                    store.message.value = "Room duplicated."
                                }
                            },
                        )
                        DropdownMenuItem(
                            text = { Text("Archive room") },
                            onClick = {
                                menu = false
                                store.run {
                                    store.update(p.copy(archived = true))
                                    onBack()
                                }
                            },
                        )
                    }
                }
            },
        )
        LazyColumn(
            modifier = Modifier.testTag("room-editor"),
            contentPadding = PaddingValues(bottom = 32.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            item {
                Row(
                    Modifier.fillMaxWidth().padding(horizontal = 20.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    listOf("Photo", "Plan", "3D").forEach { m ->
                        FilterChip(
                            selected = mode == m,
                            onClick = { mode = m },
                            label = { Text(m) },
                            modifier = Modifier.weight(1f),
                        )
                    }
                }
            }
            if (mode == "Photo" && v.image != null && v.spec.photo != null)
                item {
                    Row(
                        Modifier.padding(horizontal = 20.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Switch(originalPhoto, { originalPhoto = it })
                        Text("Show original photo", Modifier.padding(start = 12.dp))
                    }
                }
            item {
                Box(
                    Modifier.fillMaxWidth()
                        .heightIn(min = 280.dp, max = 420.dp)
                        .aspectRatio(1.2f)
                        .background(MaterialTheme.colorScheme.surfaceVariant.copy(alpha = .35f)),
                ) {
                    if (mode == "Photo") {
                        val photo = if (originalPhoto) v.spec.photo else v.image ?: v.spec.photo
                        if (photo != null) {
                            LocalPhoto(store.repo, photo, Modifier.fillMaxSize())
                            v.items
                                .filter { it.tagged }
                                .forEach { i ->
                                    BoxWithConstraints(Modifier.fillMaxSize()) {
                                        TextButton(
                                            { tap(i) },
                                            Modifier.offset(
                                                x = maxWidth * i.hotspotX.toFloat(),
                                                y = maxHeight * i.hotspotY.toFloat(),
                                            ),
                                        ) {
                                            Text(
                                                "● ${i.name.take(18)}",
                                                color = MaterialTheme.colorScheme.primary,
                                                modifier =
                                                    Modifier.background(
                                                        MaterialTheme.colorScheme.surface,
                                                    ),
                                            )
                                        }
                                    }
                                }
                        } else
                            Column(
                                Modifier.align(Alignment.Center).padding(24.dp),
                                horizontalAlignment = Alignment.CenterHorizontally,
                            ) {
                                Icon(Icons.Default.AddAPhoto, null, Modifier.size(48.dp))
                                Text("Add a room photo in your brief.")
                                TextButton(onBrief) { Text("Edit room brief") }
                            }
                    } else
                        RoomVisual(
                            v.spec,
                            v.items,
                            Modifier.fillMaxSize(),
                            mode,
                            selected,
                            ::tap,
                        ) { i ->
                            store.run {
                                store.change(p.id, "Moved ${i.name}") {
                                    it.copy(
                                        items =
                                            it.items.map { old -> if (old.id == i.id) i else old },
                                    )
                                }
                            }
                        }
                }
            }
            item {
                Column(Modifier.padding(horizontal = 20.dp)) {
                    Text(
                        if (mode == "3D") "Drag to orbit · pinch to zoom · tap a piece to shop"
                        else if (mode == "Plan") "Drag pieces to move · 5 cm snap · tap to shop"
                        else if (v.imageKind == "ar") "AR camera capture · check real clearances"
                        else if (v.image != null) "AI visualization · check dimensions in Plan"
                        else "Original photo · add product tags from the furniture list",
                        style = MaterialTheme.typography.bodySmall,
                    )
                    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                        IconButton(
                            { store.run { store.update(p.copy(cursor = p.cursor - 1)) } },
                            enabled = p.cursor > 0,
                        ) {
                            Icon(Icons.AutoMirrored.Filled.Undo, "Undo")
                        }
                        IconButton(
                            { store.run { store.update(p.copy(cursor = p.cursor + 1)) } },
                            enabled = p.cursor < p.path.lastIndex,
                        ) {
                            Icon(Icons.AutoMirrored.Filled.Redo, "Redo")
                        }
                        Spacer(Modifier.weight(1f))
                        TextButton({ fitDialog = true }) {
                            Icon(Icons.Default.Straighten, null, Modifier.size(18.dp))
                            Text(report.label)
                        }
                    }
                }
            }
            item {
                FlowRow(
                    Modifier.padding(horizontal = 20.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                    maxItemsInEachRow = if (largeText) 1 else 2,
                ) {
                    Button({ onCatalog(null) }, Modifier.weight(1f)) {
                        Icon(Icons.Default.Add, null)
                        Text("Add piece")
                    }
                    OutlinedButton(
                        {
                            store.run {
                                val planned =
                                    withContext(Dispatchers.Default) {
                                        plan(v.spec, v.items, store.catalog)
                                    }
                                store.change(p.id, "Suggested layout") { it.copy(items = planned) }
                                mode = "3D"
                            }
                        },
                        Modifier.weight(1f),
                    ) {
                        Text("Suggest layout")
                    }
                }
            }
            item {
                FlowRow(
                    Modifier.padding(horizontal = 20.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                    maxItemsInEachRow = if (largeText) 1 else 2,
                ) {
                    OutlinedButton({ ai = true }, Modifier.weight(1f)) {
                        Icon(Icons.Default.AutoAwesome, null, Modifier.size(18.dp))
                        Text("AI photo render")
                    }
                    Button({ arCamera = true }, Modifier.weight(1f).testTag("arCamera")) {
                        Icon(Icons.Default.ViewInAr, null, Modifier.size(18.dp))
                        Text("Live camera")
                    }
                    OutlinedButton(
                        { liveConversation = true },
                        Modifier.weight(1f).testTag("liveConversation"),
                    ) {
                        Icon(Icons.Default.RecordVoiceOver, null, Modifier.size(18.dp))
                        Text("Live conversation")
                    }
                    OutlinedButton({ voice = true }, Modifier.weight(1f)) {
                        Icon(Icons.Default.Mic, null, Modifier.size(18.dp))
                        Text("Voice / text")
                    }
                }
            }
            item {
                Column(Modifier.padding(20.dp, 8.dp)) {
                    Text(
                        "${money(total(v.items,store.catalog,v.spec.country),v.spec.country)} / ${money(v.spec.budget,v.spec.country)}",
                        style = MaterialTheme.typography.titleLarge,
                        fontWeight = FontWeight.SemiBold,
                    )
                    Text(
                        "Recorded item prices · shipping and unpriced pieces excluded",
                        style = MaterialTheme.typography.bodySmall,
                    )
                    if (total(v.items, store.catalog, v.spec.country) > v.spec.budget)
                        Text("Over budget", color = MaterialTheme.colorScheme.error)
                    TextButton({ existing = true }) {
                        Text("Add existing furniture or an obstacle")
                    }
                }
            }
            if (v.items.isEmpty())
                item {
                    Text(
                        "Your room is ready. Add pieces or suggest a layout to begin.",
                        Modifier.padding(horizontal = 20.dp),
                    )
                }
            items(v.items, key = { it.id }) { i ->
                ListItem(
                    headlineContent = { Text(i.name) },
                    supportingContent = {
                        Text(
                            "${(i.width/10).toInt()} × ${(i.depth/10).toInt()} × ${(i.height/10).toInt()} cm${if(i.locked)" · fixed"else""}${if(!i.dimensionsVerified)" · unverified"else""}",
                        )
                    },
                    leadingContent = {
                        Icon(
                            if (i.productId == null) Icons.Default.Inventory2
                            else Icons.Default.Chair,
                            null,
                        )
                    },
                    trailingContent = {
                        IconButton({
                            selected = i.id
                            editItem = i
                        }) {
                            Icon(Icons.Default.Tune, "Edit ${i.name}")
                        }
                    },
                    modifier = Modifier.clickable { tap(i) },
                )
            }
        }
    }
    if (history)
        AlertDialog(
            onDismissRequest = { history = false },
            title = { Text("Every version, on this phone") },
            text = {
                LazyColumn {
                    items(p.versions.asReversed(), key = { it.id }) { version ->
                        ListItem(
                            headlineContent = { Text(version.label) },
                            supportingContent = {
                                Text(version.createdAt.take(16).replace('T', ' '))
                            },
                            trailingContent = {
                                if (version.id == v.id) Icon(Icons.Default.Check, "Current")
                            },
                            modifier =
                                Modifier.clickable {
                                    store.run {
                                        store.update(p.restore(version.id))
                                        history = false
                                    }
                                },
                        )
                    }
                }
            },
            confirmButton = { TextButton({ history = false }) { Text("Done") } },
        )
    if (fitDialog)
        AlertDialog(
            onDismissRequest = { fitDialog = false },
            title = { Text(report.label) },
            text = {
                Column(
                    Modifier.verticalScroll(rememberScrollState()),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    (report.conflicts + report.unverified).forEach { Text("• $it") }
                    Text(
                        "Fit uses rectangular footprints and your measurements. Check doors, walkways, outlets and real product dimensions before buying.",
                    )
                }
            },
            confirmButton = { TextButton({ fitDialog = false }) { Text("Done") } },
        )
    if (existing)
        ExistingDialog(v.spec.country, { existing = false }) { i ->
            store.run {
                require(v.items.size < 100)
                store.change(p.id, "Added existing furniture") { it.copy(items = it.items + i) }
                existing = false
            }
        }
    editItem?.let { i ->
        ItemDialog(
            i,
            { editItem = null },
            { next ->
                store.run {
                    store.change(p.id, "Edited ${i.name}") {
                        it.copy(items = it.items.map { old -> if (old.id == i.id) next else old })
                    }
                    editItem = null
                }
            },
            {
                store.run {
                    store.change(p.id, "Removed ${i.name}") {
                        it.copy(items = it.items.filter { it.id != i.id })
                    }
                    editItem = null
                }
            },
            {
                editItem = null
                onCatalog(i.id)
            },
        )
    }
    if (ai)
        AlertDialog(
            onDismissRequest = { ai = false },
            title = { Text("Create an AI preview?") },
            text = {
                Text(
                    "Your room photo, brief and layout will be sent to your configured AI processor and OpenAI. The processor holds the result temporarily; the finished version is saved on this phone. Product likeness and measurements may differ. Provider processing may have a cost.",
                )
            },
            confirmButton = {
                TextButton({
                    ai = false
                    store.run { store.preview(p) }
                }) {
                    Text("Create preview")
                }
            },
            dismissButton = { TextButton({ ai = false }) { Text("Cancel") } },
        )
    if (voice) VoiceDialog(store, p, selected, { voice = false })
    if (arCamera)
        androidx.compose.ui.window.Dialog(
            onDismissRequest = {},
            properties =
                androidx.compose.ui.window.DialogProperties(
                    usePlatformDefaultWidth = false,
                    dismissOnBackPress = false,
                ),
        ) {
            Surface(Modifier.fillMaxSize()) { ARPlacementScreen(store, p) { arCamera = false } }
        }
    if (liveConversation)
        androidx.compose.ui.window.Dialog(
            onDismissRequest = { liveConversation = false },
            properties =
                androidx.compose.ui.window.DialogProperties(usePlatformDefaultWidth = false),
        ) {
            Surface(Modifier.fillMaxSize()) {
                LiveConversationScreen(store, p.id) { liveConversation = false }
            }
        }
}

@Composable
private fun ExistingDialog(country: String, onDismiss: () -> Unit, onSave: (SceneItem) -> Unit) {
    var name by remember { mutableStateOf("Existing sofa") }
    var category by remember { mutableStateOf("sofa") }
    var w by remember { mutableStateOf("180") }
    var d by remember { mutableStateOf("80") }
    var h by remember { mutableStateOf("75") }
    var error by remember { mutableStateOf<String?>(null) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Keep what's already there") },
        text = {
            Column(
                Modifier.verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Field("Name", name) { name = it }
                Choice(
                    "Type",
                    category,
                    listOf(
                        "sofa",
                        "chair",
                        "table",
                        "bed",
                        "shelf",
                        "desk",
                        "rug",
                        "lamp",
                        "obstacle",
                    ),
                ) {
                    category = it
                }
                Field("Width (cm)", w, true) { w = it }
                Field("Depth (cm)", d, true) { d = it }
                Field("Height (cm)", h, true) { h = it }
                Text(
                    "Fixed in suggested layouts. Unpriced in the budget.",
                    style = MaterialTheme.typography.bodySmall,
                )
                error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
            }
        },
        confirmButton = {
            TextButton({
                try {
                    val i =
                        SceneItem(
                            name = name.trim(),
                            category = category,
                            country = country,
                            width = w.toDouble() * 10,
                            depth = d.toDouble() * 10,
                            height = h.toDouble() * 10,
                            locked = true,
                        )
                    require(i.name.isNotEmpty())
                    i.validate()
                    onSave(i)
                } catch (e: Exception) {
                    error = "Enter a name and positive dimensions."
                }
            }) {
                Text("Add")
            }
        },
        dismissButton = { TextButton(onDismiss) { Text("Cancel") } },
    )
}

@Composable
private fun ItemDialog(
    i: SceneItem,
    onDismiss: () -> Unit,
    onSave: (SceneItem) -> Unit,
    onDelete: () -> Unit,
    onReplace: () -> Unit,
) {
    var x by remember { mutableStateOf((i.x / 10).toString()) }
    var z by remember { mutableStateOf((i.z / 10).toString()) }
    var rotation by remember { mutableDoubleStateOf(i.rotation) }
    var locked by remember { mutableStateOf(i.locked) }
    var tagged by remember { mutableStateOf(i.tagged) }
    var hx by remember { mutableFloatStateOf(i.hotspotX.toFloat()) }
    var hy by remember { mutableFloatStateOf(i.hotspotY.toFloat()) }
    var error by remember { mutableStateOf<String?>(null) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(i.name) },
        text = {
            Column(
                Modifier.verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Field("Plan x (cm)", x, true) { x = it }
                Field("Plan y (cm)", z, true) { z = it }
                OutlinedButton({ rotation = (rotation + 90) % 360 }) {
                    Text("Rotate · ${rotation.toInt()}°")
                }
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Checkbox(locked, { locked = it })
                    Text("Keep fixed in layout suggestions")
                }
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Checkbox(tagged, { tagged = it })
                    Text("Show product tag on photo")
                }
                if (tagged) {
                    Text("Photo tag horizontal position")
                    Slider(hx, { hx = it }, valueRange = 0f..0.85f)
                    Text("Photo tag vertical position")
                    Slider(hy, { hy = it }, valueRange = 0f..0.9f)
                }
                TextButton(onReplace) { Text("Replace with a catalog piece") }
                TextButton(onDelete) {
                    Text("Remove piece", color = MaterialTheme.colorScheme.error)
                }
                error?.let { Text(it, color = MaterialTheme.colorScheme.error) }
            }
        },
        confirmButton = {
            TextButton({
                try {
                    val next =
                        i.copy(
                            x = x.toDouble() * 10,
                            z = z.toDouble() * 10,
                            rotation = rotation,
                            locked = locked,
                            tagged = tagged,
                            hotspotX = hx.toDouble(),
                            hotspotY = hy.toDouble(),
                        )
                    next.validate()
                    onSave(next)
                } catch (e: Exception) {
                    error = "Enter valid positions."
                }
            }) {
                Text("Save change")
            }
        },
        dismissButton = { TextButton(onDismiss) { Text("Cancel") } },
    )
}

@Composable
fun ShoppingScreen(
    product: Product,
    postal: String,
    settings: ServiceSettings,
    onBack: () -> Unit,
    onError: (String) -> Unit,
) {
    val context = LocalContext.current
    var offers by remember { mutableStateOf<List<Offer>>(emptyList()) }
    var loading by remember { mutableStateOf(true) }
    var status by remember { mutableStateOf("") }
    fun open(o: Offer) {
        try {
            context.startActivity(Intent(Intent.ACTION_VIEW, android.net.Uri.parse(o.url)))
        } catch (_: Exception) {
            onError("No browser is available to open the seller page.")
        }
    }
    LaunchedEffect(product.id) {
        val snapshot =
            product.price?.let {
                Offer(
                    product.key,
                    product.country,
                    product.currency,
                    product.retailer,
                    product.url,
                    product.checkedAt,
                    it,
                )
            }
        val live =
            if (settings.url.isNotBlank())
                withContext(Dispatchers.IO) {
                    runCatching { DesignService(settings).offers(product, postal) }
                        .getOrDefault(emptyList())
                }
            else emptyList()
        offers = rankedOffers(product, live + listOfNotNull(snapshot))
        loading = false
        status =
            if (offers.firstOrNull()?.source == "catalog_snapshot")
                "Recorded price. Confirm today's price at checkout."
            else "Lowest recently checked item price among connected sellers."
        offers.firstOrNull()?.let(::open)
    }
    Column {
        TopAppBar(
            title = { Text("Find your piece") },
            navigationIcon = {
                IconButton(onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back") }
            },
        )
        Column(
            Modifier.verticalScroll(rememberScrollState()).padding(20.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            RoomVisual(
                RoomSpec(
                    width = maxOf(2000.0, (product.width ?: 1000.0) + 500),
                    length = maxOf(1800.0, (product.depth ?: 700.0) + 500),
                ),
                listOf(SceneItem.from(product)),
                Modifier.fillMaxWidth().height(230.dp),
            )
            Text(product.name, style = MaterialTheme.typography.headlineMedium)
            Text(product.sizeLabel)
            if (loading) {
                LinearProgressIndicator(Modifier.fillMaxWidth())
                Text("Checking the exact product…")
            } else {
                Text(status)
                offers.firstOrNull()?.let { o ->
                    Text(
                        money(o.price, o.country),
                        style = MaterialTheme.typography.displaySmall,
                        fontWeight = FontWeight.SemiBold,
                    )
                    Button({ open(o) }, Modifier.fillMaxWidth()) {
                        Text("Open ${o.retailer} · lowest listed price")
                    }
                }
                Text(
                    "Exact product: ${product.key}\n${if(product.country=="IN")"India"else"United States"} · ${product.currency}",
                    style = MaterialTheme.typography.bodySmall,
                )
                Text(
                    "Only connected sellers are compared. The bundled catalog currently links to IKEA. Shipping, taxes, delivery and stock require confirmation on the seller page. This is not a market-wide cheapest-price guarantee.",
                    style = MaterialTheme.typography.bodySmall,
                )
                offers.forEach { o ->
                    Card {
                        Column(Modifier.padding(16.dp)) {
                            Text(o.retailer, style = MaterialTheme.typography.titleMedium)
                            Text(money(o.price, o.country))
                            Text(
                                "Checked ${o.checkedAt.take(10)} · stock ${o.stock} · delivery ${o.delivery}",
                                style = MaterialTheme.typography.bodySmall,
                            )
                            TextButton({ open(o) }) { Text("Open listing") }
                        }
                    }
                }
            }
        }
    }
}

@Composable
fun SettingsScreen(
    store: AppStore,
    state: LocalState,
    onImport: () -> Unit,
    onOpen: (Project) -> Unit,
) {
    var service by remember { mutableStateOf(false) }
    var delete by remember { mutableStateOf<Project?>(null) }
    Column {
        TopAppBar(title = { Text("Settings") })
        LazyColumn(
            contentPadding = PaddingValues(20.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            item {
                Text("Your rooms, on your phone.", style = MaterialTheme.typography.headlineMedium)
                Text(
                    "Photos, layouts and history are stored in this app's private storage. Export a backup before uninstalling or changing phones.",
                    Modifier.padding(top = 8.dp),
                )
            }
            item { AccountEntry(store.account, compact = true) }
            item {
                Choice("Appearance", state.theme, listOf("system", "light", "dark")) {
                    store.run { store.set(state.copy(theme = it)) }
                }
            }
            item {
                Text("Default shopping region", style = MaterialTheme.typography.titleMedium)
                CountryControl(state.country) { store.run { store.set(state.copy(country = it)) } }
            }
            item {
                OutlinedButton(onImport, Modifier.fillMaxWidth()) {
                    Text("Import a project backup")
                }
            }
            item {
                Card(onClick = { service = true }) {
                    ListItem(
                        headlineContent = { Text("Optional AI processor") },
                        supportingContent = {
                            Text(
                                if (state.service.enabled) "Previews and conversation on request"
                                else "Off · local editing works without it",
                            )
                        },
                        trailingContent = { Icon(Icons.Default.ChevronRight, null) },
                    )
                }
            }
            state.pendingJob?.let { pending ->
                item {
                    Card {
                        Column(Modifier.padding(16.dp)) {
                            Text("AI preview pending", style = MaterialTheme.typography.titleMedium)
                            Text(
                                "Resume checks the same request to avoid duplicate generation charges.",
                            )
                            Row {
                                TextButton({ store.resumePreview() }) { Text("Resume") }
                                TextButton({ store.run { store.forgetPreview() } }) {
                                    Text("Forget request")
                                }
                            }
                        }
                    }
                }
            }
            if (state.projects.any { it.archived })
                item { Text("Archived rooms", style = MaterialTheme.typography.titleLarge) }
            items(state.projects.filter { it.archived }, key = { it.id }) { p ->
                Card {
                    ListItem(
                        headlineContent = { Text(p.current.spec.name) },
                        modifier = Modifier.clickable { onOpen(p) },
                        trailingContent = {
                            TextButton({ store.run { store.update(p.copy(archived = false)) } }) {
                                Text("Restore")
                            }
                        },
                    )
                }
            }
            if (state.projects.isNotEmpty())
                item { Text("Manage local storage", style = MaterialTheme.typography.titleLarge) }
            items(state.projects, key = { "delete-${it.id}" }) { p ->
                ListItem(
                    headlineContent = { Text(p.current.spec.name) },
                    supportingContent = {
                        Text(
                            "${p.versions.size} saved ${if(p.versions.size == 1) "version" else "versions"}",
                        )
                    },
                    trailingContent = {
                        IconButton({ delete = p }) {
                            Icon(Icons.Default.DeleteOutline, "Delete ${p.current.spec.name}")
                        }
                    },
                )
            }
            item {
                Text(
                    "Dwellio ${BuildConfig.VERSION_NAME}",
                    style = MaterialTheme.typography.bodySmall,
                )
            }
        }
    }
    if (service) ServiceDialog(store, state.service) { service = false }
    delete?.let { p ->
        AlertDialog(
            onDismissRequest = { delete = null },
            title = { Text("Delete ${p.current.spec.name}?") },
            text = {
                Text(
                    "This removes every version and photos used only by this room from this phone. Export a backup first if you want to keep it.",
                )
            },
            confirmButton = {
                TextButton({
                    store.run {
                        store.delete(p)
                        delete = null
                    }
                }) {
                    Text("Delete permanently", color = MaterialTheme.colorScheme.error)
                }
            },
            dismissButton = { TextButton({ delete = null }) { Text("Cancel") } },
        )
    }
}

@Composable
fun ServiceDialog(store: AppStore, initial: ServiceSettings, onDismiss: () -> Unit) {
    var url by remember { mutableStateOf(initial.url) }
    var code by remember { mutableStateOf(initial.token) }
    var enabled by remember { mutableStateOf(initial.enabled) }
    var status by remember { mutableStateOf("") }
    var checking by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Optional AI processor") },
        text = {
            Column(
                Modifier.verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Text(
                    "Keep editing locally, or connect your personal processor for AI images and live conversation. Projects are never stored as a remote library.",
                )
                Field("HTTPS service URL", url) { url = it }
                OutlinedTextField(
                    code,
                    { code = it },
                    label = { Text("Service access code") },
                    visualTransformation = PasswordVisualTransformation(),
                    singleLine = true,
                )
                Text(
                    "Use the processor's access code. Keep the OpenAI API key on the server.",
                    style = MaterialTheme.typography.bodySmall,
                )
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Switch(enabled, { enabled = it })
                    Text("Enable online AI", Modifier.padding(start = 12.dp))
                }
                OutlinedButton(
                    {
                        scope.launch {
                            checking = true
                            try {
                                val s = ServiceSettings(url, code, true).validated()
                                status = withContext(Dispatchers.IO) { DesignService(s).check() }
                            } catch (e: Exception) {
                                status = e.message ?: "Connection failed."
                            } finally {
                                checking = false
                            }
                        }
                    },
                    enabled = !checking,
                ) {
                    Text(if (checking) "Checking…" else "Check connection")
                }
                if (status.isNotBlank()) Text(status)
            }
        },
        confirmButton = {
            TextButton({
                store.run {
                    store.configure(ServiceSettings(url, code, enabled))
                    onDismiss()
                }
            }) {
                Text("Save")
            }
        },
        dismissButton = { TextButton(onDismiss) { Text("Cancel") } },
    )
}

@Composable
fun VoiceDialog(store: AppStore, p: Project, selected: String?, onDismiss: () -> Unit) {
    var text by remember { mutableStateOf("") }
    var error by remember { mutableStateOf("") }
    val context = LocalContext.current
    var tts by remember { mutableStateOf<TextToSpeech?>(null) }
    DisposableEffect(Unit) {
        tts = TextToSpeech(context) {}
        onDispose { tts?.shutdown() }
    }
    val speech =
        rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) { r ->
            if (r.resultCode == Activity.RESULT_OK)
                text =
                    r.data
                        ?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)
                        ?.firstOrNull()
                        .orEmpty()
        }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Tell your room what to do") },
        text = {
            Column(
                Modifier.verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Text(
                    "Review the words before running a command. Your device's speech service may process audio online.",
                )
                OutlinedTextField(
                    text,
                    { text = it },
                    Modifier.fillMaxWidth(),
                    label = { Text("Command") },
                    minLines = 2,
                )
                OutlinedButton({
                    try {
                        speech.launch(
                            Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                                .putExtra(
                                    RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                                    RecognizerIntent.LANGUAGE_MODEL_FREE_FORM,
                                )
                                .putExtra(RecognizerIntent.EXTRA_LANGUAGE, "en-US")
                                .putExtra(RecognizerIntent.EXTRA_PROMPT, "Say a room command"),
                        )
                    } catch (_: Exception) {
                        error = "Speech recognition is unavailable. Type your command instead."
                    }
                }) {
                    Text("Speak")
                }
                Text(
                    "Try: “suggest layout”, “set budget 30000”, “style Japandi”, “undo”, “redo” or “check fit”.",
                    style = MaterialTheme.typography.bodySmall,
                )
                if (error.isNotBlank()) Text(error, color = MaterialTheme.colorScheme.error)
            }
        },
        confirmButton = {
            TextButton({
                store.run {
                    val command = text.lowercase(Locale.ROOT).trim().replace(Regex("[.!?]+$"), "")
                    when {
                        command == "undo" -> {
                            require(p.cursor > 0) { "No earlier version." }
                            store.update(p.copy(cursor = p.cursor - 1))
                        }
                        command == "redo" -> {
                            require(p.cursor < p.path.lastIndex) { "No later version." }
                            store.update(p.copy(cursor = p.cursor + 1))
                        }
                        command in listOf("suggest layout", "create layout", "redesign room") ->
                            store.change(p.id, "Voice: suggested layout") {
                                it.copy(items = plan(it.spec, it.items, store.catalog))
                            }
                        command in listOf("check fit", "fit") -> {
                            val r = fit(p.current.spec, p.current.items)
                            error =
                                (r.conflicts + r.unverified).joinToString("\n").ifBlank { r.label }
                            tts?.speak(error, TextToSpeech.QUEUE_FLUSH, null, "fit")
                            return@run
                        }
                        Regex("(?:set )?budget (?:to )?([0-9]+(?:\\.[0-9]+)?)")
                            .matches(command) -> {
                            val amount =
                                Regex("[0-9]+(?:\\.[0-9]+)?").find(command)!!.value.toDouble()
                            val spec = p.current.spec.copy(budget = amount)
                            spec.validate()
                            store.change(p.id, "Voice: budget") { it.copy(spec = spec) }
                        }
                        styles.any {
                            command == "style ${it.lowercase()}" ||
                                command == "change style to ${it.lowercase()}"
                        } -> {
                            val style = styles.first { command.endsWith(it.lowercase()) }
                            store.change(p.id, "Voice: $style") {
                                it.copy(spec = it.spec.copy(style = style))
                            }
                        }
                        else -> {
                            error = "That command isn't supported. Try one of the examples."
                            return@run
                        }
                    }
                    onDismiss()
                }
            }) {
                Text("Run command")
            }
        },
        dismissButton = { TextButton(onDismiss) { Text("Done") } },
    )
}
