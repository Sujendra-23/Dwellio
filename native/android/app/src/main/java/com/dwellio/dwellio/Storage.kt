package com.dwellio.dwellio

import android.app.Application
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.net.Uri
import android.util.Base64
import androidx.exifinterface.media.ExifInterface
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import kotlin.math.max
import kotlin.math.roundToInt
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.MutableStateFlow

class Repository(val context: Context) {
    val root = File(context.filesDir, "dwellio").apply { mkdirs() }
    private val images = File(root, "images").apply { mkdirs() }
    private val primary = File(root, "projects.json")
    private val backup = File(root, "projects.backup.json")
    private var primaryValid = false

    fun image(name: String): File {
        require(validPhoto(name)) { "Invalid image filename." }
        return File(images, name)
    }

    fun load(): LocalState {
        if (!primary.exists() && !backup.exists()) return LocalState()
        for (f in listOf(primary, backup)) try {
            if (!f.exists()) continue
            require(f.length() <= 64L * 1024 * 1024)
            val value = codec.decodeFromString<LocalState>(f.readText())
            value.projects.forEach { it.validate() }
            require(value.projects.map { it.id }.distinct().size == value.projects.size)
            value.pendingJob?.let {
                require(validId(it.projectId))
                it.version.validate()
                require(it.jobId == null || validId(it.jobId))
            }
            primaryValid = f == primary
            return value.copy(
                service = runCatching { value.service.validated() }.getOrDefault(ServiceSettings()),
            )
        } catch (_: Exception) {
            /* Keep both files untouched until a complete state can be recovered. */
        }
        error("Saved rooms could not be read. The original files are still on this phone.")
    }

    fun save(value: LocalState) {
        val bytes = codec.encodeToString(value).toByteArray()
        require(bytes.size <= 64 * 1024 * 1024) {
            "This library is too large. Export and remove an older room before continuing."
        }
        val temp = File(root, "projects.pending.json")
        FileOutputStream(temp).use {
            it.write(bytes)
            it.fd.sync()
        }
        if (primaryValid && primary.exists()) primary.copyTo(backup, overwrite = true)
        check(temp.renameTo(primary)) {
            "The phone could not save this change. Free some storage and try again."
        }
        primaryValid = true
    }

    fun readBounded(uri: Uri, limit: Int): ByteArray =
        context.contentResolver.openInputStream(uri)!!.use { input ->
            val out = ByteArrayOutputStream()
            val buffer = ByteArray(32768)
            while (true) {
                val n = input.read(buffer)
                if (n < 0) break
                require(out.size() + n <= limit) { "This file is too large." }
                out.write(buffer, 0, n)
            }
            out.toByteArray()
        }

    fun photo(bytes: ByteArray): String {
        require(bytes.isNotEmpty() && bytes.size <= 15 * 1024 * 1024) {
            "Choose a photo smaller than 15 MB."
        }
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        require(
            bounds.outWidth > 0 &&
                bounds.outHeight > 0 &&
                bounds.outWidth.toLong() * bounds.outHeight <= 20000000,
        ) {
            "Choose a photo up to 20 megapixels."
        }
        val options =
            BitmapFactory.Options().apply {
                inSampleSize = 1
                while (max(bounds.outWidth, bounds.outHeight) / inSampleSize > 4000) inSampleSize *=
                    2
            }
        var bitmap =
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)
                ?: error("Could not read the photo.")
        val exif = runCatching { ExifInterface(ByteArrayInputStream(bytes)) }.getOrNull()
        val matrix = Matrix()
        when (exif?.getAttributeInt(ExifInterface.TAG_ORIENTATION, 1)) {
            2 -> matrix.setScale(-1f, 1f)
            3 -> matrix.setRotate(180f)
            4 -> matrix.setScale(1f, -1f)
            5 -> {
                matrix.setRotate(90f)
                matrix.postScale(-1f, 1f)
            }
            6 -> matrix.setRotate(90f)
            7 -> {
                matrix.setRotate(270f)
                matrix.postScale(-1f, 1f)
            }
            8 -> matrix.setRotate(270f)
        }
        if (!matrix.isIdentity) {
            val next = Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, bitmap.height, matrix, true)
            if (next !== bitmap) bitmap.recycle()
            bitmap = next
        }
        val factor = 2560.0 / max(bitmap.width, bitmap.height)
        if (factor < 1) {
            val next =
                Bitmap.createScaledBitmap(
                    bitmap,
                    (bitmap.width * factor).roundToInt(),
                    (bitmap.height * factor).roundToInt(),
                    true,
                )
            bitmap.recycle()
            bitmap = next
        }
        val name = "${uid()}.jpg"
        FileOutputStream(image(name)).use {
            check(bitmap.compress(Bitmap.CompressFormat.JPEG, 90, it))
            it.fd.sync()
        }
        bitmap.recycle()
        return name
    }

    fun export(project: Project): File {
        require(refs(project).size <= 100) {
            "This room contains more than 100 photos. Duplicate the current design for a smaller backup."
        }
        var total = 0L
        val photos =
            refs(project).associateWith { name ->
                val f = image(name)
                require(f.exists()) { "A room photo is missing. Restore an earlier backup first." }
                total += f.length()
                require(total <= 24 * 1024 * 1024) {
                    "Export exceeds 24 MB. Duplicate the current design for a smaller backup."
                }
                Base64.encodeToString(f.readBytes(), Base64.NO_WRAP)
            }
        val folder =
            File(context.cacheDir, "exports").apply {
                mkdirs()
                listFiles()?.forEach { it.delete() }
            }
        return File(folder, "${project.id}.dwellio").apply {
            val bytes =
                codec.encodeToString(Backup(project = project, images = photos)).toByteArray()
            require(bytes.size <= 36 * 1024 * 1024) {
                "This backup exceeds 36 MB. Duplicate the current design for a smaller backup."
            }
            writeBytes(bytes)
        }
    }

    fun import(bytes: ByteArray): Project {
        require(bytes.size <= 36 * 1024 * 1024) { "Choose a backup smaller than 36 MB." }
        val envelope = codec.decodeFromString<Backup>(bytes.toString(Charsets.UTF_8))
        require(
            envelope.format == "dwellio-project" &&
                envelope.version == 1 &&
                envelope.images.size <= 100,
        ) {
            "Unsupported Dwellio backup."
        }
        envelope.project.validate()
        val refs = refs(envelope.project)
        require(refs.all { it in envelope.images }) { "The backup is missing photos." }
        val written = mutableListOf<String>()
        try {
            val names = refs.associateWith { old ->
                require(validPhoto(old))
                photo(Base64.decode(envelope.images.getValue(old), Base64.DEFAULT)).also {
                    written += it
                }
            }
            val ids = envelope.project.versions.associate { it.id to uid() }
            return envelope.project.copy(
                id = uid(),
                createdAt = now(),
                archived = false,
                path = envelope.project.path.map { ids.getValue(it) },
                versions =
                    envelope.project.versions.map { v ->
                        v.copy(
                            id = ids.getValue(v.id),
                            spec = v.spec.copy(photo = v.spec.photo?.let { names.getValue(it) }),
                            image = v.image?.let { names.getValue(it) },
                        )
                    },
            )
        } catch (e: Exception) {
            written.forEach { image(it).delete() }
            throw e
        }
    }

    fun cleanup(projects: List<Project>) {
        backup.delete()
        val keep = projects.flatMap { refs(it) }.toSet()
        images.listFiles()?.filter { it.name !in keep }?.forEach { it.delete() }
    }

    private fun refs(p: Project) =
        p.versions.flatMap { listOfNotNull(it.spec.photo, it.image) }.toSet()
}

class AppStore(app: Application) : AndroidViewModel(app) {
    val repo = Repository(app)
    val account = AccountStore(app)

    override fun onCleared() {
        account.close()
        super.onCleared()
    }

    val state = MutableStateFlow(LocalState())
    val message = MutableStateFlow<String?>(null)
    val busy = MutableStateFlow(false)
    val loaded = MutableStateFlow(false)
    val loadError = MutableStateFlow<String?>(null)
    val catalog: List<Product> =
        codec.decodeFromString(
            app.assets.open("catalog.json").bufferedReader().use { it.readText() },
        )
    private var poller: Job? = null

    init {
        retryLoad()
    }

    fun retryLoad() {
        loadError.value = null
        viewModelScope.launch {
            try {
                state.value = withContext(Dispatchers.IO) { repo.load() }
                loaded.value = true
                if (state.value.pendingJob != null && state.value.service.enabled) resumePreview()
            } catch (e: Exception) {
                loadError.value =
                    e.message
                        ?: "Your saved rooms could not be opened. Your files remain on this phone."
            }
        }
    }

    fun run(action: suspend () -> Unit) {
        viewModelScope.launch {
            try {
                action()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                message.value = e.message ?: "The change could not be completed."
            }
        }
    }

    // Persist before publishing a state, so failed writes cannot masquerade as saved changes.
    fun set(next: LocalState) {
        check(loaded.value) { "Saved rooms have not loaded. Restart before making changes." }
        repo.save(next)
        state.value = next
    }

    fun update(project: Project) =
        set(
            state.value.copy(
                projects = state.value.projects.map { if (it.id == project.id) project else it },
            ),
        )

    fun find(id: String) = state.value.projects.first { it.id == id }

    fun create(spec: RoomSpec): Project {
        val p = Project.create(spec)
        set(state.value.copy(projects = listOf(p) + state.value.projects))
        return p
    }

    fun change(id: String, label: String, transform: (Version) -> Version) {
        val p = find(id)
        val v =
            transform(p.current).let { changed ->
                changed.copy(
                    id = uid(),
                    createdAt = now(),
                    label = label,
                    image = null,
                    imageKind = null,
                    arPlacements =
                        changed.arPlacements.filter { a ->
                            changed.items.any { it.id == a.itemId && it.dimensionsVerified }
                        },
                )
            }
        update(p.commit(v))
    }

    fun saveAR(id: String, placements: List<ARPlacement>, photo: String? = null) {
        val p = find(id)
        val v =
            p.current.copy(
                id = uid(),
                createdAt = now(),
                label = if (photo == null) "AR placement" else "AR camera capture",
                arPlacements = placements,
                image = photo ?: p.current.image,
                imageKind = if (photo == null) p.current.imageKind else "ar",
            )
        update(p.commit(v))
    }

    fun saveLiveCamera(
        base: Project,
        design: Version,
        placements: List<ARPlacement>,
        style: String,
        photo: String? = null,
    ): Project {
        val latest = state.value.projects.firstOrNull { it.id == base.id }
        val next = commitLiveCamera(base, latest, design, placements, style, photo)
        set(
            state.value.copy(
                projects =
                    if (latest == null) listOf(next) + state.value.projects
                    else state.value.projects.map { if (it.id == next.id) next else it },
            ),
        )
        return next
    }

    fun saveConversation(id: String, conversation: Conversation) {
        conversation.validate()
        val p = find(id)
        val list = p.conversations.filter { it.id != conversation.id } + conversation
        require(list.size <= 20) {
            "Export and remove an older conversation before saving another."
        }
        update(p.copy(conversations = list))
    }

    fun deleteConversation(id: String, conversationId: String) {
        val p = find(id)
        update(p.copy(conversations = p.conversations.filter { it.id != conversationId }))
    }

    fun applyProposal(id: String, proposal: VoiceProposal) {
        update(applyVoiceProposal(find(id), proposal, catalog))
    }

    fun duplicate(p: Project) {
        val base =
            Project.create(
                p.current.spec.copy(name = "${p.current.spec.name.take(100)} copy"),
                p.current.items,
            )
        val copy =
            base.copy(
                versions =
                    listOf(
                        base.current.copy(
                            image = p.current.image,
                            imageKind = p.current.imageKind,
                            arPlacements = p.current.arPlacements,
                        ),
                    ),
            )
        set(state.value.copy(projects = listOf(copy) + state.value.projects))
    }

    fun delete(p: Project) {
        require(state.value.pendingJob?.projectId != p.id) {
            "Finish or forget this room's pending AI request before deleting it."
        }
        val projects = state.value.projects.filter { it.id != p.id }
        set(state.value.copy(projects = projects))
        repo.cleanup(projects)
    }

    fun configure(service: ServiceSettings) {
        require(state.value.pendingJob == null) {
            "Finish or forget the pending AI request before changing service settings."
        }
        set(state.value.copy(service = service.validated()))
    }

    fun preview(p: Project) {
        require(state.value.pendingJob == null) {
            "A preview is already pending. Resume or forget it in Settings."
        }
        require(p.current.spec.photo != null) { "Add a room photo first." }
        require(state.value.service.enabled) {
            "Connect the optional AI service in Settings first."
        }
        val v =
            p.current.copy(
                id = uid(),
                label = "AI preview",
                createdAt = now(),
                image = null,
                imageKind = "ai",
            )
        set(state.value.copy(pendingJob = Pending(p.id, v, p.current.id)))
        resumePreview()
    }

    fun forgetPreview() {
        poller?.cancel()
        set(state.value.copy(pendingJob = null))
        busy.value = false
    }

    fun resumePreview() {
        if (poller?.isActive == true) return
        poller = viewModelScope.launch {
            busy.value = true
            try {
                var pending = state.value.pendingJob ?: return@launch
                val api = DesignService(state.value.service)
                if (pending.jobId == null) {
                    require(
                        java.time.Duration.between(
                                parseInstant(pending.version.createdAt),
                                java.time.Instant.now(),
                            )
                            .seconds <= 1800,
                    ) {
                        "This preview request has expired. Forget it before starting a new one."
                    }
                    val id = withContext(Dispatchers.IO) { api.submit(pending, repo) }
                    pending = pending.copy(jobId = id)
                    set(state.value.copy(pendingJob = pending))
                }
                repeat(200) {
                    val result = withContext(Dispatchers.IO) { api.poll(pending.jobId!!) }
                    when (result) {
                        "COMPLETED" -> {
                            val photo =
                                withContext(Dispatchers.IO) {
                                    repo.photo(api.download(pending.jobId!!))
                                }
                            val p = find(pending.projectId)
                            val v =
                                pending.version.copy(
                                    imageKind = "ai",
                                    image = photo,
                                    notes =
                                        "AI visualization. Product likeness and architectural details may differ. Verify the measured plan.",
                                )
                            // Preserve newer edits; completed preview is always retained in
                            // history.
                            val next =
                                if (p.current.id == pending.baseVersionId) p.commit(v)
                                else p.copy(versions = p.versions + v)
                            set(
                                state.value.copy(
                                    projects =
                                        state.value.projects.map {
                                            if (it.id == p.id) next else it
                                        },
                                    pendingJob = null,
                                ),
                            )
                            message.value = "AI preview saved on this phone."
                            return@launch
                        }
                        "FAILED" -> {
                            set(state.value.copy(pendingJob = null))
                            error(
                                "The AI preview failed or expired. Your previous design is unchanged.",
                            )
                        }
                    }
                    delay(3000)
                }
                message.value = "The preview is still pending. Resume it from Settings."
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                message.value =
                    e.message ?: "Preview interrupted. Resume the same request in Settings."
            } finally {
                busy.value = false
            }
        }
    }
}
