import SwiftUI

@main
struct BandjeApp: App {
    @StateObject private var store = MusicStore()
    @AppStorage("appearance") private var appearance = "system"

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .tint(Color("AccentColor"))
                .preferredColorScheme(appearance == "system" ? nil : appearance == "dark" ? .dark : .light)
                .frame(minWidth: minimumWidth, minHeight: minimumHeight)
        }
    }

    private var minimumWidth: CGFloat? {
        #if os(macOS)
        780
        #else
        nil
        #endif
    }
    private var minimumHeight: CGFloat? {
        #if os(macOS)
        560
        #else
        nil
        #endif
    }
}

@MainActor
final class MusicStore: ObservableObject {
    @Published var destination: Destination = .library
    @Published var credentials = Keychain.load() ?? Credentials()
    @Published var profile: Profile?
    @Published var status = ServerStatus()
    @Published var error: String?
    @Published var busy = false
    let server = Server()

    func connect() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        let accountCredentials = credentials
        do {
            let account: Profile = try await server.get(accountCredentials, "api/profile")
            try Keychain.save(accountCredentials)
            credentials = accountCredentials
            profile = account
            destination = .library
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    func refresh() async {
        let account = credentials
        do {
            let updated: ServerStatus = try await server.get(account, "api/status")
            guard !Task.isCancelled, profile != nil, account.server == credentials.server,
                  account.username == credentials.username, account.password == credentials.password else { return }
            status = updated
            error = nil
        } catch is CancellationError {} catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }

    func action(_ path: String, form: [URLQueryItem] = []) async throws -> ActionResponse {
        try await server.get(credentials, path, form: form)
    }

    func logout() {
        do {
            try Keychain.delete()
            profile = nil
            status = ServerStatus()
            credentials.password = ""
            error = nil
        } catch { self.error = error.localizedDescription }
    }
}
