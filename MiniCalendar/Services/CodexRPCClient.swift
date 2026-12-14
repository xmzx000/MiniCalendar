import Foundation

/// Known desktop layouts, newest first. Only use an executable shipped inside the app.
enum CodexExecutableLocator {
    static func executable(in app: URL) -> URL? {
        for path in [
            "Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex",
            "Contents/Resources/codex"
        ] {
            let candidate = app.appendingPathComponent(path)
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: candidate.path, isDirectory: &isDirectory),
               !isDirectory.boolValue, FileManager.default.isExecutableFile(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }
}

/// A short-lived connection to the installed Codex binary. Only account read methods are used.
/// Authentication stays inside Codex; MiniCalendar never reads its credentials.
// All mutable protocol state and process lifecycle operations are confined to `queue`.
final class CodexRPCClient: @unchecked Sendable {
    enum ClientError: Error { case unavailable, timedOut, invalidResponse, remote(Int) }

    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()
    private let queue = DispatchQueue(label: "MiniCalendar.CodexRPC")
    private var buffer = Data()
    private var nextID = 0
    private var pending: [Int: CheckedContinuation<Data, Error>] = [:]
    private let timeout: TimeInterval

    init(executable: URL, timeout: TimeInterval = 15) {
        self.timeout = timeout
        process.executableURL = executable
        process.arguments = ["app-server"]
        process.currentDirectoryURL = FileManager.default.temporaryDirectory
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
    }

    func start() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                self.output.fileHandleForReading.readabilityHandler = { [weak self] handle in
                    let data = handle.availableData
                    self?.queue.async { [weak self] in self?.receive(data) }
                }
                self.process.terminationHandler = { [weak self] _ in
                    self?.queue.async { [weak self] in self?.failPending(ClientError.unavailable) }
                }
                do {
                    try self.process.run()
                    continuation.resume()
                } catch { continuation.resume(throwing: error) }
            }
        }
        let _: Data = try await request("initialize", params: [
            "clientInfo": ["name": "minicalendar", "version": "1.2.0"],
            "capabilities": ["experimentalApi": true]
        ])
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                do {
                    try self.write(["method": "initialized"])
                    continuation.resume()
                } catch { continuation.resume(throwing: error) }
            }
        }
    }

    func request(_ method: String, params: [String: Any]? = nil) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                guard self.process.isRunning else {
                    continuation.resume(throwing: ClientError.unavailable)
                    return
                }
                self.nextID += 1
                let id = self.nextID
                self.pending[id] = continuation
                var message: [String: Any] = ["id": id, "method": method]
                if let params = params { message["params"] = params }
                do { try self.write(message) }
                catch { self.pending.removeValue(forKey: id)?.resume(throwing: error) }
                self.queue.asyncAfter(deadline: .now() + self.timeout) { [weak self] in
                    self?.pending.removeValue(forKey: id)?.resume(throwing: ClientError.timedOut)
                }
            }
        }
    }

    func stop() {
        queue.async {
            self.output.fileHandleForReading.readabilityHandler = nil
            self.process.terminationHandler = nil
            self.failPending(ClientError.unavailable)
            try? self.input.fileHandleForWriting.close()
            if self.process.isRunning { self.process.terminate() }
        }
    }

    private func write(_ object: [String: Any]) throws {
        var data = try JSONSerialization.data(withJSONObject: object)
        data.append(0x0A)
        try input.fileHandleForWriting.write(contentsOf: data)
    }

    private func receive(_ data: Data) {
        guard !data.isEmpty else { failPending(ClientError.unavailable); return }
        buffer.append(data)
        guard buffer.count <= 8 * 1024 * 1024 else {
            buffer.removeAll()
            failPending(ClientError.invalidResponse)
            return
        }
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer.prefix(upTo: newline)
            buffer.removeSubrange(...newline)
            guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                  let id = object["id"] as? Int,
                  let continuation = pending.removeValue(forKey: id) else { continue }
            if let error = object["error"] as? [String: Any] {
                continuation.resume(throwing: ClientError.remote(error["code"] as? Int ?? -1))
            } else if let result = object["result"],
                      let data = try? JSONSerialization.data(withJSONObject: result) {
                continuation.resume(returning: data)
            } else { continuation.resume(throwing: ClientError.invalidResponse) }
        }
    }

    private func failPending(_ error: Error) {
        let callbacks = pending.values
        pending.removeAll()
        callbacks.forEach { $0.resume(throwing: error) }
    }
}
