import SwiftUI

struct DownloadsView: View {
    @EnvironmentObject private var store: MusicStore
    @State private var search = ""
    @State private var filter = "Actief"
    @State private var limit = 100
    @State private var clearConfirmation = false
    @State private var error: String?

    private var transfers: [Transfer] {
        store.status.transfers.filter {
            (filter == "Alles" || (filter == "Gereed" ? $0.kind == "completed" : $0.kind != "completed")) &&
            (search.isEmpty || [$0.name, $0.artist ?? "", $0.title ?? ""].joined(separator: " ").localizedCaseInsensitiveContains(search))
        }
    }

    var body: some View {
        List {
            if let error = error ?? store.error { Text(error).foregroundStyle(.red) }
            if let warning = store.status.error { Text(warning).foregroundStyle(.secondary) }
            Section("Recente imports") {
                ForEach(store.status.runs.filter { search.isEmpty || ($0.name ?? "").localizedCaseInsensitiveContains(search) }, id: \.identity) { run in
                    NavigationLink {
                        ImportDetailView(identity: run.identity)
                    } label: {
                        HStack(spacing: 14) {
                            Artwork(folder: true, url: run.artworkURL).frame(width: 56, height: 56)
                            VStack(alignment: .leading, spacing: 5) {
                                Text(run.name ?? "Muziekimport").font(.headline)
                                Text(run.finished ? "Afgerond" : statusLabel(run.phase)).foregroundStyle(.secondary)
                                if let total = run.total, total > 0 {
                                    ProgressView(value: Double(run.handled), total: Double(total))
                                    Text("\(run.handled) van \(total) verwerkt").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }.padding(.vertical, 6)
                    }
                }
                if store.status.runs.isEmpty { Text("Plak een muzieklink bij Importeren om te beginnen.").foregroundStyle(.secondary) }
            }
            Section {
                Picker("Toon", selection: $filter) {
                    ForEach(["Actief", "Gereed", "Alles"], id: \.self) { Text($0) }
                }.pickerStyle(.segmented)
                ForEach(Array(transfers.prefix(limit).enumerated()), id: \.offset) { _, transfer in
                    HStack(alignment: .top, spacing: 14) {
                        Artwork(folder: false, url: transfer.artworkURL).frame(width: 56, height: 56)
                        VStack(alignment: .leading, spacing: 6) {
                        Text(transfer.title?.isEmpty == false ? transfer.title! : transfer.name).font(.headline)
                        if let artist = transfer.artist, !artist.isEmpty { Text(artist).foregroundStyle(.secondary) }
                        Text(statusLabel(transfer.kind)).font(.caption).foregroundStyle(.secondary)
                        if transfer.kind == "downloading" {
                            ProgressView(value: transfer.percent, total: 100)
                        }
                        if !transfer.error.isEmpty { Text(transfer.error).font(.caption).foregroundStyle(.red) }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.padding(.vertical, 6)
                }
                if transfers.count > limit { Button("Meer laden") { limit += 100 } }
                if transfers.isEmpty { Text("Geen downloads in deze weergave.").foregroundStyle(.secondary) }
            } header: { Text("Downloads · \(transfers.count)") }
        }
        .navigationTitle("Downloads")
        .searchable(text: $search, prompt: "Zoek imports en downloads")
        .refreshable { await store.refresh() }
        .toolbar { Button("Importgeschiedenis verbergen", systemImage: "clock.badge.xmark") { clearConfirmation = true } }
        .confirmationDialog("Importgeschiedenis verbergen? Bestanden en lopende downloads blijven behouden.", isPresented: $clearConfirmation) {
            Button("Geschiedenis verbergen", role: .destructive) {
                Task {
                    do { let _ = try await store.action("clear-history"); await store.refresh() }
                    catch { self.error = error.localizedDescription }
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
                    Text(run.name ?? "Muziekimport").font(.title2.bold())
                    Text(run.finished ? "Afgerond" : statusLabel(run.phase)).foregroundStyle(.secondary)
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
        }.navigationTitle("Import")
    }
}

struct ImportView: View {
    @EnvironmentObject private var store: MusicStore
    @State private var link = ""
    @State private var busy = false
    @State private var message: String?
    @State private var error: String?

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    Image(systemName: "tape.fill").font(.system(size: 56)).foregroundStyle(Color("AccentColor")).accessibilityHidden(true)
                    Text("Maak ruimte voor nieuwe muziek.").font(.largeTitle.bold())
                    Text("Plak een Spotify-track, album of playlist, een YouTube-video of een SoundCloud-track. Je server doet de rest.").foregroundStyle(.secondary)
                }.padding(.vertical)
                TextField("Muzieklink", text: $link)
                    #if os(iOS)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                    #endif
                Button {
                    busy = true; error = nil; message = nil
                    Task {
                        defer { busy = false }
                        do {
                            let _ = try await store.action("submit", form: [.init(name: "url", value: link.trimmingCharacters(in: .whitespacesAndNewlines))])
                            link = ""; message = "Import gestart. Bekijk de voortgang bij Downloads."
                            await store.refresh()
                        } catch { self.error = error.localizedDescription + " Controleer Downloads voordat je opnieuw importeert." }
                    }
                } label: {
                    Label(busy ? "Import starten…" : "Voeg muziek toe", systemImage: "plus")
                }.buttonStyle(.borderedProminent).disabled(busy || link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if busy { ProgressView() }
                if let message { Text(message).foregroundStyle(.green) }
                if let error { Text(error).foregroundStyle(.red) }
            }
            Section {
                Text("Downloads lopen door op je bestaande backend, ook als deze app gesloten is. Importeer alleen muziek die je mag downloaden.").font(.footnote).foregroundStyle(.secondary)
            }
        }.formStyle(.grouped).navigationTitle("Importeren")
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

    var body: some View {
        Form {
            Section("Account") {
                Label(store.profile?.username ?? "", systemImage: "person.crop.circle.fill")
                Text(store.credentials.server).foregroundStyle(.secondary)
                Button("Uitloggen", role: .destructive) { store.logout() }.disabled(busy)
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
                TextField("Chat-ID", text: $chat)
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
        }
        .formStyle(.grouped).navigationTitle("Account")
        .task { await refresh() }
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
