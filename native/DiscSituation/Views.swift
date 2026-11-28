import SwiftUI

enum Destination: String, CaseIterable, Identifiable {
    case library = "Bibliotheek", downloads = "Downloads", add = "Importeren", settings = "Account"
    var id: Self { self }
    var icon: String {
        switch self {
        case .library: return "music.note.house"
        case .downloads: return "arrow.down.circle"
        case .add: return "plus.circle"
        case .settings: return "person.crop.circle"
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var store: MusicStore
    @Environment(\.scenePhase) private var phase
    @State private var destination: Destination? = .library

    var body: some View {
        Group {
            if store.profile == nil {
                LoginView()
            } else {
                #if os(macOS)
                NavigationSplitView {
                    List(Destination.allCases, selection: $destination) { item in
                        Label(item.rawValue, systemImage: item.icon).tag(item)
                    }
                    .navigationTitle("Bandje")
                    .navigationSplitViewColumnWidth(min: 190, ideal: 220)
                } detail: {
                    NavigationStack { content(destination ?? .library) }
                }
                #else
                TabView(selection: $store.destination) {
                    ForEach(Destination.allCases) { item in
                        NavigationStack { content(item) }
                            .tabItem { Label(item.rawValue, systemImage: item.icon) }
                            .tag(item)
                    }
                }
                #endif
            }
        }
        .task { if !store.credentials.password.isEmpty { await store.connect() } }
        .task(id: "\(phase)-\(store.profile?.username ?? "")") {
            guard phase == .active, store.profile != nil else { return }
            while !Task.isCancelled {
                await store.refresh()
                do { try await Task.sleep(for: .seconds(5)) } catch { break }
            }
        }
    }

    @ViewBuilder private func content(_ item: Destination) -> some View {
        switch item {
        case .library: LibraryView(folder: "", title: "Bibliotheek")
        case .downloads: DownloadsView()
        case .add: ImportView()
        case .settings: AccountView()
        }
    }
}

struct LoginView: View {
    @EnvironmentObject private var store: MusicStore
    @FocusState private var focusedField: LoginField?
    @State private var showServer = false

    private enum LoginField { case username, password }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                Image("BandjeIcon").resizable().scaledToFit().frame(width: 112, height: 112)
                    .clipShape(RoundedRectangle(cornerRadius: 24))
                    .accessibilityHidden(true)
                VStack(spacing: 8) {
                    Text("Bandje").font(.largeTitle.bold())
                    Text("Je muziek, goed bewaard.").foregroundStyle(.secondary)
                }
                VStack(spacing: 16) {
                    TextField("Gebruikersnaam", text: $store.credentials.username)
                        .textContentType(.username)
                        .focused($focusedField, equals: .username).submitLabel(.next)
                        .onSubmit { focusedField = .password }
                    SecureField("Wachtwoord", text: $store.credentials.password)
                        .textContentType(.password)
                        .focused($focusedField, equals: .password).submitLabel(.go)
                        .onSubmit { connect() }
                }
                .textFieldStyle(.roundedBorder)
                .disabled(store.busy)
                if let error = store.error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
                Button { connect() } label: {
                    if store.busy { ProgressView() } else { Text("Verbinden").frame(maxWidth: .infinity) }
                }
                .buttonStyle(.borderedProminent).controlSize(.large)
                    .disabled(store.busy || store.credentials.username.isEmpty || store.credentials.password.isEmpty)
                DisclosureGroup("Serverinstellingen", isExpanded: $showServer) {
                    TextField("Server (HTTPS)", text: $store.credentials.server)
                        .textFieldStyle(.roundedBorder)
                        #if os(iOS)
                        .keyboardType(.URL)
                        #endif
                        .padding(.top, 8)
                }.font(.subheadline).disabled(store.busy)
                Text("Gebruik je bestaande dashboardaccount. Je wachtwoord wordt alleen in de sleutelhanger op dit apparaat bewaard.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .padding(32).frame(maxWidth: 440).frame(maxWidth: .infinity)
        }
        #if os(iOS)
        .textInputAutocapitalization(.never).autocorrectionDisabled()
        .scrollDismissesKeyboard(.interactively)
        #endif
    }

    private func connect() {
        guard !store.busy, !store.credentials.username.isEmpty, !store.credentials.password.isEmpty else { return }
        focusedField = nil
        Task { await store.connect() }
    }
}

struct Artwork: View {
    let folder: Bool
    var url: URL? = nil
    var body: some View {
        RoundedRectangle(cornerRadius: 10)
            .fill(Color("AccentColor").gradient)
            .overlay {
                if folder {
                    Image("BandjeIcon").resizable().scaledToFill()
                } else {
                    Image(systemName: "music.note").font(.largeTitle).foregroundStyle(.white)
                }
            }
            .overlay {
                if let url {
                    AsyncImage(url: url) { image in image.resizable().scaledToFill() } placeholder: { Color.clear }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .accessibilityHidden(true)
    }
}

private struct DeleteModeMotion: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let active: Bool
    @State private var tilted = false

    func body(content: Content) -> some View {
        content
            .rotationEffect(.degrees(active && !reduceMotion ? (tilted ? 1.4 : -1.4) : 0))
            .onChange(of: active && !reduceMotion, initial: true) { _, animate in
                if animate {
                    withAnimation(.easeInOut(duration: 0.14).repeatForever(autoreverses: true)) { tilted = true }
                } else {
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) { tilted = false }
                }
            }
    }
}

struct LibraryView: View {
    @EnvironmentObject private var store: MusicStore
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.dismiss) private var dismiss
    let folder: String
    let title: String
    @State private var entries: [LibraryEntry] = []
    @State private var nextOffset: Int?
    @State private var total = 0
    @State private var search = ""
    @State private var selecting = false
    @State private var selection = Set<String>()
    @State private var preview: CleanupPreview?
    @State private var previewPaths: [String] = []
    @State private var busy = false
    @State private var loading = true
    @State private var error: String?
    @State private var downloaded: URL?
    @State private var moving = false
    @State private var exportingName: String?
    @State private var sort = LibrarySort.name

    private var visible: [LibraryEntry] {
        entries.filter { $0.matches(search) }.sorted { left, right in
            if left.isFolder != right.isFolder { return left.isFolder }
            if sort == .recent, left.modified != right.modified { return left.modified > right.modified }
            return left.displayTitle.localizedStandardCompare(right.displayTitle) == .orderedAscending
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if !loading && total > 0 {
                    Text(search.isEmpty ? "\(total) items op je server" : "\(visible.count) resultaten in geladen items")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                if let error {
                    Label(error, systemImage: "exclamationmark.circle")
                        .font(.callout).foregroundStyle(.red).textSelection(.enabled)
                    Button("Opnieuw laden", systemImage: "arrow.clockwise") { Task { await load() } }.disabled(busy)
                }
                if selecting {
                    VStack(alignment: .leading, spacing: 12) {
                        Label("Verwijdermodus", systemImage: "trash").font(.headline).foregroundStyle(.red)
                        Text("Tik op een min om een map of nummer te verwijderen, of selecteer meerdere items.")
                            .font(.subheadline)
                        Text("Niet geselecteerd blijft staan. Mappen tellen inclusief alle inhoud.")
                            .font(.subheadline).foregroundStyle(.secondary)
                        Button("Zichtbare resultaten selecteren") { selection.formUnion(visible.map(\.path)) }
                        Button("Selectie wissen") { selection.removeAll() }.disabled(selection.isEmpty)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding()
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
                }
                if loading { ProgressView("Bibliotheek laden…") }
                if !loading && visible.isEmpty && error == nil {
                    ContentUnavailableView {
                        Label(search.isEmpty ? "Deze map is nog leeg" : "Geen resultaten", systemImage: search.isEmpty ? "music.note.list" : "magnifyingglass")
                    } description: {
                        Text(search.isEmpty ? "Voeg muziek toe via een Spotify-, YouTube- of SoundCloud-link. Je downloads verschijnen hier zodra ze klaar zijn." : "Zoek op titel, artiest of bestandsnaam in deze map.")
                    } actions: {
                        if search.isEmpty {
                            #if os(iOS)
                            Button("Muziek importeren") { store.destination = .add }.buttonStyle(.bordered)
                            #endif
                        } else {
                            Button("Zoekopdracht wissen") { search = "" }
                        }
                    }
                }
                let folders = visible.filter(\.isFolder)
                if !folders.isEmpty {
                    LazyVGrid(columns: typeSize.isAccessibilitySize ? [GridItem(.flexible())] : [GridItem(.adaptive(minimum: 140, maximum: 220))], alignment: .leading, spacing: 20) {
                        ForEach(folders) { entry in
                            VStack(alignment: .leading, spacing: 8) {
                                if selecting {
                                    Button { toggle(entry) } label: { folderCard(entry) }
                                        .buttonStyle(.plain).disabled(busy)
                                } else {
                                    NavigationLink { LibraryView(folder: entry.path, title: entry.name) } label: { folderCard(entry) }
                                        .buttonStyle(.plain)
                                        .highPriorityGesture(LongPressGesture(minimumDuration: 0.5).onEnded { _ in enterDeleteMode() })
                                        .accessibilityAction(named: "Verwijdermodus") { enterDeleteMode() }
                                }
                                if !selecting {
                                    Button("Bewaar als ZIP", systemImage: "arrow.down.circle") { Task { await download(entry) } }
                                        .font(.subheadline).frame(minHeight: 44).disabled(busy)
                                }
                            }
                            .overlay(alignment: .topLeading) {
                                if selecting {
                                    deleteButton(entry).offset(x: -8, y: -8)
                                }
                            }
                        }
                    }
                }
                LazyVStack(spacing: 0) {
                    ForEach(visible.filter { !$0.isFolder }) { entry in
                        HStack(spacing: 14) {
                            if selecting {
                                Button { toggle(entry) } label: {
                                    Image(systemName: selection.contains(entry.path) ? "checkmark.circle.fill" : "circle")
                                        .font(.title2).frame(width: 44, height: 44)
                                }
                                .buttonStyle(.plain).accessibilityLabel("\(entry.name) selecteren")
                                .accessibilityValue(selection.contains(entry.path) ? "Geselecteerd" : "Niet geselecteerd")
                                .disabled(busy)
                            }
                            Artwork(folder: false, url: entry.artworkURL).frame(width: 48, height: 48)
                                .modifier(DeleteModeMotion(active: selecting))
                            VStack(alignment: .leading, spacing: 4) {
                                Text(entry.displayTitle).font(.body.weight(.medium))
                                if let artist = entry.artist { Text(artist).font(.subheadline).foregroundStyle(.secondary) }
                                Text(byteLabel(entry.bytes)).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 4)
                            if !selecting {
                                Button { Task { await download(entry) } } label: {
                                    Image(systemName: "arrow.down.circle").font(.title2).frame(width: 44, height: 44)
                                }
                                .buttonStyle(.plain).accessibilityLabel("\(entry.name) bewaren of delen").disabled(busy)
                            } else {
                                deleteButton(entry)
                            }
                        }
                        .contentShape(Rectangle())
                        .onLongPressGesture(minimumDuration: 0.5) { enterDeleteMode() }
                        .accessibilityAction(named: "Verwijdermodus") { enterDeleteMode() }
                        .padding(.vertical, 10)
                        Divider()
                    }
                }
                if nextOffset != nil {
                    Button("Meer laden (\(entries.count) van \(total))") { Task { await load(more: true) } }.disabled(busy)
                    Text("Zoeken en sorteren gelden voor de geladen items in deze map.").font(.caption).foregroundStyle(.secondary)
                }
            }.padding(.horizontal, 20).padding(.vertical, 12)
        }
        .navigationTitle(title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(folder.isEmpty ? .large : .inline)
        .scrollDismissesKeyboard(.interactively)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Titel, artiest of bestandsnaam")
        #else
        .searchable(text: $search, prompt: "Titel, artiest of bestandsnaam")
        #endif
        .refreshable { await load() }
        .toolbar {
            if selecting {
                Button("Klaar") { selecting = false; selection.removeAll() }.disabled(busy)
            } else {
                Menu {
                    Picker("Sorteren", selection: $sort) {
                        ForEach(LibrarySort.allCases) { Text($0.rawValue).tag($0) }
                    }
                    Button("Selecteer om te verwijderen", systemImage: "checklist") { enterDeleteMode() }
                        .disabled(entries.isEmpty)
                    Button("Vernieuwen", systemImage: "arrow.clockwise") { Task { await load() } }
                    if !folder.isEmpty {
                        Divider()
                        Button("Verwijder deze map…", systemImage: "trash", role: .destructive) {
                            Task { await review(paths: [folder]) }
                        }
                    }
                } label: {
                    Label("Bibliotheekopties", systemImage: "ellipsis.circle")
                }.disabled(busy)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if selecting {
                HStack {
                    Text("\(selection.count) geselecteerd").font(.subheadline)
                    Spacer()
                    Button("Verwijder…", systemImage: "trash", role: .destructive) { Task { await review() } }
                        .disabled(selection.isEmpty || busy)
                }.padding().background(.bar)
            } else if let exportingName {
                HStack(spacing: 12) {
                    ProgressView()
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Ophalen van server…").font(.subheadline.bold())
                        Text(exportingName).font(.caption).lineLimit(1)
                    }
                    Spacer()
                }.padding().background(.bar)
            }
        }
        .task(id: phase) { if phase == .active { await load() } }
        .sheet(item: $preview) { plan in
            NavigationStack {
                VStack(alignment: .leading, spacing: 20) {
                    Text("\(plan.files) bestanden · \(plan.folders) mappen · \(byteLabel(plan.bytes)) vrijmaken")
                    ScrollView { Text(previewPaths.joined(separator: "\n")).frame(maxWidth: .infinity, alignment: .leading) }
                    Text("Dit verwijdert bestanden van de server. Er is geen prullenbak. Andere bestanden blijven staan; lopende downloads kunnen later opnieuw verschijnen.")
                        .foregroundStyle(.secondary)
                    if let error { Text(error).foregroundStyle(.red) }
                    HStack {
                        Button("Annuleren") { preview = nil }.disabled(busy)
                        Spacer()
                        Button("Definitief verwijderen", role: .destructive) { Task { await delete(plan) } }
                            .disabled(busy).buttonStyle(.borderedProminent).tint(.red)
                    }
                    if busy { ProgressView() }
                }.padding(24).frame(minWidth: 300, idealWidth: 480, minHeight: 340)
                    .navigationTitle("Definitief verwijderen?")
                    #if os(iOS)
                    .navigationBarTitleDisplayMode(.inline)
                    #endif
            }
            .interactiveDismissDisabled(busy)
        }
        .sheet(isPresented: Binding(get: { downloaded != nil }, set: { if !$0 { clearDownload() } })) {
            if let downloaded {
                NavigationStack {
                    ScrollView {
                        VStack(spacing: 20) {
                            Image(systemName: "checkmark.circle.fill").font(.system(size: 44)).foregroundStyle(.green).accessibilityHidden(true)
                            Text(downloaded.lastPathComponent).font(.headline).multilineTextAlignment(.center)
                            Text("Kies waar je het bestand wilt bewaren. Deze tijdelijke kopie verdwijnt als je dit venster sluit.")
                                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                            if let error { Text(error).font(.callout).foregroundStyle(.red) }
                            Button { moving = true } label: {
                                Label("Bewaar in Bestanden", systemImage: "folder").frame(maxWidth: .infinity)
                            }.buttonStyle(.borderedProminent).controlSize(.large)
                            ShareLink(item: downloaded) { Label("Delen met een andere app", systemImage: "square.and.arrow.up").frame(minHeight: 44) }
                        }.padding(24)
                    }
                    .navigationTitle("Bestand gereed")
                    #if os(iOS)
                    .navigationBarTitleDisplayMode(.inline)
                    #endif
                    .toolbar { Button("Klaar") { clearDownload() } }
                }
                .frame(minWidth: 300, minHeight: 340)
                .fileMover(isPresented: $moving, file: downloaded) { result in
                    switch result {
                    case .success: clearDownload()
                    case .failure(let failure): error = failure.localizedDescription
                    }
                }
            }
        }
        .onDisappear { clearDownload() }
    }

    private func folderCard(_ entry: LibraryEntry) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Artwork(folder: true, url: entry.artworkURL).aspectRatio(1, contentMode: .fit)
                .modifier(DeleteModeMotion(active: selecting))
                .overlay(alignment: .topTrailing) {
                    if selecting {
                        Image(systemName: selection.contains(entry.path) ? "checkmark.circle.fill" : "circle")
                            .font(.title).foregroundStyle(.white).padding(10)
                    }
                }
            Text(entry.name).font(.headline).lineLimit(2)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(selecting && selection.contains(entry.path) ? "Geselecteerd" : "")
    }

    private func toggle(_ entry: LibraryEntry) {
        if selection.contains(entry.path) { selection.remove(entry.path) } else { selection.insert(entry.path) }
    }

    private func enterDeleteMode() {
        guard !busy, !selecting else { return }
        selection.removeAll()
        selecting = true
    }

    private func deleteButton(_ entry: LibraryEntry) -> some View {
        Button {
            Task { await review(paths: [entry.path]) }
        } label: {
            Image(systemName: "minus.circle.fill")
                .font(.title2).symbolRenderingMode(.palette).foregroundStyle(.white, .red)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(busy)
        .accessibilityLabel("\(entry.name) verwijderen")
    }

    private func load(more: Bool = false) async {
        guard !busy else { return }
        busy = true
        defer { busy = false; loading = false }
        do {
            let page: LibraryPage = try await store.server.get(store.credentials, "api/library", query: [
                .init(name: "folder", value: folder), .init(name: "offset", value: String(more ? nextOffset ?? 0 : 0))])
            entries = more ? entries + page.entries : page.entries
            total = page.total; nextOffset = page.nextOffset
            selection.formIntersection(entries.map(\.path))
            error = nil
        } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
    }

    private func review(paths requestedPaths: [String]? = nil) async {
        guard !busy else { return }
        busy = true; error = nil
        defer { busy = false }
        do {
            let paths = requestedPaths ?? selection.sorted()
            let plan: CleanupPreview = try await store.server.get(store.credentials, "cleanup", form:
                [.init(name: "action", value: "preview")] + paths.map { .init(name: "path", value: $0) })
            previewPaths = paths; preview = plan
        } catch { self.error = error.localizedDescription }
    }

    private func delete(_ plan: CleanupPreview) async {
        guard !busy else { return }
        let deletingCurrentFolder = !folder.isEmpty && previewPaths.contains(folder)
        busy = true
        do {
            let _: CleanupPreview = try await store.server.get(store.credentials, "cleanup", form:
                [.init(name: "action", value: "delete"), .init(name: "fingerprint", value: plan.fingerprint)] + previewPaths.map { .init(name: "path", value: $0) })
            selection.removeAll(); preview = nil
            busy = false
            if deletingCurrentFolder {
                dismiss()
            } else {
                await load()
            }
        } catch {
            // A timeout can follow a successful delete: require a new preview, never blindly retry.
            busy = false; preview = nil
            self.error = error.localizedDescription + " Vernieuw de bibliotheek en controleer de selectie opnieuw."
        }
    }

    private func download(_ entry: LibraryEntry) async {
        busy = true; error = nil; exportingName = entry.name
        defer { busy = false; exportingName = nil }
        do { downloaded = try await store.server.download(store.credentials, entry: entry) }
        catch { self.error = error.localizedDescription }
    }

    private func clearDownload() {
        if let downloaded { try? FileManager.default.removeItem(at: downloaded.deletingLastPathComponent()) }
        downloaded = nil
    }
}
