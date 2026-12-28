import Foundation

@main
struct UsageTests {
    static func main() async throws {
        try AntigravityTests.run()
        let decoder = JSONDecoder()
        let rateData = Data(#"{"rateLimits":{"limitId":"other","primary":{"usedPercent":90}},"rateLimitsByLimitId":{"codex":{"primary":{"usedPercent":25,"windowDurationMins":10080},"secondary":{"usedPercent":105,"windowDurationMins":300}}}}"#.utf8)
        let rates = try decoder.decode(CodexRateResponse.self, from: rateData)
        precondition(rates.codex?.primary?.remainingPercent == 75)
        precondition(rates.codex?.primary?.title == "周额度剩余")
        precondition(rates.codex?.secondary?.remainingPercent == 0)
        precondition(rates.codex?.secondary?.title == "5 小时额度剩余")
        let other = try decoder.decode(CodexRateResponse.self, from: Data(#"{"rateLimits":{"limitId":"other","primary":{"usedPercent":5}}}"#.utf8))
        precondition(other.codex == nil, "Must not present a specialized model bucket as the main quota")
        let missing = try decoder.decode(CodexRateResponse.self, from: Data(#"{"rateLimits":{}}"#.utf8))
        precondition(missing.codex?.primary == nil)

        let now = Date.fromTest("2026-08-31T12:00:00Z")
        let official = try decoder.decode(CodexTokenResponse.self, from: Data(#"{"dailyUsageBuckets":[{"startDate":"2026-08-31","tokens":0}]}"#.utf8))
        precondition(official.tokens(for: now) == 0, "An explicit zero is valid")
        let delayed = try decoder.decode(CodexTokenResponse.self, from: Data(#"{"dailyUsageBuckets":[{"startDate":"2026-08-28","tokens":500}]}"#.utf8))
        precondition(delayed.tokens(for: now) == nil, "Missing today is not zero")
        let unavailable = try decoder.decode(CodexTokenResponse.self, from: Data(#"{"dailyUsageBuckets":null}"#.utf8))
        precondition(unavailable.tokens(for: now) == nil)

        let start = Date.fromTest("2026-08-31T00:00:00Z")
        let end = Date.fromTest("2026-09-01T00:00:00Z")
        var counter = TokenAccumulator(start: start, end: end)
        _ = counter.consume(event("2026-08-30T23:59:00Z", total: 1000, last: 1000))
        _ = counter.consume(event("2026-08-31T00:01:00Z", total: 1300, last: 300))
        _ = counter.consume(event("2026-08-31T00:02:00Z", total: 1300, last: 300))
        _ = counter.consume(event("2026-08-31T00:03:00Z", total: 1600, last: 300))
        precondition(counter.total == 600, "Count deltas across midnight; ignore duplicate counters")
        _ = counter.consume(event("2026-08-31T00:04:00Z", total: 50, last: 50))
        precondition(counter.total == 650, "Counter resets must not subtract usage")
        _ = counter.consume(event("2026-09-01T00:00:00Z", total: 200, last: 150))
        precondition(counter.total == 650, "Next-day events are excluded")
        _ = counter.consume(Data("not json".utf8))

        var fork = TokenAccumulator(start: start, end: end)
        _ = fork.consume(metadata("fork", timestamp: "2026-08-31T03:00:00Z"))
        _ = fork.consume(event("2026-08-31T01:00:00Z", total: 1000, last: 1000))
        _ = fork.consume(event("2026-08-31T03:01:00Z", total: 1200, last: 200))
        precondition(fork.total == 200, "Inherited fork records must not be counted")

        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("MiniCalendar-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: temp.appendingPathComponent("sessions"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: temp.appendingPathComponent("archived_sessions"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let app = temp.appendingPathComponent("Codex.app")
        let legacy = app.appendingPathComponent("Contents/Resources/codex")
        let modern = app.appendingPathComponent("Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex")
        precondition(CodexExecutableLocator.executable(in: app) == nil)
        try FileManager.default.createDirectory(at: modern.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to: legacy)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: legacy.path)
        precondition(CodexExecutableLocator.executable(in: app) == legacy)
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to: modern)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: modern.path)
        precondition(CodexExecutableLocator.executable(in: app) == legacy, "Unusable new layout must fall back")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: modern.path)
        precondition(CodexExecutableLocator.executable(in: app) == modern, "Prefer the current desktop layout")
        try FileManager.default.removeItem(at: legacy)
        precondition(CodexExecutableLocator.executable(in: app) == modern, "New releases need no legacy executable")
        try FileManager.default.removeItem(at: modern)
        try FileManager.default.createDirectory(at: modern, withIntermediateDirectories: true)
        precondition(CodexExecutableLocator.executable(in: app) == nil, "A searchable directory is not an executable")
        print("PASS: Codex old/new desktop layouts, precedence, missing and non-executable components")
        let recent = Date()
        let timestamp = ISO8601DateFormatter().string(from: recent)
        var log = metadata("same-session", timestamp: timestamp)
        log.append(10)
        log.append(event(timestamp, total: 150, last: 150))
        log.append(10)
        try log.write(to: temp.appendingPathComponent("sessions/a.jsonl"))
        try log.write(to: temp.appendingPathComponent("archived_sessions/duplicate.jsonl"))
        precondition(LocalCodexTokenReader(root: temp).tokensToday(now: recent) == 150, "Archived duplicates must be counted once")
        precondition(LocalCodexTokenReader(root: temp.appendingPathComponent("missing")).tokensToday(now: recent) == nil)

        let claudeRoot = temp.appendingPathComponent("claude")
        let claudeProject = claudeRoot.appendingPathComponent("projects/example")
        try FileManager.default.createDirectory(at: claudeProject, withIntermediateDirectories: true)
        let yesterday = ISO8601DateFormatter().string(from: recent.addingTimeInterval(-86_400))
        var claudeLog = claudeEvent(timestamp, requestId: "request-1", input: 10, output: 20, cacheCreate: 30, cacheRead: 40)
        claudeLog.append(10)
        claudeLog.append(claudeEvent(timestamp, requestId: "request-1", input: 5, output: 5))
        claudeLog.append(10)
        claudeLog.append(claudeEvent(timestamp, requestId: "request-2", input: 5, output: 6))
        claudeLog.append(10)
        claudeLog.append(claudeEvent(yesterday, requestId: "old", input: 999, output: 999))
        claudeLog.append(10)
        claudeLog.append(Data("not json".utf8))
        try claudeLog.write(to: claudeProject.appendingPathComponent("session.jsonl"))
        precondition(LocalClaudeCodeTokenReader(root: claudeRoot).tokensToday(now: recent) == 111,
                     "Claude logs must include cache tokens, exclude other days and deduplicate request IDs")
        precondition(LocalClaudeCodeTokenReader(root: temp.appendingPathComponent("missing-claude")).tokensToday(now: recent) == nil)

        let executable = temp.appendingPathComponent("fake-codex")
        try #"""
        #!/usr/bin/env python3
        import sys,json
        for line in sys.stdin:
            message=json.loads(line)
            if 'id' not in message: continue
            method=message['method']
            if method=='timeout': continue
            if method=='exit': sys.exit(0)
            if method=='error':
                reply={'id':message['id'],'error':{'code':-32601,'message':'unsupported'}}
            else:
                reply={'id':message['id'],'result':{'ok':True}}
            print(json.dumps({'method':'notification','params':{}}),flush=True)
            # Split a reply across writes to exercise stream framing.
            data=json.dumps(reply)+'\n'
            sys.stdout.write(data[:5]);sys.stdout.flush()
            sys.stdout.write(data[5:]);sys.stdout.flush()
        """#.write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        let client = CodexRPCClient(executable: executable, timeout: 1)
        defer { client.stop() }
        try await client.start()
        async let first = client.request("account/rateLimits/read")
        async let second = client.request("account/usage/read")
        let responses = try await (first, second)
        precondition(!responses.0.isEmpty && !responses.1.isEmpty)
        do { _ = try await client.request("error"); preconditionFailure("Expected remote error") }
        catch CodexRPCClient.ClientError.remote(-32601) {}
        do { _ = try await client.request("timeout"); preconditionFailure("Expected timeout") }
        catch CodexRPCClient.ClientError.timedOut {}
        do { _ = try await client.request("exit"); preconditionFailure("Expected process failure") }
        catch CodexRPCClient.ClientError.unavailable {}
        print("PASS: Codex quota/RPC/local estimates and Claude Code daily token parsing, dates, caches and deduplication")
    }

    static func event(_ timestamp: String, total: Int64, last: Int64) -> Data {
        try! JSONSerialization.data(withJSONObject: ["type": "event_msg", "timestamp": timestamp,
            "payload": ["type": "token_count", "info": ["total_token_usage": ["total_tokens": total],
                "last_token_usage": ["total_tokens": last]]]])
    }

    static func metadata(_ id: String, timestamp: String) -> Data {
        try! JSONSerialization.data(withJSONObject: ["type": "session_meta", "payload": ["id": id, "timestamp": timestamp]])
    }

    static func claudeEvent(_ timestamp: String, requestId: String, input: Int64, output: Int64,
                            cacheCreate: Int64 = 0, cacheRead: Int64 = 0) -> Data {
        try! JSONSerialization.data(withJSONObject: [
            "type": "assistant", "timestamp": timestamp, "requestId": requestId,
            "message": ["usage": [
                "input_tokens": input, "output_tokens": output,
                "cache_creation_input_tokens": cacheCreate, "cache_read_input_tokens": cacheRead
            ]]
        ])
    }
}

private extension Date {
    static func fromTest(_ value: String) -> Date { ISO8601DateFormatter().date(from: value)! }
}
