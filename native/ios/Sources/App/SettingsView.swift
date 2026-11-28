import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
  @EnvironmentObject var store: AppStore
  @State private var importing = false
  @State private var service = false
  @State private var deleting: Project?
  @State private var exportFile: ShareFile?
  var body: some View {
    List {
      Section { AccountEntry() }
      Section {
        Text("Your rooms, on your device.").font(.title2.weight(.semibold))
        Text(
          "Photos, AR layouts, conversations and history are saved in this app's private storage. Export a backup before uninstalling or changing phones."
        ).foregroundStyle(.secondary)
      }
      Section("Preferences") {
        Picker(
          "Appearance",
          selection: Binding(
            get: { store.state.theme },
            set: { theme in
              store.perform {
                var s = store.state
                s.theme = theme
                try store.set(s)
              }
            })
        ) {
          Text("System").tag("system")
          Text("Light").tag("light")
          Text("Dark").tag("dark")
        }
        Picker(
          "Default region",
          selection: Binding(
            get: { store.state.country },
            set: { country in
              store.perform {
                var s = store.state
                s.country = country
                try store.set(s)
              }
            })
        ) {
          Text("India").tag("IN")
          Text("US").tag("US")
        }
      }
      Section {
        Button("Import a project backup") { importing = true }
        Button {
          service = true
        } label: {
          HStack {
            VStack(alignment: .leading) {
              Text("Optional AI processor")
              Text(
                store.state.service.enabled
                  ? "Enabled for previews and conversation on request"
                  : "Off · local editing works without it"
              ).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.caption)
          }
        }
      }
      if store.state.pendingJob != nil {
        Section("AI preview pending") {
          Text("Resume checks the same request to avoid duplicate generation charges.")
          Button("Resume preview") { store.resumePreview() }
          Button("Forget request", role: .destructive) {
            store.perform { try store.forgetPreview() }
          }
        }
      }
      if store.state.projects.contains(where: { $0.archived }) {
        Section("Archived rooms") {
          ForEach(store.state.projects.filter(\.archived)) { p in
            HStack {
              NavigationLink(p.current.spec.name, value: p.id)
              Button("Restore") {
                store.perform {
                  var next = p
                  next.archived = false
                  try store.update(next)
                }
              }.buttonStyle(.borderless)
            }
          }
        }
      }
      if !store.state.projects.isEmpty {
        Section("Manage local storage") {
          ForEach(store.state.projects) { p in
            HStack {
              VStack(alignment: .leading) {
                Text(p.current.spec.name)
                Text("\(p.versions.count) saved versions").font(.caption).foregroundStyle(
                  .secondary)
              }
              Spacer()
              Button {
                store.perform { exportFile = ShareFile(url: try store.repo!.export(p)) }
              } label: {
                Image(systemName: "square.and.arrow.up").frame(minWidth: 44, minHeight: 44)
              }.buttonStyle(.borderless).accessibilityLabel("Export \(p.current.spec.name)")
              Button(role: .destructive) {
                deleting = p
              } label: {
                Image(systemName: "trash").frame(minWidth: 44, minHeight: 44)
              }.buttonStyle(.borderless).accessibilityLabel("Delete \(p.current.spec.name)")
            }
          }
        }
      }
      Section {
        Text(
          "Dwellio 0.8.0 · Native SwiftUI\nOptional accounts save your address. Room projects stay on this device; no project sync. Optional AI and shopping requests use the network only when requested."
        ).font(.caption).foregroundStyle(.secondary)
      }
    }.navigationTitle("Settings").navigationDestination(for: String.self) {
      EditorView(projectID: $0)
    }
    .sheet(isPresented: $service) { ServiceForm() }.sheet(item: $exportFile) {
      ShareSheet(url: $0.url)
    }
    .alert(
      "Delete this room?",
      isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })
    ) {
      Button("Cancel", role: .cancel) { deleting = nil }
      Button("Delete permanently", role: .destructive) {
        if let p = deleting {
          store.perform {
            try store.delete(p)
            deleting = nil
          }
        }
      }
    } message: {
      Text(
        "This removes every version and photos used only by this room. Export a backup first if you want to keep it."
      )
    }
    .fileImporter(isPresented: $importing, allowedContentTypes: [.data, .json]) { result in
      store.perform {
        let url = try result.get()
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? Int.max
        try check(size <= 36 * 1024 * 1024, "Choose a backup smaller than 36 MB.")
        let p = try store.repo!.importProject(Data(contentsOf: url))
        var next = store.state
        next.projects.insert(p, at: 0)
        try store.set(next)
        store.message = "Room imported to this device."
      }
    }
  }
}
struct ServiceForm: View {
  @EnvironmentObject var store: AppStore
  @Environment(\.dismiss) var dismiss
  @State private var url = ""
  @State private var code = ""
  @State private var enabled = false
  @State private var status = ""
  @State private var checking = false
  var body: some View {
    NavigationStack {
      Form {
        Section {
          Text(
            "Keep editing locally, or connect your personal processor for AI images and live conversation. Projects are never stored as a remote library."
          )
        }
        Section("Connection") {
          TextField("HTTPS service URL", text: $url).textContentType(.URL).keyboardType(.URL)
            .textInputAutocapitalization(.never).autocorrectionDisabled()
          SecureField("Service access code", text: $code).textInputAutocapitalization(.never)
            .autocorrectionDisabled()
          Text("Use the processor's access code. Keep the OpenAI API key on the server.").font(
            .caption
          ).foregroundStyle(.secondary)
          Toggle("Enable online AI", isOn: $enabled)
          Button(checking ? "Checking…" : "Check connection") {
            Task {
              checking = true
              defer { checking = false }
              do {
                status = try await DesignService(
                  ServiceSettings(url: url, token: code, enabled: true).validated()
                ).checkConnection()
              } catch { status = error.localizedDescription }
            }
          }.disabled(checking)
        }
        if !status.isEmpty { Section { Text(status) } }
      }.navigationTitle("AI processor").navigationBarTitleDisplayMode(.inline).toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save") {
            do {
              try store.configure(ServiceSettings(url: url, token: code, enabled: enabled))
              dismiss()
            } catch { status = error.localizedDescription }
          }
        }
      }.onAppear {
        url = store.state.service.url
        code = store.state.service.token
        enabled = store.state.service.enabled
      }
    }
  }
}
