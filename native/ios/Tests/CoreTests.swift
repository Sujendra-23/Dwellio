import XCTest

@testable import DwellioCore

final class CoreTests: XCTestCase {
  func product(_ id: String = "IN-123", _ price: Double = 2000, _ category: String = "sofa")
    -> Product
  {
    Product(
      id: id, name: "Test \(category)", category: category, country: "IN", currency: "INR",
      url: "https://www.ikea.com/in/en/p/test-123/", retailer: "IKEA",
      checkedAt: "2026-11-25T00:00:00Z", width: 1200, depth: 700, height: 800, price: price)
  }
  func testBranchHistoryRetainsAndRestores() throws {
    let p = try Project.create(RoomSpec())
    var v = p.current
    v.id = uid()
    v.label = "A"
    let a = try p.commit(v)
    var undo = a
    undo.cursor = 0
    var other = v
    other.id = uid()
    other.label = "B"
    let b = try undo.commit(other)
    XCTAssertEqual(b.versions.count, 3)
    XCTAssertFalse(b.path.contains(v.id))
    XCTAssertEqual(b.restoring(v.id).current.id, v.id)
    try b.validate()
  }
  func testRotatedDoorFitAndUnverified() {
    var spec = RoomSpec()
    spec.width = 1500
    spec.length = 2500
    spec.doorMeasured = true
    var i = SceneItem(product())
    i.x = 800
    i.z = 0
    i.rotation = 90
    XCTAssertTrue(fit(spec, [i]).conflicts.isEmpty)
    i.z = 600
    XCTAssertFalse(fit(spec, [i]).conflicts.isEmpty)
    i.dimensionsVerified = false
    XCTAssertFalse(fit(spec, [i]).unverified.isEmpty)
  }
  func testRugDoesNotCollide() {
    let i = SceneItem(product())
    var rug = i
    rug.id = uid()
    rug.category = "rug"
    XCTAssertTrue(fit(RoomSpec(), [i, rug]).conflicts.isEmpty)
    rug.category = "sofa"
    XCTAssertEqual(fit(RoomSpec(), [i, rug]).conflicts.count, 1)
  }
  func testPlannerPreservesFixedAndBudget() {
    var s = RoomSpec()
    s.budget = 2500
    var fixed = SceneItem(
      name: "Existing", category: "obstacle", country: "IN", width: 500, depth: 500, height: 500)
    fixed.locked = true
    let catalog = [product(), product("IN-456", 1000, "table")]
    let items = plan(s, [fixed], catalog)
    XCTAssertTrue(items.contains(fixed))
    XCTAssertLessThanOrEqual(total(items, catalog, "IN"), 2500)
    XCTAssertTrue(fit(s, items).conflicts.isEmpty)
  }
  func testExactOffersAndFreshness() {
    let p = product()
    let old = Offer(
      productKey: p.key, country: "IN", currency: "INR", retailer: "IKEA", url: p.url,
      checkedAt: "2026-11-20T00:00:00Z", price: 100)
    var fresh = old
    fresh.price = 2500
    fresh.checkedAt = "2026-11-25T00:00:00Z"
    fresh.source = "retailer_live"
    var wrong = fresh
    wrong.productKey = "OTHER"
    wrong.price = 1
    var unavailable = fresh
    unavailable.stock = "unavailable"
    unavailable.price = 1
    let offers = rankedOffers(
      p, [old, fresh, wrong, unavailable], date: parseDate("2026-11-25T01:00:00Z")!)
    XCTAssertEqual(offers.count, 1)
    XCTAssertEqual(offers.first?.price, 2500)
  }
  func testRejectsProviderKeyAndRemoteCleartext() throws {
    for url in [
      "http://example.com", "https://user:pass@example.com", "https://example.com/api/../secret",
      "https://example.com/api/%2e%2e/secret", "https://example.com/api//secret",
      "https://example.com/api?token=secret",
    ] {
      XCTAssertThrowsError(
        try ServiceSettings(url: url, token: String(repeating: "x", count: 30), enabled: true)
          .validated())
    }
    XCTAssertThrowsError(
      try ServiceSettings(url: "https://example.com", token: " sk-secret", enabled: true)
        .validated())
    XCTAssertEqual(
      try ServiceSettings(
        url: "https://example.supabase.co/functions/v1/ai-processor/",
        token: String(repeating: "x", count: 30), enabled: true
      ).validated().url, "https://example.supabase.co/functions/v1/ai-processor")
  }
  func testLegacyIdentityIsDroppedAndRoundTrip() throws {
    let p = try Project.create(RoomSpec())
    var j = try JSONSerialization.jsonObject(with: JSONEncoder().encode(p)) as! [String: Any]
    j["owner"] = "old-account"
    let decoded = try JSONDecoder().decode(
      Project.self, from: JSONSerialization.data(withJSONObject: j))
    try decoded.validate()
    XCTAssertEqual(decoded.id, p.id)
    XCTAssertFalse(
      String(data: try JSONEncoder().encode(decoded), encoding: .utf8)!.contains("old-account"))
  }
  func testRejectsTraversalAndInvalidGeometry() {
    XCTAssertFalse(validPhoto("../secret.jpg"))
    var i = SceneItem(product())
    i.rotation = 45
    XCTAssertThrowsError(try i.validate())
    var s = RoomSpec()
    s.doorMeasured = true
    s.doorX = 4400
    XCTAssertThrowsError(try s.validate())
  }
}
