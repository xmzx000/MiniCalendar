import Foundation

enum AntigravityTests {
    static func run() throws {
        let rows = #"""
        {"userStatus":{"cascadeModelConfigData":{"clientModelConfigs":[
          {"label":"Gemini (High)","quotaInfo":{"remainingFraction":0.75,"resetTime":"2026-12-29T12:00:00Z"}},
          {"label":"Gemini (Low)","quotaInfo":{"remainingFraction":0.75,"resetTime":"2026-12-29T12:00:00.000Z"}},
          {"label":"Claude (Low)","quotaInfo":{"remainingFraction":0}},
          {"label":"Claude (High)","quotaInfo":{"remainingFraction":1}},
          {"label":"No data","quotaInfo":{}},
          {"label":"Boolean","quotaInfo":{"remainingFraction":true}},
          {"label":"Out of range","quotaInfo":{"remainingFraction":1.1}},
          {"label":"Small","quotaInfo":{"remainingFraction":0.003}}
        ]}}}
        """#
        let quotas = try AntigravityQuota.parse(Data(rows.utf8))
        precondition(quotas.map(\.model) == ["Gemini", "Claude (Low)", "Claude (High)", "Small"])
        precondition(quotas.map(\.percentage) == ["75%", "0%", "100%", "<1%"])
        precondition(quotas[0].reset != nil && quotas[1].reset == nil)
        let missing = try AntigravityQuota.parse(Data("{}".utf8))
        precondition(missing.isEmpty)
        precondition((try? AntigravityQuota.parse(Data("bad".utf8))) == nil)
        let request = AntigravityReader.Hub(pid: 1, httpPort: 54321, csrfToken: "fixture").request()
        precondition(request?.url?.host == "127.0.0.1" && request?.url?.port == 54321)
        precondition(request?.httpMethod == "POST" && request?.httpBody == Data("{}".utf8))
        precondition(AntigravityReader.Hub(pid: 1, httpPort: 123456, csrfToken: "bad").request() == nil)
        precondition(AntigravityReader.Hub(pid: 1, httpPort: 4567, csrfToken: "").request() == nil)
        print("PASS: Antigravity quotas, grouping, reset dates, missing data and local requests")
    }
}
