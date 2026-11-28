import RoomPlan
import SwiftUI
import UIKit
import simd

struct CameraSheet: View {
  @Environment(\.dismiss) var dismiss
  var onCapture: (Data) -> Void
  var body: some View {
    #if targetEnvironment(simulator)
      SimulatorCamera(onCapture: onCapture)
    #else
      if UIImagePickerController.isSourceTypeAvailable(.camera) {
        NativeCamera(onCapture: onCapture).ignoresSafeArea()
      } else {
        VStack(spacing: 20) {
          Text("Camera unavailable").font(.title2)
          Text("Choose a room photo from your library.")
          Button("Done") { dismiss() }
        }.padding()
      }
    #endif
  }
}
struct NativeCamera: UIViewControllerRepresentable {
  var onCapture: (Data) -> Void
  @Environment(\.dismiss) var dismiss
  class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
    var parent: NativeCamera
    init(_ p: NativeCamera) { parent = p }
    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    func imagePickerController(
      _ picker: UIImagePickerController,
      didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
    ) {
      if let image = info[.originalImage] as? UIImage,
        let data = image.jpegData(compressionQuality: 0.88)
      {
        parent.onCapture(data)
      } else {
        parent.dismiss()
      }
    }
  }
  func makeCoordinator() -> Coordinator { Coordinator(self) }
  func makeUIViewController(context: Context) -> UIImagePickerController {
    let p = UIImagePickerController()
    p.sourceType = .camera
    p.cameraCaptureMode = .photo
    p.delegate = context.coordinator
    return p
  }
  func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}
}
struct SimulatorCamera: View {
  @Environment(\.dismiss) var dismiss
  var onCapture: (Data) -> Void
  @State private var data: Data?
  @State private var status =
    "The simulator has no built-in camera. Use Choose photo, or launch the debug Mac camera bridge."
  var body: some View {
    NavigationStack {
      VStack(spacing: 20) {
        if let data, let image = UIImage(data: data) {
          Image(uiImage: image).resizable().scaledToFit()
          Button("Capture room") { onCapture(data) }.buttonStyle(.borderedProminent).foregroundStyle(Color.dwellioOnAccent)
        } else {
          Image(systemName: "camera").font(.largeTitle)
          Text(status).multilineTextAlignment(.center)
        }
      }.padding().navigationTitle("Simulator camera").toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
      }.task {
        #if DEBUG
          guard let token = ProcessInfo.processInfo.environment["DWELLIO_MAC_CAMERA_TOKEN"],
            !token.isEmpty
          else { return }
          let session = URLSession(configuration: .ephemeral)
          while !Task.isCancelled {
            do {
              var req = URLRequest(url: URL(string: "http://127.0.0.1:8746/frame.jpg")!)
              req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
              req.timeoutInterval = 5
              let (d, r) = try await session.data(for: req)
              if (r as? HTTPURLResponse)?.statusCode == 200 && d.count < 15 * 1024 * 1024 {
                data = d
              } else {
                status = "Waiting for the Mac camera bridge…"
              }
              try await Task.sleep(nanoseconds: 200_000_000)
            } catch {
              status = "Mac camera is unavailable. Choose a photo instead."
              try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
          }
        #endif
      }
    }
  }

}
struct RoomScanner: UIViewControllerRepresentable {
  static var supported: Bool { RoomCaptureSession.isSupported }
  var complete: (Result<(Double, Double, Double), Error>) -> Void
  func makeUIViewController(context: Context) -> UINavigationController {
    let controller = RoomScanController()
    controller.complete = complete
    return UINavigationController(rootViewController: controller)
  }
  func updateUIViewController(_ uiViewController: UINavigationController, context: Context) {}
}
final class RoomScanController: UIViewController, RoomCaptureViewDelegate {
  let capture = RoomCaptureView(frame: .zero)
  var complete: ((Result<(Double, Double, Double), Error>) -> Void)?
  private var estimate: (Double, Double, Double)?, finished = false
  override func viewDidLoad() {
    super.viewDidLoad()
    view = capture
    capture.delegate = self
    title = "Scan your room"
    navigationItem.leftBarButtonItem = UIBarButtonItem(
      barButtonSystemItem: .cancel, target: self, action: #selector(cancel))
    navigationItem.rightBarButtonItem = UIBarButtonItem(
      title: "Finish scan", style: .done, target: self, action: #selector(finish))
    capture.captureSession.run(configuration: RoomCaptureSession.Configuration())
  }
  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    capture.captureSession.stop()
  }
  func close(_ result: Result<(Double, Double, Double), Error>) {
    guard !finished else { return }
    finished = true
    capture.captureSession.stop()
    complete?(result)
  }
  @objc func cancel() {
    close(.failure(DwellioError.invalid("Scan cancelled. Your measurements are unchanged.")))
  }
  @objc func finish() {
    capture.captureSession.stop()
    navigationItem.rightBarButtonItem?.isEnabled = false
  }
  func captureView(shouldPresent roomDataForProcessing: CapturedRoomData, error: Error?) -> Bool {
    if let error {
      close(.failure(error))
      return false
    }
    return true
  }
  func captureView(didPresent processedResult: CapturedRoom, error: Error?) {
    if let error {
      close(.failure(error))
      return
    }
    let walls = processedResult.walls
    guard let longest = walls.max(by: { $0.dimensions.x < $1.dimensions.x }), !walls.isEmpty else {
      close(
        .failure(
          DwellioError.invalid(
            "The room size could not be estimated. Enter measured dimensions instead.")))
      return
    }
    let column = longest.transform.columns.0
    let axis = simd_normalize(SIMD2<Float>(column.x, column.z))
    let perpendicular = SIMD2<Float>(-axis.y, axis.x)
    var xs = [Float]()
    var zs = [Float]()
    for wall in walls {
      let c = wall.transform.columns.3
      let a = wall.transform.columns.0
      let center = SIMD2<Float>(c.x, c.z)
      let direction = SIMD2<Float>(a.x, a.z)
      for sign: Float in [-1, 1] {
        let endpoint = center + direction * (wall.dimensions.x / 2) * sign
        xs.append(simd_dot(endpoint, axis))
        zs.append(simd_dot(endpoint, perpendicular))
      }
    }
    let w = Double((xs.max()! - xs.min()!) * 1000)
    let l = Double((zs.max()! - zs.min()!) * 1000)
    let h = Double((walls.map { $0.dimensions.y }.max() ?? 0) * 1000)
    guard [w, l, h].allSatisfy({ $0.isFinite && $0 >= 100 && $0 <= 100000 }) else {
      close(
        .failure(DwellioError.invalid("The scan is incomplete. Enter measured dimensions instead."))
      )
      return
    }
    estimate = (w, l, h)
    navigationItem.rightBarButtonItem = UIBarButtonItem(
      title: "Review sizes", style: .done, target: self, action: #selector(review))
  }
  @objc func review() {
    let alert = UIAlertController(
      title: "Review the scan estimate",
      message:
        "Dwellio imports a bounding rectangle. Irregular walls, doors and clearances need manual correction. Check dimensions with a tape before relying on fit checks.",
      preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: "Keep reviewing", style: .cancel))
    alert.addAction(
      UIAlertAction(title: "Import estimate", style: .default) { [weak self] _ in
        if let estimate = self?.estimate { self?.close(.success(estimate)) }
      })
    present(alert, animated: true)
  }
}
