import SwiftUI
#if os(iOS)
import UserNotifications

@MainActor
final class PushNotifications: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    static var current: PushNotifications?
    var opensDownloads = false
    private var token: String?
    private var registrationError: Error?
    let device: String = {
        if let saved = UserDefaults.standard.string(forKey: "pushDevice") { return saved }
        let value = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        UserDefaults.standard.set(value, forKey: "pushDevice")
        return value
    }()

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        Self.current = self
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        token = deviceToken.map { String(format: "%02x", $0) }.joined()
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        registrationError = error
    }

    func prepare(_ credentials: Credentials, askPermission: Bool) async throws -> String? {
        let center = UNUserNotificationCenter.current()
        var settings = await center.notificationSettings()
        if settings.authorizationStatus == .notDetermined && askPermission {
            _ = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            settings = await center.notificationSettings()
        }
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else {
            try await unregister(credentials)
            return nil
        }
        registrationError = nil
        UIApplication.shared.registerForRemoteNotifications()
        for _ in 0..<100 {
            if token != nil || registrationError != nil { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        if let registrationError { throw registrationError }
        guard let token else { throw ServerError.message("Pushregistratie duurt te lang. Probeer opnieuw.") }
        #if DEBUG
        let environment = "sandbox"
        #else
        let environment = "production"
        #endif
        let _: ActionResponse = try await Server().get(credentials, "api/push/register", form: [
            .init(name: "device", value: device), .init(name: "token", value: token), .init(name: "environment", value: environment)])
        return device
    }

    func unregister(_ credentials: Credentials) async throws {
        let _: ActionResponse = try await Server().get(credentials, "api/push/unregister", form: [.init(name: "device", value: device)])
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        Task { @MainActor in
            Self.current?.opensDownloads = true
            NotificationCenter.default.post(name: .init("openDownloads"), object: nil)
            completionHandler()
        }
    }
}
#endif

@main
struct BandjeApp: App {
    #if os(iOS)
    @UIApplicationDelegateAdaptor(PushNotifications.self) private var push
    #endif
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
        #if os(macOS)
        .defaultSize(width: 1180, height: 800)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Muziek toevoegen") { store.destination = .add }
                    .keyboardShortcut("n", modifiers: .command).disabled(store.profile == nil)
            }
            CommandMenu("Bandje") {
                Button("Bibliotheek") { store.destination = .library }.keyboardShortcut("1", modifiers: .command)
                Button("Downloads") { store.destination = .downloads }.keyboardShortcut("2", modifiers: .command)
                Button("Importeren") { store.destination = .add }.keyboardShortcut("3", modifiers: .command)
                Button("Account") { store.destination = .settings }.keyboardShortcut("4", modifiers: .command)
                Divider()
                Button("Vernieuw downloadstatus") { Task { await store.refresh() } }
                    .keyboardShortcut("r", modifiers: .command).disabled(store.profile == nil)
            }
        }
        #endif
    }

    private var minimumWidth: CGFloat? {
        #if os(macOS)
        940
        #else
        nil
        #endif
    }
    private var minimumHeight: CGFloat? {
        #if os(macOS)
        640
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
            #if os(iOS)
            if PushNotifications.current?.opensDownloads == true {
                destination = .downloads
                PushNotifications.current?.opensDownloads = false
            }
            _ = try await PushNotifications.current?.prepare(accountCredentials, askPermission: false)
            #endif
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

    func logout() async {
        do {
            #if os(iOS)
            try await PushNotifications.current?.unregister(credentials)
            #endif
            try Keychain.delete()
            profile = nil
            status = ServerStatus()
            credentials.password = ""
            error = nil
        } catch { self.error = error.localizedDescription }
    }
}
