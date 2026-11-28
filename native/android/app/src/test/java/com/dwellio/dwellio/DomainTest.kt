package com.dwellio.dwellio

import java.time.Instant
import org.junit.Assert.*
import org.junit.Test

class DomainTest {
    private fun product(id: String = "IN-123", price: Double = 2000.0, category: String = "sofa") =
        Product(
            id,
            "Test $category",
            category,
            "IN",
            currency = "INR",
            url = "https://www.ikea.com/in/en/p/test-123/",
            retailer = "IKEA",
            checkedAt = "2026-11-25T00:00:00Z",
            width = 1200.0,
            depth = 700.0,
            height = 800.0,
            price = price,
        )

    @Test
    fun historyRetainsBranchesAndRestores() {
        val p = Project.create(RoomSpec())
        val v = p.current.copy(id = uid(), label = "A")
        val a = p.commit(v)
        val b = a.copy(cursor = 0).commit(v.copy(id = uid(), label = "B"))
        assertEquals(3, b.versions.size)
        assertFalse(b.path.contains(v.id))
        assertEquals(v.id, b.restore(v.id).current.id)
        b.validate()
    }

    @Test
    fun fitDetectsRotatedFootprintsDoorAndUnknownSizes() {
        val s =
            RoomSpec(
                width = 1500.0,
                length = 2500.0,
                doorMeasured = true,
                doorX = 0.0,
                doorWidth = 900.0,
                doorClearance = 900.0,
            )
        val i = SceneItem.from(product()).copy(x = 800.0, z = 0.0, rotation = 90.0)
        assertTrue(fit(s, listOf(i)).conflicts.isEmpty())
        assertFalse(fit(s, listOf(i.copy(z = 600.0))).conflicts.isEmpty())
        assertTrue(fit(s, listOf(i.copy(dimensionsVerified = false))).unverified.isNotEmpty())
    }

    @Test
    fun rugsDoNotCreateFurnitureCollisions() {
        val i = SceneItem.from(product()).copy(x = 100.0, z = 100.0)
        assertEquals(
            0,
            fit(RoomSpec(), listOf(i, i.copy(id = uid(), category = "rug"))).conflicts.size,
        )
        assertEquals(1, fit(RoomSpec(), listOf(i, i.copy(id = uid()))).conflicts.size)
    }

    @Test
    fun plannerPreservesFixedItemsFitsAndRespectsKnownBudget() {
        val fixed =
            SceneItem(
                name = "Existing",
                category = "obstacle",
                country = "IN",
                width = 500.0,
                depth = 500.0,
                height = 500.0,
                locked = true,
            )
        val s = RoomSpec(budget = 2500.0)
        val result = plan(s, listOf(fixed), listOf(product(), product("IN-456", 1000.0, "table")))
        assertTrue(result.contains(fixed))
        assertTrue(
            total(result, listOf(product(), product("IN-456", 1000.0, "table")), "IN") <= 2500,
        )
        assertTrue(fit(s, result).conflicts.isEmpty())
    }

    @Test
    fun pricesRejectWrongSkuCountryCurrencyAndUnavailable() {
        val p = product()
        val o = Offer(p.key, "IN", "INR", "IKEA", p.url, p.checkedAt, 2000.0)
        val rows =
            listOf(
                o,
                o.copy(productKey = "IKEA:OTHER", price = 1.0),
                o.copy(country = "US", price = 1.0),
                o.copy(currency = "USD", price = 1.0),
                o.copy(stock = "unavailable", price = 1.0),
                o.copy(url = "javascript:alert(1)", price = 1.0),
            )
        assertEquals(listOf(o), rankedOffers(p, rows, Instant.parse("2026-11-25T01:00:00Z")))
    }

    @Test
    fun freshPriceOverridesOldCheaperSnapshot() {
        val p = product()
        val old = Offer(p.key, "IN", "INR", "IKEA", p.url, "2026-11-20T00:00:00Z", 100.0)
        val fresh =
            old.copy(price = 2500.0, checkedAt = "2026-11-25T00:00:00Z", source = "retailer_live")
        assertEquals(
            2500.0,
            rankedOffers(p, listOf(old, fresh), Instant.parse("2026-11-25T01:00:00Z"))
                .first()
                .price,
            0.01,
        )
    }

    @Test
    fun secretsAndRemoteCleartextAreRejected() {
        listOf(
                ServiceSettings("https://example.com", " sk-secret", true),
                ServiceSettings("http://example.com", "x".repeat(30), true),
                ServiceSettings("https://user:pass@example.com", "x".repeat(30), true),
                ServiceSettings("https://example.com/api/../secret", "x".repeat(30), true),
                ServiceSettings("https://example.com/api/%2e%2e/secret", "x".repeat(30), true),
                ServiceSettings("https://example.com/api//secret", "x".repeat(30), true),
                ServiceSettings("https://example.com/api?token=secret", "x".repeat(30), true),
            )
            .forEach { assertTrue(runCatching { it.validated() }.isFailure) }
        assertEquals(
            "http://127.0.0.1:8877",
            ServiceSettings("http://127.0.0.1:8877/", "x".repeat(30), true).validated().url,
        )
        assertEquals(
            "https://example.supabase.co/functions/v1/ai-processor",
            ServiceSettings(
                    "https://example.supabase.co/functions/v1/ai-processor/",
                    "x".repeat(30),
                    true,
                )
                .validated()
                .url,
        )
    }

    @Test
    fun legacyLocalFileDecodesWithoutCloudIdentity() {
        val p = Project.create(RoomSpec())
        val json =
            codec.encodeToString(Project.serializer(), p).dropLast(1) +
                ",\"owner\":\"old-account\"}"
        val decoded = codec.decodeFromString(Project.serializer(), json)
        decoded.validate()
        assertEquals(p.id, decoded.id)
        assertFalse(codec.encodeToString(Project.serializer(), decoded).contains("old-account"))
    }

    @Test
    fun rejectsPathTraversalAndInvalidGeometry() {
        assertFalse(validPhoto("../secret.jpg"))
        assertTrue(
            runCatching { SceneItem.from(product()).copy(rotation = 45.0).validate() }.isFailure,
        )
        assertTrue(
            runCatching { RoomSpec(doorMeasured = true, doorX = 4400.0).validate() }.isFailure,
        )
    }
}
