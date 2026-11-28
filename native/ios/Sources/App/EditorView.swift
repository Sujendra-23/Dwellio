import AVFoundation
import Speech
import SwiftUI

struct EditorView: View {
  @EnvironmentObject var store: AppStore
  @Environment(\.dismiss) var dismiss
  var projectID: String
  @State private var mode = "3D"
  @State private var originalPhoto = false
  @State private var selected: String?
  @State private var brief = false
  @State private var catalog = false
  @State private var history = false
  @State private var fitDetails = false
  @State private var existing = false
  @State private var ai = false
  @State private var voice = false
  @State private var arCamera = false
  @State private var liveConversation = false
  @State private var replacing: String?
  @State private var editing: SceneItem?
  @State private var shopping: Product?
  @State private var exportFile: ShareFile?
  var project: Project? { store.project(projectID) }
  private var spatialVoiceButtons: some View {
    Group {
      Button {
        arCamera = true
      } label: {
        Label("Live camera", systemImage: "arkit")
      }.buttonStyle(.bordered).accessibilityIdentifier("arCamera")
      Button {
        liveConversation = true
      } label: {
        Label("Live conversation", systemImage: "waveform")
      }.buttonStyle(.bordered).accessibilityIdentifier("liveConversation")
    }
  }
  var body: some View {
    Group {
      if let p = project {
        let v = p.current
        ScrollView {
          VStack(alignment: .leading, spacing: 16) {
            Picker("Room view", selection: $mode) {
              Text("Photo").tag("Photo")
              Text("Plan").tag("Plan")
              Text("3D").tag("3D")
            }.pickerStyle(.segmented)
            if mode == "Photo" && v.image != nil && v.spec.photo != nil {
              Toggle("Show original photo", isOn: $originalPhoto)
            }
            Group {
              if mode == "Photo" {
                if let name = originalPhoto ? v.spec.photo : v.image ?? v.spec.photo {
                  GeometryReader { geo in
                    ZStack {
                      LocalPhoto(repo: store.repo, name: name).frame(
                        width: geo.size.width, height: geo.size.height)
                      ForEach(v.items.filter(\.tagged)) { i in
                        Button {
                          tap(i)
                        } label: {
                          Text("● \(i.name)").font(.caption).padding(6).background(
                            .regularMaterial, in: Capsule())
                        }.position(
                          x: geo.size.width * min(0.85, i.hotspotX),
                          y: geo.size.height * min(0.9, i.hotspotY))
                      }
                    }
                  }
                } else {
                  VStack(spacing: 12) {
                    Image(systemName: "camera").font(.largeTitle)
                    Text("Add a room photo in your brief.")
                    Button("Edit room brief") { brief = true }
                  }.frame(maxWidth: .infinity)
                }
              } else if mode == "Plan" {
                PlanView(spec: v.spec, items: v.items, selected: selected, onTap: tap) { i in
                  store.perform {
                    try store.change(p.id, "Moved \(i.name)") {
                      $0.items = $0.items.map { $0.id == i.id ? i : $0 }
                    }
                  }
                }
              } else {
                Room3D(spec: v.spec, items: v.items, selected: selected, onTap: tap)
              }
            }.frame(height: 340).background(
              Color(uiColor: .secondarySystemGroupedBackground),
              in: RoundedRectangle(cornerRadius: 16))
            Text(
              mode == "3D"
                ? "Drag to orbit · pinch to zoom · tap a piece to shop"
                : mode == "Plan"
                  ? "Drag pieces to move · 5 cm snap · tap to shop"
                  : v.image != nil
                    ? (v.imageKind == "ar"
                      ? "AR camera capture · check real clearances"
                      : "AI visualization · check dimensions in Plan")
                    : "Original photo · add product tags from the furniture list"
            ).font(.caption).foregroundStyle(.secondary)
            HStack {
              Button {
                store.perform {
                  var next = p
                  next.cursor -= 1
                  try store.update(next)
                }
              } label: {
                Image(systemName: "arrow.uturn.backward").frame(minWidth: 44, minHeight: 44)
              }.disabled(p.cursor == 0).accessibilityLabel("Undo")
              Button {
                store.perform {
                  var next = p
                  next.cursor += 1
                  try store.update(next)
                }
              } label: {
                Image(systemName: "arrow.uturn.forward").frame(minWidth: 44, minHeight: 44)
              }.disabled(p.cursor == p.path.count - 1).accessibilityLabel("Redo")
              Spacer()
              Button(fit(v.spec, v.items).label) { fitDetails = true }
            }
            ViewThatFits(in: .horizontal) {
              actionButtons(p)
              VStack {
                Button("Add piece") {
                  replacing = nil
                  catalog = true
                }.buttonStyle(.borderedProminent).foregroundStyle(Color.dwellioOnAccent)
                Button("Suggest layout") { suggest(p) }.buttonStyle(.bordered)
              }
            }
            HStack {
              Button {
                ai = true
              } label: {
                Label("AI photo render", systemImage: "sparkles")
              }.buttonStyle(.bordered)
              Button {
                voice = true
              } label: {
                Label("Voice / text", systemImage: "mic")
              }.buttonStyle(.bordered)
            }
            ViewThatFits(in: .horizontal) {
              HStack { spatialVoiceButtons }
              VStack(alignment: .leading) { spatialVoiceButtons }
            }
            VStack(alignment: .leading, spacing: 6) {
              Text(
                "\(money(total(v.items,store.catalog,v.spec.country),v.spec.country)) / \(money(v.spec.budget,v.spec.country))"
              ).font(.title2.weight(.semibold))
              Text("Recorded item prices · shipping and unpriced pieces excluded").font(.caption)
                .foregroundStyle(.secondary)
              if total(v.items, store.catalog, v.spec.country) > v.spec.budget {
                Text("Over budget").foregroundStyle(.red)
              }
            }
            Button("Add existing furniture or an obstacle") { existing = true }.frame(minHeight: 44)
            if v.items.isEmpty {
              Text("Your room is ready. Add pieces or suggest a layout to begin.").foregroundStyle(
                .secondary)
            }
            ForEach(v.items) { i in
              HStack {
                Button {
                  tap(i)
                } label: {
                  HStack {
                    Image(systemName: i.productId == nil ? "shippingbox" : "chair.lounge").frame(
                      width: 30)
                    VStack(alignment: .leading, spacing: 5) {
                      Text(i.name).foregroundStyle(.primary)
                      Text(
                        "\(Int(i.width/10)) × \(Int(i.depth/10)) × \(Int(i.height/10)) cm\(i.locked ? " · fixed":"")\(!i.dimensionsVerified ? " · unverified":"")"
                      ).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                  }
                }.buttonStyle(.plain)
                Button {
                  selected = i.id
                  editing = i
                } label: {
                  Image(systemName: "slider.horizontal.3").frame(width: 44, height: 44)
                }.accessibilityLabel("Edit \(i.name)")
              }.padding(12).background(
                Color(uiColor: .secondarySystemGroupedBackground),
                in: RoundedRectangle(cornerRadius: 14))
            }
          }.padding(20).frame(maxWidth: 1000)
        }.background(Color(uiColor: .systemGroupedBackground)).navigationTitle(v.spec.name)
          .navigationBarTitleDisplayMode(.inline).toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
              Button {
                history = true
              } label: {
                Image(systemName: "clock.arrow.circlepath")
              }.accessibilityLabel("Version history")
              Menu {
                Button("Edit room brief") { brief = true }
                Button("Export project backup") {
                  store.perform { exportFile = ShareFile(url: try store.repo!.export(p)) }
                }
                Button("Duplicate current design") {
                  store.perform {
                    try store.duplicate(p)
                    store.message = "Room duplicated."
                  }
                }
                Button("Archive room") {
                  store.perform {
                    var next = p
                    next.archived = true
                    try store.update(next)
                    dismiss()
                  }
                }
              } label: {
                Image(systemName: "ellipsis.circle")
              }.accessibilityLabel("Room actions")
            }
          }
          .fullScreenCover(isPresented: $arCamera) {
            ARPlacementView(project: p, catalog: store.catalog)
          }
          .fullScreenCover(isPresented: $liveConversation) {
            LiveConversationView(store: store, projectID: p.id)
          }
          .sheet(isPresented: $brief) {
            RoomForm(initial: v.spec) { spec in
              store.perform {
                try store.change(p.id, "Updated room brief") { $0.spec = spec }
                brief = false
              }
            }
          }
          .sheet(isPresented: $catalog) {
            NavigationStack {
              CatalogView(country: v.spec.country, selecting: true) { product in
                store.perform {
                  try store.change(
                    p.id, replacing == nil ? "Added \(product.name)" : "Replaced furniture"
                  ) { version in
                    try check(
                      version.items.count < 100 || replacing != nil,
                      "A room can contain up to 100 items.")
                    if let replacing {
                      version.items = version.items.map {
                        $0.id == replacing ? $0.replacing(product) : $0
                      }
                    } else {
                      version.items.append(SceneItem(product))
                    }
                  }
                  catalog = false
                }
              }.toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { catalog = false } }
              }
            }
          }
          .sheet(isPresented: $history) {
            NavigationStack {
              List(p.versions.reversed()) { version in
                Button {
                  store.perform {
                    try store.update(p.restoring(version.id))
                    history = false
                  }
                } label: {
                  HStack {
                    VStack(alignment: .leading) {
                      Text(version.label)
                      Text(version.createdAt.prefix(16).replacingOccurrences(of: "T", with: " "))
                        .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if version.id == v.id { Image(systemName: "checkmark") }
                  }
                }
              }.navigationTitle("Version history").toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { history = false } }
              }
            }
          }
          .sheet(isPresented: $fitDetails) {
            let report = fit(v.spec, v.items)
            NavigationStack {
              List {
                Section(report.label) {
                  ForEach(report.conflicts + report.unverified, id: \.self) { Text($0) }
                }
                Section {
                  Text(
                    "Fit uses rectangular footprints and your measurements. Check doors, walkways, outlets and real product dimensions before buying."
                  )
                }
              }.navigationTitle("Check the fit").toolbar {
                ToolbarItem(placement: .confirmationAction) {
                  Button("Done") { fitDetails = false }
                }
              }
            }
          }
          .sheet(isPresented: $existing) {
            ExistingForm(country: v.spec.country) { item in
              store.perform {
                try store.change(p.id, "Added existing furniture") {
                  try check($0.items.count < 100, "A room can contain up to 100 items.")
                  $0.items.append(item)
                }
                existing = false
              }
            }
          }
          .sheet(item: $editing) { item in
            ItemForm(item: item) { next in
              store.perform {
                try store.change(p.id, "Edited \(item.name)") {
                  $0.items = $0.items.map { $0.id == item.id ? next : $0 }
                }
                editing = nil
              }
            } onDelete: {
              store.perform {
                try store.change(p.id, "Removed \(item.name)") {
                  $0.items.removeAll { $0.id == item.id }
                }
                editing = nil
              }
            } onReplace: {
              replacing = item.id
              editing = nil
              DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { catalog = true }
            }
          }
          .sheet(item: $shopping) { product in
            NavigationStack { ShoppingView(product: product, postal: v.spec.postal) }
          }
          .sheet(item: $exportFile) { ShareSheet(url: $0.url) }
          .sheet(isPresented: $voice) { VoiceView(projectID: p.id) }
          .alert("Create an AI preview?", isPresented: $ai) {
            Button("Cancel", role: .cancel) {}
            Button("Create preview") { store.perform { try store.preview(p) } }
          } message: {
            Text(
              "Your room photo, brief and layout will be sent to your configured AI processor and OpenAI. The processor holds the result temporarily; the finished version is saved on this device. Product likeness and measurements may differ. Provider processing may have a cost."
            )
          }
      } else {
        Text("This room is no longer on this device.")
      }
    }
  }
  @ViewBuilder func actionButtons(_ p: Project) -> some View {
    HStack {
      Button {
        replacing = nil
        catalog = true
      } label: {
        Label("Add piece", systemImage: "plus").frame(maxWidth: .infinity)
      }.buttonStyle(.borderedProminent).foregroundStyle(Color.dwellioOnAccent)
      Button("Suggest layout") { suggest(p) }.buttonStyle(.bordered)
    }
  }
  func suggest(_ p: Project) {
    store.perform {
      let items = plan(p.current.spec, p.current.items, store.catalog)
      try store.change(p.id, "Suggested layout") { $0.items = items }
      mode = "3D"
    }
  }
  func tap(_ item: SceneItem) {
    selected = item.id
    if let product = store.catalog.first(where: { $0.id == item.productId }) {
      shopping = product
    } else {
      editing = item
    }
  }
}

struct ExistingForm: View {
  @Environment(\.dismiss) var dismiss
  var country: String, onSave: (SceneItem) -> Void
  @State private var name = "Existing sofa"
  @State private var category = "sofa"
  @State private var width = 180.0
  @State private var depth = 80.0
  @State private var height = 75.0
  @State private var error: String?
  var body: some View {
    NavigationStack {
      Form {
        TextField("Name", text: $name)
        Picker("Type", selection: $category) {
          ForEach(
            ["sofa", "chair", "table", "bed", "shelf", "desk", "rug", "lamp", "obstacle"],
            id: \.self
          ) { Text($0) }
        }
        NumberRow(label: "Width (cm)", value: $width)
        NumberRow(label: "Depth (cm)", value: $depth)
        NumberRow(label: "Height (cm)", value: $height)
        Text("Fixed in suggested layouts. Unpriced in the budget.").font(.caption)
        if let error { Text(error).foregroundStyle(.red) }
      }.navigationTitle("Keep what's there").toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button("Add") {
            do {
              var i = SceneItem(
                name: name, category: category, country: country, width: width * 10,
                depth: depth * 10, height: height * 10)
              i.locked = true
              try check(!name.trimmingCharacters(in: .whitespaces).isEmpty, "Enter a name.")
              try i.validate()
              onSave(i)
            } catch { self.error = error.localizedDescription }
          }
        }
      }
    }
  }
}
struct ItemForm: View {
  @Environment(\.dismiss) var dismiss
  @State var item: SceneItem
  var onSave: (SceneItem) -> Void, onDelete: () -> Void, onReplace: () -> Void
  @State private var error: String?
  func cm(_ kp: WritableKeyPath<SceneItem, Double>) -> Binding<Double> {
    Binding(get: { item[keyPath: kp] / 10 }, set: { item[keyPath: kp] = $0 * 10 })
  }
  var body: some View {
    NavigationStack {
      Form {
        Section("Position") {
          NumberRow(label: "Plan x (cm)", value: cm(\.x))
          NumberRow(label: "Plan y (cm)", value: cm(\.z))
          Button("Rotate · \(Int(item.rotation))°") {
            item.rotation = (item.rotation + 90).truncatingRemainder(dividingBy: 360)
          }
          Toggle("Keep fixed in layout suggestions", isOn: $item.locked)
        }
        Section("Photo tag") {
          Toggle("Show product tag on photo", isOn: $item.tagged)
          if item.tagged {
            Text("Horizontal position")
            Slider(value: $item.hotspotX, in: 0...0.85)
            Text("Vertical position")
            Slider(value: $item.hotspotY, in: 0...0.9)
          }
        }
        Section {
          Button("Replace with a catalog piece", action: onReplace)
          Button("Remove piece", role: .destructive, action: onDelete)
        }
        if let error { Text(error).foregroundStyle(.red) }
      }.navigationTitle(item.name).navigationBarTitleDisplayMode(.inline).toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save change") {
            do {
              try item.validate()
              onSave(item)
            } catch { self.error = error.localizedDescription }
          }
        }
      }
    }
  }
}

@MainActor final class SpeechInput: ObservableObject {
  @Published var text = ""
  @Published var status = ""
  @Published var listening = false
  private let engine = AVAudioEngine(), synth = AVSpeechSynthesizer()
  private var task: SFSpeechRecognitionTask?, request: SFSpeechAudioBufferRecognitionRequest?
  private var tapped = false
  func start() {
    SFSpeechRecognizer.requestAuthorization { auth in
      DispatchQueue.main.async {
        guard auth == .authorized else {
          self.status = "Speech permission is unavailable. Type a command instead."
          return
        }
        AVAudioSession.sharedInstance().requestRecordPermission { ok in
          DispatchQueue.main.async {
            if ok {
              self.begin()
            } else {
              self.status = "Microphone permission is unavailable. Type a command instead."
            }
          }
        }
      }
    }
  }
  private func begin() {
    stop()
    do {
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(.record, mode: .measurement, options: .duckOthers)
      try session.setActive(true, options: .notifyOthersOnDeactivation)
      guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US")),
        recognizer.isAvailable
      else { throw DwellioError.invalid("Speech recognition is unavailable. Type your command.") }
      let req = SFSpeechAudioBufferRecognitionRequest()
      req.shouldReportPartialResults = true
      request = req
      let input = engine.inputNode
      input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) {
        buffer, _ in req.append(buffer)
      }
      tapped = true
      engine.prepare()
      try engine.start()
      listening = true
      task = recognizer.recognitionTask(with: req) { result, error in
        DispatchQueue.main.async {
          if let result { self.text = result.bestTranscription.formattedString }
          if error != nil || result?.isFinal == true { self.stop() }
        }
      }
    } catch {
      status = error.localizedDescription
      stop()
    }
  }
  func stop() {
    engine.stop()
    if tapped {
      engine.inputNode.removeTap(onBus: 0)
      tapped = false
    }
    request?.endAudio()
    task?.cancel()
    task = nil
    request = nil
    listening = false
    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
  }
  func speak(_ s: String) {
    stop()
    try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
    synth.speak(AVSpeechUtterance(string: s))
  }
}
struct VoiceView: View {
  @EnvironmentObject var store: AppStore
  @Environment(\.dismiss) var dismiss
  var projectID: String
  @StateObject private var speech = SpeechInput()
  var body: some View {
    NavigationStack {
      Form {
        Section {
          Text(
            "Review the words before running a command. The device's speech service may process audio online."
          )
          TextField("Command", text: $speech.text, axis: .vertical).lineLimit(2...5)
          Button(speech.listening ? "Stop listening" : "Speak") {
            if speech.listening { speech.stop() } else { speech.start() }
          }
        }
        Section("Examples") {
          Text("suggest layout\nset budget 30000\nstyle Japandi\nundo\nredo\ncheck fit")
        }
        if !speech.status.isEmpty { Section { Text(speech.status) } }
      }.navigationTitle("Voice or text").toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) { Button("Run command") { run() } }
      }.onDisappear { speech.stop() }
    }
  }
  func run() {
    speech.stop()
    guard let p = store.project(projectID) else { return }
    let command = speech.text.lowercased().trimmingCharacters(
      in: .whitespacesAndNewlines.union(.punctuationCharacters))
    do {
      if command == "undo" {
        try check(p.cursor > 0, "No earlier version.")
        var next = p
        next.cursor -= 1
        try store.update(next)
      } else if command == "redo" {
        try check(p.cursor < p.path.count - 1, "No later version.")
        var next = p
        next.cursor += 1
        try store.update(next)
      } else if ["suggest layout", "create layout", "redesign room"].contains(command) {
        let items = plan(p.current.spec, p.current.items, store.catalog)
        try store.change(p.id, "Voice: suggested layout") { $0.items = items }
      } else if ["fit", "check fit"].contains(command) {
        let r = fit(p.current.spec, p.current.items)
        speech.status = (r.conflicts + r.unverified).joined(separator: "\n")
        if speech.status.isEmpty { speech.status = r.label }
        speech.speak(speech.status)
        return
      } else if let style = designStyles.first(where: {
        command == "style \($0.lowercased())" || command == "change style to \($0.lowercased())"
      }) {
        try store.change(p.id, "Voice: \(style)") { $0.spec.style = style }
      } else if let match = command.range(
        of: "^(set )?budget (to )?([0-9]+(\\.[0-9]+)?)$", options: .regularExpression),
        let number = String(command[match]).range(
          of: "[0-9]+(\\.[0-9]+)?", options: .regularExpression),
        let amount = Double(String(String(command[match])[number]))
      {
        var spec = p.current.spec
        spec.budget = amount
        try spec.validate()
        try store.change(p.id, "Voice: budget") { $0.spec = spec }
      } else {
        speech.status = "That command isn't supported. Try one of the examples."
        return
      }
      dismiss()
    } catch { speech.status = error.localizedDescription }
  }
}
struct ShareFile: Identifiable {
  let id = UUID()
  var url: URL
}
struct ShareSheet: UIViewControllerRepresentable {
  var url: URL
  func makeUIViewController(context: Context) -> UIActivityViewController {
    UIActivityViewController(activityItems: [url], applicationActivities: nil)
  }
  func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
