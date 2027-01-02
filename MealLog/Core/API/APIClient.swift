import Foundation

enum APIError: LocalizedError {
    case unauthorized
    case server(status: Int, message: String)
    case invalidResponse
    /// 開いた後に、ほかの画面で直されていた（DESIGN §5.5）
    case stale(String)

    var errorDescription: String? {
        switch self {
        case .unauthorized: "接続できません（トークンを確認してください）"
        case .server(let status, let message): message.isEmpty ? "サーバーのエラー（\(status)）" : message
        case .invalidResponse: "応答を読めませんでした"
        case .stale(let message): message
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

    /// 画面を離れて通信を止めたときは、失敗ではなく取り消しとして投げる（URLSession は URLError の -999 で返す）
    private static func load(_ request: URLRequest) async throws -> (Data, URLResponse) {
        do {
            return try await session.data(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        }
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await Self.load(request)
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
            let message = body?["error"] as? String ?? ""
            if status == 409, body?["code"] as? String == "stale" {
                throw APIError.stale(message.isEmpty ? "ほかの画面で直されていました" : message)
            }
            throw APIError.server(status: status, message: message)
        }
    }

    func day(_ day: String) async throws -> DayResponse {
        let (data, http) = try await send(request(path: "api/meals", query: [URLQueryItem(name: "date", value: day)]))
        guard let model = try? JSONDecoder().decode(MealsModelDTO.self, from: data) else { throw APIError.invalidResponse }
        return DayResponse(model: model, data: data, apiVersion: http.value(forHTTPHeaderField: "X-Meal-Api").flatMap(Int.init))
    }

    func history(mealType: String, term: String) async throws -> [HistoryItemDTO] {
        let query = [URLQueryItem(name: "mealType", value: mealType), URLQueryItem(name: "q", value: String(term.prefix(40)))]
        let (data, _) = try await send(request(path: "api/meals/history", query: query))
        guard let decoded = try? JSONDecoder().decode(HistoryDTO.self, from: data) else { throw APIError.invalidResponse }
        return decoded.items
    }

    /// 手元の版と同じなら nil（304）
    func foodsExport(version: String?) async throws -> Data? {
        let query = version.map { [URLQueryItem(name: "version", value: $0)] } ?? []
        var request = request(path: "api/meals/foods/export", query: query)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, response) = try await Self.load(request)
        guard let http = response as? HTTPURLResponse else { throw APIError.invalidResponse }
        if http.statusCode == 304 { return nil }
        try Self.check(status: http.statusCode, data: data)
        return data
    }

    /// 地図リンク（か、リンクを含む共有の文）から店名を読む。保存はしない
    func placeLink(text: String) async throws -> PlaceLinkDTO {
        var request = request(path: "api/meals/place-link")
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["text": String(text.prefix(2000))])
        let (data, _) = try await send(request)
        guard let decoded = try? JSONDecoder().decode(PlaceLinkDTO.self, from: data) else { throw APIError.invalidResponse }
        return decoded
    }

    func json(_ method: String, _ path: String, body: Data? = nil) async throws {
        var request = request(path: path)
        request.httpMethod = method
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        _ = try await send(request)
    }

    func update(id: String, _ update: MealUpdate) async throws {
        try await json("PUT", "api/meals/\(id)", body: try JSONEncoder().encode(update))
    }

    /// answers: 「確かめたいこと」への答え（メモとは別に、前の答えへ足される）
    func reanalyze(id: String, note: String, answers: [QuestionAnswer] = []) async throws {
        var body: [String: Any] = ["action": "reanalyze", "note": note]
        if !answers.isEmpty { body["answers"] = answers.map { ["question": $0.question, "answer": $0.answer] } }
        try await json("POST", "api/meals/\(id)", body: try JSONSerialization.data(withJSONObject: body))
    }

    func deleteMeal(id: String) async throws {
        try await json("DELETE", "api/meals/\(id)")
    }

    func statuses(ids: [String]) async throws -> [MealStatusDTO] {
        struct Response: Decodable { var meals: [MealStatusDTO] }
        let (data, _) = try await send(request(path: "api/meals/status", query: [URLQueryItem(name: "ids", value: ids.joined(separator: ","))]))
        guard let decoded = try? JSONDecoder().decode(Response.self, from: data) else { throw APIError.invalidResponse }
        return decoded.meals
    }

    func picture(_ picture: Picture) async throws -> Data {
        try await send(request(path: picture.path)).0
    }

    @discardableResult
    private func upload(_ method: String, _ path: String, form: Multipart) async throws -> Data {
        var form = form
        var request = request(path: path)
        request.httpMethod = method
        request.setValue(form.contentType, forHTTPHeaderField: "Content-Type")
        request.httpBody = form.finish()
        return try await send(request).0
    }

    /// 記録した食事に写真を足すか、replacing の写真と差し替える
    /// 新しい写真の id を返す
    func putPhoto(mealId: String, jpeg: Data, replacing: String?) async throws -> String {
        struct Response: Decodable { var photoId: String }
        var form = Multipart()
        if let replacing { form.field("replacePhotoId", replacing) }
        form.jpeg("photo", filename: "photo.jpg", jpeg)
        let data = try await upload("POST", "api/meals/\(mealId)/photos", form: form)
        guard let decoded = try? JSONDecoder().decode(Response.self, from: data) else { throw APIError.invalidResponse }
        return decoded.photoId
    }

    func deletePhoto(mealId: String, photoId: String) async throws {
        var request = request(path: "api/meals/\(mealId)/photos", query: [URLQueryItem(name: "photoId", value: photoId)])
        request.httpMethod = "DELETE"
        _ = try await send(request)
    }

    /// 品目の代表の画像を差し替える（過去の食事の写真は変わらない）
    func putItemImage(name: String, jpeg: Data) async throws {
        var form = Multipart()
        form.field("name", name)
        form.jpeg("photo", filename: "item.jpg", jpeg)
        try await upload("PUT", "api/meals/item-images", form: form)
    }
}
