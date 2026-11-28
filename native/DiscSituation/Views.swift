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
                TabView {
                    ForEach(Destination.allCases) { item in
                        NavigationStack { content(item) }
                            .tabItem { Label(item.rawValue, systemImage: item.icon) }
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
                    TextField("Server (HTTPS)", text: $store.credentials.server)
                    TextField("Gebruikersnaam", text: $store.credentials.username)
                        .textContentType(.username)
                    SecureField("Wachtwoord", text: $store.credentials.password)
                        .textContentType(.password)
                }
                .textFieldStyle(.roundedBorder)
                .disabled(store.busy)
                if let error = store.error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
                Button { Task { await store.connect() } } label: {
                    if store.busy { ProgressView() } else { Text("Verbinden").frame(maxWidth: .infinity) }
                }
                .buttonStyle(.borderedProminent).controlSize(.large).disabled(store.busy)
                Text("Gebruik je bestaande dashboardaccount. Je wachtwoord wordt alleen in de sleutelhanger op dit apparaat bewaard.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .padding(32).frame(maxWidth: 440).frame(maxWidth: .infinity)
        }
        #if os(iOS)
        .textInputAutocapitalization(.never).autocorrectionDisabled()
        #endif
    }
}

struct Artwork: View {
    let folder: Bool
    var url: URL? = nil
    var body: some View {
        RoundedRectangle(cornerRadius: 10)
            .fill(Color("AccentColor").gradient)
            .overlay {
                Image(systemName: folder ? "tape" : "music.note")
                    .font(.largeTitle).foregroundStyle(.white)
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

struct LibraryView: View {
    @EnvironmentObject private var store: MusicStore
    @Environment(\.scenePhase) private var phase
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

    private var visible: [LibraryEntry] {
        entries.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).font(.largeTitle.bold())
                    Text("\(total) items op je server").foregroundStyle(.secondary)
                }
                if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
                if selecting {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Selecteer wat weg mag").font(.headline)
                        Text("Niet geselecteerd blijft staan. Mappen tellen inclusief alle inhoud.")
                            .font(.subheadline).foregroundStyle(.secondary)
                        Button("Zichtbare resultaten selecteren") { selection.formUnion(visible.map(\.path)) }
                        Button("Selectie wissen") { selection.removeAll() }.disabled(selection.isEmpty)
                        Button("\(selection.count) items verwijderen…", role: .destructive) { Task { await review() } }
                            .disabled(selection.isEmpty || busy)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding()
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
                }
                if loading { ProgressView("Bibliotheek laden…") }
                if !loading && visible.isEmpty {
                    ContentUnavailableView(search.isEmpty ? "Nog geen muziek" : "Geen resultaten",
                                           systemImage: "music.note", description: Text("Importeer een muzieklink of vernieuw de bibliotheek."))
                }
                let folders = visible.filter(\.isFolder)
                if !folders.isEmpty {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 140, maximum: 220))], alignment: .leading, spacing: 24) {
                        ForEach(folders) { entry in
                            VStack(alignment: .leading, spacing: 8) {
                                if selecting {
                                    Button { toggle(entry) } label: { folderCard(entry) }
                                        .buttonStyle(.plain).disabled(busy)
                                } else {
                                    NavigationLink { LibraryView(folder: entry.path, title: entry.name) } label: { folderCard(entry) }
                                        .buttonStyle(.plain)
                                }
                                if !selecting {
                                    Button("Bewaar ZIP", systemImage: "arrow.down.circle") { Task { await download(entry) } }
                                        .font(.caption).disabled(busy)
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
                            }
                        }
                        .padding(.vertical, 10)
                        Divider()
                    }
                }
                if nextOffset != nil {
                    Button("Meer laden (\(entries.count) van \(total))") { Task { await load(more: true) } }.disabled(busy)
                    Text("Zoeken filtert de geladen items in deze map.").font(.caption).foregroundStyle(.secondary)
                }
                if busy { ProgressView("Bezig…") }
            }.padding(24)
        }
        .navigationTitle(title)
        .searchable(text: $search, prompt: "Zoek in deze map")
        .refreshable { await load() }
        .toolbar {
            Button(selecting ? "Klaar" : "Selecteer", systemImage: selecting ? "checkmark" : "checklist") {
                selecting.toggle(); selection.removeAll()
            }.disabled(busy)
            Button("Vernieuwen", systemImage: "arrow.clockwise") { Task { await load() } }.disabled(busy)
        }
        .task(id: phase) { if phase == .active { await load() } }
        .sheet(item: $preview) { plan in
            NavigationStack {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Definitief verwijderen?").font(.title.bold())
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
            }
            .interactiveDismissDisabled(busy)
        }
        .sheet(isPresented: Binding(get: { downloaded != nil }, set: { if !$0 { clearDownload() } })) {
            if let downloaded {
                VStack(spacing: 24) {
                    Image(systemName: "checkmark.circle.fill").font(.largeTitle).foregroundStyle(.green)
                    Text(downloaded.lastPathComponent).font(.headline)
                    ShareLink(item: downloaded) { Label("Delen", systemImage: "square.and.arrow.up") }
                    Button("Bewaar in bestanden…") { moving = true }
                    Button("Klaar") { clearDownload() }
                }.padding(32).frame(minWidth: 300, minHeight: 280)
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
                .overlay(alignment: .topTrailing) {
                    if selecting {
                        Image(systemName: selection.contains(entry.path) ? "checkmark.circle.fill" : "circle")
                            .font(.title).foregroundStyle(.white).padding(10)
                    }
                }
            Text(entry.name).font(.headline).lineLimit(2)
            Text("Map / collectie").font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(selecting && selection.contains(entry.path) ? "Geselecteerd" : "")
    }

    private func toggle(_ entry: LibraryEntry) {
        if selection.contains(entry.path) { selection.remove(entry.path) } else { selection.insert(entry.path) }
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

    private func review() async {
        busy = true; error = nil
        defer { busy = false }
        do {
            let paths = selection.sorted()
            let plan: CleanupPreview = try await store.server.get(store.credentials, "cleanup", form:
                [.init(name: "action", value: "preview")] + paths.map { .init(name: "path", value: $0) })
            previewPaths = paths; preview = plan
        } catch { self.error = error.localizedDescription }
    }

    private func delete(_ plan: CleanupPreview) async {
        busy = true
        do {
            let _: CleanupPreview = try await store.server.get(store.credentials, "cleanup", form:
                [.init(name: "action", value: "delete"), .init(name: "fingerprint", value: plan.fingerprint)] + previewPaths.map { .init(name: "path", value: $0) })
            selection.removeAll(); preview = nil
            busy = false
            await load()
        } catch {
            // A timeout can follow a successful delete: require a new preview, never blindly retry.
            busy = false; preview = nil
            self.error = error.localizedDescription + " Vernieuw de bibliotheek en controleer de selectie opnieuw."
        }
    }

    private func download(_ entry: LibraryEntry) async {
        busy = true; error = nil
        defer { busy = false }
        do { downloaded = try await store.server.download(store.credentials, entry: entry) }
        catch { self.error = error.localizedDescription }
    }

    private func clearDownload() {
        if let downloaded { try? FileManager.default.removeItem(at: downloaded.deletingLastPathComponent()) }
        downloaded = nil
    }
}
