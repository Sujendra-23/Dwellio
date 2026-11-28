package com.dwellio.dwellio

import kotlinx.serialization.json.*
import org.junit.Assert.*
import org.junit.Test

class SpatialVoiceTest {
    private val item =
        SceneItem(
            name = "Measured sofa",
            category = "sofa",
            country = "IN",
            width = 2000.0,
            depth = 800.0,
            height = 750.0,
            x = 500.0,
            z = 700.0,
            rotation = 90.0,
        )

    private fun project() = Project.create(RoomSpec(width = 4000.0, length = 5000.0), listOf(item))

    @Test
    fun arUsesMetresRotatedCentreAndExcludesUnknownDimensions() {
        val p = project()
        val poses =
            initialARPlacements(
                p.current.copy(
                    items = listOf(item, item.copy(id = uid(), dimensionsVerified = false)),
                ),
            )
        assertEquals(1, poses.size)
        assertEquals(-1.1, poses[0].x, 0.00001)
        assertEquals(-0.8, poses[0].z, 0.00001)
        assertEquals(90.0, poses[0].rotation, 0.0)
        val saved = poses[0].copy(x = 1.25, z = -2.0, visible = false)
        assertEquals(
            saved,
            initialARPlacements(p.current.copy(arPlacements = listOf(saved))).single(),
        )
    }

    @Test
    fun arAndMultilingualTranscriptsRoundTripInsideProjectBackup() {
        val p = project()
        val chat =
            Conversation(
                language = "te",
                turns =
                    listOf(
                        ChatTurn("msg_1", "user", "నా గదిని మార్చండి"),
                        ChatTurn("msg_2", "assistant", "మార్పును సమీక్షించండి"),
                    ),
            )
        val next =
            p.copy(
                versions =
                    listOf(
                        p.current.copy(
                            arPlacements = initialARPlacements(p.current),
                            image = "capture.jpg",
                            imageKind = "ar",
                        ),
                    ),
                conversations = listOf(chat),
            )
        next.validate()
        val backup = Backup(project = next, images = mapOf("capture.jpg" to "test"))
        val decoded =
            codec.decodeFromString<Backup>(codec.encodeToString(Backup.serializer(), backup))
        decoded.project.validate()
        assertEquals("ar", decoded.project.current.imageKind)
        assertEquals("నా గదిని మార్చండి", decoded.project.conversations.single().turns.first().text)
        assertEquals(next.current.arPlacements, decoded.project.current.arPlacements)
    }

    @Test
    fun rejectsBadARReferencesCoordinatesAndConversationLimits() {
        val p = project()
        val pose = initialARPlacements(p.current).single()
        listOf(pose.copy(x = Double.NaN), pose.copy(z = 101.0), pose.copy(rotation = 45.0))
            .forEach { assertTrue(runCatching { it.validate() }.isFailure) }
        assertTrue(
            runCatching {
                p.current.copy(arPlacements = listOf(pose.copy(itemId = "missing"))).validate()
            }
                .isFailure,
        )
        assertTrue(
            runCatching { p.current.copy(arPlacements = listOf(pose, pose)).validate() }.isFailure,
        )
        assertTrue(runCatching { Conversation(language = "missing").validate() }.isFailure)
        assertTrue(
            runCatching {
                Conversation(turns = List(201) { ChatTurn("msg_$it", "user", "hi") }).validate()
            }
                .isFailure,
        )
    }

    @Test
    fun oldVersionsDecodeWithoutNewFields() {
        val root =
            codec.encodeToJsonElement(Project.serializer(), project()).jsonObject.toMutableMap()
        root.remove("conversations")
        root["versions"] =
            JsonArray(
                root["versions"]!!.jsonArray.map { v ->
                    JsonObject(
                        v.jsonObject.filterKeys { it !in listOf("arPlacements", "imageKind") },
                    )
                },
            )
        val decoded = codec.decodeFromJsonElement<Project>(JsonObject(root))
        decoded.validate()
        assertTrue(decoded.conversations.isEmpty())
        assertTrue(decoded.current.arPlacements.isEmpty())
    }

    @Test
    fun proposalNeedsReviewCurrentVersionAndPreservesUndoHistory() {
        val p = project()
        val proposal = VoiceProposal("call_budget", p.current.id, "set_budget", budget = 25000.0)
        assertNotEquals(25000.0, p.current.spec.budget)
        val next = applyVoiceProposal(p, proposal, emptyList())
        assertEquals(25000.0, next.current.spec.budget, 0.0)
        assertEquals(2, next.versions.size)
        assertEquals(p.current.id, next.copy(cursor = 0).current.id)
        assertTrue(runCatching { applyVoiceProposal(next, proposal, emptyList()) }.isFailure)
        assertTrue(
            runCatching {
                applyVoiceProposal(p, proposal.copy(action = "delete_project"), emptyList())
            }
                .isFailure,
        )
    }

    @Test
    fun proposalsRejectLockedUnknownAndCrossRegionItems() {
        val p = project()
        val proposal =
            VoiceProposal(
                "call_move",
                p.current.id,
                "move_item",
                itemId = item.id,
                xCm = 30.0,
                zCm = 60.0,
            )
        val moved = applyVoiceProposal(p, proposal, emptyList())
        assertEquals(300.0, moved.current.items.single().x, 0.0)
        assertTrue(
            runCatching {
                applyVoiceProposal(
                    p.copy(
                        versions = listOf(p.current.copy(items = listOf(item.copy(locked = true)))),
                    ),
                    proposal,
                    emptyList(),
                )
            }
                .isFailure,
        )
        assertTrue(
            runCatching { applyVoiceProposal(p, proposal.copy(itemId = "missing"), emptyList()) }
                .isFailure,
        )
        assertTrue(
            runCatching {
                applyVoiceProposal(
                    p,
                    proposal.copy(action = "replace_item", productId = "US-unknown"),
                    emptyList(),
                )
            }
                .isFailure,
        )
    }

    @Test
    fun scanMeasuresRotatedRoomFacesAndRejectsBadCorners() {
        // A 4 x 3 m room rotated 90 degrees in AR world coordinates.
        val scan =
            measureRoom(
                listOf(
                    ScanPoint(10.0, .02, 5.0),
                    ScanPoint(10.0, .01, 9.0),
                    ScanPoint(7.0, .0, 9.0),
                    ScanPoint(7.0, .01, 5.0),
                ),
            )
        assertEquals(4000.0, scan.width, .01)
        assertEquals(3000.0, scan.length, .01)
        assertEquals(12.0, scan.area, .0001)
        assertEquals(listOf(4000.0, 3000.0, 4000.0, 3000.0), scan.wallLengths)
        val spec = scan.spec(RoomSpec(), 2.61)
        assertEquals(2600.0, spec.height, .01)
        assertTrue(spec.scanEstimated)
        assertEquals(4, spec.outline.size)
        assertEquals(-Math.PI / 2, scan.yaw, .0001)
        assertTrue(runCatching { scan.spec(RoomSpec(), .8) }.isFailure)
        assertTrue(
            runCatching {
                measureRoom(
                    listOf(
                        ScanPoint(0.0, 0.0, 0.0),
                        ScanPoint(2.0, .4, 0.0),
                        ScanPoint(2.0, 0.0, 2.0),
                    ),
                )
            }
                .isFailure,
        )
        assertTrue(
            runCatching {
                measureRoom(
                    listOf(
                        ScanPoint(0.0, 0.0, 0.0),
                        ScanPoint(4.0, 0.0, 4.0),
                        ScanPoint(0.0, 0.0, 3.0),
                        ScanPoint(4.0, 0.0, 0.0),
                    ),
                )
            }
                .isFailure,
        )
    }

    @Test
    fun concaveScanPreventsFurnitureAcrossUnoccupiedAlcoveAndRoundTrips() {
        val outline =
            listOf(
                RoomPoint(0.0, 0.0),
                RoomPoint(4000.0, 0.0),
                RoomPoint(4000.0, 4000.0),
                RoomPoint(3000.0, 4000.0),
                RoomPoint(3000.0, 1000.0),
                RoomPoint(1000.0, 1000.0),
                RoomPoint(1000.0, 4000.0),
                RoomPoint(0.0, 4000.0),
            )
        val spec =
            RoomSpec(width = 4000.0, length = 4000.0, outline = outline, scanEstimated = true)
        spec.validate()
        val across = item.copy(width = 3000.0, depth = 3000.0, x = 500.0, z = 500.0, rotation = 0.0)
        assertFalse(footprintInsideOutline(across, outline))
        assertTrue(fit(spec, listOf(across)).conflicts.isNotEmpty())
        assertTrue(
            footprintInsideOutline(
                across.copy(width = 600.0, depth = 600.0, x = 200.0, z = 2000.0),
                outline,
            ),
        )
        val decoded =
            codec.decodeFromString<RoomSpec>(codec.encodeToString(RoomSpec.serializer(), spec))
        assertEquals(outline, decoded.outline)
        assertTrue(decoded.scanEstimated)
        fun product(
            id: String,
            category: String,
            width: Double,
            depth: Double,
            height: Double,
            price: Double,
        ) =
            Product(
                id = id,
                name = id,
                category = category,
                country = "IN",
                currency = "INR",
                url = "https://www.ikea.com/in/en/p/test-123/",
                retailer = "IKEA",
                checkedAt = "2026-11-28",
                width = width,
                depth = depth,
                height = height,
                price = price,
            )
        val catalog =
            listOf(
                product("too-wide", "sofa", 4000.0, 2000.0, 800.0, 10.0),
                product("too-tall", "chair", 600.0, 600.0, 5000.0, 10.0),
                product("fits", "chair", 600.0, 600.0, 800.0, 100.0),
            )
        val suggested = plan(spec.copy(budget = 500.0), emptyList(), catalog)
        assertEquals(listOf("fits"), suggested.map { it.productId })
        assertTrue(fit(spec, suggested).conflicts.isEmpty())
    }

    @Test
    fun liveCameraDraftOnlyCommitsExplicitlyAndRejectsStaleSave() {
        val base = project()
        val design = base.current
        val poses = liveCameraPlacements(design, item.id, false)
        assertEquals(0.0, poses.single().x, 0.0)
        assertTrue(poses.single().visible)
        val saved = commitLiveCamera(base, null, design, poses, "Japandi")
        assertEquals("Scandinavian", base.current.spec.style)
        assertEquals("Japandi", saved.current.spec.style)
        assertEquals(1600.0, saved.current.items.single().x, .001)
        assertEquals(1500.0, saved.current.items.single().z, .001)
        assertNull(saved.current.image)
        assertEquals(1, saved.versions.size)
        val edited = commitLiveCamera(base, base, design, poses, "Modern")
        assertEquals(2, edited.versions.size)
        assertEquals(design.id, edited.versions.first().id)
        assertTrue(
            runCatching { commitLiveCamera(base, edited, design, poses, "Minimal") }.isFailure,
        )
        assertTrue(
            runCatching { commitLiveCamera(base, null, design, poses, "Imaginary") }.isFailure,
        )
        assertEquals(styles.size, styles.map(::liveStyleColors).distinct().size)
    }
}
