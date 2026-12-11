import Foundation

/// Uma janela de limite da assinatura, como a própria CLI informa.
public struct UsageWindow: Equatable, Sendable {
    public let label: String
    public let usedPercent: Int
    public let resetsAt: Date?

    public init(label: String, usedPercent: Int, resetsAt: Date?) {
        self.label = label
        self.usedPercent = usedPercent
        self.resetsAt = resetsAt
    }
}

public struct Usage: Equatable, Sendable {
    public let windows: [UsageWindow]

    public init(windows: [UsageWindow]) { self.windows = windows }

    /// A janela de 5 horas, a que o rodapé mostra.
    public var fiveHour: UsageWindow? { windows.first { $0.label == "5 horas" } }

    /// A semana quase no fim (90% ou mais) precisa aparecer mesmo com as 5 horas folgadas.
    public var weekAlert: UsageWindow? {
        windows.filter { $0.label.hasPrefix("Semana") && $0.usedPercent >= 90 }.max { $0.usedPercent < $1.usedPercent }
    }

    /// Esgotado: quando volta a dar para usar (a última renovação entre as janelas cheias).
    public var blockedUntil: Date? {
        windows.filter { $0.usedPercent >= 100 }.compactMap(\.resetsAt).max()
    }

    /// "2 d 3 h", "2 h 13 min" ou "5 min".
    public static func remaining(until date: Date, from now: Date) -> String {
        let minutes = max(Int((date.timeIntervalSince(now) / 60).rounded(.up)), 0)
        if minutes >= 24 * 60 { return "\(minutes / 1440) d \(minutes % 1440 / 60) h" }
        if minutes >= 60 { return "\(minutes / 60) h \(minutes % 60) min" }
        return "\(minutes) min"
    }
}

/// Lê o limite pelos comandos das próprias CLIs, sem API e sem gastar cota.
public enum UsageReader {
    public struct Unavailable: Error, Equatable, Sendable {
        public let message: String
    }

    public static func read(_ id: ProviderID, executable: URL, environment: [String: String]) async -> Result<Usage, Unavailable> {
        let environment = ShellEnvironment.forCLI(environment)
        // Pasta neutra: a consulta não pode virar a "última conversa" de um projeto.
        let directory = FileManager.default.temporaryDirectory
        do {
            let usage: Usage? = switch id {
            case .claude:
                parseClaude(try await Command.run(
                    executable,
                    ["-p", "/usage", "--output-format", "json", "--no-session-persistence", "--strict-mcp-config"],
                    in: directory, environment: environment, timeout: .seconds(30)).stdout, now: .now)
            case .gemini:
                parseGemini(try await Command.run(
                    executable, ["usage"], in: directory, environment: environment, timeout: .seconds(30)).stdout)
            case .codex:
                parseCodex(try await askCodex("account/rateLimits/read", executable, in: directory, environment: environment))
            }
            if let usage, !usage.windows.isEmpty { return .success(usage) }
        } catch {
            return .failure(Unavailable(message: "Não consegui consultar o \(id.displayName): \(error.localizedDescription)"))
        }
        return .failure(Unavailable(message: "O \(id.displayName) não informou o limite."))
    }

    // MARK: Claude

    /// Só aceita a resposta do comando local `/usage`, que não passa pelo modelo.
    public static func parseClaude(_ output: String, now: Date) -> Usage? {
        guard let json = try? JSONSerialization.jsonObject(with: Data(output.utf8)) as? [String: Any],
              json["local_command"] as? String == "usage", let text = json["result"] as? String
        else { return nil }

        let windows = text.split(separator: "\n").compactMap { line -> UsageWindow? in
            guard let match = line.wholeMatch(
                of: /Current (session|week)(?: \(([^)]*)\))?: (\d+)% used(?: · resets (.+?) \(([^)]+)\))?\s*/)
            else { return nil }
            var label = match.1 == "session" ? "5 horas" : "Semana"
            if let model = match.2, model != "all models" { label += " (\(model))" }
            var reset: Date?
            if let when = match.4, let zone = match.5 {
                reset = claudeDate(String(when), zone: String(zone), now: now)
            }
            return UsageWindow(label: label, usedPercent: Int(match.3) ?? 0, resetsAt: reset)
        }
        return Usage(windows: windows)
    }

    /// "Dec 10 at 10:50pm", "Dec 13 at 6pm" ou só a hora.
    private static func claudeDate(_ text: String, zone: String, now: Date) -> Date? {
        guard let timeZone = TimeZone(identifier: zone) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        guard let match = text.wholeMatch(of: /(?:([A-Z][a-z]{2}) (\d{1,2})(?: at|,) )?(\d{1,2})(?::(\d{2}))?([ap]m)/)
        else { return nil }
        var parts = calendar.dateComponents([.year, .month, .day], from: now)
        if let month = match.1, let day = match.2 {
            let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
            guard let index = months.firstIndex(of: String(month)) else { return nil }
            parts.month = index + 1
            parts.day = Int(day)
        }
        parts.hour = (Int(match.3) ?? 0) % 12 + (match.5 == "pm" ? 12 : 0)
        parts.minute = match.4.flatMap { Int($0) } ?? 0
        guard let date = calendar.date(from: parts) else { return nil }
        if date >= now.addingTimeInterval(-3600) { return date }
        // Passou: é amanhã (só hora) ou no ano que vem (virada de dezembro).
        return calendar.date(byAdding: match.1 == nil ? .day : .year, value: 1, to: date)
    }

    // MARK: Gemini

    /// Linhas separadas por tabulação; os modelos Claude e GPT do `agy` não interessam.
    public static func parseGemini(_ output: String) -> Usage {
        Usage(windows: output.split(separator: "\n").compactMap { line -> UsageWindow? in
            let fields = line.split(separator: "\t").map { $0.trimmingCharacters(in: .whitespaces) }
            guard fields.count >= 3, fields[0].hasPrefix("Gemini"),
                  let left = Int(fields[2].replacingOccurrences(of: "%", with: ""))
            else { return nil }
            let label = fields[1].hasPrefix("Weekly") ? "Semana" : fields[1].hasPrefix("Five Hour") ? "5 horas" : fields[1]
            let reset = fields.count > 3 ? ISO8601DateFormatter().date(from: fields[3]) : nil
            return UsageWindow(label: label, usedPercent: 100 - left, resetsAt: reset)
        })
    }

    // MARK: Codex

    /// A resposta de `account/rateLimits/read` do `codex app-server`.
    public static func parseCodex(_ line: String) -> Usage? {
        guard let json = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
              let result = json["result"] as? [String: Any], let limits = result["rateLimits"] as? [String: Any]
        else { return nil }
        return Usage(windows: ["primary", "secondary"].compactMap { key -> UsageWindow? in
            guard let window = limits[key] as? [String: Any], let used = window["usedPercent"] as? Double else { return nil }
            let minutes = window["windowDurationMins"] as? Int ?? 0
            let label = minutes >= 7 * 1440 ? "Semana" : "\(minutes / 60) horas"
            let reset = (window["resetsAt"] as? Double).map { Date(timeIntervalSince1970: $0) }
            return UsageWindow(label: label, usedPercent: Int(used.rounded()), resetsAt: reset)
        })
    }

    /// E-mail e plano da conta do Codex; vazio se ele não disser.
    static func codexAccount(_ executable: URL, environment: [String: String]) async -> Account {
        guard let line = try? await askCodex(
            "account/read", executable, in: FileManager.default.temporaryDirectory, environment: environment),
            let json = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
            let account = (json["result"] as? [String: Any])?["account"] as? [String: Any]
        else { return Account() }
        return Account(email: account["email"] as? String, plan: (account["planType"] as? String)?.capitalized)
    }

    /// Conversa curta por entrada e saída padrão; o processo termina junto com a consulta.
    private static func askCodex(
        _ method: String, _ executable: URL, in directory: URL, environment: [String: String]
    ) async throws -> String {
        let process = Process()
        let input = Pipe()
        let output = Pipe()
        process.executableURL = executable
        process.arguments = ["app-server", "-c", "check_for_update_on_startup=false"]
        process.currentDirectoryURL = directory
        process.environment = environment
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        // Se o Codex fechar antes de ler, a escrita falha com erro em vez de o sinal derrubar o app.
        // Só neste descritor: ignorar o SIGPIPE no processo seria herdado pelas CLIs.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        let pid = process.processIdentifier
        let watchdog = Task {
            try await Task.sleep(for: .seconds(20))
            kill(pid, SIGKILL)
        }
        defer {
            watchdog.cancel()
            try? input.fileHandleForWriting.close()
            if process.isRunning { process.terminate() }
        }

        let messages = [
            #"{"id":1,"method":"initialize","params":{"clientInfo":{"name":"akalehub","title":"Akale Hub","version":"0.1"}}}"#,
            #"{"method":"initialized"}"#,
            #"{"id":2,"method":""# + method + #"","params":{}}"#,
        ]
        try input.fileHandleForWriting.write(contentsOf: Data((messages.joined(separator: "\n") + "\n").utf8))
        for try await line in output.fileHandleForReading.bytes.lines {
            let json = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any]
            if json?["id"] as? Int == 2 { return line }
        }
        return ""
    }
}
