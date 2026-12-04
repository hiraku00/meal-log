import Foundation

/// 写真の送信はバックグラウンドの URLSession で行う（アプリを閉じても OS が送り続ける）。
final class UploadService: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    static let identifier = "com.hiraku.MealLog.upload"
    static let shared = UploadService()

    typealias Handler = @MainActor @Sendable (UUID, UploadOutcome) -> Void

    private let lock = NSLock()
    private var bodies: [Int: Data] = [:]
    private var handler: Handler?
    private var systemCompletion: (@MainActor @Sendable () -> Void)?

    private(set) lazy var session: URLSession = {
        let configuration = URLSessionConfiguration.background(withIdentifier: Self.identifier)
        configuration.sessionSendsLaunchEvents = true
        configuration.timeoutIntervalForResource = 86400
        return URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }()

    func start(handler: @escaping Handler) {
        lock.withLock { self.handler = handler }
        _ = session
    }

    func setSystemCompletion(_ completion: @escaping @MainActor @Sendable () -> Void) {
        lock.withLock { systemCompletion = completion }
    }

    func upload(_ request: URLRequest, file: URL, id: UUID) {
        let task = session.uploadTask(with: request, fromFile: file)
        task.taskDescription = id.uuidString
        task.resume()
    }

    func activeIds() async -> Set<UUID> {
        Set(await session.allTasks.compactMap { $0.taskDescription.flatMap(UUID.init) })
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.withLock { bodies[dataTask.taskIdentifier, default: Data()].append(data) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let (body, handler) = lock.withLock { (bodies.removeValue(forKey: task.taskIdentifier) ?? Data(), self.handler) }
        guard let id = task.taskDescription.flatMap(UUID.init) else { return }
        let redirected = task.currentRequest?.url?.host() != task.originalRequest?.url?.host()
        let outcome = UploadOutcome.classify(status: (task.response as? HTTPURLResponse)?.statusCode, body: body,
                                             redirected: redirected, error: error?.localizedDescription)
        Task { @MainActor in handler?(id, outcome) }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        let completion = lock.withLock {
            defer { systemCompletion = nil }
            return systemCompletion
        }
        Task { @MainActor in completion?() }
    }
}
