import Foundation
import Security

struct Credentials: Codable {
    var server = "https://dj.reinout.dance"
    var username = ""
    var password = ""

    var baseURL: URL {
        get throws {
            guard let url = URL(string: server), url.scheme == "https", url.host != nil,
                  url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
                  url.path.isEmpty || url.path == "/", !username.contains(":"),
                  !username.isEmpty, !password.isEmpty else {
                throw ServerError.message("Gebruik een HTTPS-serveradres en vul je accountgegevens in.")
            }
            return url
        }
    }
}

enum ServerError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let text) = self { return text }; return nil }
}

enum Keychain {
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "dance.reinout.discsituation", kSecAttrAccount as String: "server"]
    }

    static func load() -> Credentials? {
        var query = query
        query[kSecReturnData as String] = true
        var value: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &value) == errSecSuccess,
              let data = value as? Data else { return nil }
        return try? JSONDecoder().decode(Credentials.self, from: data)
    }

    static func save(_ credentials: Credentials) throws {
        let data = try JSONEncoder().encode(credentials)
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else {
                throw ServerError.message("Inloggegevens konden niet in de sleutelhanger worden opgeslagen.")
            }
        } else if status != errSecSuccess {
            throw ServerError.message("De sleutelhanger is niet beschikbaar.")
        }
    }

    static func delete() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw ServerError.message("Inloggegevens konden niet worden verwijderd.")
        }
    }
}

// Never follow a server redirect with account credentials or repeat a mutating request.
final class Server: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 45
        config.urlCache = nil
        config.httpCookieStorage = nil
        return URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }()

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func request(_ credentials: Credentials, _ path: String,
                 query: [URLQueryItem] = [], form: [URLQueryItem]? = nil) throws -> URLRequest {
        let base = try credentials.baseURL
        var components = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        components.queryItems = query.isEmpty ? nil : query
        var request = URLRequest(url: components.url!)
        request.setValue("Basic " + Data("\(credentials.username):\(credentials.password)".utf8).base64EncodedString(), forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let form {
            request.httpMethod = "POST"
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            request.setValue(base.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")), forHTTPHeaderField: "Origin")
            var encoded = URLComponents()
            encoded.queryItems = form
            request.httpBody = encoded.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)
        }
        return request
    }

    func check(_ response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else { throw ServerError.message("Ongeldig serverantwoord.") }
        if http.statusCode == 401 { throw ServerError.message("Inloggen mislukt. Controleer je gebruikersnaam en wachtwoord.") }
        guard (200..<300).contains(http.statusCode) else {
            let error = try? JSONDecoder().decode(APIError.self, from: data)
            throw ServerError.message((error?.deleted.map { "\($0) bestanden al verwijderd. " } ?? "") + (error?.error ?? "Serverfout \(http.statusCode). Controleer of de native API is gedeployd."))
        }
    }

    func get<T: Decodable>(_ credentials: Credentials, _ path: String,
                           query: [URLQueryItem] = [], form: [URLQueryItem]? = nil) async throws -> T {
        let (data, response) = try await session.data(for: request(credentials, path, query: query, form: form))
        try check(response, data: data)
        return try JSONDecoder().decode(T.self, from: data)
    }

    func download(_ credentials: Credentials, entry: LibraryEntry) async throws -> URL {
        let (temporary, response) = try await session.download(for: request(credentials, entry.isFolder ? "zip" : "file", query: [.init(name: "path", value: entry.path)]))
        defer { try? FileManager.default.removeItem(at: temporary) }
        // Download error bodies are small; successful audio stays on disk, not in RAM.
        try check(response, data: (response as? HTTPURLResponse)?.statusCode == 200 ? Data() : Data(contentsOf: temporary))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = directory.appendingPathComponent(entry.name + (entry.isFolder ? ".zip" : ""))
        try FileManager.default.moveItem(at: temporary, to: destination)
        return destination
    }
}
