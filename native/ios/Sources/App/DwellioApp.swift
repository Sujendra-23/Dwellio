import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

@main struct DwellioApp: App {
  @StateObject private var store = AppStore()
  @StateObject private var account = AccountStore()
  @Environment(\.scenePhase) private var phase
  var body: some Scene {
    WindowGroup {
      appContent.environmentObject(store).environmentObject(account).onChange(of: phase) {
        if $0 == .active { account.refresh() }
      }.tint(.dwellio).preferredColorScheme(
        store.state.theme == "dark" ? .dark : store.state.theme == "light" ? .light : nil)
    }
  }
  @ViewBuilder private var appContent: some View {
    #if DEBUG
      if let feature = ProcessInfo.processInfo.environment["DWELLIO_UI_PREVIEW"],
        ["ar", "live", "account", "room", "catalog"].contains(feature)
      {
        if feature == "ar" {
          ARPlacementView(
            project: try! Project.create(sampleSpec, items: sampleItems), catalog: store.catalog)
        } else if feature == "catalog" {
          NavigationStack { CatalogView(country: store.state.country) }
        } else if feature == "room" {
          RoomForm(initial: RoomSpec()) { _ in }
        } else if feature == "account" {
          AccountView(initialMode: "Create account")
        } else {
          LiveConversationView(store: store, projectID: "debug-preview")
        }
      } else {
        RootView()
      }
    #else
      RootView()
    #endif
  }

}
struct RootView: View {
  @EnvironmentObject var store: AppStore
  var body: some View {
    TabView {
      NavigationStack { RoomsView() }.tabItem { Label("Rooms", systemImage: "house") }
      NavigationStack { CatalogView(country: store.state.country) }.tabItem {
        Label("Discover", systemImage: "chair.lounge")
      }
      NavigationStack { SettingsView() }.tabItem { Label("Settings", systemImage: "gearshape") }
    }.alert(
      "Dwellio",
      isPresented: Binding(get: { store.message != nil }, set: { if !$0 { store.message = nil } })
    ) {
      Button("OK") { store.message = nil }
    } message: {
      Text(store.message ?? "")
    }
  }
}
struct RoomsView: View {
  @EnvironmentObject var store: AppStore
  @EnvironmentObject var account: AccountStore
  @State private var accountOpen = false
  @Environment(\.horizontalSizeClass) var sizeClass
  @State private var liveDraft: Project?
  @State private var creating = false
  @State private var importing = false
  @State private var destination: String?
  let columns = [GridItem(.adaptive(minimum: 300), spacing: 16)]
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 24) {
        VStack(alignment: .leading, spacing: 8) {
          Text("See furniture in your room").font(.largeTitle.weight(.semibold))
          Text("Start with your camera. No account needed.").foregroundStyle(.secondary)
        }
        StartRoomPanel(compact: store.state.projects.contains { !$0.archived }, onLive: startCamera)
        VStack(spacing: 0) {
          Button {
            creating = true
          } label: {
            HomeActionRow(
              title: "Enter room size", detail: "Already measured? Start with three sizes.",
              symbol: "ruler")
          }.buttonStyle(.plain).accessibilityLabel("Enter room size")
          if store.state.projects.filter({ !$0.archived }).isEmpty {
            Divider()
            Button(action: startSample) {
              HomeActionRow(
                title: "Try a sample room",
                detail: "Move furniture around before scanning your space.", symbol: "hand.tap")
            }.buttonStyle(.plain).accessibilityIdentifier("trySample")
          }
        }
        if !store.state.projects.filter({ !$0.archived }).isEmpty {
          VStack(alignment: .leading, spacing: 5) {
            Text("Your rooms").font(.title2.weight(.semibold))
            Label("Saved on this device", systemImage: "lock.iphone").font(.caption)
              .foregroundStyle(.secondary)
          }
          LazyVGrid(columns: columns, spacing: 16) {
            ForEach(store.state.projects.filter { !$0.archived }) { p in
              NavigationLink(value: p.id) {
                VStack(alignment: .leading, spacing: 0) {
                  Group {
                    if let photo = p.current.image ?? p.current.spec.photo {
                      LocalPhoto(repo: store.repo, name: photo)
                    } else {
                      Room3D(spec: p.current.spec, items: p.current.items).allowsHitTesting(false)
                    }
                  }.frame(height: 200).frame(maxWidth: .infinity).background(Color.dwellioPreview)
                  HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                      Text(p.current.spec.name).font(.title2.weight(.semibold))
                      Text("\(p.current.spec.type) · \(p.current.spec.style)").font(.subheadline)
                        .foregroundStyle(.secondary)
                      Text("\(p.current.items.count) pieces · \(p.versions.count) versions").font(
                        .caption
                      ).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.right").font(.body.weight(.semibold))
                      .foregroundStyle(.secondary)
                  }.padding(18)
                }.background(
                  Color(uiColor: .secondarySystemGroupedBackground),
                  in: RoundedRectangle(cornerRadius: 16)
                )
                .clipShape(RoundedRectangle(cornerRadius: 16)).contentShape(Rectangle())
              }.buttonStyle(.plain)
            }
          }
        }
      }.padding(20).frame(maxWidth: 1100)
    }.background(Color(uiColor: .systemGroupedBackground)).navigationTitle("Dwellio")
      .toolbar {
        ToolbarItem(placement: .primaryAction) {
          Button {
            accountOpen = true
          } label: {
            Image(systemName: "person.crop.circle")
          }.accessibilityLabel("Account (optional)")
        }
      }
      .toolbar {
        ToolbarItem(placement: .primaryAction) {
          Menu {
            Button("Import backup") { importing = true }
          } label: {
            Image(systemName: "ellipsis.circle")
          }.accessibilityLabel("Room options")
        }
      }
      .sheet(isPresented: $accountOpen) { AccountView() }
      .navigationBarTitleDisplayMode(.inline)
      .navigationDestination(for: String.self) { id in EditorView(projectID: id) }
      .fullScreenCover(item: $liveDraft) { p in
        ARPlacementView(project: p, catalog: store.catalog, isDraft: true) { saved in
          destination = saved.id
        }
      }
      .sheet(isPresented: $creating) {
        RoomForm(initial: defaultRoomSpec(store.state.country, account.profile)) { s in
          store.perform {
            let p = try store.create(s)
            destination = p.id
            creating = false
          }
        }
      }
      .navigationDestination(
        isPresented: Binding(get: { destination != nil }, set: { if !$0 { destination = nil } })
      ) { if let id = destination { EditorView(projectID: id) } }
      .fileImporter(isPresented: $importing, allowedContentTypes: [.data, .json]) { result in
        store.perform {
          let url = try result.get()
          let scoped = url.startAccessingSecurityScopedResource()
          defer { if scoped { url.stopAccessingSecurityScopedResource() } }
          let values = try url.resourceValues(forKeys: [.fileSizeKey])
          try check(
            (values.fileSize ?? Int.max) <= 36 * 1024 * 1024, "Choose a backup smaller than 36 MB.")
          let p = try store.repo!.importProject(Data(contentsOf: url))
          var next = store.state
          next.projects.insert(p, at: 0)
          try store.set(next)
          destination = p.id
        }
      }
  }
  private func startCamera() {
    store.perform {
      var spec = defaultRoomSpec(store.state.country, account.profile)
      spec.name = "My live room"
      spec.photo = nil
      liveDraft = try Project.create(spec)
    }
  }
  private func startSample() {
    store.perform {
      var spec = sampleSpec
      spec.name = "Sample room"
      spec.country = store.state.country
      spec.budget = spec.country == "IN" ? 50000 : 1500
      let items = sampleItems.map { item in
        var copy = item
        copy.id = uid()
        copy.country = spec.country
        return copy
      }
      let sample = try Project.create(spec, items: items)
      var next = store.state
      next.projects.insert(sample, at: 0)
      try store.set(next)
      destination = sample.id
    }
  }
}

private struct HomeActionRow: View {
  var title: String
  var detail: String
  var symbol: String
  var body: some View {
    HStack(spacing: 14) {
      Image(systemName: symbol).font(.title3).foregroundStyle(Color.dwellio).frame(width: 28)
      VStack(alignment: .leading, spacing: 4) {
        Text(title).font(.headline)
        Text(detail).font(.subheadline).foregroundStyle(.secondary)
      }.frame(maxWidth: .infinity, alignment: .leading)
      Image(systemName: "chevron.right").font(.body.weight(.semibold)).foregroundStyle(.secondary)
    }.padding(.vertical, 16).frame(minHeight: 52).contentShape(Rectangle())
  }
}

private struct StartRoomPanel: View {
  @Environment(\.horizontalSizeClass) private var sizeClass
  @Environment(\.dynamicTypeSize) private var textSize
  var compact = false
  var onLive: () -> Void
  var body: some View {
    Group {
      if compact || textSize.isAccessibilitySize {
        actions
      } else if sizeClass == .regular {
        HStack(spacing: 0) {
          preview
          actions
        }
      } else {
        VStack(spacing: 0) {
          preview
          actions
        }
      }
    }.background(
      Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16)
    )
    .clipShape(RoundedRectangle(cornerRadius: 16))
  }
  private var preview: some View {
    VStack(alignment: .leading, spacing: 0) {
      Room3D(spec: sampleSpec, items: sampleItems).frame(height: sizeClass == .regular ? 248 : 190)
      Text("Sample layout · drag to look around").font(.caption).foregroundStyle(.secondary)
        .padding(.horizontal, 18).padding(.vertical, 10)
    }.frame(maxWidth: .infinity).background(Color.dwellioPreview)
  }
  private var actions: some View {
    VStack(alignment: .leading, spacing: 12) {
      if !compact && !textSize.isAccessibilitySize {
        Text("Try it in your space").font(.title2.weight(.semibold))
      }
      if !compact {
        Text("Scan your room, then place furniture live.").foregroundStyle(.secondary)
      }
      Button(action: onLive) {
        HStack(spacing: 12) {
          Image(systemName: "arkit")
          Text("Live camera").frame(maxWidth: .infinity, alignment: .leading)
          Image(systemName: "arrow.right")
        }.frame(minHeight: 36)
      }.buttonStyle(.borderedProminent).controlSize(.large).foregroundStyle(Color.dwellioOnAccent)
        .buttonBorderShape(.roundedRectangle(radius: 12)).accessibilityIdentifier("liveCamera")
    }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
  }
}

struct CatalogView: View {
  @EnvironmentObject var store: AppStore
  @EnvironmentObject var account: AccountStore
  @State var country: String
  var selecting = false
  var onChoose: ((Product) -> Void)?
  @State private var query = ""
  @State private var category = "All"
  @State private var shopping: Product?
  @State private var manualCountry = false
  @Environment(\.dynamicTypeSize) private var textSize
  @State private var recommendations = [ProductRecommendation]()
  @State private var recommendationNotice: String?
  var activeCountry: String {
    selecting || manualCountry ? country : account.profile?.country ?? country
  }
  var postal: String {
    account.profile?.country == activeCountry ? account.profile!.postalCode : ""
  }
  var filtered: [Product] {
    let order = Dictionary(
      uniqueKeysWithValues: recommendations.enumerated().map { ($0.element.productId, $0.offset) })
    return store.catalog.filter {
      $0.country == activeCountry && (category == "All" || category == $0.category)
        && (query.isEmpty
          || "\($0.name) \($0.category) \($0.color ?? "")".localizedCaseInsensitiveContains(query))
    }.sorted { (order[$0.id] ?? Int.max) < (order[$1.id] ?? Int.max) }
  }
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        if !selecting {
          VStack(alignment: .leading, spacing: 6) {
            Text(
              account.profile?.country == activeCountry
                ? "For \(account.profile!.city), \(countryName(activeCountry))"
                : "Find your next piece"
            ).font(.headline)
            Text(
              !["IN", "US"].contains(activeCountry)
                ? "Your address is saved. Our catalog currently covers India and the United States."
                : postal.isEmpty
                  ? "Choose your shopping country below. An address is optional."
                  : "Postal code \(postal) · seller delivery needs confirmation"
            ).font(.footnote).foregroundStyle(.secondary)
            if let recommendationNotice {
              Text(recommendationNotice).font(.footnote).foregroundStyle(.secondary)
            }
          }
          Picker(
            "Region",
            selection: Binding(
              get: { activeCountry },
              set: {
                country = $0
                category = "All"
                manualCountry = true
                if !selecting {
                  store.perform {
                    var next = store.state
                    next.country = country
                    try store.set(next)
                  }
                }
              })
          ) {
            if !["IN", "US"].contains(activeCountry) {
              Text(countryName(activeCountry)).tag(activeCountry)
            }
            Text("India").tag("IN")
            Text("US").tag("US")
          }.pickerStyle(.segmented)
        }
        ScrollView(.horizontal, showsIndicators: false) {
          HStack {
            ForEach(
              ["All"]
                + Array(Set(store.catalog.filter { $0.country == activeCountry }.map(\.category)))
                .sorted(), id: \.self
            ) { c in
              Button {
                category = c
              } label: {
                HStack(spacing: 5) {
                  if category == c { Image(systemName: "checkmark") }
                  Text(c.replacingOccurrences(of: "_", with: " "))
                }.frame(minHeight: 32)
              }.buttonStyle(.bordered).tint(category == c ? .dwellio : .secondary)
                .accessibilityAddTraits(category == c ? .isSelected : [])
            }
          }
        }
        Text("\(filtered.count) pieces · \(countryName(activeCountry))").font(
          .subheadline.weight(.semibold))
        Text(
          "Approximate 3D models. Tap a piece to \(selecting ? "add it" : "open its lowest listed price")."
        )
        .font(.caption).foregroundStyle(.secondary)
        LazyVGrid(
          columns: [
            GridItem(.adaptive(minimum: textSize.isAccessibilitySize ? 280 : 160), spacing: 12)
          ], spacing: 16
        ) {
          ForEach(filtered) { p in
            Button {
              if let onChoose { onChoose(p) } else { shopping = p }
            } label: {
              VStack(alignment: .leading, spacing: 8) {
                Room3D(spec: productSpec(p), items: [SceneItem(p)]).frame(height: 145)
                  .background(Color.dwellioPreview).allowsHitTesting(false)
                VStack(alignment: .leading, spacing: 7) {
                  Text(p.name).font(.subheadline.weight(.semibold))
                  Text(p.sizeLabel).font(.caption).foregroundStyle(.secondary)
                  Text(money(p.price, p.country)).font(.title2.weight(.semibold))
                  if let row = recommendations.first(where: {
                    $0.productId == p.id && $0.deliveryStatus == "postcode_match"
                  }) {
                    Text(row.reason).font(.caption2).foregroundStyle(Color.dwellio)
                  }
                  Text("\(p.retailer) · recorded price").font(.caption2).foregroundStyle(.secondary)
                  Label(
                    selecting ? "Add piece" : "View price",
                    systemImage: selecting ? "plus" : "arrow.up.right"
                  )
                  .font(.subheadline.weight(.semibold)).foregroundStyle(Color.dwellio).padding(
                    .top, 4)
                }.padding([.horizontal, .bottom], 14)
              }.frame(maxWidth: .infinity, alignment: .leading).background(
                Color(uiColor: .secondarySystemGroupedBackground),
                in: RoundedRectangle(cornerRadius: 16))
            }.buttonStyle(.plain).foregroundStyle(.primary)
          }
        }
        if filtered.isEmpty {
          VStack(alignment: .leading, spacing: 12) {
            Image(systemName: "magnifyingglass").font(.title).foregroundStyle(.secondary)
            Text("No matching pieces").font(.title2.weight(.semibold))
            Text("Try another search or browse all furniture.").foregroundStyle(.secondary)
            Button("Clear filters") {
              query = ""
              category = "All"
            }.buttonStyle(.bordered).controlSize(.large)
          }.padding(.vertical, 24)
        }
      }.padding(20).frame(maxWidth: 1100)
    }.background(Color(uiColor: .systemGroupedBackground)).navigationTitle(
      selecting ? "Choose a piece" : "Discover"
    ).searchable(text: $query, prompt: "Search furniture").sheet(item: $shopping) { p in
      NavigationStack { ShoppingView(product: p, postal: postal) }
    }
    .onChange(of: account.profile) { _ in manualCountry = false }
    .task(id: activeCountry + "|" + postal + "|" + store.state.service.url) {
      let chosen = activeCountry
      let code = postal
      recommendations = countryRecommendations(store.catalog, chosen)
      recommendationNotice = nil
      guard !store.state.service.url.isEmpty else { return }
      do {
        let result = try await DesignService(store.state.service).recommendations(chosen, code)
        guard !Task.isCancelled else { return }
        recommendations = result.items.filter { row in
          store.catalog.contains { $0.id == row.productId && $0.country == chosen }
            && row.reason.count <= 200
            && ["postcode_match", "unconfirmed"].contains(row.deliveryStatus)
        }
      } catch {
        if !Task.isCancelled {
          recommendationNotice =
            "Using the country catalog. Delivery to this postal code could not be checked."
        }
      }
    }

  }
}
func productSpec(_ p: Product) -> RoomSpec {
  var s = RoomSpec()
  s.width = max(1800, (p.width ?? 1000) + 600)
  s.length = max(1500, (p.depth ?? 700) + 600)
  s.height = max(1800, p.height ?? 1000)
  return s
}

struct RoomForm: View {
  @EnvironmentObject var store: AppStore
  @Environment(\.dismiss) var dismiss
  @State var spec: RoomSpec
  var onSave: (RoomSpec) -> Void
  @State private var picked: PhotosPickerItem?
  @State private var camera = false
  @State private var scan = false
  @State private var moreOptions = false
  @State private var photoOptions = false
  @State private var error: String?
  init(initial: RoomSpec, onSave: @escaping (RoomSpec) -> Void) {
    _spec = State(initialValue: initial)
    self.onSave = onSave
  }
  func cm(_ keyPath: WritableKeyPath<RoomSpec, Double>) -> Binding<Double> {
    Binding(
      get: { spec[keyPath: keyPath] / 10 },
      set: {
        spec[keyPath: keyPath] = $0 * 10
        spec.outline = nil
        spec.scanEstimated = false
      })
  }
  var body: some View {
    NavigationStack {
      Form {
        Section {
          NumberRow(label: "Width (cm)", value: cm(\.width))
          NumberRow(label: "Length (cm)", value: cm(\.length))
          NumberRow(label: "Height (cm)", value: cm(\.height))
          if RoomScanner.supported { Button("Scan with LiDAR") { scan = true } }
        } header: {
          Text("Check room size")
        } footer: {
          Text("Use measured sizes for fit checks. Everything else can be changed later.")
        }
        Section {
          DisclosureGroup("More room options", isExpanded: $moreOptions) {
            TextField("Room name", text: $spec.name)
            Picker("Room type", selection: $spec.type) {
              ForEach(roomTypes, id: \.self) { Text($0) }
            }
            Picker("Style", selection: $spec.style) {
              ForEach(designStyles, id: \.self) { Text($0) }
            }
            Picker("Shopping region", selection: $spec.country) {
              Text("India").tag("IN")
              Text("US").tag("US")
            }.onChange(of: spec.country) { _ in spec.postal = "" }
            NumberRow(label: "Budget (\(spec.country=="IN" ? "INR" : "USD"))", value: $spec.budget)
            TextField("Postal code (optional)", text: $spec.postal)
            TextField("Notes (optional)", text: $spec.notes, axis: .vertical).lineLimit(2...4)
            Toggle("Add measured door clearance", isOn: $spec.doorMeasured)
            if spec.doorMeasured {
              NumberRow(label: "Door left offset (cm)", value: cm(\.doorX))
              NumberRow(label: "Door width (cm)", value: cm(\.doorWidth))
              NumberRow(label: "Keep-clear depth (cm)", value: cm(\.doorClearance))
              Text("Door is on the bottom edge of the plan.").font(.caption)
            }
          }.accessibilityIdentifier("roomMoreOptions")
        }
        Section {
          DisclosureGroup("Add a photo (optional)", isExpanded: $photoOptions) {
            if let photo = spec.photo {
              LocalPhoto(repo: store.repo, name: photo).frame(maxHeight: 160)
            }
            Button {
              camera = true
            } label: {
              Label("Take photo", systemImage: "camera")
            }
            PhotosPicker(selection: $picked, matching: .images) {
              Label("Choose photo", systemImage: "photo")
            }
            Text("Photos stay on this device.").font(.caption).foregroundStyle(.secondary)
          }
        }
        if let error { Section { Text(error).foregroundStyle(.red) } }
      }.frame(maxWidth: 640).frame(maxWidth: .infinity).background(
        Color(uiColor: .systemGroupedBackground)
      ).navigationTitle("Room size").navigationBarTitleDisplayMode(.inline).toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save room") {
            do {
              try spec.validate()
              onSave(spec)
            } catch { self.error = error.localizedDescription }
          }
        }
      }
      .onChange(of: picked) { item in
        Task {
          do {
            if let d = try await item?.loadTransferable(type: Data.self) {
              spec.photo = try store.repo!.photo(d)
            }
          } catch { self.error = error.localizedDescription }
        }
      }
      .sheet(isPresented: $camera) {
        CameraSheet { data in
          do {
            spec.photo = try store.repo!.photo(data)
            camera = false
          } catch {
            self.error = error.localizedDescription
            camera = false
          }
        }
      }
      .fullScreenCover(isPresented: $scan) {
        RoomScanner { result in
          scan = false
          switch result {
          case .success(let sizes):
            spec.outline = nil
            spec.scanEstimated = false
            spec.width = sizes.0
            spec.length = sizes.1
            spec.height = sizes.2
          case .failure(let e): error = e.localizedDescription
          }
        }
      }
    }
  }
}
struct NumberRow: View {
  var label: String
  @Binding var value: Double
  var body: some View {
    HStack {
      Text(label)
      Spacer()
      TextField(label, value: $value, format: .number).keyboardType(.decimalPad)
        .multilineTextAlignment(.trailing).frame(minWidth: 70, maxWidth: 140).accessibilityLabel(
          label)
    }
  }
}

struct ShoppingView: View {
  @EnvironmentObject var store: AppStore
  @Environment(\.dismiss) var dismiss
  @Environment(\.openURL) var openURL
  var product: Product, postal: String
  @State private var offers = [Offer]()
  @State private var loading = true
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        Room3D(spec: productSpec(product), items: [SceneItem(product)]).frame(height: 240)
        Text(product.name).font(.title.bold())
        Text(product.sizeLabel).foregroundStyle(.secondary)
        if loading {
          ProgressView("Checking the exact product…")
        } else if let best = offers.first {
          Text(money(best.price, best.country)).font(.largeTitle.bold())
          Text(
            best.source == "catalog_snapshot"
              ? "Recorded price. Confirm today's price at checkout."
              : "Lowest recently checked item price among connected sellers.")
          Button {
            open(best)
          } label: {
            Text("Open \(best.retailer) · lowest listed price").frame(maxWidth: .infinity)
          }.buttonStyle(.borderedProminent).foregroundStyle(Color.dwellioOnAccent)
        }
        Text("Exact product: \(product.key)\n\(product.country) · \(product.currency)").font(
          .caption)
        Text(
          "Only connected sellers are compared. The bundled catalog currently links to IKEA. Shipping, taxes, delivery and stock require confirmation at the seller. This is not a market-wide cheapest-price guarantee."
        ).font(.caption).foregroundStyle(.secondary)
        ForEach(offers) { o in
          VStack(alignment: .leading, spacing: 8) {
            HStack {
              Text(o.retailer).font(.headline)
              Spacer()
              Text(money(o.price, o.country)).bold()
            }
            Text("Checked \(o.checkedAt.prefix(10)) · stock \(o.stock) · delivery \(o.delivery)")
              .font(.caption).foregroundStyle(.secondary)
            Button("Open listing") { open(o) }
          }.padding().background(
            Color(uiColor: .secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 14))
        }
      }.padding(20)
    }.navigationTitle("Find your piece").navigationBarTitleDisplayMode(.inline).toolbar {
      ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
    }.task(id: product.id) {
      var rows = (try? await DesignService(store.state.service).offers(product, postal)) ?? []
      if let price = product.price {
        rows.append(
          Offer(
            productKey: product.key, country: product.country, currency: product.currency,
            retailer: product.retailer, url: product.url, checkedAt: product.checkedAt, price: price
          ))
      }
      offers = rankedOffers(product, rows)
      loading = false
      if let best = offers.first { open(best) }
    }
  }
  func open(_ offer: Offer) {
    guard let url = URL(string: offer.url) else { return }
    openURL(url) { success in
      if !success { store.message = "No browser could open the seller page." }
    }
  }
}
