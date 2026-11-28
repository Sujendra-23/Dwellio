import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

final class Repository {
  let root: URL
  private var primaryValid = false
  var primary: URL { root.appendingPathComponent("projects.json") }
  var backup: URL { root.appendingPathComponent("projects.backup.json") }
  init() throws {
    var support = try FileManager.default.url(
      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try support.setResourceValues(values)
    root = support.appendingPathComponent("dwellio", isDirectory: true)
    try FileManager.default.createDirectory(
      at: root.appendingPathComponent("images"), withIntermediateDirectories: true)
    var r = root
    try r.setResourceValues(values)
  }
  func image(_ name: String) throws -> URL {
    try check(validPhoto(name), "Invalid image filename.")
    return root.appendingPathComponent("images").appendingPathComponent(name)
  }
  func load() throws -> LocalState {
    if !FileManager.default.fileExists(atPath: primary.path)
      && !FileManager.default.fileExists(atPath: backup.path)
    {
      return LocalState()
    }
    for url in [primary, backup] {
      do {
        let data = try Data(contentsOf: url)
        try check(data.count <= 64 * 1024 * 1024, "The project library is too large.")
        var value = try JSONDecoder().decode(LocalState.self, from: data)
        try value.projects.forEach { try $0.validate() }
        try check(Set(value.projects.map(\.id)).count == value.projects.count, "Duplicate rooms.")
        if let p = value.pendingJob {
          try p.version.validate()
          try check(
            UUID(uuidString: p.projectId) != nil
              && (p.jobId == nil || UUID(uuidString: p.jobId!) != nil), "Invalid preview request.")
        }
        value.service = (try? value.service.validated()) ?? ServiceSettings()
        primaryValid = url == primary
        return value
      } catch { continue }
    }
    throw DwellioError.invalid(
      "Saved rooms could not be read. Your original files are still on this device.")
  }
  func save(_ state: LocalState) throws {
    let data = try JSONEncoder().encode(state)
    try check(
      data.count <= 64 * 1024 * 1024,
      "This library is too large. Export and remove an older room before continuing.")
    if primaryValid && FileManager.default.fileExists(atPath: primary.path) {
      try Data(contentsOf: primary).write(
        to: backup, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    try data.write(
      to: primary, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    primaryValid = true
  }
  func photo(_ data: Data) throws -> String {
    try check(!data.isEmpty && data.count <= 15 * 1024 * 1024, "Choose a photo smaller than 15 MB.")
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
      let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      let width = props[kCGImagePropertyPixelWidth] as? Int,
      let height = props[kCGImagePropertyPixelHeight] as? Int
    else { throw DwellioError.invalid("Could not read this photo.") }
    try check(
      width > 0 && height > 0 && width * height <= 20_000_000, "Choose a photo up to 20 megapixels."
    )
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 2560,
    ]
    guard let bitmap = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    else { throw DwellioError.invalid("Could not resize this photo.") }
    let name = "\(uid()).jpg"
    let url = try image(name)
    guard
      let output = CGImageDestinationCreateWithURL(
        url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
    else { throw DwellioError.invalid("Could not save the photo.") }
    CGImageDestinationAddImage(
      output, bitmap, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
    try check(CGImageDestinationFinalize(output), "Could not save the photo.")
    try FileManager.default.setAttributes(
      [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
      ofItemAtPath: url.path)
    return name
  }
  func refs(_ p: Project) -> Set<String> {
    Set(p.versions.flatMap { [$0.spec.photo, $0.image].compactMap { $0 } })
  }
  func export(_ p: Project) throws -> URL {
    var photos = [String: String]()
    var size = 0
    for name in refs(p) {
      let data = try Data(contentsOf: image(name))
      size += data.count
      try check(
        size <= 24 * 1024 * 1024,
        "This backup exceeds 24 MB. Duplicate the current design for a smaller backup.")
      photos[name] = data.base64EncodedString()
    }
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(
      "exports", isDirectory: true)
    try? FileManager.default.removeItem(at: folder)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = folder.appendingPathComponent("\(p.id).dwellio")
    let data = try JSONEncoder().encode(Backup(project: p, images: photos))
    try check(
      data.count <= 36 * 1024 * 1024,
      "This backup exceeds 36 MB. Duplicate the current design for a smaller backup.")
    try data.write(to: file, options: .atomic)
    return file
  }
  func importProject(_ data: Data) throws -> Project {
    try check(data.count <= 36 * 1024 * 1024, "Choose a backup smaller than 36 MB.")
    let envelope = try JSONDecoder().decode(Backup.self, from: data)
    try envelope.project.validate()
    try check(
      envelope.format == "dwellio-project" && envelope.version == 1 && envelope.images.count <= 100,
      "Unsupported Dwellio backup.")
    let names = refs(envelope.project)
    try check(names.allSatisfy { envelope.images[$0] != nil }, "The backup is missing photos.")
    var mapping = [String: String]()
    var written = [String]()
    do {
      for name in names {
        try check(validPhoto(name), "Invalid photo reference.")
        guard let d = Data(base64Encoded: envelope.images[name]!) else {
          throw DwellioError.invalid("Invalid backup photo.")
        }
        let n = try photo(d)
        mapping[name] = n
        written.append(n)
      }
      var p = envelope.project
      p.id = uid()
      p.createdAt = timestamp()
      p.archived = false
      let ids = Dictionary(uniqueKeysWithValues: p.versions.map { ($0.id, uid()) })
      p.path = p.path.map { ids[$0]! }
      p.versions = p.versions.map { v in
        var v = v
        v.id = ids[v.id]!
        v.spec.photo = v.spec.photo.flatMap { mapping[$0] }
        v.image = v.image.flatMap { mapping[$0] }
        return v
      }
      return p
    } catch {
      for n in written { try? FileManager.default.removeItem(at: image(n)) }
      throw error
    }
  }
  func cleanup(_ projects: [Project]) throws {
    try? FileManager.default.removeItem(at: backup)
    let keep = projects.reduce(into: Set<String>()) { $0.formUnion(refs($1)) }
    for url in try FileManager.default.contentsOfDirectory(
      at: root.appendingPathComponent("images"), includingPropertiesForKeys: nil)
    where !keep.contains(url.lastPathComponent) { try FileManager.default.removeItem(at: url) }
  }
}

@MainActor final class AppStore: ObservableObject {
  @Published private(set) var state = LocalState()
  @Published var message: String?
  @Published var busy = false
  private(set) var loaded = false
  private(set) var repo: Repository?
  let catalog: [Product]
  private var poller: Task<Void, Never>?
  init() {
    catalog =
      (try? JSONDecoder().decode(
        [Product].self,
        from: Data(contentsOf: Bundle.main.url(forResource: "catalog", withExtension: "json")!)))
      ?? []
    do {
      let r = try Repository()
      repo = r
      state = try r.load()
      loaded = true
    } catch {
      repo = nil
      message = error.localizedDescription
    }
    if state.pendingJob != nil && state.service.enabled { resumePreview() }
  }
  func perform(_ action: () throws -> Void) {
    do { try action() } catch { message = error.localizedDescription }
  }
  func set(_ value: LocalState) throws {
    try check(loaded, "Saved rooms have not loaded. Restart before making changes.")
    try repo!.save(value)
    state = value
  }
  func project(_ id: String) -> Project? { state.projects.first { $0.id == id } }
  func update(_ p: Project) throws {
    var next = state
    next.projects = next.projects.map { $0.id == p.id ? p : $0 }
    try set(next)
  }
  func create(_ s: RoomSpec) throws -> Project {
    let p = try Project.create(s)
    var next = state
    next.projects.insert(p, at: 0)
    try set(next)
    return p
  }
  func change(_ id: String, _ label: String, _ transform: (inout Version) throws -> Void) throws {
    guard let p = project(id) else { return }
    var v = p.current
    try transform(&v)
    v.id = uid()
    v.createdAt = timestamp()
    v.label = label
    v.image = nil
    v.imageKind = nil
    v.arPlacements = v.arPlacements?.filter { a in
      v.items.contains { $0.id == a.itemId && $0.dimensionsVerified }
    }
    try update(p.commit(v))
  }
  func saveAR(_ id: String, _ placements: [ARPlacement], photo: String? = nil) throws {
    guard let p = project(id) else { return }
    var v = p.current
    v.id = uid()
    v.createdAt = timestamp()
    v.label = photo == nil ? "AR placement" : "AR camera capture"
    v.arPlacements = placements
    if let photo {
      v.image = photo
      v.imageKind = "ar"
    }
    try update(p.commit(v))
  }
  func saveLiveCamera(
    _ base: Project, _ design: Version, _ placements: [ARPlacement], _ style: String,
    _ photo: String? = nil
  ) throws -> Project {
    let latest = project(base.id)
    let next = try commitLiveCamera(base, latest, design, placements, style, photo)
    var state = self.state
    if latest == nil {
      state.projects.insert(next, at: 0)
    } else {
      state.projects = state.projects.map { $0.id == next.id ? next : $0 }
    }
    try set(state)
    return next
  }
  func saveConversation(_ id: String, _ conversation: Conversation) throws {
    try conversation.validate()
    guard var p = project(id) else { return }
    var list = (p.conversations ?? []).filter { $0.id != conversation.id }
    list.append(conversation)
    try check(list.count <= 20, "Export and remove an older conversation before saving another.")
    p.conversations = list
    try update(p)
  }
  func deleteConversation(_ id: String, _ conversationId: String) throws {
    guard var p = project(id) else { return }
    p.conversations = p.conversations?.filter { $0.id != conversationId }
    try update(p)
  }
  func applyProposal(_ id: String, _ proposal: VoiceProposal) throws {
    guard let p = project(id) else { return }
    try update(applyVoiceProposal(p, proposal, catalog))
  }

  func duplicate(_ p: Project) throws {
    var spec = p.current.spec
    spec.name = String(spec.name.prefix(100)) + " copy"
    var copy = try Project.create(spec, items: p.current.items)
    copy.versions[0].image = p.current.image
    copy.versions[0].imageKind = p.current.imageKind
    copy.versions[0].arPlacements = p.current.arPlacements
    var next = state
    next.projects.insert(copy, at: 0)
    try set(next)
  }
  func delete(_ p: Project) throws {
    try check(
      state.pendingJob?.projectId != p.id,
      "Finish or forget this room's pending AI request before deleting it.")
    var next = state
    next.projects.removeAll { $0.id == p.id }
    try set(next)
    try repo!.cleanup(next.projects)
  }
  func configure(_ s: ServiceSettings) throws {
    try check(
      state.pendingJob == nil,
      "Finish or forget the pending AI request before changing the service.")
    var next = state
    next.service = try s.validated()
    try set(next)
  }
  func preview(_ p: Project) throws {
    try check(
      state.pendingJob == nil, "A preview is already pending. Resume or forget it in Settings.")
    try check(p.current.spec.photo != nil, "Add a room photo first.")
    try check(state.service.enabled, "Connect the optional AI processor in Settings first.")
    var v = p.current
    v.id = uid()
    v.createdAt = timestamp()
    v.label = "AI preview"
    v.imageKind = "ai"
    v.image = nil
    var next = state
    next.pendingJob = Pending(projectId: p.id, version: v, baseVersionId: p.current.id)
    try set(next)
    resumePreview()
  }
  func forgetPreview() throws {
    poller?.cancel()
    poller = nil
    var next = state
    next.pendingJob = nil
    try set(next)
    busy = false
  }
  func resumePreview() {
    guard poller == nil else { return }
    poller = Task {
      busy = true
      defer {
        busy = false
        poller = nil
      }
      do {
        guard var pending = state.pendingJob, let repo else { return }
        let api = DesignService(state.service)
        if pending.jobId == nil {
          try check(
            Date().timeIntervalSince(parseDate(pending.version.createdAt) ?? .distantPast) <= 1800,
            "This preview request expired. Forget it before creating a new one.")
          pending.jobId = try await api.submit(pending, repo)
          var next = state
          next.pendingJob = pending
          try set(next)
        }
        for _ in 0..<200 {
          try Task.checkCancellation()
          let status = try await api.poll(pending.jobId!)
          if status == "COMPLETED" {
            let data = try await api.download(pending.jobId!)
            let photo = try repo.photo(data)
            guard let p = project(pending.projectId) else { return }
            var v = pending.version
            v.image = photo
            v.notes =
              "AI visualization. Product likeness and architecture may differ. Verify the measured plan."
            var next = state
            let updated: Project
            if p.current.id == pending.baseVersionId {
              updated = try p.commit(v)
            } else {
              var pp = p
              pp.versions.append(v)
              updated = pp
            }
            next.projects = next.projects.map { $0.id == p.id ? updated : $0 }
            next.pendingJob = nil
            try set(next)
            message = "AI preview saved on this device."
            return
          }
          if status == "FAILED" {
            var next = state
            next.pendingJob = nil
            try set(next)
            throw DwellioError.invalid(
              "The preview failed or expired. Your previous design is unchanged.")
          }
          try await Task.sleep(nanoseconds: 3_000_000_000)
        }
        message = "Preview still pending. Resume the same request in Settings."
      } catch is CancellationError {} catch { message = error.localizedDescription }
    }
  }
}
