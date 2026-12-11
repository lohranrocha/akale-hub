import Foundation

/// Roda um programa até o fim, sem shell e sem entrada.
public enum Command {
    public struct Output: Sendable {
        public let status: Int32
        public let stdout: String
        public let stderr: String
    }

    public static func run(
        _ executable: URL, _ arguments: [String], in directory: URL? = nil,
        environment: [String: String], timeout: Duration
    ) async throws -> Output {
        let files = FileManager.default
        // Saída em arquivo: um pipe cheio travaria o processo.
        let scratch = files.temporaryDirectory.appending(path: "starhub-cmd-\(UUID().uuidString)")
        try files.createDirectory(at: scratch, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: scratch) }
        let out = scratch.appending(path: "out")
        let err = scratch.appending(path: "err")
        _ = files.createFile(atPath: out.path(percentEncoded: false), contents: nil)
        _ = files.createFile(atPath: err.path(percentEncoded: false), contents: nil)

        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        if let directory { process.currentDirectoryURL = directory }
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = try FileHandle(forWritingTo: out)
        process.standardError = try FileHandle(forWritingTo: err)

        let finished = AsyncStream<Void> { continuation in
            process.terminationHandler = { _ in continuation.finish() }
        }
        try process.run()
        let pid = process.processIdentifier
        let watchdog = Task {
            try await Task.sleep(for: timeout)
            kill(pid, SIGTERM)
            // Um shell interativo ignora SIGTERM.
            try await Task.sleep(for: .seconds(1))
            kill(pid, SIGKILL)
        }
        // Tarefa à parte: se quem chamou for cancelado, ainda se espera o processo sair.
        // Ler o status antes disso derruba o app.
        await Task.detached { for await _ in finished {} }.value
        watchdog.cancel()

        // Bytes soltos na saída (cores, outro idioma) não podem apagar o resto.
        func read(_ url: URL) -> String {
            String(decoding: (try? Data(contentsOf: url)) ?? Data(), as: UTF8.self)
        }
        return Output(status: process.terminationStatus, stdout: read(out), stderr: read(err))
    }
}
