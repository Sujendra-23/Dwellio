import SceneKit
import SwiftUI

extension Color {
  static let dwellioPreview = Color(
    uiColor: UIColor { traits in
      traits.userInterfaceStyle == .dark
        ? UIColor(red: 0.15, green: 0.13, blue: 0.17, alpha: 1)
        : UIColor(red: 0.94, green: 0.92, blue: 0.91, alpha: 1)
    })
  static let dwellioOnAccent = Color(
    uiColor: UIColor { traits in
      traits.userInterfaceStyle == .dark
        ? UIColor(red: 0.19, green: 0.14, blue: 0.25, alpha: 1) : UIColor.white
    })
  static let dwellio = Color(
    uiColor: UIColor { traits in
      traits.userInterfaceStyle == .dark
        ? UIColor(red: 0.83, green: 0.74, blue: 0.91, alpha: 1)
        : UIColor(red: 0.408, green: 0.333, blue: 0.522, alpha: 1)
    })
}
let sampleSpec = RoomSpec(name: "A little more room to imagine")
let sampleItems: [SceneItem] = {
  var sofa = SceneItem(
    name: "Sofa", category: "sofa", country: "IN", width: 1800, depth: 800, height: 750)
  sofa.x = 220
  sofa.z = 180
  var rug = SceneItem(
    name: "Rug", category: "rug", country: "IN", width: 2100, depth: 1700, height: 15)
  rug.x = 350
  rug.z = 1200
  var table = SceneItem(
    name: "Coffee table", category: "table", country: "IN", width: 1000, depth: 550, height: 420)
  table.x = 750
  table.z = 1500
  var chair = SceneItem(
    name: "Chair", category: "chair", country: "IN", width: 650, depth: 700, height: 850)
  chair.x = 3000
  chair.z = 1250
  var shelf = SceneItem(
    name: "Shelf", category: "shelf", country: "IN", width: 1000, depth: 350, height: 1600)
  shelf.x = 2900
  shelf.z = 200
  return [sofa, rug, table, chair, shelf]
}()
func modelColor(_ i: SceneItem) -> UIColor {
  switch i.category {
  case "sofa", "chair": return UIColor(red: 0.56, green: 0.52, blue: 0.62, alpha: 1)
  case "rug": return UIColor(red: 0.83, green: 0.71, blue: 0.63, alpha: 1)
  case "bed": return UIColor(red: 0.71, green: 0.72, blue: 0.67, alpha: 1)
  case "obstacle": return .systemGray
  default: return UIColor(red: 0.76, green: 0.60, blue: 0.47, alpha: 1)
  }
}

struct Room3D: UIViewRepresentable {
  var spec: RoomSpec
  var items: [SceneItem]
  var selected: String? = nil
  var onTap: (SceneItem) -> Void = { _ in }
  class Coordinator: NSObject {
    var parent: Room3D
    var signature = Data()
    init(_ p: Room3D) { parent = p }
    @objc func tap(_ gesture: UITapGestureRecognizer) {
      guard let view = gesture.view as? SCNView else { return }
      for hit in view.hitTest(gesture.location(in: view), options: [:]) {
        var n: SCNNode? = hit.node
        while let node = n {
          if let id = node.name, let item = parent.items.first(where: { $0.id == id }) {
            parent.onTap(item)
            return
          }
          n = node.parent
        }
      }
    }
  }
  func makeCoordinator() -> Coordinator { Coordinator(self) }
  func makeUIView(context: Context) -> SCNView {
    let view = SCNView()
    view.allowsCameraControl = true
    view.autoenablesDefaultLighting = true
    view.antialiasingMode = .multisampling4X
    view.backgroundColor = .clear
    view.defaultCameraController.interactionMode = .orbitTurntable
    view.defaultCameraController.inertiaEnabled = true
    view.addGestureRecognizer(
      UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap(_:))))
    view.accessibilityLabel =
      "Interactive 3D room. Approximate furniture models. Drag to orbit and pinch to zoom."
    return view
  }
  func updateUIView(_ view: SCNView, context: Context) {
    context.coordinator.parent = self
    var sig = (try? JSONEncoder().encode(spec)) ?? Data()
    sig.append((try? JSONEncoder().encode(items)) ?? Data())
    sig.append(Data((selected ?? "").utf8))
    guard sig != context.coordinator.signature else { return }
    context.coordinator.signature = sig
    let oldCamera = view.pointOfView?.presentation.worldTransform
    let scene = SCNScene()
    let w = spec.width / 1000
    let l = spec.length / 1000
    func box(
      _ parent: SCNNode, _ x: Double, _ y: Double, _ z: Double, _ width: Double, _ height: Double,
      _ depth: Double, _ color: UIColor
    ) {
      let b = SCNBox(
        width: width, height: height, length: depth,
        chamferRadius: min(0.018, min(width, min(height, depth)) / 8))
      b.firstMaterial?.diffuse.contents = color
      b.firstMaterial?.roughness.contents = 0.8
      let node = SCNNode(geometry: b)
      node.position = SCNVector3(x + width / 2, y + height / 2, z + depth / 2)
      parent.addChildNode(node)
    }
    if let outline = spec.outline, !outline.isEmpty {
      let path = UIBezierPath()
      for (index, p) in outline.enumerated() {
        let point = CGPoint(x: p.x / 1000, y: -p.z / 1000)
        if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
      }
      path.close()
      let floor = SCNShape(path: path, extrusionDepth: 0)
      floor.firstMaterial?.diffuse.contents = UIColor.secondarySystemGroupedBackground
      floor.firstMaterial?.isDoubleSided = true
      let node = SCNNode(geometry: floor)
      node.eulerAngles.x = -.pi / 2
      node.position.y = -0.005
      scene.rootNode.addChildNode(node)
    } else {
      box(scene.rootNode, 0, -0.08, 0, w, 0.08, l, UIColor.secondarySystemGroupedBackground)
    }
    for item in items {
      let parent = SCNNode()
      parent.name = item.id
      let ww = item.width / 1000
      let dd = item.depth / 1000
      let hh = item.height / 1000
      let rot = Int(item.rotation) % 360
      var dx = 0.0
      var dz = 0.0
      if rot == 90 { dx = dd }
      if rot == 180 {
        dx = ww
        dz = dd
      }
      if rot == 270 { dz = ww }
      parent.position = SCNVector3(item.x / 1000 + dx, 0, item.z / 1000 + dz)
      parent.eulerAngles.y = -Float(item.rotation * .pi / 180)
      let color = item.id == selected ? UIColor(Color.dwellio) : modelColor(item)
      switch item.category {
      case "sofa", "chair":
        box(parent, 0, 0, 0, ww, hh * 0.45, dd, color)
        box(parent, 0, hh * 0.45, 0, ww, hh * 0.55, dd * 0.16, color)
        box(parent, 0, hh * 0.45, dd * 0.16, ww * 0.1, hh * 0.3, dd * 0.84, color)
        box(parent, ww * 0.9, hh * 0.45, dd * 0.16, ww * 0.1, hh * 0.3, dd * 0.84, color)
      case "table", "desk", "dining_table":
        box(parent, 0, hh * 0.88, 0, ww, hh * 0.12, dd, color)
        for x in [ww * 0.07, ww * 0.86] {
          for z in [dd * 0.07, dd * 0.86] {
            box(parent, x, 0, z, ww * 0.07, hh * 0.88, dd * 0.07, color)
          }
        }
      case "bed":
        box(parent, 0, 0, 0, ww, hh * 0.55, dd, color)
        box(parent, 0, hh * 0.55, 0, ww, hh * 0.45, dd * 0.08, color)
        box(
          parent, ww * 0.1, hh * 0.55, dd * 0.14, ww * 0.8, hh * 0.07, dd * 0.25, .systemBackground)
      case "lamp":
        box(parent, ww * 0.1, 0, dd * 0.1, ww * 0.8, hh * 0.04, dd * 0.8, color)
        box(parent, ww * 0.46, hh * 0.04, dd * 0.46, ww * 0.08, hh * 0.7, dd * 0.08, color)
        box(parent, 0, hh * 0.74, 0, ww, hh * 0.26, dd, .systemGray4)
      default: box(parent, 0, 0, 0, ww, hh, dd, color)
      }
      scene.rootNode.addChildNode(parent)
    }
    let camera = SCNNode()
    camera.camera = SCNCamera()
    camera.camera?.zFar = 300
    camera.position = SCNVector3(w * 1.5, max(w, l) * 0.9, l * 1.5)
    camera.look(at: SCNVector3(w / 2, 0.4, l / 2))
    scene.rootNode.addChildNode(camera)
    view.scene = scene
    view.pointOfView = camera
    view.defaultCameraController.target = SCNVector3(w / 2, 0, l / 2)
    if let oldCamera { camera.transform = oldCamera }
  }
}

struct PlanView: View {
  var spec: RoomSpec
  var items: [SceneItem]
  var selected: String? = nil
  var onTap: (SceneItem) -> Void
  var onMove: (SceneItem) -> Void
  @State private var drag: SceneItem?
  @State private var original: SceneItem?
  func viewport(_ size: CGSize) -> (CGPoint, Double) {
    let scale = min((size.width - 48) / spec.width, (size.height - 48) / spec.length)
    return (
      CGPoint(x: (size.width - spec.width * scale) / 2, y: (size.height - spec.length * scale) / 2),
      scale
    )
  }
  func hit(_ p: CGPoint, _ size: CGSize) -> SceneItem? {
    let (o, s) = viewport(size)
    let x = (p.x - o.x) / s
    let z = (p.y - o.y) / s
    return items.reversed().first {
      x >= $0.x && x <= $0.x + $0.fw && z >= $0.z && z <= $0.z + $0.fd
    }
  }
  var body: some View {
    GeometryReader { geo in
      Canvas { context, size in
        let (o, s) = viewport(size)
        let rect = CGRect(x: o.x, y: o.y, width: spec.width * s, height: spec.length * s)
        let outline = spec.outline ?? []
        let floor: Path
        if outline.isEmpty {
          floor = Path(rect)
        } else {
          floor = Path { path in
            for (index, p) in outline.enumerated() {
              let point = CGPoint(x: o.x + p.x * s, y: o.y + p.z * s)
              if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            path.closeSubpath()
          }
        }
        context.fill(floor, with: .color(Color(uiColor: .secondarySystemGroupedBackground)))
        context.stroke(floor, with: .color(.dwellio), lineWidth: 2)
        if spec.doorMeasured {
          context.fill(
            Path(
              CGRect(
                x: o.x + spec.doorX * s, y: o.y + (spec.length - spec.doorClearance) * s,
                width: spec.doorWidth * s, height: spec.doorClearance * s)),
            with: .color(.orange.opacity(0.25)))
        }
        for base in items.sorted(by: { $0.category == "rug" && $1.category != "rug" }) {
          let i = drag?.id == base.id ? drag! : base
          let r = CGRect(x: o.x + i.x * s, y: o.y + i.z * s, width: i.fw * s, height: i.fd * s)
          context.fill(Path(r), with: .color(Color(uiColor: modelColor(i))))
          context.stroke(
            Path(r), with: .color(i.id == selected ? .dwellio : .white.opacity(0.7)),
            lineWidth: i.id == selected ? 3 : 1)
          context.draw(
            Text(String(i.name.prefix(16))).font(.system(size: 10)).foregroundColor(.primary),
            at: CGPoint(x: r.minX + 4, y: r.minY + 4), anchor: .topLeading)
        }
        context.draw(
          Text(
            "\(spec.width/1000,specifier:"%.1f") × \(spec.length/1000,specifier:"%.1f") m · 5 cm snap"
          ).font(.caption), at: CGPoint(x: o.x, y: rect.maxY + 8), anchor: .topLeading)
      }.contentShape(Rectangle()).gesture(
        SpatialTapGesture().onEnded { value in if let i = hit(value.location, geo.size) { onTap(i) }
        }
      ).simultaneousGesture(
        DragGesture(minimumDistance: 5).onChanged { value in
          if original == nil {
            original = hit(value.startLocation, geo.size)
            if original?.locked == true { original = nil }
          }
          if var i = original {
            let (_, s) = viewport(geo.size)
            i.x += value.translation.width / s
            i.z += value.translation.height / s
            drag = i
          }
        }.onEnded { _ in
          if var i = drag {
            i.x = (i.x / 50).rounded() * 50
            i.z = (i.z / 50).rounded() * 50
            onMove(i)
          }
          drag = nil
          original = nil
        })
    }.accessibilityLabel(
      "Measured room plan. Use the furniture list to edit positions and dimensions.")
  }
}

struct LocalPhoto: View {
  var repo: Repository?
  var name: String
  @State private var image: UIImage?
  var body: some View {
    Group {
      if let image {
        Image(uiImage: image).resizable().scaledToFit().accessibilityLabel("Room photo")
      } else {
        ContentUnavailablePhoto()
      }
    }.task(id: name) {
      guard let url = try? repo?.image(name) else { return }
      image = UIImage(contentsOfFile: url.path)
    }
  }
}
struct ContentUnavailablePhoto: View {
  var body: some View {
    VStack(spacing: 12) {
      Image(systemName: "photo").font(.largeTitle)
      Text("Photo unavailable")
    }.foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}
