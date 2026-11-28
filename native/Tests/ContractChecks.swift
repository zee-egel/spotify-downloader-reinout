import Foundation

@main
struct ContractChecks {
    static func main() throws {
        let server = Server()
        let credentials = Credentials(server: "https://example.com", username: "dj", password: "secret")
        let request = try server.request(credentials, "cleanup", form: [
            .init(name: "path", value: "Album/Track + & é.mp3"),
            .init(name: "path", value: "other.mp3")])
        assert(request.url?.absoluteString == "https://example.com/cleanup")
        assert(request.value(forHTTPHeaderField: "Origin") == "https://example.com")
        assert(request.value(forHTTPHeaderField: "Authorization") == "Basic ZGo6c2VjcmV0")
        let body = String(data: request.httpBody!, encoding: .utf8)!
        assert(body.contains("%2B") && body.contains("%26") && body.components(separatedBy: "path=").count == 3)
        for address in ["http://example.com", "https://user:pass@example.com", "https://example.com/path", "https://example.com?x=y"] {
            do {
                _ = try Credentials(server: address, username: "dj", password: "secret").baseURL
                assertionFailure("Unsafe URL accepted")
            } catch {}
        }
        let page = try JSONDecoder().decode(LibraryPage.self, from: Data(#"{"folder":"","entries":[{"path":"one.mp3","name":"one.mp3","isFolder":false,"bytes":5,"modified":0}],"total":1,"nextOffset":null}"#.utf8))
        assert(page.entries[0].displayTitle == "one" && page.nextOffset == nil)
        let status = try JSONDecoder().decode(ServerStatus.self, from: Data(#"{"runs":[{"submissionId":"x","id":"y","name":null,"phase":"resolving","total":null,"handled":0,"finished":false,"tracks":[]}],"transfers":[],"error":null}"#.utf8))
        assert(status.runs[0].identity == "x")
        assert(status.runs[0].artworkURL == nil)
        assert(spotifyArtworkURL("https://i.scdn.co/image/album") != nil)
        for address in ["http://i.scdn.co/image", "https://evil.test/image", "https://user@i.scdn.co/image", "https://i.scdn.co:8080/image"] {
            assert(spotifyArtworkURL(address) == nil)
        }
        let track = try JSONDecoder().decode(ImportTrack.self, from: Data(#"{"title":"Song","artist":"Artist","status":"completed","reason":"","percent":100,"coverUrl":"https://i.scdn.co/image/album"}"#.utf8))
        assert(track.artworkURL?.host == "i.scdn.co")
        print("Swift contract checks passed")
    }
}
