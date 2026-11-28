import Foundation

struct LibraryPage: Decodable {
    let folder: String
    let entries: [LibraryEntry]
    let total: Int
    let nextOffset: Int?
}

struct LibraryEntry: Decodable, Identifiable {
    let path: String
    let name: String
    let isFolder: Bool
    let bytes: Int64
    let modified: Double
    let title: String?
    let artist: String?
    let coverUrl: String?
    var id: String { path }
    var displayTitle: String { title ?? (isFolder ? name : (name as NSString).deletingPathExtension) }
    var artworkURL: URL? {
        spotifyArtworkURL(coverUrl)
    }
}

struct ServerStatus: Decodable {
    var runs: [ImportRun] = []
    var transfers: [Transfer] = []
    var error: String?
}

struct ImportRun: Decodable, Identifiable {
    let submissionId: String?
    let id: String?
    let name: String?
    let phase: String
    let total: Int?
    let handled: Int
    let finished: Bool
    let tracks: [ImportTrack]
    let coverUrl: String?
    var artworkURL: URL? { spotifyArtworkURL(coverUrl) }
    var identity: String { submissionId ?? id ?? "" }
}

struct ImportTrack: Decodable {
    let title: String
    let artist: String
    let status: String
    let reason: String
    let percent: Double?
    let coverUrl: String?
    var artworkURL: URL? { spotifyArtworkURL(coverUrl) }
}

struct Transfer: Decodable {
    let id: String
    let name: String
    let kind: String
    let percent: Double
    let error: String
    let artist: String?
    let title: String?
    let coverUrl: String?
    var artworkURL: URL? { spotifyArtworkURL(coverUrl) }
}

func spotifyArtworkURL(_ value: String?) -> URL? {
    guard let value, let url = URL(string: value), url.scheme == "https", url.host == "i.scdn.co",
          url.port == nil || url.port == 443, url.user == nil, url.password == nil else { return nil }
    return url
}

struct Profile: Decodable {
    let username: String
    let spotifyName: String?
    let telegramName: String?
    let telegramChat: String?
}

struct CleanupPreview: Decodable, Identifiable {
    let fingerprint: String
    let files: Int
    let folders: Int
    let bytes: Int64
    var id: String { fingerprint }
}

struct ActionResponse: Decodable { let ok: Bool; let redirect: String }
struct APIError: Decodable { let error: String; let deleted: Int? }

func statusLabel(_ value: String) -> String {
    switch value {
    case "completed", "already/duplicate": return "Gereed"
    case "downloading", "youtube downloading": return "Downloaden"
    case "resolving", "submitting", "submitted": return "Muzieklink uitlezen"
    case "queued locally", "queued remotely", "queued", "youtube waiting": return "In de wachtrij"
    case "unavailable", "failed", "no match", "search error", "search timeout": return "Niet beschikbaar"
    case "needs review": return "Controleren"
    case "final": return "Afgerond"
    case "trying another source", "youtube searching": return "Andere bron zoeken"
    default: return "Verwerken"
    }
}

func byteLabel(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}
