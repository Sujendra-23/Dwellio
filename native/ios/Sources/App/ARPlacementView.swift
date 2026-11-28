import ARKit
import AVFoundation
import SceneKit
import SwiftUI

@MainActor
final class ARRoomController: NSObject, ObservableObject, ARSCNViewDelegate, ARSessionDelegate {
  @Published var design: Version
  @Published var placements: [ARPlacement]
  @Published var selected: String?
  @Published var style: String {
    didSet {
      rebuild()
      if placed { dirty = true }
    }
  }
  @Published var status = "Move slowly in a well-lit room."
  @Published var placed = false
  @Published var dirty = false
  @Published var canPlace = false
  @Published var stable = false
  @Published var shopping: Product?
  @Published var failure: String?
  @Published var notice: String?
  @Published var scanStage: Int
  @Published var corners = [ScanPoint]()
  @Published var measured: MeasuredRoom?
  @Published var ceilingY: Double?
  @Published var wholeRoom = true
  let catalog: [Product]
  var items: [SceneItem] { design.items.filter(\.dimensionsVerified) }
  weak var view: ARSCNView?
  private var anchor: ARAnchor?
  private let root = SCNNode()
  private let scanRoot = SCNNode()
  private var cornerAnchors = [ARAnchor]()
  private var lastUpdate: TimeInterval = 0
  private var didAttach = false
  init(_ version: Version, _ catalog: [Product], _ draft: Bool) {
    let design =
      draft && version.spec.scanEstimated != true ? version : liveCameraVersion(version, catalog)
    self.design = design
    self.catalog = catalog
    style = version.spec.style
    let selection = design.items.first(where: \.dimensionsVerified)?.id
    selected = selection
    placements = (try? liveCameraPlacements(design, selection, true)) ?? []
    scanStage = draft && version.spec.scanEstimated != true ? 0 : 3
    super.init()
  }
  func attach(_ view: ARSCNView) {
    if didAttach {
      anchor = nil
      cornerAnchors = []
      corners = []
      measured = nil
      ceilingY = nil
      placed = false
      scanStage = 0
    }
    didAttach = true
    self.view = view
    view.scene.rootNode.addChildNode(root)
    view.scene.rootNode.addChildNode(scanRoot)
    rebuild()
    resume()
  }
  func resume() {
    let config = ARWorldTrackingConfiguration()
    config.planeDetection = [.horizontal, .vertical]
    config.environmentTexturing = .automatic
    view?.session.run(config)
  }
  func pause() {
    view?.session.pause()
    stable = false
    canPlace = false
  }
  private func ray(_ height: Bool = false, _ point: CGPoint? = nil) -> ARRaycastResult? {
    guard stable, let view, let frame = view.session.currentFrame else { return nil }
    let point = point ?? CGPoint(x: view.bounds.midX, y: view.bounds.midY)
    guard
      let query = view.raycastQuery(
        from: point, allowing: .existingPlaneGeometry, alignment: height ? .any : .horizontal)
    else { return nil }
    return view.session.raycast(query).first { hit in
      let y = Double(hit.worldTransform.columns.3.y)
      if height {
        guard let room = measured else { return false }
        return (1.8...6).contains(y - room.floorY)
      }
      return y < Double(frame.camera.transform.columns.3.y) - 0.25
    }
  }
  private func levelTransform(_ at: simd_float4x4) -> simd_float4x4 {
    guard let camera = view?.session.currentFrame?.camera.transform else { return at }
    let yaw = atan2(camera.columns.2.x, camera.columns.2.z)
    var matrix = simd_float4x4(simd_quatf(angle: yaw, axis: SIMD3(0, 1, 0)))
    matrix.columns.3 = at.columns.3
    return matrix
  }
  private func setAnchor(_ transform: simd_float4x4) {
    if let anchor { view?.session.remove(anchor: anchor) }
    let next = ARAnchor(transform: transform)
    anchor = next
    view?.session.add(anchor: next)
    root.simdTransform = transform
    root.isHidden = false
    placed = true
    dirty = true
  }
  func place() {
    guard let hit = ray() else {
      notice = "Aim at the detected floor and wait for steady tracking."
      return
    }
    setAnchor(levelTransform(hit.worldTransform))
  }
  func recenter() {
    if let anchor { view?.session.remove(anchor: anchor) }
    anchor = nil
    placed = false
    dirty = true
  }
  func restartScan() {
    recenter()
    cornerAnchors.forEach { view?.session.remove(anchor: $0) }
    cornerAnchors = []
    corners = []
    measured = nil
    ceilingY = nil
    scanStage = 0
    notice = nil
    root.isHidden = true
    drawScan()
  }
  private func scanPoints() -> [ScanPoint] {
    cornerAnchors.map { saved in
      let transform =
        view?.session.currentFrame?.anchors.first(where: { $0.identifier == saved.identifier })?
        .transform ?? saved.transform
      let p = transform.columns.3
      return ScanPoint(x: Double(p.x), y: Double(p.y), z: Double(p.z))
    }
  }
  func markCorner() {
    guard let hit = ray(), cornerAnchors.count < 12 else {
      notice = "Aim at a detected floor corner."
      return
    }
    let p = hit.worldTransform.columns.3
    guard scanPoints().allSatisfy({ hypot($0.x - Double(p.x), $0.z - Double(p.z)) >= 0.2 }) else {
      notice = "That corner is already marked. Aim at the next corner or tap Next."
      return
    }
    let next = ARAnchor(transform: hit.worldTransform)
    view?.session.add(anchor: next)
    cornerAnchors.append(next)
    corners = scanPoints()
    dirty = true
    notice = nil
    drawScan()
  }
  func undoCorner() {
    if let last = cornerAnchors.popLast() { view?.session.remove(anchor: last) }
    corners = scanPoints()
    drawScan()
  }
  private func checkCornerTracking() throws {
    let ids = Set(view?.session.currentFrame?.anchors.map(\.identifier) ?? [])
    try check(
      stable && cornerAnchors.allSatisfy { ids.contains($0.identifier) },
      "Return toward the marked corners to restore tracking, or rescan.")
  }
  func finishFloor() {
    do {
      try checkCornerTracking()
      measured = try measureRoom(scanPoints())
      corners = scanPoints()
      scanStage = 1
      notice = nil
      drawScan()
    } catch { notice = error.localizedDescription }
  }
  func markHeight() {
    do {
      try checkCornerTracking()
      guard let hit = ray(true) else {
        throw DwellioError.invalid("Aim at the top edge where a tracked wall meets the ceiling.")
      }
      let room = try measureRoom(scanPoints())
      let y = Double(hit.worldTransform.columns.3.y)
      _ = try room.spec(design.spec, ceilingY: y)
      measured = room
      ceilingY = y
      scanStage = 2
      notice = nil
    } catch { notice = error.localizedDescription }
  }
  func acceptScan(_ type: String, _ budget: Double) {
    do {
      guard stable, let room = measured, let ceilingY else {
        throw DwellioError.invalid("Wait for steady tracking before placing the design.")
      }
      var spec = try room.spec(design.spec, ceilingY: ceilingY)
      spec.type = type
      spec.budget = budget
      try spec.validate()
      design.spec = spec
      design.items = plan(spec, design.items.filter(\.locked), catalog)
      design.arPlacements = []
      selected = items.first?.id
      wholeRoom = true
      placements = try initialARPlacements(design)
      var transform = simd_float4x4(simd_quatf(angle: Float(room.yaw), axis: SIMD3(0, 1, 0)))
      let x = room.originX + cos(room.yaw) * room.width / 2000 + sin(room.yaw) * room.length / 2000
      let z = room.originZ - sin(room.yaw) * room.width / 2000 + cos(room.yaw) * room.length / 2000
      transform.columns.3 = SIMD4(Float(x), Float(room.floorY), Float(z), 1)
      scanStage = 3
      scanRoot.isHidden = true
      setAnchor(transform)
      rebuild()
      notice = nil
    } catch { notice = error.localizedDescription }
  }
  func select(_ id: String) {
    selected = id
    if !wholeRoom {
      placements = (try? liveCameraPlacements(design, id, false)) ?? placements
      dirty = placed
    }
    rebuild()
  }
  func toggleLayout() {
    wholeRoom.toggle()
    placements = (try? liveCameraPlacements(design, selected, wholeRoom)) ?? placements
    dirty = placed
    rebuild()
  }
  func changeSelected() {
    guard let at = placements.firstIndex(where: { $0.itemId == selected }) else { return }
    placements[at].rotation = (placements[at].rotation + 90).truncatingRemainder(dividingBy: 360)
    dirty = true
    rebuild()
  }
  func rebuild() {
    root.childNodes.forEach { $0.removeFromParentNode() }
    for pose in placements where pose.visible {
      guard let item = items.first(where: { $0.id == pose.itemId }) else { continue }
      let node = arModel(item, style: style)
      node.position = SCNVector3(pose.x, 0, pose.z)
      node.eulerAngles.y = -Float(pose.rotation * .pi / 180)
      root.addChildNode(node)
    }
    root.isHidden = scanStage < 3
  }
  private func drawScan() {
    scanRoot.childNodes.forEach { $0.removeFromParentNode() }
    scanRoot.isHidden = scanStage == 3
    let points = scanPoints()
    for p in points {
      let node = SCNNode(geometry: SCNSphere(radius: 0.035))
      node.geometry?.firstMaterial?.diffuse.contents = UIColor.systemMint
      node.position = SCNVector3(p.x, p.y + 0.025, p.z)
      scanRoot.addChildNode(node)
    }
    let count = scanStage > 0 ? points.count : max(0, points.count - 1)
    for n in 0..<count {
      let a = points[n]
      let b = points[(n + 1) % points.count]
      let distance = hypot(b.x - a.x, b.z - a.z)
      let node = SCNNode(
        geometry: SCNBox(width: distance, height: 0.015, length: 0.02, chamferRadius: 0))
      node.geometry?.firstMaterial?.diffuse.contents = UIColor.systemMint
      node.position = SCNVector3((a.x + b.x) / 2, (a.y + b.y) / 2 + 0.01, (a.z + b.z) / 2)
      node.eulerAngles.y = -Float(atan2(b.z - a.z, b.x - a.x))
      scanRoot.addChildNode(node)
    }
  }
  @objc func tap(_ gesture: UITapGestureRecognizer) {
    guard scanStage == 3, stable, let view else { return }
    let point = gesture.location(in: view)
    if placed {
      for hit in view.hitTest(point, options: [:]) {
        var node: SCNNode? = hit.node
        while let current = node {
          if let id = current.name, let item = items.first(where: { $0.id == id }) {
            select(id)
            shopping = catalog.first(where: { $0.id == item.productId })
            return
          }
          node = current.parent
        }
      }
    }
    guard let hit = ray(false, point) else { return }
    if !placed {
      setAnchor(levelTransform(hit.worldTransform))
    } else if let at = placements.firstIndex(where: { $0.itemId == selected }) {
      let world = hit.worldTransform.columns.3
      let local = root.simdConvertPosition(SIMD3(world.x, world.y, world.z), from: nil)
      guard abs(local.y) < 0.15 else { return }
      placements[at].x = Double(local.x)
      placements[at].z = Double(local.z)
      placements[at].visible = true
      dirty = true
      rebuild()
    }
  }
  nonisolated func session(_ session: ARSession, didUpdate frame: ARFrame) {
    Task { @MainActor in
      guard frame.timestamp - self.lastUpdate > 0.08, let view = self.view else { return }
      self.lastUpdate = frame.timestamp
      if case .normal = frame.camera.trackingState {
        self.stable = true
      } else {
        self.stable = false
      }
      self.canPlace = self.ray(self.scanStage == 1) != nil
      if self.scanStage < 3 {
        self.root.isHidden = true
        self.drawScan()
        self.status =
          !self.stable
          ? "Move slowly in a well-lit room."
          : self.scanStage == 0
            ? (self.canPlace
              ? "Floor found. Mark each corner in order."
              : "Aim at the floor and move sideways to find its surface.")
            : self.scanStage == 1
              ? "Aim at the top edge where a wall meets the ceiling."
              : "Review the scan before furniture is suggested."
      } else if self.stable {
        self.root.isHidden = false
        if let anchor = self.anchor {
          if let updated = frame.anchors.first(where: { $0.identifier == anchor.identifier }) {
            self.root.simdTransform = updated.transform
            self.status = "Walk around your live design. Tap furniture to shop."
          } else {
            self.root.isHidden = true
            self.stable = false
            self.canPlace = false
            self.status =
              "Return toward the scanned room to restore tracking, or reposition the layout."
          }
        } else if let hit = self.ray() {
          self.root.simdTransform = self.levelTransform(hit.worldTransform)
          self.status = "Floor found. Tap Place here to keep the furniture in this spot."
        } else {
          var at = frame.camera.transform
          let p = at * SIMD4<Float>(0, -0.7, -2, 1)
          at.columns.3 = p
          self.root.simdTransform = self.levelTransform(at)
          self.status = "Approximate preview. Aim at the floor to place at measured scale."
        }
      } else {
        self.root.isHidden = true
        self.status = "Move slowly to restore camera tracking."
      }
      _ = view
    }
  }
  nonisolated func sessionWasInterrupted(_ session: ARSession) {
    Task { @MainActor in
      self.stable = false
      self.canPlace = false
      self.status = "Camera interrupted. Return to Dwellio to resume."
    }
  }
  nonisolated func session(_ session: ARSession, didFailWithError error: Error) {
    Task { @MainActor in self.failure = "Camera tracking stopped. Close Live camera and try again."
    }
  }
}

private func arModel(_ item: SceneItem, style: String) -> SCNNode {
  let root = SCNNode()
  root.name = item.id
  let w = item.width / 1000
  let d = item.depth / 1000
  let h = item.height / 1000
  let palette = liveStyleColors(style).map { hex in
    UIColor(
      red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
      blue: CGFloat(hex & 255) / 255, alpha: 1)
  }
  let color = palette[0]
  func box(
    _ x: Double, _ y: Double, _ z: Double, _ ww: Double, _ hh: Double, _ dd: Double, _ c: UIColor
  ) {
    let shape = SCNBox(
      width: ww, height: hh, length: dd, chamferRadius: min(0.015, min(ww, min(hh, dd)) / 8))
    shape.firstMaterial?.diffuse.contents = c
    shape.firstMaterial?.roughness.contents = 0.85
    let node = SCNNode(geometry: shape)
    node.position = SCNVector3(x + ww / 2 - w / 2, y + hh / 2, z + dd / 2 - d / 2)
    root.addChildNode(node)
  }
  switch item.category {
  case "sofa", "chair":
    box(0, 0, 0, w, h * 0.45, d, color)
    box(0, h * 0.45, 0, w, h * 0.55, d * 0.16, color)
    box(0, h * 0.45, d * 0.16, w * 0.1, h * 0.3, d * 0.84, color)
    box(w * 0.9, h * 0.45, d * 0.16, w * 0.1, h * 0.3, d * 0.84, color)
  case "table", "desk", "dining_table":
    box(0, h * 0.88, 0, w, h * 0.12, d, color)
    for x in [w * 0.07, w * 0.86] {
      for z in [d * 0.07, d * 0.86] { box(x, 0, z, w * 0.07, h * 0.88, d * 0.07, color) }
    }
  case "bed":
    box(0, 0, 0, w, h * 0.55, d, color)
    box(0, h * 0.55, 0, w, h * 0.45, d * 0.08, color)
  case "lamp":
    box(w * 0.1, 0, d * 0.1, w * 0.8, h * 0.04, d * 0.8, color)
    box(w * 0.46, h * 0.04, d * 0.46, w * 0.08, h * 0.7, d * 0.08, color)
    box(0, h * 0.74, 0, w, h * 0.26, d, .lightGray)
  default: box(0, 0, 0, w, h, d, color)
  }
  return root
}

private struct ARCameraSurface: UIViewRepresentable {
  @ObservedObject var controller: ARRoomController
  func makeUIView(context: Context) -> ARSCNView {
    let view = ARSCNView()
    view.scene = SCNScene()
    view.automaticallyUpdatesLighting = true
    view.autoenablesDefaultLighting = true
    view.delegate = controller
    view.session.delegate = controller
    view.addGestureRecognizer(
      UITapGestureRecognizer(target: controller, action: #selector(ARRoomController.tap(_:))))
    view.accessibilityLabel =
      "AR camera. Tap a detected horizontal surface to align the room or move the selected piece."
    controller.attach(view)
    return view
  }
  func updateUIView(_ view: ARSCNView, context: Context) {}
  static func dismantleUIView(_ view: ARSCNView, coordinator: ()) {
    view.session.pause()
    view.session.delegate = nil
    view.delegate = nil
  }
}

struct ARPlacementView: View {
  @EnvironmentObject var store: AppStore
  @Environment(\.dismiss) private var dismiss
  @Environment(\.scenePhase) private var phase
  @StateObject private var controller: ARRoomController
  private let base: Project
  private let onSaved: ((Project) -> Void)?
  @State private var idleTimerWasDisabled = false
  @State private var started = false
  @State private var error: String?
  @State private var closing = false
  @State private var roomType: String
  @State private var scanPreferences = false
  @State private var reviewDetails = false
  @State private var budget: Double
  init(
    project: Project, catalog: [Product], isDraft: Bool = false, onSaved: ((Project) -> Void)? = nil
  ) {
    base = project
    self.onSaved = onSaved
    _controller = StateObject(wrappedValue: ARRoomController(project.current, catalog, isDraft))
    _roomType = State(initialValue: project.current.spec.type)
    _budget = State(initialValue: project.current.spec.budget)
  }
  var body: some View {
    NavigationStack {
      VStack(spacing: 0) {
        if started && error == nil && controller.failure == nil {
          ARCameraSurface(controller: controller).overlay(alignment: .top) {
            Text(controller.status).font(.callout).padding(12).frame(maxWidth: .infinity)
              .background(.regularMaterial).clipShape(RoundedRectangle(cornerRadius: 12)).padding(
                16)
          }.overlay {
            Image(systemName: "viewfinder").font(.system(size: 32)).foregroundStyle(
              controller.canPlace ? Color.mint : .white
            ).accessibilityHidden(true)
          }.frame(minHeight: 200, maxHeight: .infinity)
          ScrollView {
            VStack(alignment: .leading, spacing: 10) {
              if controller.scanStage < 3 { scanControls } else { furnitureControls }
              if let notice = controller.notice {
                Text(notice).font(.callout).foregroundStyle(.red)
              }
            }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
          }.frame(maxHeight: 330)
        } else {
          ScrollView {
            VStack(alignment: .leading, spacing: 16) {
              Image(systemName: "arkit").font(.system(size: 48)).foregroundStyle(Color.dwellio)
              Text(error ?? controller.failure ?? "Opening live camera…").font(.title2.bold())
              Text(
                "Mark the floor corners and ceiling edge. Review the size, then try furniture live. No photo or account needed."
              )
              Text(
                "Camera frames stay on this device. Only Snapshot takes a picture. Camera measurements and product models are estimates; check clearances before buying."
              ).font(.callout).foregroundStyle(.secondary)
              if error != nil || controller.failure != nil {
                Button("Retry live camera") { Task { await begin() } }.buttonStyle(
                  .borderedProminent)
                if AVCaptureDevice.authorizationStatus(for: .video) == .denied {
                  Button("Open camera settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                      UIApplication.shared.open(url)
                    }
                  }
                }
              } else {
                ProgressView()
              }
              Button("Use Plan and 3D") { dismiss() }.buttonStyle(.bordered)
            }.padding(24)
          }
        }
      }.navigationTitle("Live camera").navigationBarTitleDisplayMode(.inline).toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Close") { if controller.dirty { closing = true } else { dismiss() } }
        }
        ToolbarItem(placement: .primaryAction) {
          if controller.scanStage == 3 && started && error == nil && controller.failure == nil {
            Button("Scan room") { controller.restartScan() }
          }
        }
      }.task { await begin() }.interactiveDismissDisabled(controller.dirty)
        .confirmationDialog(
          "Save this live design?", isPresented: $closing, titleVisibility: .visible
        ) {
          Button("Save and close") { save(false) }.disabled(
            !controller.placed || controller.scanStage != 3)
          Button("Discard changes", role: .destructive) { dismiss() }
          Button("Keep editing", role: .cancel) {}
        }
        .sheet(item: $controller.shopping, onDismiss: { if started { controller.resume() } }) {
          product in
          NavigationStack { ShoppingView(product: product, postal: controller.design.spec.postal) }
        }
        .onChange(of: phase) { next in
          if next == .active && started { controller.resume() } else { controller.pause() }
        }
        .onAppear {
          idleTimerWasDisabled = UIApplication.shared.isIdleTimerDisabled
          UIApplication.shared.isIdleTimerDisabled = true
        }
        .onDisappear {
          controller.pause()
          UIApplication.shared.isIdleTimerDisabled = idleTimerWasDisabled
        }
    }
  }
  @ViewBuilder private var scanControls: some View {
    Text(
      controller.scanStage == 0
        ? "Floor outline · \(controller.corners.count) corners"
        : controller.scanStage == 1 ? "Measure the ceiling height" : "Review your measured room"
    ).font(.headline)
    if controller.scanStage == 0 {
      Text(
        "Mark each floor corner in order, including alcoves. Tap Next when you have finished."
      ).font(.callout)
      ViewThatFits(in: .horizontal) {
        HStack { cornerButtons }
        VStack { cornerButtons }
      }
    } else if controller.scanStage == 1 {
      Text(
        "Mark where a wall meets the ceiling. This scan uses a level floor and one ceiling height."
      ).font(.callout)
      Button("Mark ceiling edge") { controller.markHeight() }.buttonStyle(.borderedProminent)
        .disabled(!controller.canPlace)
      Button("Rescan") { controller.restartScan() }.buttonStyle(.bordered)
    } else if let room = controller.measured, let ceiling = controller.ceilingY {
      let height = ceiling - room.floorY
      Text(
        String(
          format: "%.2f × %.2f m · %.2f m high · %.1f m²", room.width / 1000, room.length / 1000,
          height, room.area))
      Text(
        "Floor + ceiling + \(room.outline.count) wall faces. Camera estimates; confirm corners and clearances."
      ).font(.caption)
      DisclosureGroup("Wall measurements", isExpanded: $reviewDetails) {
        Text(
          room.wallLengths.enumerated().map {
            String(format: "Wall %d: %.2f × %.2f m", $0.offset + 1, $0.element / 1000, height)
          }.joined(separator: "  ·  ")
        ).font(.caption)
      }
      HStack {
        Text("\(roomType) · \(countryName(controller.design.spec.country))").font(.callout)
        Spacer()
        Button(scanPreferences ? "Done" : "Change") { scanPreferences.toggle() }
      }
      Text("Budget limit: \(money(budget,controller.design.spec.country))").font(.caption)
      if scanPreferences {
        Picker("Room type", selection: $roomType) { ForEach(roomTypes, id: \.self) { Text($0) } }
        Picker("Shopping region", selection: $controller.design.spec.country) {
          Text("India").tag("IN")
          Text("US").tag("US")
        }.onChange(of: controller.design.spec.country) { country in
          budget = country == "IN" ? 50000 : 1500
          controller.design.spec.postal = ""
        }
        NumberRow(
          label: "Budget (\(controller.design.spec.country=="IN" ? "INR" : "USD"))", value: $budget)
      }
      Button("Try furniture") { controller.acceptScan(roomType, budget) }.buttonStyle(
        .borderedProminent
      ).disabled(!controller.stable)
      Button("Rescan") { controller.restartScan() }.buttonStyle(.bordered)
    }
  }
  private var cornerButtons: some View {
    Group {
      Button("Mark corner") { controller.markCorner() }.buttonStyle(.borderedProminent).disabled(
        !controller.canPlace || controller.corners.count >= 12)
      Button("Undo") { controller.undoCorner() }.buttonStyle(.bordered).disabled(
        controller.corners.isEmpty)
      Button("Next") { controller.finishFloor() }.buttonStyle(.bordered).disabled(
        controller.corners.count < 3)
    }
  }
  private var furnitureControls: some View {
    VStack(alignment: .leading, spacing: 10) {
      if controller.items.isEmpty {
        Text(
          "No catalog pieces fit this scan and budget. Save the room, then adjust the budget or add measured furniture."
        ).font(.callout)
      }
      ScrollView(.horizontal) {
        HStack {
          ForEach(designStyles, id: \.self) { value in
            Button(value) { controller.style = value }.buttonStyle(.bordered).tint(
              controller.style == value ? .dwellio : .secondary)
          }
        }
      }
      ScrollView(.horizontal) {
        HStack {
          Button(controller.wholeRoom ? "Full layout" : "One piece") { controller.toggleLayout() }
            .buttonStyle(.bordered)
          ForEach(controller.items) { item in
            Button(item.name) { controller.select(item.id) }.buttonStyle(.bordered).tint(
              controller.selected == item.id ? .dwellio : .secondary)
          }
        }
      }
      HStack {
        Button(controller.placed ? "Save room" : "Place here") {
          if controller.placed { save(false) } else { controller.place() }
        }.buttonStyle(.borderedProminent).disabled(
          controller.placed ? !controller.stable : !controller.canPlace)
        Button {
          save(true)
        } label: {
          Label("Snapshot", systemImage: "camera")
        }.buttonStyle(.bordered).disabled(
          !controller.placed || !controller.stable)
      }
      ScrollView(.horizontal) {
        HStack {
          Button("Rotate piece") { controller.changeSelected() }.disabled(
            controller.selected == nil)
          Button("Reposition layout") { controller.recenter() }.disabled(!controller.placed)
          if let item = controller.items.first(where: { $0.id == controller.selected }),
            let product = controller.catalog.first(where: { $0.id == item.productId })
          {
            Button("Shop selected") { controller.shopping = product }
          }
        }.buttonStyle(.bordered)
      }
      Text("Live dimension models · illustrative style colors · frames stay on this device").font(
        .caption
      ).foregroundStyle(.secondary)
    }
  }
  private func begin() async {
    guard ARWorldTrackingConfiguration.isSupported else {
      error = "Live AR needs a supported physical iPhone or iPad. Plan and 3D work on this device."
      return
    }
    let allowed =
      AVCaptureDevice.authorizationStatus(for: .video) == .authorized
      ? true : await AVCaptureDevice.requestAccess(for: .video)
    if allowed {
      started = true
      error = nil
      controller.failure = nil
    } else {
      error = "Allow camera access in Settings, then retry Live camera."
    }
  }
  private func save(_ capture: Bool) {
    do {
      var photo: String?
      if capture {
        guard let data = controller.view?.snapshot().jpegData(compressionQuality: 0.9) else {
          throw DwellioError.invalid("Could not capture this camera view.")
        }
        photo = try store.repo!.photo(data)
      }
      let saved = try store.saveLiveCamera(
        base, controller.design, controller.placements, controller.style, photo)
      controller.dirty = false
      onSaved?(saved)
      dismiss()
    } catch { controller.notice = error.localizedDescription }
  }
}
