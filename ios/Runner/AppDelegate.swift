import Flutter
import UIKit
import RoomPlan
import ARKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    if var support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
      do {
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try support.setResourceValues(values)
      } catch { NSLog("Dwellio could not apply its local-backup exclusion") }
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "DwellioEnvironment")!
    let channel = FlutterMethodChannel(
      name: "dwellio/environment", binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "isSimulator":
        #if targetEnvironment(simulator)
        result(true)
        #else
        result(false)
        #endif
      case "isLocalStorageExcludedFromBackup":
        if let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first,
           let values = try? support.resourceValues(forKeys: [.isExcludedFromBackupKey]) {
          result(values.isExcludedFromBackup == true)
        } else { result(false) }
      case "scanRoom":
        if #available(iOS 16.0, *), RoomCaptureSession.isSupported {
          guard let root = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene }).flatMap({ $0.windows })
            .first(where: { $0.isKeyWindow })?.rootViewController else {
            result(FlutterError(code: "unavailable", message: "The room scanner could not open.", details: nil))
            return
          }
          let scanner = DwellioRoomScanner()
          scanner.complete = result
          let nav = UINavigationController(rootViewController: scanner)
          nav.modalPresentationStyle = .fullScreen
          var presenter = root
          while let next = presenter.presentedViewController { presenter = next }
          presenter.present(nav, animated: true)
        } else {
          result(FlutterError(code: "unsupported", message: "Room scanning needs a supported LiDAR iPhone or iPad. Enter measured dimensions instead.", details: nil))
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}

@available(iOS 16.0, *)
final class DwellioRoomScanner: UIViewController, RoomCaptureViewDelegate {
  private var capture: RoomCaptureView!
  private var estimate: [String: Double]?
  var complete: FlutterResult?
  override func viewDidLoad() {
    super.viewDidLoad()
    title = "Scan room"
    capture = RoomCaptureView(frame: view.bounds)
    capture.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    capture.delegate = self
    view.addSubview(capture)
    navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel, target: self, action: #selector(cancel))
    navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Finish scan", style: .done, target: self, action: #selector(finish))
  }
  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    capture.captureSession.run(configuration: RoomCaptureSession.Configuration())
  }
  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    capture.captureSession.stop()
  }
  @objc private func cancel() { close(nil) }
  @objc private func finish() {
    navigationItem.rightBarButtonItem?.isEnabled = false
    capture.captureSession.stop()
  }
  private func close(_ value: Any?) {
    let callback = complete
    complete = nil
    dismiss(animated: true) { callback?(value) }
  }
  func captureView(shouldPresent roomDataForProcessing: CapturedRoomData, error: Error?) -> Bool {
    if error != nil {
      close(FlutterError(code: "scan_failed", message: "The scan could not be processed. Use manual measurements.", details: nil))
      return false
    }
    return true
  }
  func captureView(didPresent room: CapturedRoom, error: Error?) {
    guard error == nil, let reference = room.walls.max(by: { $0.dimensions.x < $1.dimensions.x }), room.walls.count >= 3 else {
      close(FlutterError(code: "scan_incomplete", message: "Scan at least three complete walls, or enter manual measurements.", details: nil))
      return
    }
    // Orient the bounding rectangle to the longest detected wall. This does not
    // pretend an irregular room is rectangular or that the estimate is verified.
    let axis = simd_normalize(SIMD2<Float>(reference.transform.columns.0.x, reference.transform.columns.0.z))
    let perpendicular = SIMD2<Float>(-axis.y, axis.x)
    var xs: [Float] = [], zs: [Float] = []
    for wall in room.walls {
      let center = SIMD2<Float>(wall.transform.columns.3.x, wall.transform.columns.3.z)
      let half = SIMD2<Float>(wall.transform.columns.0.x, wall.transform.columns.0.z) * wall.dimensions.x / 2
      for endpoint in [center - half, center + half] {
        xs.append(simd_dot(endpoint, axis)); zs.append(simd_dot(endpoint, perpendicular))
      }
    }
    let width = Double((xs.max()! - xs.min()!) * 1000)
    let length = Double((zs.max()! - zs.min()!) * 1000)
    let height = Double((room.walls.map({ $0.dimensions.y }).max() ?? 0) * 1000)
    guard [width,length,height].allSatisfy({ $0.isFinite && $0 >= 100 && $0 <= 100000 }) else {
      close(FlutterError(code: "scan_incomplete", message: "The room size could not be estimated. Enter measured dimensions instead.", details: nil)); return
    }
    estimate = ["width":width,"length":length,"height":height]
    navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Review sizes", style: .done, target: self, action: #selector(useEstimate))
  }
  @objc private func useEstimate() {
    let alert = UIAlertController(title: "Review the scan estimate", message: "Dwellio imports a bounding rectangle. Irregular walls, door positions and clearances need manual correction. Check all dimensions with a tape before relying on fit checks.", preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: "Keep reviewing", style: .cancel))
    alert.addAction(UIAlertAction(title: "Import estimate", style: .default) { [weak self] _ in self?.close(self?.estimate) })
    present(alert, animated: true)
  }
}
