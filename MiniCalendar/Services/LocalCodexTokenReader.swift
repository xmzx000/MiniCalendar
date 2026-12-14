import Foundation

/// Fallback estimate for this Mac only. Ignores message text, counts token deltas once,
/// and retains the previous counter when a session crosses midnight.
struct LocalCodexTokenReader {
    var root = ProcessInfo.processInfo.environment["CODEX_HOME"].map { URL(fileURLWithPath: $0) }
        ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")

    func tokensToday(now: Date = Date()) -> Int64? {
        let calendar = AppCalendar.gregorian
        let start = calendar.startOfDay(for: now)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return nil }
        var sessionIDs = Set<String>()
        var total: Int64 = 0
        var foundToday = false
        var readable = false
        for folder in ["sessions", "archived_sessions"] {
            guard let enumerator = FileManager.default.enumerator(
                at: root.appendingPathComponent(folder),
                includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
                options: [.skipsHiddenFiles]
            ) else { continue }
            for case let url as URL in enumerator where url.pathExtension == "jsonl" {
                guard let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey]),
                      values.isRegularFile == true,
                      let modified = values.contentModificationDate, modified >= start,
                      let handle = try? FileHandle(forReadingFrom: url) else { continue }
                readable = true
                var accumulator = TokenAccumulator(start: start, end: end)
                var buffer = Data()
                var skipFile = false
                // Stream to keep memory bounded even for long-running tasks.
                while let chunk = try? handle.read(upToCount: 64 * 1024), !chunk.isEmpty {
                    buffer.append(chunk)
                    while let newline = buffer.firstIndex(of: 0x0A) {
                        let line = Data(buffer.prefix(upTo: newline))
                        buffer.removeSubrange(...newline)
                        if let id = accumulator.consume(line) {
                            if !sessionIDs.insert(id).inserted { skipFile = true; break }
                        }
                    }
                    if skipFile { break }
                }
                try? handle.close()
                if !skipFile {
                    let sum = total.addingReportingOverflow(accumulator.total)
                    guard !sum.overflow else { return nil }
                    total = sum.partialValue
                    foundToday = foundToday || accumulator.foundToday
                }
            }
        }
        // Don't claim zero if there are no usable token records for this day.
        return readable && foundToday ? total : nil
    }
}

struct TokenAccumulator {
    let start: Date
    let end: Date
    private var previous: Int64?
    private var sessionStart: Date?
    private(set) var total: Int64 = 0
    private(set) var foundToday = false
    private let formatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
    private let wholeSecondFormatter = ISO8601DateFormatter()

    init(start: Date, end: Date) { self.start = start; self.end = end }

    mutating func consume(_ data: Data) -> String? {
        // Decode only records containing metadata or usage, never store conversation text.
        guard let line = String(data: data, encoding: .utf8),
              line.contains("\"token_count\"") || line.contains("\"session_meta\""),
              let record = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let payload = record["payload"] as? [String: Any] else { return nil }
        if record["type"] as? String == "session_meta" {
            if let timestamp = payload["timestamp"] as? String { sessionStart = parseDate(timestamp) }
            return payload["id"] as? String
        }
        guard record["type"] as? String == "event_msg", payload["type"] as? String == "token_count",
              let info = payload["info"] as? [String: Any],
              let usage = info["total_token_usage"] as? [String: Any],
              let counter = usage["total_tokens"] as? Int64, counter >= 0,
              let timestamp = record["timestamp"] as? String,
              let date = parseDate(timestamp) else { return nil }
        let last = (info["last_token_usage"] as? [String: Any])?["total_tokens"] as? Int64
        let delta: Int64
        if let previous = previous, counter >= previous { delta = counter - previous }
        else { delta = max(0, last ?? 0) }
        previous = counter
        // Forks can contain inherited records from before the new session was created.
        guard date >= start, date < end, sessionStart.map({ date >= $0 }) ?? true else { return nil }
        let sum = total.addingReportingOverflow(delta)
        guard !sum.overflow else { return nil }
        total = sum.partialValue
        foundToday = true
        return nil
    }

    private func parseDate(_ string: String) -> Date? {
        formatter.date(from: string) ?? wholeSecondFormatter.date(from: string)
    }
}

/// Reads Claude Code's local JSONL transcripts without decoding or retaining message text.
/// The result covers this Mac only and is therefore presented as an estimate.
struct LocalClaudeCodeTokenReader {
    var root = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"].map { URL(fileURLWithPath: $0) }
        ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude")

    func tokensToday(now: Date = Date()) -> Int64? {
        let calendar = AppCalendar.gregorian
        let start = calendar.startOfDay(for: now)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start),
              let enumerator = FileManager.default.enumerator(
                at: root.appendingPathComponent("projects"),
                includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
                options: [.skipsHiddenFiles]
              ) else { return nil }

        var tokensByRequest: [String: Int64] = [:]
        var readable = false
        var anonymousIndex = 0
        for case let url as URL in enumerator where url.pathExtension == "jsonl" {
            guard let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey]),
                  values.isRegularFile == true,
                  let modified = values.contentModificationDate, modified >= start,
                  let handle = try? FileHandle(forReadingFrom: url) else { continue }
            readable = true
            var buffer = Data()
            while let chunk = try? handle.read(upToCount: 64 * 1024), !chunk.isEmpty {
                buffer.append(chunk)
                while let newline = buffer.firstIndex(of: 0x0A) {
                    let line = Data(buffer.prefix(upTo: newline))
                    buffer.removeSubrange(...newline)
                    consume(line, source: url.path, start: start, end: end,
                            anonymousIndex: &anonymousIndex, tokensByRequest: &tokensByRequest)
                }
            }
            if !buffer.isEmpty {
                consume(buffer, source: url.path, start: start, end: end,
                        anonymousIndex: &anonymousIndex, tokensByRequest: &tokensByRequest)
            }
            try? handle.close()
        }

        guard readable, !tokensByRequest.isEmpty else { return nil }
        var total: Int64 = 0
        for value in tokensByRequest.values {
            let sum = total.addingReportingOverflow(value)
            guard !sum.overflow else { return nil }
            total = sum.partialValue
        }
        return total
    }

    private func consume(_ data: Data, source: String, start: Date, end: Date,
                         anonymousIndex: inout Int, tokensByRequest: inout [String: Int64]) {
        guard let record = try? JSONDecoder().decode(ClaudeLogRecord.self, from: data),
              record.type == "assistant",
              let timestamp = record.timestamp,
              let date = Self.parseDate(timestamp), date >= start, date < end,
              let usage = record.message?.usage,
              let total = usage.total, total >= 0 else { return }
        anonymousIndex += 1
        let key = record.requestId.map { "request:\($0)" } ?? "line:\(source):\(anonymousIndex)"
        tokensByRequest[key] = max(tokensByRequest[key] ?? 0, total)
    }

    private static func parseDate(_ value: String) -> Date? {
        fractionalFormatter.date(from: value) ?? wholeSecondFormatter.date(from: value)
    }

    private static let fractionalFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
    private static let wholeSecondFormatter = ISO8601DateFormatter()
}

private struct ClaudeLogRecord: Decodable {
    let type: String?
    let timestamp: String?
    let requestId: String?
    let message: ClaudeLogMessage?
}

private struct ClaudeLogMessage: Decodable {
    let usage: ClaudeLogUsage?
}

private struct ClaudeLogUsage: Decodable {
    let inputTokens: Int64?
    let outputTokens: Int64?
    let cacheCreationInputTokens: Int64?
    let cacheReadInputTokens: Int64?

    enum CodingKeys: String, CodingKey {
        case inputTokens = "input_tokens"
        case outputTokens = "output_tokens"
        case cacheCreationInputTokens = "cache_creation_input_tokens"
        case cacheReadInputTokens = "cache_read_input_tokens"
    }

    var total: Int64? {
        let values = [inputTokens ?? 0, outputTokens ?? 0,
                      cacheCreationInputTokens ?? 0, cacheReadInputTokens ?? 0]
        guard values.allSatisfy({ $0 >= 0 }) else { return nil }
        var result: Int64 = 0
        for value in values {
            let sum = result.addingReportingOverflow(value)
            guard !sum.overflow else { return nil }
            result = sum.partialValue
        }
        return result
    }
}
