import Foundation
import StarHubCore
import Testing

private func isRunning(_ pid: pid_t) -> Bool {
    // `kill(pid, 0)` também aceita zumbi; o `ps` diz o estado.
    let process = Process()
    let pipe = Pipe()
    process.executableURL = URL(filePath: "/bin/ps")
    process.arguments = ["-o", "stat=", "-p", "\(pid)"]
    process.standardOutput = pipe
    try? process.run()
    let state = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        .trimmingCharacters(in: .whitespacesAndNewlines)
    return !state.isEmpty && !state.hasPrefix("Z")
}

@Test func encerraTambemFilhoQueIgnoraOAviso() async throws {
    let process = Process()
    let pipe = Pipe()
    process.executableURL = URL(filePath: "/bin/sh")
    // Um neto que ignora SIGHUP, como um servidor deixado por uma CLI.
    process.arguments = ["-c", "(trap '' HUP; exec sleep 60) & echo $!; wait"]
    process.standardOutput = pipe
    try process.run()
    let line = String(decoding: pipe.fileHandleForReading.availableData, as: UTF8.self)
    let child = try #require(pid_t(line.trimmingCharacters(in: .whitespacesAndNewlines)))
    #expect(isRunning(child))

    await ProcessTree.terminate(process.processIdentifier, grace: .milliseconds(300))
    process.waitUntilExit()
    try await Task.sleep(for: .milliseconds(100))

    #expect(!isRunning(child))
}
