#if os(macOS)
import SwiftUI
import AppKit
import UniformTypeIdentifiers

enum MacStyle {
    static let forest = Color(red: 0.10, green: 0.25, blue: 0.22)
    static let orange = Color(red: 0.84, green: 0.38, blue: 0.20)
    static let canvas = Color(nsColor: .windowBackgroundColor)
    static let card = Color(nsColor: .controlBackgroundColor)
}

struct MacLoginView: View {
    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 28) {
                Spacer()
                MacTapeIllustration().frame(width: 200, height: 180).frame(maxWidth: .infinity).accessibilityHidden(true)
                Spacer()
            }
            .padding(40).frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(.white).background(MacStyle.forest)
            LoginView().frame(maxWidth: .infinity, maxHeight: .infinity).background(MacStyle.canvas)
        }
    }
}

struct MacWorkspaceView: View {
    @EnvironmentObject private var store: MusicStore

    private var activeCount: Int { store.status.transfers.filter(DownloadFilter.active.includes).count }

    var body: some View {
        NavigationSplitView {
            VStack(alignment: .leading, spacing: 26) {
                HStack(spacing: 11) {
                    Image("BandjeIcon").resizable().frame(width: 42, height: 42)
                        .clipShape(RoundedRectangle(cornerRadius: 11)).accessibilityHidden(true)
                    Text("bandje").font(.system(size: 25, weight: .heavy, design: .rounded)).tracking(-1)
                }.padding(.top, 14).padding(.horizontal, 18)

                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Destination.allCases) { destination in
                        Button { store.destination = destination } label: {
                            HStack(spacing: 12) {
                                Image(systemName: destination.icon).font(.system(size: 17)).frame(width: 22)
                                Text(destination.rawValue).font(.system(size: 13, weight: .semibold))
                                Spacer(minLength: 0)
                                if destination == .downloads && activeCount > 0 {
                                    Text("\(activeCount)").font(.system(size: 10, weight: .bold)).monospacedDigit()
                                        .padding(.horizontal, 7).padding(.vertical, 3)
                                        .background(.primary.opacity(0.1), in: Capsule())
                                }
                            }
                            .padding(.horizontal, 14).frame(minHeight: 44)
                            .foregroundStyle(store.destination == destination ? Color.white : Color.primary.opacity(0.7))
                            .background(store.destination == destination ? MacStyle.forest : .clear, in: RoundedRectangle(cornerRadius: 10))
                            .contentShape(RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(store.destination == destination ? .isSelected : [])
                    }
                }.padding(.horizontal, 10)

                Spacer(minLength: 12)
                if let transfer = store.status.transfers.first(where: DownloadFilter.active.includes) {
                    Button { store.destination = .downloads } label: {
                        VStack(alignment: .leading, spacing: 9) {
                            Text(transfer.displayTitle).font(.system(size: 12, weight: .medium)).lineLimit(2)
                            ProgressView(value: transfer.percent, total: 100).tint(MacStyle.orange)
                            Text(statusLabel(transfer.kind)).font(.caption).foregroundStyle(.secondary)
                        }
                        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
                    }.buttonStyle(.plain).padding(.horizontal, 14)
                }
                VStack(alignment: .leading, spacing: 10) {
                    Divider()
                    HStack(spacing: 9) {
                        Image(systemName: "person.crop.circle.fill").font(.title2).foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(store.profile?.username ?? "").font(.system(size: 12, weight: .semibold))
                            Label(store.error == nil ? "Verbonden" : "Verbinding controleren",
                                  systemImage: store.error == nil ? "circle.fill" : "exclamationmark.circle")
                                .font(.system(size: 9)).foregroundStyle(store.error == nil ? Color.secondary : .orange)
                        }
                    }
                }.padding(.horizontal, 18).padding(.bottom, 18)
            }
            .navigationSplitViewColumnWidth(min: 225, ideal: 235, max: 270)
            .background(.ultraThinMaterial)
        } detail: {
            NavigationStack {
                Group {
                    switch store.destination {
                    case .library: LibraryView(folder: "", title: "Bibliotheek")
                    case .downloads: MacActivityView()
                    case .add: ImportView()
                    case .settings: AccountView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(MacStyle.canvas)
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        if store.destination != .add {
                            Button { store.destination = .add } label: { Label("Muziek toevoegen", systemImage: "plus") }
                                .help("Muziek toevoegen (⌘N)")
                        }
                    }
                }
            }
            .id(store.destination)
        }
        .navigationSplitViewStyle(.balanced)
    }
}

struct MacSectionHeading: View {
    let title: String
    var count: Int?
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.system(size: 20, weight: .semibold, design: .rounded))
            Spacer()
            if let count { Text("\(count)").font(.caption).foregroundStyle(.secondary) }
        }.padding(.top, 8)
    }
}

struct MacLibraryHeader: View {
    let title: String
    let total: Int
    let loading: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.system(size: 34, weight: .bold, design: .rounded)).tracking(-1)
            Spacer()
            if !loading {
                Text("\(total) items").font(.system(size: 12, weight: .medium)).monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct MacTapeIllustration: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14).fill(.black.opacity(0.2)).rotationEffect(.degrees(9)).offset(x: 4, y: 10)
            Image("BandjeIcon").resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 16))
                .rotationEffect(.degrees(hovered && !reduceMotion ? -3 : -9))
                .shadow(color: .black.opacity(0.25), radius: 14, x: 0, y: 12)
        }
        .onHover { hovered = $0 }
        .animation(reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.7), value: hovered)
    }
}

struct MacCollectionCard: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let entry: LibraryEntry
    let selecting: Bool
    let selected: Bool
    @State private var hovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Artwork(folder: true, url: entry.artworkURL)
                .aspectRatio(1, contentMode: .fit)
                .overlay(alignment: .bottomLeading) {
                    if !selecting {
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 12, weight: .semibold))
                            .padding(9).background(.ultraThinMaterial, in: Capsule())
                            .padding(12).opacity(hovered ? 1 : 0)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if selecting {
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .font(.title2).foregroundStyle(.white).shadow(radius: 3).padding(12)
                    }
                }
                .shadow(color: .black.opacity(hovered ? 0.20 : 0.10), radius: hovered ? 15 : 6, x: 0, y: hovered ? 8 : 3)
            VStack(alignment: .leading, spacing: 5) {
                Text(entry.name).font(.system(size: 14, weight: .semibold)).lineLimit(2)
                    .foregroundStyle(.primary)
                Text(byteLabel(entry.bytes)).font(.system(size: 11)).monospacedDigit().foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .background(MacStyle.card.opacity(hovered || selected ? 1 : 0), in: RoundedRectangle(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(.primary.opacity(hovered || selected ? 0.09 : 0)) }
        .offset(y: hovered && !reduceMotion && !selecting ? -3 : 0)
        .onHover { hovered = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: hovered)
        .accessibilityElement(children: .combine)
        .accessibilityValue(selecting ? (selected ? "Geselecteerd" : "Niet geselecteerd") : "")
    }
}

struct MacHoverSurface: ViewModifier {
    @State private var hovered = false
    func body(content: Content) -> some View {
        content.background(MacStyle.card.opacity(hovered ? 1 : 0), in: RoundedRectangle(cornerRadius: 10))
            .onHover { hovered = $0 }
    }
}

struct MacImportComposer: View {
    @EnvironmentObject private var store: MusicStore
    @Binding var link: String
    let busy: Bool
    let message: String?
    let error: String?
    let submit: () -> Void
    @State private var targeted = false
    @FocusState private var focused: Bool

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                MacTapeIllustration().frame(width: 140, height: 125).padding(.top, 12).accessibilityHidden(true)
                Text("Muziek toevoegen").font(.system(size: 32, weight: .medium, design: .serif)).tracking(-0.6)

                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        Label("Muzieklink", systemImage: "link").font(.system(size: 12, weight: .medium))
                        Spacer()
                        Button { if let value = NSPasteboard.general.string(forType: .string) { link = value; focused = true } } label: {
                            Label("Plak link", systemImage: "doc.on.clipboard")
                        }.buttonStyle(.borderless).font(.caption).disabled(busy)
                    }.foregroundStyle(.secondary)
                    TextField("Plak of sleep je muzieklink hier…", text: $link, axis: .vertical)
                        .font(.system(size: 17)).lineLimit(2...4).textFieldStyle(.plain)
                        .focused($focused).disabled(busy).accessibilityLabel("Muzieklink")
                    Divider()
                    HStack {
                        Text("Spotify · YouTube · SoundCloud").font(.system(size: 11)).foregroundStyle(.secondary)
                        Spacer()
                        Button(action: submit) {
                            HStack(spacing: 9) {
                                if busy { ProgressView().controlSize(.small) }
                                Text(busy ? "Import starten…" : "Start import")
                                Image(systemName: "arrow.up.right")
                            }.font(.system(size: 13, weight: .semibold)).padding(.horizontal, 14).padding(.vertical, 7)
                        }
                        .buttonStyle(.borderedProminent).tint(MacStyle.forest)
                        .keyboardShortcut(.return, modifiers: .command)
                        .disabled(busy || link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .padding(24).background(MacStyle.card, in: RoundedRectangle(cornerRadius: 18))
                .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(targeted || focused ? Color.accentColor : .primary.opacity(0.1), lineWidth: targeted ? 2 : 1) }
                .shadow(color: .black.opacity(0.05), radius: 20, y: 8)
                .onDrop(of: [.url, .plainText], isTargeted: $targeted) { providers in
                    guard !busy, let provider = providers.first else { return false }
                    if provider.canLoadObject(ofClass: NSURL.self) {
                        _ = provider.loadObject(ofClass: NSURL.self) { value, _ in
                            if let value = value as? URL { Task { @MainActor in link = value.absoluteString } }
                        }
                        return true
                    }
                    guard provider.canLoadObject(ofClass: String.self) else { return false }
                    _ = provider.loadObject(ofClass: String.self) { value, _ in
                        if let value { Task { @MainActor in link = value.trimmingCharacters(in: .whitespacesAndNewlines) } }
                    }
                    return true
                }
                if let message {
                    HStack {
                        Label(message, systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        Spacer()
                        Button("Bekijk voortgang →") { store.destination = .downloads }.buttonStyle(.borderless)
                    }.font(.callout)
                }
                if let error {
                    VStack(alignment: .leading, spacing: 10) {
                        Label(error, systemImage: "exclamationmark.circle").foregroundStyle(.red).textSelection(.enabled)
                        Button("Controleer downloads") { store.destination = .downloads }
                    }.font(.callout).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(maxWidth: 700).padding(40).frame(maxWidth: .infinity)
        }
        .background(MacStyle.canvas)
        .navigationTitle("")
    }
}

struct MacActivityView: View {
    @EnvironmentObject private var store: MusicStore
    @State private var filter = DownloadFilter.active
    @State private var search = ""
    @State private var limit = 100

    private var transfers: [Transfer] {
        store.status.transfers.filter {
            filter.includes($0) && (search.isEmpty || [$0.displayTitle, $0.artist ?? "", $0.name].joined(separator: " ").localizedCaseInsensitiveContains(search))
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(alignment: .bottom) {
                    Text("Downloads").font(.system(size: 34, weight: .bold, design: .rounded)).tracking(-1)
                    Spacer()
                    Button { Task { await store.refresh() } } label: { Image(systemName: "arrow.clockwise") }.help("Downloads vernieuwen")
                }
                HStack(spacing: 14) {
                    metric(filter: .active, symbol: "waveform", color: .accentColor)
                    metric(filter: .completed, symbol: "checkmark.circle", color: .green)
                    metric(filter: .failed, symbol: "exclamationmark.circle", color: .orange)
                }
                if let error = store.error ?? store.status.error {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).font(.callout).textSelection(.enabled)
                }
                if !store.status.runs.isEmpty {
                    MacSectionHeading(title: "Recente imports")
                    ForEach(store.status.runs.prefix(3), id: \.identity) { run in
                        NavigationLink { ImportDetailView(identity: run.identity) } label: {
                            HStack(spacing: 14) {
                                Artwork(folder: true, url: run.artworkURL).frame(width: 46, height: 46)
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(run.name ?? "Muziekimport").font(.system(size: 13, weight: .semibold)).foregroundStyle(.primary)
                                    Text(run.finished ? "Verwerkt" : statusLabel(run.phase)).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if let total = run.total, total > 0 {
                                    VStack(alignment: .trailing, spacing: 5) {
                                        Text("\(run.handled) / \(total) verwerkt").font(.system(size: 10)).foregroundStyle(.secondary)
                                        ProgressView(value: Double(run.handled), total: Double(total)).frame(width: 100)
                                    }
                                }
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                            }.padding(14).background(MacStyle.card, in: RoundedRectangle(cornerRadius: 12))
                        }.buttonStyle(.plain)
                    }
                }
                HStack {
                    Picker("Toon", selection: $filter) {
                        ForEach(DownloadFilter.allCases) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.segmented).frame(maxWidth: 340)
                    Spacer()
                    Text("\(transfers.count) bestanden").font(.caption).foregroundStyle(.secondary)
                }
                LazyVStack(spacing: 0) {
                    ForEach(transfers.prefix(limit)) { transfer in
                        HStack(spacing: 14) {
                            Artwork(folder: false, url: transfer.artworkURL).frame(width: 40, height: 40)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(transfer.displayTitle).font(.system(size: 13, weight: .medium)).lineLimit(2)
                                if let artist = transfer.artist { Text(artist).font(.caption).foregroundStyle(.secondary) }
                                if !transfer.error.isEmpty { Text(transfer.error).font(.caption).foregroundStyle(.red).textSelection(.enabled) }
                            }
                            Spacer(minLength: 20)
                            VStack(alignment: .trailing, spacing: 7) {
                                Text(statusLabel(transfer.kind)).font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(transfer.kind == "failed" ? .orange : .secondary)
                                if transfer.kind == "downloading" {
                                    HStack(spacing: 8) {
                                        ProgressView(value: transfer.percent, total: 100).frame(width: 80)
                                        Text("\(Int(transfer.percent))%").font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }.padding(14).modifier(MacHoverSurface())
                        Divider().padding(.leading, 68)
                    }
                    if transfers.isEmpty {
                        ContentUnavailableView(search.isEmpty ? "Geen downloads" : "Geen resultaten", systemImage: "waveform")
                        HStack {
                            Button("Muziek toevoegen") { store.destination = .add }
                            Button("Open bibliotheek") { store.destination = .library }
                        }.padding(.bottom, 24)
                    }
                }
                if transfers.count > limit { Button("Meer laden") { limit += 100 } }
                NavigationLink("Importgeschiedenis", destination: DownloadsView())
                    .font(.caption).padding(.bottom, 12)
            }.padding(32)
        }
        .background(MacStyle.canvas).navigationTitle("")
        .searchable(text: $search, prompt: "Zoek nummer of artiest")
        .onChange(of: search) { _, _ in limit = 100 }
        .onChange(of: filter) { _, _ in limit = 100 }
    }

    private func metric(filter: DownloadFilter, symbol: String, color: Color) -> some View {
        Button { self.filter = filter } label: {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Image(systemName: symbol).foregroundStyle(color)
                    Spacer()
                    Text("\(store.status.transfers.filter(filter.includes).count)")
                        .font(.system(size: 28, weight: .medium, design: .rounded)).monospacedDigit()
                }
                Text(filter.rawValue).font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
            }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
                .background(MacStyle.card, in: RoundedRectangle(cornerRadius: 14))
                .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(self.filter == filter ? color.opacity(0.5) : .primary.opacity(0.06)) }
                .contentShape(RoundedRectangle(cornerRadius: 14))
        }.buttonStyle(.plain).accessibilityLabel("\(filter.rawValue): \(store.status.transfers.filter(filter.includes).count)")
    }
}
#endif
