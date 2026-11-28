@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)

package com.dwellio.dwellio

import android.Manifest
import android.content.pm.PackageManager
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalClipboardManager
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.unit.dp
import androidx.core.content.ContextCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle

@Composable
fun LiveConversationScreen(store: AppStore, projectId: String, onDismiss: () -> Unit) {
    val controller = remember(projectId) { LiveConversationController(store, projectId) }
    val state by controller.state.collectAsStateWithLifecycle()
    val local by store.state.collectAsStateWithLifecycle()
    val context = LocalContext.current
    val lifecycle = LocalLifecycleOwner.current
    var language by remember { mutableStateOf("auto") }
    var text by remember { mutableStateOf("") }
    var error by remember { mutableStateOf<String?>(null) }
    var settings by remember { mutableStateOf(false) }
    var history by remember { mutableStateOf(false) }
    val project = local.projects.firstOrNull { it.id == projectId }
    fun begin(voice: Boolean) {
        error = null
        runCatching { controller.start(language, voice) }.onFailure { error = it.message }
    }
    val permission =
        rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
            if (granted) begin(true)
            else
                error =
                    "Microphone permission was declined. Connect with text only, or allow it in Android Settings."
        }
    DisposableEffect(controller, lifecycle) {
        val observer = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_STOP) controller.stop()
        }
        lifecycle.lifecycle.addObserver(observer)
        onDispose {
            lifecycle.lifecycle.removeObserver(observer)
            controller.release()
        }
    }
    LaunchedEffect(project?.current?.id) {
        runCatching { controller.refreshContext() }.onFailure { error = it.message }
    }
    BackHandler {
        controller.stop()
        onDismiss()
    }
    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("Live conversation") },
                navigationIcon = {
                    IconButton({
                        controller.stop()
                        onDismiss()
                    }) {
                        Icon(Icons.Default.Close, "Close")
                    }
                },
                actions = {
                    IconButton({ history = true }) {
                        Icon(Icons.Default.History, "Saved conversations")
                    }
                },
            )
        },
    ) { padding ->
        Column(Modifier.fillMaxSize().padding(padding)) {
            Column(
                Modifier.heightIn(max = (LocalConfiguration.current.screenHeightDp * 0.55f).dp)
                    .verticalScroll(rememberScrollState())
                    .padding(20.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                if (!state.connected && !state.connecting) {
                    Choice(
                        "Language",
                        voiceLanguages[language] ?: "Auto detect",
                        voiceLanguages.values.toList(),
                    ) { label ->
                        language = voiceLanguages.entries.first { it.value == label }.key
                    }
                    Text(
                        "Talk naturally, interrupt replies, or type. Audio and room details stream through your processor and OpenAI. Dwellio saves text on this phone, never an audio recording. Project backups include transcripts; no photos are sent. Provider processing may have a cost.",
                        style = MaterialTheme.typography.bodySmall,
                    )
                    if (!local.service.enabled)
                        TextButton({ settings = true }) {
                            Text("Connect the optional AI processor")
                        }
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Button(
                            {
                                if (!local.service.enabled) {
                                    settings = true
                                } else if (
                                    ContextCompat.checkSelfPermission(
                                        context,
                                        Manifest.permission.RECORD_AUDIO,
                                    ) == PackageManager.PERMISSION_GRANTED
                                )
                                    begin(true)
                                else permission.launch(Manifest.permission.RECORD_AUDIO)
                            },
                            Modifier.weight(1f),
                        ) {
                            Icon(Icons.Default.Mic, null)
                            Text("Start voice")
                        }
                        OutlinedButton({ begin(false) }, Modifier.weight(1f)) { Text("Text only") }
                    }
                } else {
                    Text(
                        "${voiceLanguages[language]} · ${state.status}",
                        style = MaterialTheme.typography.titleSmall,
                    )
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        if (state.voice)
                            OutlinedButton({
                                runCatching { controller.toggleMute() }
                                    .onFailure { error = it.message }
                            }) {
                                Icon(
                                    if (state.muted) Icons.Default.MicOff else Icons.Default.Mic,
                                    null,
                                )
                                Text(if (state.muted) "Unmute" else "Mute")
                            }
                        TextButton({
                            runCatching { controller.interrupt() }.onFailure { error = it.message }
                        }) {
                            Text("Interrupt")
                        }
                        TextButton({ controller.stop() }) { Text("End") }
                    }
                    if (state.connecting) LinearProgressIndicator(Modifier.fillMaxWidth())
                }
                (error ?: state.error)?.let {
                    Text(
                        it,
                        color = MaterialTheme.colorScheme.error,
                        style = MaterialTheme.typography.bodySmall,
                    )
                }
            }
            LazyColumn(
                Modifier.weight(1f).fillMaxWidth(),
                contentPadding = PaddingValues(20.dp, 0.dp, 20.dp, 20.dp),
                verticalArrangement = Arrangement.spacedBy(16.dp),
            ) {
                if (state.turns.isEmpty())
                    item {
                        Text(
                            if (state.connected)
                                "Speak when you're ready. Changes will appear here for review."
                            else
                                "Your conversation will appear here. Voice needs a connected processor; local editing remains available.",
                            style = MaterialTheme.typography.bodyLarge,
                        )
                    }
                items(state.turns, key = { it.id }) { turn ->
                    Column(verticalArrangement = Arrangement.spacedBy(5.dp)) {
                        Text(
                            if (turn.role == "user") "You"
                            else if (turn.role == "assistant") "Dwellio AI" else "Room update",
                            style = MaterialTheme.typography.labelMedium,
                            color = MaterialTheme.colorScheme.primary,
                        )
                        Text(turn.text, style = MaterialTheme.typography.bodyLarge)
                    }
                }
                items(state.proposals, key = { "proposal-${it.id}" }) { proposal ->
                    Card {
                        Column(
                            Modifier.padding(16.dp),
                            verticalArrangement = Arrangement.spacedBy(10.dp),
                        ) {
                            Text(
                                "Review a room change",
                                style = MaterialTheme.typography.titleMedium,
                            )
                            Text(
                                project?.let { proposal.description(it, store.catalog) }
                                    ?: "Room unavailable",
                            )
                            state.decisions[proposal.id]?.let {
                                Text(it, style = MaterialTheme.typography.labelLarge)
                            }
                                ?: Row {
                                    Button({
                                        runCatching { controller.apply(proposal) }
                                            .onFailure { error = it.message }
                                    }) {
                                        Text("Apply")
                                    }
                                    TextButton({ controller.dismiss(proposal) }) { Text("Dismiss") }
                                }
                        }
                    }
                }
            }
            if (state.connected)
                Row(
                    Modifier.fillMaxWidth().imePadding().padding(12.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    OutlinedTextField(
                        text,
                        { text = it.take(6000) },
                        Modifier.weight(1f),
                        label = { Text("Message") },
                        maxLines = 4,
                    )
                    IconButton(
                        {
                            runCatching {
                                controller.sendText(text)
                                text = ""
                            }
                                .onFailure { error = it.message }
                        },
                        enabled = text.isNotBlank(),
                    ) {
                        Icon(Icons.Default.Send, "Send message")
                    }
                }
        }
    }
    if (settings) ServiceDialog(store, local.service) { settings = false }
    if (history) ConversationHistory(store, projectId) { history = false }
}

@Composable
private fun ConversationHistory(store: AppStore, projectId: String, onDismiss: () -> Unit) {
    val state by store.state.collectAsStateWithLifecycle()
    val chats = state.projects.firstOrNull { it.id == projectId }?.conversations.orEmpty()
    var selected by remember { mutableStateOf<Conversation?>(null) }
    var deleting by remember { mutableStateOf<Conversation?>(null) }
    val clipboard = LocalClipboardManager.current
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Conversations on this phone") },
        text = {
            LazyColumn {
                if (chats.isEmpty()) item { Text("No saved conversations yet.") }
                items(chats.asReversed(), key = { it.id }) { chat ->
                    ListItem(
                        headlineContent = {
                            Text(
                                chat.turns.firstOrNull { it.role == "user" }?.text?.take(60)
                                    ?: "Conversation",
                            )
                        },
                        supportingContent = {
                            Text(
                                "${voiceLanguages[chat.language]} · ${chat.createdAt.take(16).replace('T',' ')}",
                            )
                        },
                        trailingContent = { TextButton({ selected = chat }) { Text("Open") } },
                    )
                }
            }
        },
        confirmButton = { TextButton(onDismiss) { Text("Done") } },
    )
    selected?.let { chat ->
        AlertDialog(
            onDismissRequest = { selected = null },
            title = { Text(voiceLanguages[chat.language] ?: "Conversation") },
            text = {
                Column(
                    Modifier.verticalScroll(rememberScrollState()),
                    verticalArrangement = Arrangement.spacedBy(16.dp),
                ) {
                    chat.turns.forEach { turn ->
                        Text("${if(turn.role=="user")"You"else"Dwellio AI"}: ${turn.text}")
                    }
                }
            },
            confirmButton = {
                TextButton({
                    clipboard.setText(
                        AnnotatedString(
                            chat.turns.joinToString("\n\n") { "${it.role}: ${it.text}" },
                        ),
                    )
                }) {
                    Text("Copy text")
                }
            },
            dismissButton = {
                Row {
                    TextButton({ deleting = chat }) { Text("Delete") }
                    TextButton({ selected = null }) { Text("Done") }
                }
            },
        )
    }
    deleting?.let { chat ->
        AlertDialog(
            onDismissRequest = { deleting = null },
            title = { Text("Delete this transcript?") },
            text = { Text("This removes its text from this phone. No audio recording is stored.") },
            confirmButton = {
                TextButton({
                    store.run {
                        store.deleteConversation(projectId, chat.id)
                        deleting = null
                        selected = null
                    }
                }) {
                    Text("Delete")
                }
            },
            dismissButton = { TextButton({ deleting = null }) { Text("Cancel") } },
        )
    }
}
