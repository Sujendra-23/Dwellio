import Foundation

func uid() -> String { UUID().uuidString.lowercased() }
func timestamp() -> String { ISO8601DateFormatter().string(from: Date()) }
func parseDate(_ s: String) -> Date? {
  let f = ISO8601DateFormatter()
  f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
  return f.date(from: s) ?? ISO8601DateFormatter().date(from: s)
}
let designStyles = ["Scandinavian", "Japandi", "Modern", "Minimal", "Industrial", "Bohemian"]
let roomTypes = ["Living room", "Bedroom", "Workspace", "Dining room"]
enum DwellioError: LocalizedError {
  case invalid(String)
  var errorDescription: String? {
    if case .invalid(let s) = self { return s }
    return nil
  }
}
func check(_ condition: Bool, _ message: String) throws {
  if !condition { throw DwellioError.invalid(message) }
}
func validPhoto(_ s: String?) -> Bool {
  s == nil
    || s!.range(of: "^[a-zA-Z0-9_-]+\\.(jpg|jpeg|png|webp)$", options: .regularExpression) != nil
}
func money(_ value: Double?, _ country: String) -> String {
  guard let v = value else { return "Check retailer" }
  return (country == "IN" ? "₹" : "$")
    + v.formatted(
      .number.precision(.fractionLength(v.truncatingRemainder(dividingBy: 1) == 0 ? 0 : 2)))
}

struct Product: Codable, Identifiable {
  var id, name, category, country, currency, url, retailer, checkedAt: String
  var color: String?
  var width, depth, height, price: Double?
  var productKey: String?
  var key: String {
    productKey
      ?? "\(retailer):\(id.replacingOccurrences(of: "^(IN|US)-", with: "", options: .regularExpression))"
  }
  var measured: Bool { [width, depth, height].allSatisfy { $0 != nil && $0!.isFinite && $0! > 0 } }
  var sizeLabel: String {
    measured
      ? "\(Int(width!/10)) × \(Int(depth!/10)) × \(Int(height!/10)) cm" : "Dimensions not verified"
  }
}
struct RoomSpec: Codable, Equatable {
  var name = "My room", type = "Living room", country = "IN", postal = "", style = "Scandinavian",
    notes = ""
  var photo: String?
  var width = 4500.0, length = 3600.0, height = 2700.0, budget = 50000.0
  var outline: [RoomPoint]?
  var scanEstimated: Bool?
  var doorMeasured = false
  var doorX = 0.0, doorWidth = 900.0, doorClearance = 900.0
  init(name: String = "My room", country: String = "IN") {
    self.name = name
    self.country = country
    budget = country == "IN" ? 50000 : 1500
  }
  enum CodingKeys: String, CodingKey {
    case name, type, country, postal, style, notes, photo, width, length, height, budget,
      doorMeasured, doorX, doorWidth, doorClearance, outline, scanEstimated
  }
  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    name = try c.decode(String.self, forKey: .name)
    country = try c.decode(String.self, forKey: .country)
    type = try c.decodeIfPresent(String.self, forKey: .type) ?? "Living room"
    postal = try c.decodeIfPresent(String.self, forKey: .postal) ?? ""
    style = try c.decodeIfPresent(String.self, forKey: .style) ?? "Scandinavian"
    notes = try c.decodeIfPresent(String.self, forKey: .notes) ?? ""
    photo = try c.decodeIfPresent(String.self, forKey: .photo)
    width = try c.decode(Double.self, forKey: .width)
    length = try c.decode(Double.self, forKey: .length)
    height = try c.decode(Double.self, forKey: .height)
    budget = try c.decode(Double.self, forKey: .budget)
    outline = try c.decodeIfPresent([RoomPoint].self, forKey: .outline)
    scanEstimated = try c.decodeIfPresent(Bool.self, forKey: .scanEstimated)
    doorMeasured = try c.decodeIfPresent(Bool.self, forKey: .doorMeasured) ?? false
    doorX = try c.decodeIfPresent(Double.self, forKey: .doorX) ?? 0
    doorWidth = try c.decodeIfPresent(Double.self, forKey: .doorWidth) ?? 900
    doorClearance = try c.decodeIfPresent(Double.self, forKey: .doorClearance) ?? 900
  }
  func validate() throws {
    try check(
      !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && name.count <= 120
        && ["IN", "US"].contains(country) && roomTypes.contains(type)
        && designStyles.contains(style), "Check the room name, type and country.")
    try check(
      validPhoto(photo) && notes.count <= 3000 && postal.count <= 40, "Invalid room photo or notes."
    )
    try check(
      [width, length, height].allSatisfy { $0.isFinite && (100...100000).contains($0) }
        && budget.isFinite && budget > 0 && budget <= 100_000_000,
      "Enter positive room dimensions and budget.")
    try validateOutline(outline ?? [], width, length)
    try check(
      !doorMeasured
        || [doorX, doorWidth, doorClearance].allSatisfy(\.isFinite) && doorX >= 0 && doorWidth > 0
          && doorX + doorWidth <= width && doorClearance > 0 && doorClearance <= length,
      "Keep the door and its clearance inside the room.")
  }
}
struct SceneItem: Codable, Identifiable, Equatable {
  var id = uid(), name: String, category: String, country: String
  var productId: String?
  var width: Double, depth: Double, height: Double
  var x = 100.0, z = 100.0, rotation = 0.0, hotspotX = 0.5, hotspotY = 0.5
  var dimensionsVerified = true, locked = false, tagged = false
  var fw: Double { Int(rotation) % 180 == 0 ? width : depth }
  var fd: Double { Int(rotation) % 180 == 0 ? depth : width }
  init(
    name: String, category: String, country: String, width: Double, depth: Double, height: Double
  ) {
    self.name = name
    self.category = category
    self.country = country
    self.width = width
    self.depth = depth
    self.height = height
  }
  init(_ p: Product) {
    name = p.name
    category = p.category
    country = p.country
    productId = p.id
    width = p.width ?? 600
    depth = p.depth ?? 600
    height = p.height ?? 600
    dimensionsVerified = p.measured
  }
  enum CodingKeys: String, CodingKey {
    case id, name, category, country, productId, width, depth, height, x, z, rotation, hotspotX,
      hotspotY, dimensionsVerified, locked, tagged
  }
  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = try c.decode(String.self, forKey: .id)
    name = try c.decode(String.self, forKey: .name)
    category = try c.decode(String.self, forKey: .category)
    country = try c.decode(String.self, forKey: .country)
    productId = try c.decodeIfPresent(String.self, forKey: .productId)
    width = try c.decode(Double.self, forKey: .width)
    depth = try c.decode(Double.self, forKey: .depth)
    height = try c.decode(Double.self, forKey: .height)
    x = try c.decodeIfPresent(Double.self, forKey: .x) ?? 0
    z = try c.decodeIfPresent(Double.self, forKey: .z) ?? 0
    rotation = try c.decodeIfPresent(Double.self, forKey: .rotation) ?? 0
    hotspotX = try c.decodeIfPresent(Double.self, forKey: .hotspotX) ?? 0.5
    hotspotY = try c.decodeIfPresent(Double.self, forKey: .hotspotY) ?? 0.5
    dimensionsVerified = try c.decodeIfPresent(Bool.self, forKey: .dimensionsVerified) ?? false
    locked = try c.decodeIfPresent(Bool.self, forKey: .locked) ?? false
    tagged = try c.decodeIfPresent(Bool.self, forKey: .tagged) ?? false
  }
  func validate() throws {
    try check(
      !id.isEmpty && id.count <= 100 && name.count <= 200
        && [width, depth, height].allSatisfy { $0.isFinite && $0 > 0 && $0 <= 100000 }
        && [x, z, rotation, hotspotX, hotspotY].allSatisfy(\.isFinite)
        && rotation.truncatingRemainder(dividingBy: 90) == 0 && (0...1).contains(hotspotX)
        && (0...1).contains(hotspotY), "Invalid furniture geometry.")
  }
  func replacing(_ p: Product) -> SceneItem {
    var i = SceneItem(p)
    i.id = id
    i.x = x
    i.z = z
    i.rotation = rotation
    i.locked = locked
    i.tagged = tagged
    i.hotspotX = hotspotX
    i.hotspotY = hotspotY
    return i
  }
}
struct Version: Codable, Identifiable {
  var id = uid()
  var label: String
  var createdAt = timestamp()
  var notes = ""
  var spec: RoomSpec, items: [SceneItem]
  var image: String?
  var imageKind: String?
  var arPlacements: [ARPlacement]?
  func validate() throws {
    try check(
      UUID(uuidString: id) != nil && parseDate(createdAt) != nil && validPhoto(image)
        && items.count <= 100 && notes.count <= 12000 && label.count <= 200
        && Set(items.map(\.id)).count == items.count, "Invalid design version.")
    try spec.validate()
    try items.forEach { try $0.validate() }
    try check(imageKind == nil || ["ai", "ar"].contains(imageKind!), "Invalid image kind.")
    let placements = arPlacements ?? []
    try check(
      placements.count <= 100 && Set(placements.map(\.itemId)).count == placements.count
        && placements.allSatisfy { a in
          items.contains { $0.id == a.itemId && $0.dimensionsVerified }
        }, "Invalid AR furniture references.")
    try placements.forEach { try $0.validate() }
  }
}
struct Project: Codable, Identifiable {
  var id = uid()
  var createdAt = timestamp()
  var versions: [Version]
  var path: [String]
  var cursor = 0
  var archived = false
  var conversations: [Conversation]?
  var current: Version { versions.first { $0.id == path[cursor] }! }
  static func create(_ spec: RoomSpec, items: [SceneItem] = []) throws -> Project {
    try spec.validate()
    let v = Version(label: "Original brief", spec: spec, items: items)
    return Project(versions: [v], path: [v.id])
  }
  func commit(_ version: Version) throws -> Project {
    try check(versions.count < 1000, "Duplicate this room to continue beyond 1,000 versions.")
    try version.validate()
    var p = self
    p.versions.append(version)
    p.path = Array(path.prefix(cursor + 1)) + [version.id]
    p.cursor = cursor + 1
    return p
  }
  func restoring(_ id: String) -> Project {
    var p = self
    guard versions.contains(where: { $0.id == id }) else { return p }
    if let at = path.firstIndex(of: id) {
      p.cursor = at
    } else {
      p.path = Array(path.prefix(cursor + 1)) + [id]
      p.cursor = cursor + 1
    }
    return p
  }
  func validate() throws {
    try check(
      UUID(uuidString: id) != nil && parseDate(createdAt) != nil
        && (1...1000).contains(versions.count) && Set(versions.map(\.id)).count == versions.count
        && !path.isEmpty && path.indices.contains(cursor)
        && path.allSatisfy { pid in versions.contains { $0.id == pid } }, "Invalid project history."
    )
    try versions.forEach { try $0.validate() }
    let chats = conversations ?? []
    try check(
      chats.count <= 20 && Set(chats.map(\.id)).count == chats.count,
      "Export and remove an older conversation before saving another.")
    try chats.forEach { try $0.validate() }
  }
}
struct FitReport {
  var conflicts = [String](), unverified = [String]()
  var label: String {
    !conflicts.isEmpty
      ? "\(conflicts.count) fit issues"
      : !unverified.isEmpty ? "Measurements to check" : "No measured conflicts"
  }
}
func overlap(_ a: SceneItem, _ b: SceneItem) -> Bool {
  a.x < b.x + b.fw - 0.1 && a.x + a.fw > b.x + 0.1 && a.z < b.z + b.fd - 0.1
    && a.z + a.fd > b.z + 0.1
}
func fit(_ spec: RoomSpec, _ items: [SceneItem]) -> FitReport {
  var r = FitReport()
  if !spec.doorMeasured { r.unverified.append("Measure the door and its clearance.") }
  var door = SceneItem(
    name: "Door", category: "obstacle", country: spec.country, width: spec.doorWidth,
    depth: spec.doorClearance, height: 1)
  door.x = spec.doorX
  door.z = spec.length - spec.doorClearance
  for (index, a) in items.enumerated() {
    if !a.dimensionsVerified { r.unverified.append("\(a.name): verify dimensions.") }
    if a.x < 0 || a.z < 0 || a.x + a.fw > spec.width + 0.1 || a.z + a.fd > spec.length + 0.1
      || a.height > spec.height || !footprintInsideOutline(a, spec.outline ?? [])
    {
      r.conflicts.append("\(a.name) extends outside the room.")
    }
    if spec.doorMeasured && a.category != "rug" && overlap(a, door) {
      r.conflicts.append("\(a.name) blocks the door clearance.")
    }
    for b in items.dropFirst(index + 1)
    where a.category != "rug" && b.category != "rug" && overlap(a, b) {
      r.conflicts.append("\(a.name) overlaps \(b.name).")
    }
  }
  return r
}
func total(_ items: [SceneItem], _ catalog: [Product], _ country: String) -> Double {
  items.reduce(0) { sum, i in
    sum + (catalog.first { $0.id == i.productId && $0.country == country }?.price ?? 0)
  }
}
func plan(_ spec: RoomSpec, _ existing: [SceneItem], _ catalog: [Product]) -> [SceneItem] {
  var result = existing.filter(\.locked)
  var remaining = spec.budget - total(result, catalog, spec.country)
  let categories: [String]
  switch spec.type {
  case "Bedroom": categories = ["bed", "shelf", "lamp", "rug"]
  case "Workspace": categories = ["desk", "chair", "shelf", "lamp"]
  case "Dining room": categories = ["dining_table", "chair", "lamp"]
  default: categories = ["sofa", "table", "chair", "lamp", "rug"]
  }
  let step = max(250, ceil(max(spec.width, spec.length) / 24 / 50) * 50)
  for cat in categories where !result.contains(where: { $0.category == cat }) {
    let choices = catalog.filter {
      $0.country == spec.country && $0.category == cat && $0.measured && ($0.price ?? .infinity) > 0
        && ($0.price ?? .infinity) <= remaining
    }.sorted { ($0.price ?? .infinity) < ($1.price ?? .infinity) }
    var placed = false
    products: for product in choices {
      for rot in [0.0, 90.0] {
        for z in stride(from: 100.0, to: spec.length, by: step) {
          for x in stride(from: 100.0, to: spec.width, by: step) {
            var item = SceneItem(product)
            item.x = x
            item.z = z
            item.rotation = rot
            if fit(spec, result + [item]).conflicts.count == fit(spec, result).conflicts.count {
              result.append(item)
              remaining -= product.price!
              placed = true
              break products
            }
          }
        }
      }
    }
    if !placed { continue }
  }
  return result
}
struct ServiceSettings: Codable {
  var url = "", token = "", enabled = false
  func validated() throws -> ServiceSettings {
    let clean = url.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(
      in: CharacterSet(charactersIn: "/"))
    let code = token.trimmingCharacters(in: .whitespacesAndNewlines)
    if !clean.isEmpty {
      guard let u = URLComponents(string: clean) else {
        throw DwellioError.invalid("Invalid service URL.")
      }
      let path = u.percentEncodedPath
      let safePath =
        path.count <= 240
        && (path.isEmpty || path == "/"
          || path.hasPrefix("/") && !path.contains("//")
            && path.dropFirst().split(separator: "/", omittingEmptySubsequences: false).allSatisfy {
              segment in
              segment != "." && segment != ".."
                && String(segment).range(of: "^[A-Za-z0-9._~-]+$", options: .regularExpression)
                  != nil
            })
      try check(
        u.host != nil && u.user == nil && u.password == nil && u.query == nil && u.fragment == nil
          && safePath
          && (u.scheme == "https"
            || u.scheme == "http" && ["localhost", "127.0.0.1"].contains(u.host!)),
        "Use HTTPS, or localhost for testing.")
    }
    try check(
      !code.hasPrefix("sk-") && !code.hasPrefix("sb_secret_"),
      "Use the service access code, not a provider API key.")
    try check(
      !enabled || !clean.isEmpty && code.count >= 24,
      "Enter a service URL and access code of at least 24 characters.")
    return ServiceSettings(url: clean, token: code, enabled: enabled)
  }
}
struct Pending: Codable {
  var projectId: String, version: Version, baseVersionId: String
  var jobId: String?
}
struct LocalState: Codable {
  var projects = [Project](), country = Locale.current.region?.identifier == "US" ? "US" : "IN",
    theme = "system", service = ServiceSettings()
  var pendingJob: Pending?
  init() {}
  enum CodingKeys: String, CodingKey { case projects, country, theme, service, pendingJob }
  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    projects = try c.decodeIfPresent([Project].self, forKey: .projects) ?? []
    country = try c.decodeIfPresent(String.self, forKey: .country) ?? "IN"
    theme = try c.decodeIfPresent(String.self, forKey: .theme) ?? "system"
    service = try c.decodeIfPresent(ServiceSettings.self, forKey: .service) ?? ServiceSettings()
    pendingJob = try c.decodeIfPresent(Pending.self, forKey: .pendingJob)
  }
}
struct Backup: Codable {
  var format = "dwellio-project"
  var version = 1
  var project: Project
  var images: [String: String]
}
struct Offer: Codable, Identifiable {
  var productKey, country, currency, retailer, url, checkedAt: String
  var price: Double
  var stock = "unknown", delivery = "unknown", source = "catalog_snapshot"
  var id: String { url }
}
func rankedOffers(_ p: Product, _ rows: [Offer], date: Date = Date()) -> [Offer] {
  let valid = rows.filter { o in
    guard let u = URLComponents(string: o.url) else { return false }
    return o.productKey == p.key && o.country == p.country && o.currency == p.currency
      && o.price.isFinite && o.price > 0 && o.price < 1e9 && o.stock != "unavailable"
      && o.delivery != "unavailable" && u.scheme == "https" && u.host != nil && u.user == nil
      && u.password == nil && (u.port == nil || u.port == 443)
  }
  let unique = Dictionary(grouping: valid, by: { $0.url }).compactMap {
    $0.value.max {
      (parseDate($0.checkedAt) ?? .distantPast) < (parseDate($1.checkedAt) ?? .distantPast)
    }
  }
  let fresh = unique.filter { o in
    guard let d = parseDate(o.checkedAt) else { return false }
    return (0...86400).contains(date.timeIntervalSince(d))
  }
  return (fresh.isEmpty ? unique : fresh).sorted { $0.price < $1.price }
}
