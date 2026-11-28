package com.dwellio.dwellio

import android.content.ContextWrapper
import android.graphics.Bitmap
import androidx.test.platform.app.InstrumentationRegistry
import java.io.ByteArrayOutputStream
import java.io.File
import org.junit.Assert.*
import org.junit.Test

class RepositoryTest {
    private fun repository(): Repository {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        check(context.packageName.endsWith(".dev"))
        val folder =
            File(context.cacheDir, "repository-test").apply {
                deleteRecursively()
                mkdirs()
            }
        return Repository(
            object : ContextWrapper(context) {
                override fun getFilesDir() = folder
            },
        )
    }

    @Test
    fun legacyPythonTimestampAndDefaults() {
        val repo = repository()
        val p =
            Project.create(
                RoomSpec(name = "Upgrade check", photo = "upgrade-fixture.png", style = "Japandi"),
            )
        val date = "2026-11-26T05:36:06.175587+00:00"
        val versions =
            listOf(
                p.current.copy(createdAt = date),
                p.current.copy(id = uid(), createdAt = date, label = "Saved before native update"),
            )
        val legacy =
            p.copy(createdAt = date, versions = versions, path = versions.map { it.id }, cursor = 1)
        legacy.validate()
        val text =
            codec.encodeToString(
                LocalState.serializer(),
                LocalState(projects = listOf(legacy), theme = "light"),
            )
        File(repo.root, "projects.json").writeText(text)
        assertEquals(2, repo.load().projects.first().versions.size)
    }

    @Test
    fun recoversPreviousCompleteSaveWithoutDestroyingIt() {
        val repo = repository()
        val p = Project.create(RoomSpec(name = "First room"))
        val one = LocalState(projects = listOf(p))
        repo.save(one)
        repo.save(one.copy(theme = "dark"))
        File(repo.root, "projects.json").writeText("corrupted")
        val reopened = Repository(repo.context)
        assertEquals(p.id, reopened.load().projects.first().id)
        reopened.save(one.copy(country = "US"))
        assertEquals(
            p.id,
            codec
                .decodeFromString<LocalState>(File(repo.root, "projects.backup.json").readText())
                .projects
                .first()
                .id,
        )
    }

    @Test
    fun exportImportsPhotosAndHistoryWithNewIdsWithoutCredentials() {
        val repo = repository()
        val bitmap = Bitmap.createBitmap(32, 24, Bitmap.Config.ARGB_8888)
        bitmap.eraseColor(android.graphics.Color.GRAY)
        val out = ByteArrayOutputStream()
        bitmap.compress(Bitmap.CompressFormat.PNG, 100, out)
        val name = repo.photo(out.toByteArray())
        val item =
            SceneItem(
                name = "Chair",
                category = "chair",
                country = "IN",
                width = 600.0,
                depth = 600.0,
                height = 800.0,
            )
        val base = Project.create(RoomSpec(photo = name), listOf(item))
        val p =
            base.copy(
                versions =
                    listOf(
                        base.current.copy(
                            image = name,
                            imageKind = "ar",
                            arPlacements = initialARPlacements(base.current),
                        ),
                    ),
                conversations =
                    listOf(
                        Conversation(
                            language = "te",
                            turns = listOf(ChatTurn("msg_1", "user", "నా గది")),
                        ),
                    ),
            )
        repo.save(
            LocalState(
                projects = listOf(p),
                service = ServiceSettings("https://example.com", "private-code-never-export", true),
            ),
        )
        val bytes = repo.export(p).readBytes()
        assertFalse(bytes.toString(Charsets.UTF_8).contains("private-code-never-export"))
        val copy = repo.import(bytes)
        copy.validate()
        assertNotEquals(p.id, copy.id)
        assertNotEquals(p.current.id, copy.current.id)
        assertNotEquals(name, copy.current.spec.photo)
        assertTrue(repo.image(copy.current.spec.photo!!).exists())
        assertEquals(1, copy.versions.size)
        assertEquals("ar", copy.current.imageKind)
        assertEquals(p.current.arPlacements, copy.current.arPlacements)
        assertEquals("నా గది", copy.conversations.single().turns.single().text)
    }
}
