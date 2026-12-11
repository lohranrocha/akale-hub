import Foundation
import StarHubCore
import Testing

private func date(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

@Test func leOLimiteDoClaude() throws {
    let text = "You are currently using your subscription\\n\\nCurrent session: 20% used · resets Dec 10 at 10:50pm (America/Sao_Paulo)\\nCurrent week (all models): 34% used · resets Dec 13 at 6pm (America/Sao_Paulo)\\nCurrent week (Sonnet): 0% used"
    let usage = try #require(UsageReader.parseClaude(
        #"{"local_command":"usage","result":"\#(text)"}"#, now: date("2026-12-10T21:00:00Z")))

    #expect(usage.windows == [
        UsageWindow(label: "5 horas", usedPercent: 20, resetsAt: date("2026-12-11T01:50:00Z")),
        UsageWindow(label: "Semana", usedPercent: 34, resetsAt: date("2026-12-13T21:00:00Z")),
        UsageWindow(label: "Semana (Sonnet)", usedPercent: 0, resetsAt: nil),
    ])
    // O rodapé mostra as 5 horas, mesmo com a semana mais gasta.
    #expect(usage.fiveHour?.usedPercent == 20)
    #expect(usage.weekAlert == nil)
}

@Test func semanaQuaseNoFimAparece() {
    let usage = Usage(windows: [
        UsageWindow(label: "5 horas", usedPercent: 0, resetsAt: nil),
        UsageWindow(label: "Semana", usedPercent: 93, resetsAt: nil),
    ])
    #expect(usage.fiveHour?.usedPercent == 0)
    #expect(usage.weekAlert?.usedPercent == 93)
}

@Test func renovacaoDepoisDaViradaDoAno() throws {
    let usage = try #require(UsageReader.parseClaude(
        #"{"local_command":"usage","result":"Current week (all models): 9% used · resets Jan 2 at 9am (UTC)"}"#,
        now: date("2026-12-30T12:00:00Z")))
    #expect(usage.windows.first?.resetsAt == date("2027-01-02T09:00:00Z"))
}

/// Se `/usage` fosse parar no modelo, a resposta não seria do comando local.
@Test func respostaDoModeloNaoEAceita() {
    #expect(UsageReader.parseClaude(#"{"result":"Current session: 1% used"}"#, now: .now) == nil)
    #expect(UsageReader.parseClaude("erro", now: .now) == nil)
}

@Test func leSoOsModelosGeminiDoAgy() {
    let usage = UsageReader.parseGemini("""
        Gemini Models\tWeekly Limit Remaining\t28%\t2026-12-12T21:51:26Z
        Gemini Models\tFive Hour Limit Remaining\t0%\t2026-12-11T03:16:25Z
        Claude and GPT models\tWeekly Limit Remaining\t100%\t
        """)
    #expect(usage.windows.map(\.usedPercent) == [72, 100])
    #expect(usage.windows.map(\.label) == ["Semana", "5 horas"])
    #expect(usage.blockedUntil == date("2026-12-11T03:16:25Z"))
}

@Test func leOLimiteDoCodex() throws {
    let usage = try #require(UsageReader.parseCodex("""
        {"id":2,"result":{"rateLimits":{"primary":{"usedPercent":22,"windowDurationMins":300,"resetsAt":1796950059},"secondary":{"usedPercent":6,"windowDurationMins":10080,"resetsAt":1797518855}}}}
        """))
    #expect(usage.windows.map(\.label) == ["5 horas", "Semana"])
    #expect(usage.windows.map(\.usedPercent) == [22, 6])
    #expect(usage.blockedUntil == nil)
}

@Test(arguments: [(30.0, "1 min"), (7980.0, "2 h 13 min"), (183_600.0, "2 d 3 h"), (-5.0, "0 min")] as [(Double, String)])
func tempoQueFalta(seconds: Double, expected: String) {
    #expect(Usage.remaining(until: Date(timeIntervalSince1970: seconds), from: Date(timeIntervalSince1970: 0)) == expected)
}
