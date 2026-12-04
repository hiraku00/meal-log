import Foundation

enum APIError: LocalizedError {
    case unauthorized
    case server(status: Int, message: String)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .unauthorized: "接続できません（トークンを確認してください）"
        case .server(let status, let message): message.isEmpty ? "サーバーのエラー（\(status)）" : message
        case .invalidResponse: "応答を読めませんでした"
        }
    }
}

struct DayResponse: Sendable {
    var model: MealsModelDTO
    var data: Data
    var apiVersion: Int?
}

/// 転送には従わない。Access は認証できないとログイン画面へ転送するため、
/// 従うと HTML が 200 で返るうえ、トークンのヘッダーが別のホストに渡る。
private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest) async -> URLRequest? {
        nil
    }
}

struct APIClient: Sendable {
    /// このアプリが読める X-Meal-Api の版
    static let supportedAPIVersion = 1

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        return URLSession(configuration: configuration, delegate: NoRedirect(), delegateQueue: nil)
    }()

    let credentials: Credentials

    func request(path: String, query: [URLQueryItem] = []) -> URLRequest {
        var url = credentials.baseURL.appending(path: path)
        if !query.isEmpty { url.append(queryItems: query) }
        var request = URLRequest(url: url)
        request.setValue(credentials.clientId, forHTTPHeaderField: "CF-Access-Client-Id")
        request.setValue(credentials.clientSecret, forHTTPHeaderField: "CF-Access-Client-Secret")
        return request
    }

    private func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await Self.session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.invalidResponse }
        try Self.check(status: http.statusCode, data: data)
        return (data, http)
    }

    static func check(status: Int, data: Data) throws {
        switch status {
        case 200..<300: return
        case 300..<400, 401, 403: throw APIError.unauthorized
        default:
            let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            throw APIError.server(status: status, message: body?["error"] as? String ?? "")
        }
    }

    func day(_ day: String) async throws -> DayResponse {
        let (data, http) = try await send(request(path: "api/meals", query: [URLQueryItem(name: "date", value: day)]))
        guard let model = try? JSONDecoder().decode(MealsModelDTO.self, from: data) else { throw APIError.invalidResponse }
        return DayResponse(model: model, data: data, apiVersion: http.value(forHTTPHeaderField: "X-Meal-Api").flatMap(Int.init))
    }

    func photo(id: String) async throws -> Data {
        try await send(request(path: "api/meals/photos/\(id)")).0
    }
}
