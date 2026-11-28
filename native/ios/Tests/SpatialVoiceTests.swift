import XCTest

@testable import DwellioCore

final class SpatialVoiceTests: XCTestCase {
  func project() throws -> Project {
    var spec = RoomSpec()
    spec.width = 4000
    spec.length = 5000
    var item = SceneItem(
      name: "Measured sofa", category: "sofa", country: "IN", width: 2000, depth: 800, height: 750)
    item.x = 500
    item.z = 700
    item.rotation = 90
    return try Project.create(spec, items: [item])
  }
  func testARUsesMetresAndRotatedCentre() throws {
    var p = try project()
    var unknown = p.current.items[0]
    unknown.id = uid()
    unknown.dimensionsVerified = false
    p.versions[0].items.append(unknown)
    let poses = try initialARPlacements(p.current)
    XCTAssertEqual(poses.count, 1)
    XCTAssertEqual(poses[0].x, -1.1, accuracy: 0.00001)
    XCTAssertEqual(poses[0].z, -0.8, accuracy: 0.00001)
    var saved = poses[0]
    saved.x = 1.25
    saved.visible = false
    p.versions[0].arPlacements = [saved]
    XCTAssertEqual(try initialARPlacements(p.current).first, saved)
  }
  func testARAndMultilingualTranscriptsRoundTrip() throws {
    var p = try project()
    p.versions[0].arPlacements = try initialARPlacements(p.current)
    p.versions[0].image = "capture.jpg"
    p.versions[0].imageKind = "ar"
    p.conversations = [
      Conversation(language: "te", turns: [ChatTurn(id: "msg_1", role: "user", text: "నా గదిని మార్చండి")])
    ]
    try p.validate()
    let backup = Backup(project: p, images: ["capture.jpg": "test"])
    let decoded = try JSONDecoder().decode(Backup.self, from: JSONEncoder().encode(backup))
    try decoded.project.validate()
    XCTAssertEqual(decoded.project.current.imageKind, "ar")
    XCTAssertEqual(decoded.project.current.arPlacements, p.current.arPlacements)
    XCTAssertEqual(decoded.project.conversations?.first?.turns.first?.text, "నా గదిని మార్చండి")
  }
  func testRejectsBadReferencesCoordinatesAndLimits() throws {
    var p = try project()
    var pose = try initialARPlacements(p.current)[0]
    pose.x = .nan
    XCTAssertThrowsError(try pose.validate())
    pose.x = 0
    pose.rotation = 45
    XCTAssertThrowsError(try pose.validate())
    pose.rotation = 0
    pose.itemId = "missing"
    p.versions[0].arPlacements = [pose]
    XCTAssertThrowsError(try p.validate())
    XCTAssertThrowsError(try Conversation(language: "missing").validate())
    XCTAssertThrowsError(
      try Conversation(turns: (0..<201).map { ChatTurn(id: "msg_\($0)", role: "user", text: "hi") })
        .validate())
  }
  func testOldVersionsDecodeWithoutNewFields() throws {
    let p = try project()
    var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(p)) as! [String: Any]
    json.removeValue(forKey: "conversations")
    var versions = json["versions"] as! [[String: Any]]
    versions[0].removeValue(forKey: "arPlacements")
    versions[0].removeValue(forKey: "imageKind")
    json["versions"] = versions
    let decoded = try JSONDecoder().decode(
      Project.self, from: JSONSerialization.data(withJSONObject: json))
    try decoded.validate()
    XCTAssertNil(decoded.conversations)
    XCTAssertNil(decoded.current.arPlacements)
  }
  func testProposalRequiresCurrentVersionAndPreservesUndo() throws {
    let p = try project()
    let proposal = VoiceProposal(
      id: "call_budget", baseVersionId: p.current.id, action: "set_budget", budget: 25000)
    XCTAssertNotEqual(p.current.spec.budget, 25000)
    let next = try applyVoiceProposal(p, proposal, [])
    XCTAssertEqual(next.current.spec.budget, 25000)
    XCTAssertEqual(next.versions.count, 2)
    XCTAssertEqual(next.versions[0].id, p.current.id)
    XCTAssertThrowsError(try applyVoiceProposal(next, proposal, []))
    var invalid = proposal
    invalid.action = "delete_project"
    XCTAssertThrowsError(try applyVoiceProposal(p, invalid, []))
  }
  func testLockedUnknownAndCrossRegionItemsRejected() throws {
    var p = try project()
    let proposal = VoiceProposal(
      id: "call_move", baseVersionId: p.current.id, action: "move_item",
      itemId: p.current.items[0].id, xCm: 30, zCm: 60)
    let moved = try applyVoiceProposal(p, proposal, [])
    XCTAssertEqual(moved.current.items[0].x, 300)
    p.versions[0].items[0].locked = true
    XCTAssertThrowsError(try applyVoiceProposal(p, proposal, []))
    var invalid = proposal
    invalid.action = "replace_item"
    invalid.productId = "US-unknown"
    XCTAssertThrowsError(try applyVoiceProposal(p, invalid, []))
  }
  func testScanMeasuresRotatedRoomFacesAndRejectsBadCorners() throws {
    let scan = try measureRoom([
      ScanPoint(x: 10, y: 0.02, z: 5), ScanPoint(x: 10, y: 0.01, z: 9), ScanPoint(x: 7, y: 0, z: 9),
      ScanPoint(x: 7, y: 0.01, z: 5),
    ])
    XCTAssertEqual(scan.width, 4000, accuracy: 0.01)
    XCTAssertEqual(scan.length, 3000, accuracy: 0.01)
    XCTAssertEqual(scan.area, 12, accuracy: 0.0001)
    XCTAssertEqual(scan.wallLengths, [4000, 3000, 4000, 3000])
    let spec = try scan.spec(RoomSpec(), ceilingY: 2.61)
    XCTAssertEqual(spec.height, 2600, accuracy: 0.01)
    XCTAssertEqual(spec.outline?.count, 4)
    XCTAssertEqual(spec.scanEstimated, true)
    XCTAssertEqual(scan.yaw, -Double.pi / 2, accuracy: 0.0001)
    XCTAssertThrowsError(try scan.spec(RoomSpec(), ceilingY: 0.8))
    XCTAssertThrowsError(
      try measureRoom([
        ScanPoint(x: 0, y: 0, z: 0), ScanPoint(x: 2, y: 0.4, z: 0), ScanPoint(x: 2, y: 0, z: 2),
      ]))
    XCTAssertThrowsError(
      try measureRoom([
        ScanPoint(x: 0, y: 0, z: 0), ScanPoint(x: 4, y: 0, z: 4), ScanPoint(x: 0, y: 0, z: 3),
        ScanPoint(x: 4, y: 0, z: 0),
      ]))
  }
  func testConcaveScanPreventsFurnitureAcrossAlcoveAndRoundTrips() throws {
    let outline = [
      RoomPoint(x: 0, z: 0), RoomPoint(x: 4000, z: 0), RoomPoint(x: 4000, z: 4000),
      RoomPoint(x: 3000, z: 4000), RoomPoint(x: 3000, z: 1000), RoomPoint(x: 1000, z: 1000),
      RoomPoint(x: 1000, z: 4000), RoomPoint(x: 0, z: 4000),
    ]
    var spec = RoomSpec()
    spec.width = 4000
    spec.length = 4000
    spec.outline = outline
    spec.scanEstimated = true
    try spec.validate()
    var across = SceneItem(
      name: "Across alcove", category: "sofa", country: "IN", width: 3000, depth: 3000, height: 750)
    across.x = 500
    across.z = 500
    XCTAssertFalse(footprintInsideOutline(across, outline))
    XCTAssertFalse(fit(spec, [across]).conflicts.isEmpty)
    across.width = 600
    across.depth = 600
    across.x = 200
    across.z = 2000
    XCTAssertTrue(footprintInsideOutline(across, outline))
    let decoded = try JSONDecoder().decode(RoomSpec.self, from: JSONEncoder().encode(spec))
    XCTAssertEqual(decoded.outline, outline)
    XCTAssertEqual(decoded.scanEstimated, true)
    func product(
      _ id: String, _ category: String, _ width: Double, _ depth: Double, _ height: Double,
      _ price: Double
    ) -> Product {
      Product(
        id: id, name: id, category: category, country: "IN", currency: "INR",
        url: "https://www.ikea.com/in/en/p/test-123/", retailer: "IKEA", checkedAt: "2026-11-28",
        width: width, depth: depth, height: height, price: price)
    }
    let catalog = [
      product("too-wide", "sofa", 4000, 2000, 800, 10),
      product("too-tall", "chair", 600, 600, 5000, 10),
      product("fits", "chair", 600, 600, 800, 100),
    ]
    spec.budget = 500
    let suggested = plan(spec, [], catalog)
    XCTAssertEqual(suggested.map(\.productId), ["fits"])
    XCTAssertTrue(fit(spec, suggested).conflicts.isEmpty)
  }
  func testLiveCameraExplicitCommitRejectsStaleSave() throws {
    let base = try project()
    let design = base.current
    let poses = try liveCameraPlacements(design, design.items[0].id, false)
    XCTAssertEqual(poses[0].x, 0)
    XCTAssertTrue(poses[0].visible)
    let saved = try commitLiveCamera(base, nil, design, poses, "Japandi")
    XCTAssertEqual(base.current.spec.style, "Scandinavian")
    XCTAssertEqual(saved.current.spec.style, "Japandi")
    XCTAssertEqual(saved.current.items[0].x, 1600, accuracy: 0.001)
    XCTAssertEqual(saved.current.items[0].z, 1500, accuracy: 0.001)
    XCTAssertNil(saved.current.image)
    XCTAssertEqual(saved.versions.count, 1)
    let edited = try commitLiveCamera(base, base, design, poses, "Modern")
    XCTAssertEqual(edited.versions.count, 2)
    XCTAssertThrowsError(try commitLiveCamera(base, edited, design, poses, "Minimal"))
    XCTAssertThrowsError(try commitLiveCamera(base, nil, design, poses, "Imaginary"))
    XCTAssertEqual(
      Set(designStyles.map { liveStyleColors($0).map(String.init).joined(separator: ",") }).count,
      designStyles.count)
  }
}
