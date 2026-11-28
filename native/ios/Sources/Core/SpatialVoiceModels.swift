import Foundation

let voiceLanguages: [(String, String)] = [
  ("auto", "Auto detect"), ("en", "English"), ("hi", "हिन्दी · Hindi"), ("te", "తెలుగు · Telugu"),
  ("ta", "தமிழ் · Tamil"), ("kn", "ಕನ್ನಡ · Kannada"), ("ml", "മലയാളം · Malayalam"),
  ("mr", "मराठी · Marathi"), ("bn", "বাংলা · Bengali"), ("gu", "ગુજરાતી · Gujarati"), ("ur", "اردو · Urdu"),
  ("es", "Español"), ("fr", "Français"), ("de", "Deutsch"), ("it", "Italiano"), ("pt", "Português"),
  ("ar", "العربية"), ("ja", "日本語"), ("ko", "한국어"), ("zh", "中文"),
]
struct ARPlacement: Codable, Equatable {
  var itemId: String
  var x: Double
  var z: Double
  var rotation = 0.0
  var visible = true
  func validate() throws {
    try check(
      !itemId.isEmpty && itemId.count <= 100 && [x, z, rotation].allSatisfy(\.isFinite)
        && abs(x) <= 100 && abs(z) <= 100 && [0, 90, 180, 270].contains(rotation),
      "Invalid AR placement.")
  }
  static func from(_ i: SceneItem, _ s: RoomSpec) throws -> ARPlacement {
    let value = ARPlacement(
      itemId: i.id, x: (i.x + i.fw / 2 - s.width / 2) / 1000,
      z: (i.z + i.fd / 2 - s.length / 2) / 1000,
      rotation: (i.rotation.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(
        dividingBy: 360))
    try value.validate()
    return value
  }
}
func initialARPlacements(_ v: Version) throws -> [ARPlacement] {
  try v.items.filter(\.dimensionsVerified).map { i in
    if let a = v.arPlacements?.first(where: { $0.itemId == i.id }) { return a }
    return try ARPlacement.from(i, v.spec)
  }
}
struct RoomPoint: Codable, Equatable {
  var x: Double
  var z: Double
}
struct ScanPoint {
  var x: Double
  var y: Double
  var z: Double
}
struct MeasuredRoom {
  var outline: [RoomPoint]
  var width: Double
  var length: Double
  var floorY: Double
  var originX: Double
  var originZ: Double
  var yaw: Double
  var wallLengths: [Double] {
    outline.indices.map { n in
      let a = outline[n]
      let b = outline[(n + 1) % outline.count]
      return hypot(b.x - a.x, b.z - a.z)
    }
  }
  var area: Double {
    abs(
      outline.indices.reduce(0.0) { sum, n in
        let a = outline[n]
        let b = outline[(n + 1) % outline.count]
        return sum + a.x * b.z - b.x * a.z
      }) / 2 / 1_000_000
  }
  func spec(_ base: RoomSpec, ceilingY: Double) throws -> RoomSpec {
    let height = (ceilingY - floorY) * 1000
    try check(
      height.isFinite && (1800...6000).contains(height),
      "Aim at the ceiling edge, between 1.8 and 6 metres above the floor.")
    var s = base
    s.width = width
    s.length = length
    s.height = height
    s.outline = outline
    s.scanEstimated = true
    s.doorMeasured = false
    try s.validate()
    return s
  }
}
private func cross(_ a: RoomPoint, _ b: RoomPoint, _ c: RoomPoint) -> Double {
  (b.x - a.x) * (c.z - a.z) - (b.z - a.z) * (c.x - a.x)
}
private func properIntersection(_ a: RoomPoint, _ b: RoomPoint, _ c: RoomPoint, _ d: RoomPoint)
  -> Bool
{ cross(a, b, c) * cross(a, b, d) < -0.0001 && cross(c, d, a) * cross(c, d, b) < -0.0001 }
func validateOutline(_ points: [RoomPoint], _ width: Double, _ length: Double) throws {
  if points.isEmpty { return }
  try check((3...12).contains(points.count), "Mark between 3 and 12 floor corners.")
  try check(
    points.allSatisfy {
      $0.x.isFinite && $0.z.isFinite && $0.x >= -0.1 && $0.x <= width + 0.1 && $0.z >= -0.1
        && $0.z <= length + 0.1
    }, "Scanned corners must be inside the room bounds.")
  for n in points.indices {
    let a = points[n]
    let b = points[(n + 1) % points.count]
    try check(hypot(b.x - a.x, b.z - a.z) >= 200, "Mark distinct floor corners in order.")
    for m in points.indices
    where n != m && (n + 1) % points.count != m && (m + 1) % points.count != n {
      try check(
        !properIntersection(a, b, points[m], points[(m + 1) % points.count])
          && !(abs(cross(a, b, points[m])) < 0.1 && points[m].x >= min(a.x, b.x) - 0.1
            && points[m].x <= max(a.x, b.x) + 0.1 && points[m].z >= min(a.z, b.z) - 0.1
            && points[m].z <= max(a.z, b.z) + 0.1),
        "Walk around the room without crossing edges.")
    }
  }
  let area =
    abs(
      points.indices.reduce(0.0) { sum, n in
        let a = points[n]
        let b = points[(n + 1) % points.count]
        return sum + a.x * b.z - b.x * a.z
      }) / 2
  try check(area >= 500000, "The scanned floor must cover at least 0.5 square metres.")
}
func measureRoom(_ points: [ScanPoint]) throws -> MeasuredRoom {
  try check(
    (3...12).contains(points.count)
      && points.allSatisfy { [$0.x, $0.y, $0.z].allSatisfy(\.isFinite) },
    "Mark at least three floor corners.")
  let first = points[0]
  let second = points[1]
  let distance = hypot(second.x - first.x, second.z - first.z)
  try check(
    distance >= 0.2 && points.map(\.y).max()! - points.map(\.y).min()! <= 0.15,
    "Mark distinct corners on the same floor level.")
  let ux = (second.x - first.x) / distance
  let uz = (second.z - first.z) / distance
  let local = points.map {
    RoomPoint(
      x: ($0.x - first.x) * ux + ($0.z - first.z) * uz,
      z: -($0.x - first.x) * uz + ($0.z - first.z) * ux)
  }
  let minX = local.map(\.x).min()!
  let minZ = local.map(\.z).min()!
  let width = (local.map(\.x).max()! - minX) * 1000
  let length = (local.map(\.z).max()! - minZ) * 1000
  try check(
    (500...25000).contains(width) && (500...25000).contains(length),
    "Scan one room at a time, with sides between 0.5 and 25 metres.")
  let outline = local.map { RoomPoint(x: ($0.x - minX) * 1000, z: ($0.z - minZ) * 1000) }
  try validateOutline(outline, width, length)
  return MeasuredRoom(
    outline: outline, width: width, length: length,
    floorY: points.map(\.y).reduce(0, +) / Double(points.count),
    originX: first.x + ux * minX - uz * minZ, originZ: first.z + uz * minX + ux * minZ,
    yaw: atan2(-uz, ux))
}
func footprintInsideOutline(_ i: SceneItem, _ outline: [RoomPoint]) -> Bool {
  if outline.isEmpty { return true }
  func inside(_ p: RoomPoint) -> Bool {
    var yes = false
    for n in outline.indices {
      let a = outline[n]
      let b = outline[(n + 1) % outline.count]
      if abs(cross(a, b, p)) < 0.1 && p.x >= min(a.x, b.x) - 0.1 && p.x <= max(a.x, b.x) + 0.1
        && p.z >= min(a.z, b.z) - 0.1 && p.z <= max(a.z, b.z) + 0.1
      {
        return true
      }
      if (a.z > p.z) != (b.z > p.z) && p.x < (b.x - a.x) * (p.z - a.z) / (b.z - a.z) + a.x {
        yes.toggle()
      }
    }
    return yes
  }
  let corners = [
    RoomPoint(x: i.x, z: i.z), RoomPoint(x: i.x + i.fw, z: i.z),
    RoomPoint(x: i.x + i.fw, z: i.z + i.fd), RoomPoint(x: i.x, z: i.z + i.fd),
  ]
  return corners.allSatisfy(inside)
    && corners.indices.allSatisfy { n in
      let a = corners[n]
      let b = corners[(n + 1) % 4]
      return inside(RoomPoint(x: (a.x + b.x) / 2, z: (a.z + b.z) / 2))
        && outline.indices.allSatisfy { m in
          !properIntersection(a, b, outline[m], outline[(m + 1) % outline.count])
        }
    }
}
func liveCameraVersion(_ v: Version, _ catalog: [Product]) -> Version {
  var next = v
  if v.items.isEmpty { next.items = plan(v.spec, [], catalog) }
  return next
}
func liveCameraPlacements(_ v: Version, _ selected: String?, _ wholeRoom: Bool) throws
  -> [ARPlacement]
{
  let poses = try initialARPlacements(v)
  if !wholeRoom {
    return poses.map { p in
      var n = p
      if p.itemId == selected {
        n.x = 0
        n.z = 0
      }
      n.visible = p.itemId == selected
      return n
    }
  }
  if !(v.arPlacements ?? []).isEmpty || poses.isEmpty {
    return poses.map { p in
      var n = p
      n.visible = true
      return n
    }
  }
  let cx = (poses.map(\.x).min()! + poses.map(\.x).max()!) / 2
  let cz = (poses.map(\.z).min()! + poses.map(\.z).max()!) / 2
  return poses.map { p in
    var n = p
    n.x -= cx
    n.z -= cz
    return n
  }
}
func liveStyleColors(_ style: String) -> [UInt32] {
  switch style {
  case "Japandi": return [0xb6ac93, 0x80654b, 0xe6dfcd]
  case "Modern": return [0x50676b, 0x403c39, 0xcbbca5]
  case "Minimal": return [0xdedbd3, 0xaaa493, 0xf4f0e8]
  case "Industrial": return [0x716960, 0x3f4244, 0xb77950]
  case "Bohemian": return [0xb16950, 0x96724f, 0xc9b47b]
  default: return [0xb4bfba, 0xb9956e, 0xeee3cf]
  }
}
func liveCameraItems(_ design: Version, _ placements: [ARPlacement]) -> [SceneItem] {
  design.items.map { item in
    guard let pose = placements.first(where: { $0.itemId == item.id && $0.visible }) else {
      return item
    }
    var next = item
    next.rotation = pose.rotation
    next.x = pose.x * 1000 + design.spec.width / 2 - next.fw / 2
    next.z = pose.z * 1000 + design.spec.length / 2 - next.fd / 2
    return next
  }
}
func commitLiveCamera(
  _ base: Project, _ latest: Project?, _ design: Version, _ placements: [ARPlacement],
  _ style: String, _ photo: String? = nil
) throws -> Project {
  try check(
    latest == nil || latest!.current.id == base.current.id,
    "This room changed while the camera was open. Reopen Live camera before saving.")
  var v = design
  v.id = uid()
  v.createdAt = timestamp()
  v.label = "Live camera · \(style)"
  v.items = liveCameraItems(design, placements)
  v.spec.style = style
  v.arPlacements = placements
  v.image = photo
  v.imageKind = photo == nil ? nil : "ar"
  try v.validate()
  let next: Project
  if let latest {
    next = try latest.commit(v)
  } else {
    var draft = base
    draft.versions = [v]
    draft.path = [v.id]
    draft.cursor = 0
    next = draft
  }
  try next.validate()
  return next
}

struct ChatTurn: Codable, Identifiable {
  var id: String
  var role: String
  var text: String
  var createdAt = timestamp()
  func validate() throws {
    try check(
      !id.isEmpty && id.count <= 128 && ["user", "assistant", "note"].contains(role)
        && text.count <= 6000 && parseDate(createdAt) != nil, "Invalid conversation turn.")
  }
}
struct Conversation: Codable, Identifiable {
  var id = uid()
  var createdAt = timestamp()
  var language = "auto"
  var turns = [ChatTurn]()
  func validate() throws {
    try check(
      UUID(uuidString: id) != nil && parseDate(createdAt) != nil
        && voiceLanguages.contains { $0.0 == language } && turns.count <= 200
        && Set(turns.map(\.id)).count == turns.count, "Invalid local conversation.")
    try turns.forEach { try $0.validate() }
  }
}
struct VoiceProposal: Codable, Identifiable {
  var id: String
  var baseVersionId: String
  var action: String
  var itemId: String?
  var productId: String?
  var budget: Double?
  var style: String?
  var xCm: Double?
  var zCm: Double?
  var rotation: Double?
  func description(_ p: Project, _ catalog: [Product]) -> String {
    let name = p.current.items.first { $0.id == itemId }?.name ?? "selected piece"
    switch action {
    case "set_budget": return "Set the budget to \(money(budget,p.current.spec.country))"
    case "set_style": return "Change the style to \(style ?? "")"
    case "suggest_layout": return "Suggest a layout within the budget. Unfixed pieces may change."
    case "move_item": return "Move \(name) to x \(xCm ?? 0) cm, y \(zCm ?? 0) cm in the plan"
    case "rotate_item": return "Rotate \(name) to \(Int(rotation ?? 0))°"
    case "replace_item":
      return "Replace \(name) with \(catalog.first{$0.id==productId}?.name ?? "a catalog piece")"
    case "remove_item": return "Remove \(name) from the design"
    case "undo": return "Undo the latest design change"
    case "redo": return "Redo the next design change"
    default: return "Unsupported room action"
    }
  }
}
func applyVoiceProposal(_ p: Project, _ proposal: VoiceProposal, _ catalog: [Product]) throws
  -> Project
{
  try check(
    p.current.id == proposal.baseVersionId,
    "The room changed since this suggestion. Ask for an updated suggestion.")
  try check(!proposal.id.isEmpty && proposal.id.count <= 128, "Invalid suggestion.")
  if proposal.action == "undo" {
    try check(p.cursor > 0, "No earlier version.")
    var next = p
    next.cursor -= 1
    return next
  }
  if proposal.action == "redo" {
    try check(p.cursor < p.path.count - 1, "No later version.")
    var next = p
    next.cursor += 1
    return next
  }
  var v = p.current
  switch proposal.action {
  case "set_budget":
    guard let amount = proposal.budget else { throw DwellioError.invalid("Missing budget.") }
    v.spec.budget = amount
    try v.spec.validate()
  case "set_style":
    guard let style = proposal.style, designStyles.contains(style) else {
      throw DwellioError.invalid("Choose a supported style.")
    }
    v.spec.style = style
  case "suggest_layout": v.items = plan(v.spec, v.items, catalog)
  case "move_item", "rotate_item", "replace_item", "remove_item":
    guard let at = v.items.firstIndex(where: { $0.id == proposal.itemId }) else {
      throw DwellioError.invalid("That furniture is no longer in the room.")
    }
    if ["move_item", "rotate_item"].contains(proposal.action) {
      try check(!v.items[at].locked, "Unlock this piece in the editor before moving it.")
    }
    switch proposal.action {
    case "remove_item": v.items.remove(at: at)
    case "replace_item":
      guard
        let product = catalog.first(where: {
          $0.id == proposal.productId && $0.country == v.spec.country
        })
      else { throw DwellioError.invalid("Choose a catalog piece for this region.") }
      v.items[at] = v.items[at].replacing(product)
    case "move_item":
      guard let x = proposal.xCm, let z = proposal.zCm else {
        throw DwellioError.invalid("Missing position.")
      }
      try check([x, z].allSatisfy { $0.isFinite && abs($0) <= 10000 }, "Invalid plan position.")
      v.items[at].x = x * 10
      v.items[at].z = z * 10
    default:
      guard let r = proposal.rotation, [0.0, 90, 180, 270].contains(r) else {
        throw DwellioError.invalid("Use a quarter-turn rotation.")
      }
      v.items[at].rotation = r
    }
  default: throw DwellioError.invalid("This room action isn't supported.")
  }
  v.id = uid()
  v.createdAt = timestamp()
  v.label = "Conversation: " + proposal.action.replacingOccurrences(of: "_", with: " ")
  v.image = nil
  v.imageKind = nil
  v.arPlacements = v.arPlacements?.filter { a in
    v.items.contains { $0.id == a.itemId && $0.dimensionsVerified }
  }
  return try p.commit(v)
}
