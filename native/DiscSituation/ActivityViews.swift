import SwiftUI

struct DownloadsView: View {
    @EnvironmentObject private var store: MusicStore
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var search = ""
    @State private var filter = DownloadFilter.active
    @State private var limit = 100
    @State private var clearConfirmation = false
    @State private var error: String?

    private var runs: [ImportRun] {
        store.status.runs.filter { search.isEmpty || ($0.name ?? "").localizedCaseInsensitiveContains(search) }
    }

    private var transfers: [Transfer] {
        store.status.transfers.filter {
            filter.includes($0) &&
            (search.isEmpty || [$0.name, $0.artist ?? "", $0.title ?? ""].joined(separator: " ").localizedCaseInsensitiveContains(search))
        }
    }

    var body: some View {
        List {
            if let error = error ?? store.error {
                Label(error, systemImage: "wifi.exclamationmark").font(.callout).foregroundStyle(.red)
            }
            if let warning = store.status.error {
                Label(warning, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.secondary)
            }
            if !runs.isEmpty { recentImports }
            Section {
                if typeSize.isAccessibilitySize {
                    filterPicker.pickerStyle(.menu)
                } else {
                    filterPicker.pickerStyle(.segmented)
                }
                ForEach(transfers.prefix(limit)) { transfer in
                    (typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(alignment: .top, spacing: 14))) {
                        Artwork(folder: false, url: transfer.artworkURL).frame(width: 56, height: 56)
                        VStack(alignment: .leading, spacing: 6) {
                        Text(transfer.displayTitle).font(.headline)
                        if let artist = transfer.artist, !artist.isEmpty { Text(artist).font(.subheadline).foregroundStyle(.secondary) }
                        HStack {
                            Label(statusLabel(transfer.kind), systemImage: transfer.kind == "failed" ? "exclamationmark.circle" : transfer.kind == "completed" ? "checkmark.circle" : "arrow.down.circle")
                            if transfer.kind == "downloading" {
                                Spacer()
                                Text("\(Int(transfer.percent))%").monospacedDigit()
                            }
                        }.font(.caption).foregroundStyle(transfer.kind == "failed" ? .red : .secondary)
                        if transfer.kind == "downloading" {
                            ProgressView(value: transfer.percent, total: 100)
                        }
                        if !transfer.error.isEmpty { Text(transfer.error).font(.caption).foregroundStyle(.red) }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.padding(.vertical, 6)
                }
                if transfers.count > limit { Button("Meer laden") { limit += 100 } }
                if transfers.isEmpty {
                    ContentUnavailableView {
                        Label(search.isEmpty ? "Geen \(filter == .active ? "actieve downloads" : filter == .failed ? "mislukte downloads" : "downloads")" : "Niets gevonden", systemImage: search.isEmpty ? "tray" : "magnifyingglass")
                    } description: {
                        Text(search.isEmpty ? "Downloads gebeuren op je server. Afgeronde bestanden vind je in Bibliotheek." : "Probeer een andere titel of artiest, of kies Alles.")
                    } actions: {
                        #if os(iOS)
                        if search.isEmpty && filter != .failed {
                            Button(filter == .completed ? "Open bibliotheek" : "Muziek importeren") {
                                store.destination = filter == .completed ? .library : .add
                            }
                        }
                        #endif
                    }
                }
            } header: { Text("Bestandsoverdrachten · \(transfers.count)") }
              footer: {
                  if filter == .failed && !transfers.isEmpty {
                      Text("Open de bijbehorende import voor details. Controleer de bibliotheek voordat je een link opnieuw importeert.")
                  }
              }
        }
        .navigationTitle("Downloads")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.large)
        .scrollDismissesKeyboard(.interactively)
        #endif
        .searchable(text: $search, prompt: "Zoek imports en downloads")
        .refreshable { await store.refresh() }
        .toolbar {
            Menu {
                Button("Vernieuwen", systemImage: "arrow.clockwise") { Task { await store.refresh() } }
                Button("Importgeschiedenis verbergen", systemImage: "clock.badge.xmark", role: .destructive) { clearConfirmation = true }
                    .disabled(store.status.runs.isEmpty)
            } label: { Label("Downloadopties", systemImage: "ellipsis.circle") }
        }
        .onChange(of: filter) { _, _ in limit = 100 }
        .onChange(of: search) { _, _ in limit = 100 }
        .confirmationDialog("Importgeschiedenis verbergen?", isPresented: $clearConfirmation, titleVisibility: .visible) {
            Button("Geschiedenis verbergen", role: .destructive) {
                Task {
                    do { let _ = try await store.action("clear-history"); await store.refresh() }
                    catch { self.error = error.localizedDescription }
                }
            }
            Button("Annuleren", role: .cancel) {}
        } message: {
            Text("Bestanden en lopende downloads blijven behouden.")
        }
    }

    private var filterPicker: some View {
        Picker("Toon", selection: $filter) {
            ForEach(DownloadFilter.allCases) { Text($0.rawValue).tag($0) }
        }
    }

    private var recentImports: some View {
        Section("Recente imports") {
            ForEach(runs.prefix(3), id: \.identity) { run in
                NavigationLink { ImportDetailView(identity: run.identity) } label: {
                    (typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 14))) {
                        Artwork(folder: true, url: run.artworkURL).frame(width: 48, height: 48)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(run.name ?? "Muziekimport").font(.headline).lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                            Text(run.finished ? "Verwerkt · bekijk het resultaat" : statusLabel(run.phase))
                                .font(.subheadline).foregroundStyle(.secondary)
                            if let total = run.total, total > 0 {
                                ProgressView(value: Double(run.handled), total: Double(total))
                                Text("\(run.handled) van \(total) verwerkt").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }.padding(.vertical, 4)
                }
            }
            if runs.count > 3 {
                NavigationLink("Alle imports (\(runs.count))") {
                    List(runs, id: \.identity) { run in
                        NavigationLink(run.name ?? "Muziekimport") { ImportDetailView(identity: run.identity) }
                    }.navigationTitle("Imports")
                }
            }
        }
    }
}

struct ImportDetailView: View {
    @EnvironmentObject private var store: MusicStore
    let identity: String

    var body: some View {
        List {
            if let run = store.status.runs.first(where: { $0.identity == identity }) {
                Section {
                    HStack(spacing: 14) {
                        Artwork(folder: true, url: run.artworkURL).frame(width: 64, height: 64)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(run.name ?? "Muziekimport").font(.headline)
                            Text(run.finished ? "Verwerking afgerond" : statusLabel(run.phase)).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    if let total = run.total, total > 0 {
                        ProgressView(value: Double(run.handled), total: Double(total))
                        Text("\(run.handled) van \(total) verwerkt. Verwerkt betekent niet dat elk nummer is gedownload.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    #if os(iOS)
                    Button("Open bibliotheek", systemImage: "music.note.house") { store.destination = .library }
                    #endif
                }
                if run.tracks.isEmpty {
                    Text(run.finished ? "Er zijn geen trackdetails beschikbaar voor deze import." : "De server leest de muzieklink uit. Je kunt de app gerust sluiten; het werk loopt door.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                ForEach(Array(run.tracks.enumerated()), id: \.offset) { _, track in
                    HStack(alignment: .top, spacing: 14) {
                        Artwork(folder: false, url: track.artworkURL).frame(width: 56, height: 56)
                        VStack(alignment: .leading, spacing: 6) {
                        Text(track.title).font(.headline)
                        Text(track.artist).foregroundStyle(.secondary)
                        Label(statusLabel(track.status), systemImage: track.status == "completed" ? "checkmark.circle.fill" : "arrow.down.circle")
                            .font(.caption)
                        if let percent = track.percent, track.status.contains("downloading") { ProgressView(value: percent, total: 100) }
                        if !track.reason.isEmpty { Text(track.reason).font(.caption).foregroundStyle(.secondary) }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.padding(.vertical, 6)
                }
            } else { Text("Deze import staat niet meer in de recente geschiedenis.") }
        }.navigationTitle("Importdetails")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .refreshable { await store.refresh() }
    }
}

struct ImportView: View {
    @EnvironmentObject private var store: MusicStore
    @State private var link = ""
    @State private var busy = false
    @State private var message: String?
    @State private var error: String?
    @FocusState private var linkFocused: Bool

    var body: some View {
        Form {
            Section {
                TextField("Plak je muzieklink", text: $link, axis: .vertical)
                    .lineLimit(2...4).focused($linkFocused)
                    #if os(iOS)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                    #endif
                    .accessibilityLabel("Muzieklink")
                    .disabled(busy)
                #if os(iOS)
                PasteButton(payloadType: String.self) { values in
                    if let value = values.first { link = value.trimmingCharacters(in: .whitespacesAndNewlines) }
                }.disabled(busy)
                #endif
                Button { submit() } label: {
                    HStack {
                        if busy { ProgressView() } else { Image(systemName: "plus.circle.fill") }
                        Text(busy ? "Import starten…" : "Start import")
                    }.frame(maxWidth: .infinity).frame(minHeight: 30)
                }.buttonStyle(.borderedProminent).controlSize(.large)
                    .disabled(busy || link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } header: {
                Text("Muzieklink")
            } footer: {
                Text("Spotify: track, album of playlist. YouTube en SoundCloud: een losse video of track.")
            }
            if let message {
                Section {
                    Label(message, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    #if os(iOS)
                    Button("Bekijk voortgang", systemImage: "arrow.down.circle") { store.destination = .downloads }
                    #else
                    NavigationLink("Bekijk voortgang") { DownloadsView() }
                    #endif
                }
            }
            if let error {
                Section {
                    Label(error, systemImage: "exclamationmark.circle").foregroundStyle(.red)
                    #if os(iOS)
                    Button("Controleer downloads") { store.destination = .downloads }
                    #endif
                }
            }
            Section("Goed om te weten") {
                Label("Je server downloadt de muziek, ook als je deze app sluit.", systemImage: "server.rack")
                Label("Klaar? Open Bibliotheek om bestanden te bewaren of te delen.", systemImage: "folder")
                Text("Importeer alleen muziek die je mag downloaden.").font(.footnote).foregroundStyle(.secondary)
            }
        }.formStyle(.grouped).navigationTitle("Importeren")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.large)
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Klaar") { linkFocused = false }
            }
        }
        #endif
    }

    private func submit() {
        guard !busy else { return }
        busy = true; error = nil; message = nil; linkFocused = false
        let submittedLink = link.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            defer { busy = false }
            do {
                let _ = try await store.action("submit", form: [.init(name: "url", value: submittedLink)])
                link = ""; message = "Import ontvangen door de server."
                await store.refresh()
            } catch { self.error = error.localizedDescription + " Controleer Downloads voordat je opnieuw importeert." }
        }
    }
}

struct AccountView: View {
    @EnvironmentObject private var store: MusicStore
    @Environment(\.openURL) private var openURL
    @AppStorage("appearance") private var appearance = "system"
    @State private var token = ""
    @State private var chat = ""
    @State private var busy = false
    @State private var error: String?
    @State private var message: String?
    @State private var logoutConfirmation = false

    var body: some View {
        Form {
            Section {
                Label(store.profile?.username ?? "", systemImage: "person.crop.circle.fill")
                LabeledContent("Server", value: URL(string: store.credentials.server)?.host ?? store.credentials.server)
                    .font(.subheadline)
            }
            Section("Weergave") {
                Picker("Thema", selection: $appearance) {
                    Text("Systeem").tag("system")
                    Text("Licht").tag("light")
                    Text("Donker").tag("dark")
                }
            }
            Section("Spotify") {
                Text(store.profile?.spotifyName.map { "Verbonden als \($0)" } ?? "Niet verbonden")
                Button("Spotify koppelen…") {
                    perform("spotify/connect") { response in
                        guard let url = URL(string: response.redirect), url.scheme == "https", url.host == "accounts.spotify.com" else {
                            throw ServerError.message("Ongeldig Spotify-aanmeldadres.")
                        }
                        openURL(url)
                    }
                }.disabled(busy)
                Text("De koppeling opent in je browser. Meld je daar zo nodig aan met hetzelfde dashboardaccount. Keer daarna terug en vernieuw je account.")
                    .font(.caption).foregroundStyle(.secondary)
                if store.profile?.spotifyName != nil {
                    Button("Spotify ontkoppelen", role: .destructive) { perform("spotify/disconnect") }.disabled(busy)
                }
            }
            Section("Telegram") {
                Text(store.profile?.telegramName.map { "Verbonden met @\($0)" } ?? "Niet verbonden")
                SecureField("Bottoken (leeg = huidig token behouden)", text: $token)
                    #if os(iOS)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    #endif
                TextField("Chat-ID", text: $chat)
                    #if os(iOS)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.numbersAndPunctuation)
                    #endif
                Button("Opslaan") {
                    perform("profile/telegram", form: [.init(name: "token", value: token), .init(name: "chat", value: chat)]) { _ in token = "" }
                }.disabled(busy)
                if store.profile?.telegramName != nil {
                    Button("Testbericht sturen") { perform("profile/telegram-test") }.disabled(busy)
                    Button("Telegram ontkoppelen", role: .destructive) { perform("profile/telegram-disconnect") }.disabled(busy)
                }
            }
            Section {
                Button("Account vernieuwen") { Task { await refresh() } }.disabled(busy)
                if busy { ProgressView() }
                if let error { Text(error).foregroundStyle(.red) }
                if let message { Text(message).foregroundStyle(.secondary) }
            }
            Section {
                Button("Uitloggen", role: .destructive) { logoutConfirmation = true }.disabled(busy)
            } footer: {
                Text("Bandje · Je muziek, goed bewaard.")
            }
        }
        .formStyle(.grouped).navigationTitle("Account")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.large)
        .scrollDismissesKeyboard(.interactively)
        #endif
        .refreshable { await refresh() }
        .task { await refresh() }
        .confirmationDialog("Uitloggen bij Bandje?", isPresented: $logoutConfirmation, titleVisibility: .visible) {
            Button("Uitloggen", role: .destructive) { store.logout() }
            Button("Annuleren", role: .cancel) {}
        } message: {
            Text("Je muziek blijft op de server staan. Je hebt je accountgegevens nodig om opnieuw in te loggen.")
        }
    }

    private func refresh() async {
        do {
            store.profile = try await store.server.get(store.credentials, "api/profile")
            chat = store.profile?.telegramChat ?? ""
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    private func perform(_ path: String, form: [URLQueryItem] = [], then: @escaping (ActionResponse) throws -> Void = { _ in }) {
        busy = true; error = nil; message = nil
        Task {
            defer { busy = false }
            do {
                let response = try await store.action(path, form: form)
                try then(response)
                await refresh()
                message = "Verzoek uitgevoerd."
            } catch { self.error = error.localizedDescription }
        }
    }
}
