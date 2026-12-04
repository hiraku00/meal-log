import Foundation

/// Mac の scripts/push_connection.sh が Documents に置いた接続情報を Keychain へ移し、ファイルを消す。
enum ConnectionImporter {
    private struct File: Decodable {
        var baseURL: String
        var clientId: String
        var clientSecret: String
    }

    static func parse(_ data: Data) -> Credentials? {
        guard let file = try? JSONDecoder().decode(File.self, from: data) else { return nil }
        return Credentials(baseURL: file.baseURL, clientId: file.clientId, clientSecret: file.clientSecret)
    }

    static func importPending(into store: CredentialStore, directory: URL = .documentsDirectory) -> Credentials? {
        let url = directory.appending(path: "meallog_connection.json")
        guard let data = try? Data(contentsOf: url) else { return nil }
        // 読めない中身でも、secret を端末のファイルに残さない
        guard let credentials = parse(data) else {
            try? FileManager.default.removeItem(at: url)
            return nil
        }
        // Keychain に入らなかったときは、次に開いたときにやり直せるよう残す
        guard (try? store.save(credentials)) != nil else { return nil }
        try? FileManager.default.removeItem(at: url)
        return credentials
    }
}
