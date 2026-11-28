package com.dwellio.dwellio

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.media.*
import android.media.audiofx.AcousticEchoCanceler
import android.media.audiofx.NoiseSuppressor
import android.os.Handler
import android.os.Looper
import android.util.Base64
import androidx.core.content.ContextCompat
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.max
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.serialization.json.*
import okhttp3.*

/** Native 24 kHz PCM transport. Microphone/audio buffers never touch disk. */
class NativeVoiceAudio(private val context: Context) {
    data class Position(val itemId: String?, val milliseconds: Long)

    private data class Chunk(val id: String, val bytes: ByteArray)

    private val queue = ArrayBlockingQueue<Chunk>(120)
    private val running = AtomicBoolean(false)
    private val recording = AtomicBoolean(false)
    private val lock = Any()
    private var track: AudioTrack? = null
    private var recorder: AudioRecord? = null
    private var echo: AcousticEchoCanceler? = null
    private var noise: NoiseSuppressor? = null
    private var written = 0L
    private val starts = linkedMapOf<String, Long>()
    private val manager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private var previousMode = AudioManager.MODE_NORMAL
    private var previousSpeaker = false
    private var routing = false
    @Volatile private var outputGeneration = 0
    @Volatile private var micGeneration = 0
    @Volatile private var playbackEpoch = 0

    fun startPlayback() {
        if (running.getAndSet(true)) return
        previousMode = manager.mode
        previousSpeaker = manager.isSpeakerphoneOn
        routing = true
        outputGeneration++
        val generation = outputGeneration
        manager.mode = AudioManager.MODE_IN_COMMUNICATION
        manager.isSpeakerphoneOn = true
        val minimum =
            AudioTrack.getMinBufferSize(
                24000,
                AudioFormat.CHANNEL_OUT_MONO,
                AudioFormat.ENCODING_PCM_16BIT,
            )
        track =
            AudioTrack.Builder()
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_VOICE_COMMUNICATION)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                        .build(),
                )
                .setAudioFormat(
                    AudioFormat.Builder()
                        .setSampleRate(24000)
                        .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                        .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                        .build(),
                )
                .setTransferMode(AudioTrack.MODE_STREAM)
                .setBufferSizeInBytes(max(minimum * 2, 4800))
                .build()
                .also {
                    check(it.state == AudioTrack.STATE_INITIALIZED) {
                        "Audio playback is unavailable."
                    }
                    it.play()
                }
        Thread(
                {
                    android.os.Process.setThreadPriority(android.os.Process.THREAD_PRIORITY_AUDIO)
                    while (running.get() && generation == outputGeneration) try {
                        val chunk = queue.poll(200, TimeUnit.MILLISECONDS) ?: continue
                        val epoch = playbackEpoch
                        var offset = 0
                        while (
                            offset < chunk.bytes.size &&
                                running.get() &&
                                generation == outputGeneration &&
                                epoch == playbackEpoch
                        ) {
                            val n =
                                synchronized(lock) {
                                    if (epoch != playbackEpoch || generation != outputGeneration) 0
                                    else {
                                        val player = track ?: return@Thread
                                        if (!starts.containsKey(chunk.id))
                                            starts[chunk.id] = written
                                        player
                                            .write(
                                                chunk.bytes,
                                                offset,
                                                chunk.bytes.size - offset,
                                                AudioTrack.WRITE_NON_BLOCKING,
                                            )
                                            .also { if (it > 0) written += it / 2 }
                                    }
                                }
                            if (n < 0) break
                            if (n > 0) offset += n else Thread.sleep(5)
                        }
                    } catch (_: Exception) {
                        if (!running.get()) break
                    }
                },
                "Dwellio-speaker",
            )
            .start()
    }

    fun enqueue(id: String, encoded: String) {
        if (!running.get()) return
        val bytes = Base64.decode(encoded, Base64.DEFAULT)
        require(bytes.size <= 192000 && bytes.size % 2 == 0) { "Invalid voice audio packet." }
        check(queue.offer(Chunk(id, bytes))) {
            "Audio playback fell behind. End this session and reconnect on a steadier network."
        }
    }

    fun interrupt(): Position =
        synchronized(lock) {
            val head = (track?.playbackHeadPosition?.toLong() ?: 0L) and 0xffffffffL
            val item = starts.entries.lastOrNull { it.value <= head }
            val pos =
                Position(
                    item?.key,
                    if (item == null) 0 else max(0, (head - item.value) * 1000 / 24000),
                )
            playbackEpoch++
            queue.clear()
            track?.pause()
            track?.flush()
            track?.stop()
            written = 0
            starts.clear()
            if (running.get()) track?.play()
            pos
        }

    @Suppress("MissingPermission")
    fun startMicrophone(onAudio: (ByteArray) -> Unit, onError: (String) -> Unit) {
        if (recording.get()) return
        require(
            ContextCompat.checkSelfPermission(context, Manifest.permission.RECORD_AUDIO) ==
                PackageManager.PERMISSION_GRANTED,
        ) {
            "Allow microphone access, or connect in text-only mode."
        }
        var rate = 24000
        var minimum =
            AudioRecord.getMinBufferSize(
                rate,
                AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT,
            )
        if (minimum <= 0) {
            rate = 48000
            minimum =
                AudioRecord.getMinBufferSize(
                    rate,
                    AudioFormat.CHANNEL_IN_MONO,
                    AudioFormat.ENCODING_PCM_16BIT,
                )
        }
        check(minimum > 0) { "This microphone format is unavailable. Use text instead." }
        val input =
            AudioRecord.Builder()
                .setAudioSource(MediaRecorder.AudioSource.VOICE_COMMUNICATION)
                .setAudioFormat(
                    AudioFormat.Builder()
                        .setSampleRate(rate)
                        .setChannelMask(AudioFormat.CHANNEL_IN_MONO)
                        .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                        .build(),
                )
                .setBufferSizeInBytes(max(minimum * 2, rate / 5))
                .build()
        check(input.state == AudioRecord.STATE_INITIALIZED) {
            input.release()
            "Microphone unavailable. Use text instead."
        }
        recorder = input
        if (AcousticEchoCanceler.isAvailable())
            echo = AcousticEchoCanceler.create(input.audioSessionId)?.apply { enabled = true }
        if (NoiseSuppressor.isAvailable())
            noise = NoiseSuppressor.create(input.audioSessionId)?.apply { enabled = true }
        input.startRecording()
        recording.set(true)
        micGeneration++
        val generation = micGeneration
        Thread(
                {
                    android.os.Process.setThreadPriority(android.os.Process.THREAD_PRIORITY_AUDIO)
                    val samples = ShortArray(rate / 25)
                    var pending: Short? = null
                    try {
                        while (recording.get() && generation == micGeneration) {
                            val n = input.read(samples, 0, samples.size, AudioRecord.READ_BLOCKING)
                            if (n <= 0) {
                                if (recording.get())
                                    error("Microphone disconnected. You can still type.")
                                break
                            }
                            val bytes = ByteBuffer.allocate(n * 2).order(ByteOrder.LITTLE_ENDIAN)
                            if (rate == 24000) {
                                for (i in 0 until n) bytes.putShort(samples[i])
                            } else
                                for (i in 0 until n) {
                                    val prior = pending
                                    if (prior == null) pending = samples[i]
                                    else {
                                        bytes.putShort(
                                            ((prior.toInt() + samples[i].toInt()) / 2).toShort(),
                                        )
                                        pending = null
                                    }
                                }
                            if (bytes.position() > 0)
                                onAudio(bytes.array().copyOf(bytes.position()))
                        }
                    } catch (e: Exception) {
                        if (recording.get() && generation == micGeneration)
                            onError(e.message ?: "Microphone stopped. You can still type.")
                    }
                },
                "Dwellio-microphone",
            )
            .start()
    }

    fun stopMicrophone() {
        micGeneration++
        recording.set(false)
        runCatching { recorder?.stop() }
        runCatching { recorder?.release() }
        recorder = null
        echo?.release()
        echo = null
        noise?.release()
        noise = null
    }

    fun close() {
        stopMicrophone()
        outputGeneration++
        running.set(false)
        synchronized(lock) {
            queue.clear()
            runCatching { track?.pause() }
            runCatching { track?.flush() }
            runCatching { track?.release() }
            track = null
            starts.clear()
            written = 0
        }
        if (routing) {
            manager.mode = previousMode
            manager.isSpeakerphoneOn = previousSpeaker
            routing = false
        }
    }
}

data class LiveState(
    val connected: Boolean = false,
    val connecting: Boolean = false,
    val voice: Boolean = false,
    val muted: Boolean = false,
    val status: String = "Ready",
    val error: String? = null,
    val turns: List<ChatTurn> = emptyList(),
    val proposals: List<VoiceProposal> = emptyList(),
    val decisions: Map<String, String> = emptyMap(),
)

class LiveConversationController(private val store: AppStore, private val projectId: String) {
    val state = MutableStateFlow(LiveState())
    private val handler = Handler(Looper.getMainLooper())
    private val audio = NativeVoiceAudio(store.getApplication())
    private val client =
        OkHttpClient.Builder()
            .connectTimeout(15, TimeUnit.SECONDS)
            .readTimeout(0, TimeUnit.MILLISECONDS)
            .writeTimeout(15, TimeUnit.SECONDS)
            .pingInterval(20, TimeUnit.SECONDS)
            .retryOnConnectionFailure(false)
            .build()
    private var socket: WebSocket? = null
    private var conversation = Conversation()
    private var sessionGeneration = 0
    private var stopping = false
    private var versionSent = ""
    private val edited = mutableSetOf<String>()

    fun start(language: String, voice: Boolean) {
        if (state.value.connecting || state.value.connected) return
        val config = store.state.value.service.validated()
        require(config.enabled) { "Enable your optional AI processor in Settings first." }
        require(language in voiceLanguages)
        val p = store.find(projectId)
        require(p.conversations.size < 20) {
            "Export and remove an older conversation before starting another."
        }
        conversation = Conversation(language = language)
        edited.clear()
        stopping = false
        sessionGeneration++
        val generation = sessionGeneration
        state.value = LiveState(connecting = true, voice = voice, status = "Connecting…")
        val url =
            config.url.replaceFirst("https://", "wss://").replaceFirst("http://", "ws://") +
                "/api/realtime"
        socket =
            client.newWebSocket(
                Request.Builder()
                    .url(url)
                    .header("Authorization", "Bearer ${config.token}")
                    .build(),
                object : WebSocketListener() {
                    override fun onOpen(webSocket: WebSocket, response: Response) {
                        handler.post {
                            if (generation != sessionGeneration) return@post
                            versionSent = p.current.id
                            send(
                                buildJsonObject {
                                    put("type", "dwellio.start")
                                    put("language", language)
                                    put("voice", voice)
                                    put("version", codec.encodeToJsonElement(p.current))
                                },
                            )
                        }
                    }

                    override fun onMessage(webSocket: WebSocket, text: String) {
                        if (generation != sessionGeneration) return
                        try {
                            require(text.length <= 2 * 1024 * 1024)
                            val event = codec.parseToJsonElement(text).jsonObject
                            if (event["type"]?.jsonPrimitive?.content == "dwellio.audio") {
                                audio.enqueue(
                                    event["id"]!!.jsonPrimitive.content,
                                    event["audio"]!!.jsonPrimitive.content,
                                )
                            } else
                                handler.post { if (generation == sessionGeneration) handle(event) }
                        } catch (_: Exception) {
                            handler.post {
                                if (generation == sessionGeneration)
                                    fail(
                                        "The voice stream could not continue. Your transcript is kept locally.",
                                    )
                            }
                        }
                    }

                    override fun onFailure(
                        webSocket: WebSocket,
                        t: Throwable,
                        response: Response?,
                    ) {
                        handler.post {
                            if (generation == sessionGeneration && !stopping)
                                fail(
                                    "Could not connect. Check the processor URL, access code, Realtime access and network.",
                                )
                        }
                    }

                    override fun onClosed(webSocket: WebSocket, code: Int, reason: String) {
                        handler.post { if (generation == sessionGeneration) stop() }
                    }
                },
            )
        handler.postDelayed(
            {
                if (generation == sessionGeneration && state.value.connecting)
                    fail(
                        "The processor did not become ready. Check its Realtime model and network.",
                    )
            },
            25000,
        )
    }

    private fun send(event: JsonObject) {
        val ws = socket ?: return
        check(ws.queueSize() < 192000) { "Network is too slow for live audio." }
        check(ws.send(event.toString())) { "Conversation connection closed." }
    }

    private fun handle(event: JsonObject) {
        try {
            fun str(key: String) = event[key]?.jsonPrimitive?.content.orEmpty()
            when (str("type")) {
                "dwellio.ready" -> {
                    state.value =
                        state.value.copy(
                            connecting = false,
                            connected = true,
                            status = if (state.value.voice) "Listening" else "Connected",
                        )
                    if (state.value.voice) {
                        audio.startPlayback()
                        runCatching { startMic() }
                            .onFailure {
                                state.value = state.value.copy(muted = true, error = it.message)
                            }
                    }
                }
                "dwellio.status" -> state.value = state.value.copy(status = str("status"))
                "dwellio.user_transcript" -> turn(str("id"), "user", str("text"), false, true)
                "dwellio.assistant_delta" -> turn(str("id"), "assistant", str("delta"), true, false)
                "dwellio.assistant_done" -> turn(str("id"), "assistant", str("text"), false, true)
                "dwellio.interrupted" -> interrupt()
                "dwellio.proposal" -> {
                    val p = codec.decodeFromJsonElement<VoiceProposal>(event["proposal"]!!)
                    if (state.value.proposals.none { it.id == p.id })
                        state.value =
                            state.value.copy(proposals = (state.value.proposals + p).takeLast(30))
                }
                "dwellio.notice" -> state.value = state.value.copy(error = str("message"))
                "dwellio.error" -> fail(str("message"))
                "dwellio.closed" -> stop()
            }
        } catch (e: Exception) {
            fail(e.message ?: "Conversation stopped.")
        }
    }

    private fun startMic() {
        audio.startMicrophone(
            { bytes ->
                try {
                    send(
                        buildJsonObject {
                            put("type", "dwellio.audio")
                            put("audio", Base64.encodeToString(bytes, Base64.NO_WRAP))
                        },
                    )
                } catch (_: Exception) {
                    handler.post {
                        fail("The network fell behind. Reconnect when the connection is steadier.")
                    }
                }
            },
            { error ->
                handler.post {
                    audio.stopMicrophone()
                    state.value = state.value.copy(muted = true, error = error)
                }
            },
        )
    }

    private fun turn(id: String, role: String, text: String, append: Boolean, complete: Boolean) {
        val list = state.value.turns.toMutableList()
        val at = list.indexOfFirst { it.id == id }
        if (at >= 0)
            list[at] = list[at].copy(text = ((if (append) list[at].text else "") + text).take(6000))
        else if (list.size < 200) list += ChatTurn(id, role, text.take(6000))
        else {
            fail("Transcript limit reached. Start a new conversation.")
            return
        }
        state.value = state.value.copy(turns = list)
        if (complete) persist()
    }

    private fun persist() {
        if (state.value.turns.isEmpty()) return
        conversation = conversation.copy(turns = state.value.turns)
        runCatching { store.saveConversation(projectId, conversation) }
            .onFailure {
                state.value =
                    state.value.copy(error = "Transcript could not be saved: ${it.message}")
            }
    }

    fun sendText(text: String) {
        require(text.isNotBlank() && text.length <= 6000)
        require(state.value.connected && state.value.status !in listOf("Thinking", "Replying")) {
            "Wait for this reply or interrupt it before sending another message."
        }
        send(
            buildJsonObject {
                put("type", "dwellio.text")
                put("text", text.trim())
            },
        )
        state.value = state.value.copy(status = "Thinking")
    }

    fun toggleMute() {
        if (!state.value.voice || !state.value.connected) return
        val muted = !state.value.muted
        if (muted) {
            audio.stopMicrophone()
            send(buildJsonObject { put("type", "dwellio.mute") })
        } else startMic()
        state.value = state.value.copy(muted = muted)
    }

    fun interrupt() {
        val pos = audio.interrupt()
        if (state.value.connected)
            send(
                buildJsonObject {
                    put("type", "dwellio.interrupt")
                    pos.itemId?.let { put("itemId", it) }
                    put("playedMs", pos.milliseconds)
                },
            )
    }

    fun apply(proposal: VoiceProposal) {
        if (proposal.id in edited) return
        store.applyProposal(projectId, proposal)
        edited += proposal.id
        state.value =
            state.value.copy(decisions = state.value.decisions + (proposal.id to "Applied locally"))
        refreshContext()
    }

    fun dismiss(proposal: VoiceProposal) {
        edited += proposal.id
        state.value =
            state.value.copy(decisions = state.value.decisions + (proposal.id to "Dismissed"))
    }

    fun refreshContext() {
        if (!state.value.connected) return
        val v = store.find(projectId).current
        if (v.id != versionSent) {
            versionSent = v.id
            send(
                buildJsonObject {
                    put("type", "dwellio.context")
                    put("version", codec.encodeToJsonElement(v))
                },
            )
        }
    }

    private fun fail(error: String) {
        state.value = state.value.copy(error = error)
        stop()
    }

    fun stop() {
        if (stopping) return
        stopping = true
        sessionGeneration++
        runCatching { send(buildJsonObject { put("type", "dwellio.stop") }) }
        socket?.close(1000, "User ended conversation")
        socket = null
        audio.close()
        persist()
        state.value =
            state.value.copy(
                connected = false,
                connecting = false,
                status = "Ended · transcript on this phone",
            )
    }

    fun release() {
        stop()
        client.dispatcher.executorService.shutdown()
        client.connectionPool.evictAll()
    }
}
