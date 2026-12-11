import Foundation

/// Salvar sessão: commit e push do projeto (docs/arquitetura.md, seção 6). Nunca `--force`.
public struct SessionSaver: Sendable {
    public struct ChangedFile: Equatable, Sendable, Identifiable {
        public let path: String
        /// Por que pede confirmação separada; `nil` se não pede.
        public let risk: String?
        public var id: String { path }
    }

    public struct Preview: Equatable, Sendable {
        public let branch: String
        public let files: [ChangedFile]
        public let pendingCommits: Int
        public let hasRemote: Bool
        /// Endereço para onde o envio vai.
        public let destination: String?

        public var riskyPaths: Set<String> { Set(files.filter { $0.risk != nil }.map(\.path)) }
    }

    public enum Commit: Equatable, Sendable {
        case committed(hash: String)
        case nothingToCommit
    }

    public enum Push: Equatable, Sendable {
        case pushed, nothingToPush, noRemote
        case failed(String)
    }

    public struct Result: Equatable, Sendable {
        public let commit: Commit
        public let push: Push

        public init(commit: Commit, push: Push) {
            self.commit = commit
            self.push = push
        }
    }

    public enum Refusal: Error, Equatable, LocalizedError {
        case notRepository, detachedHead, severalDestinations, destinationChanged
        case inProgress(String)
        case riskyFiles([String])

        public var errorDescription: String? {
            switch self {
            case .notRepository: "Esta pasta não é um repositório git."
            case .detachedHead: "O repositório não está em nenhuma branch."
            case .severalDestinations: "O git está configurado para enviar a mais de um endereço. Deixe um só antes de salvar."
            case .destinationChanged: "O destino do envio mudou desde que a lista foi mostrada. Confira e salve de novo."
            case .inProgress(let operation): "Há um \(operation) pela metade. Termine ou desfaça antes de salvar."
            case .riskyFiles(let paths): "Estes arquivos pedem confirmação: \(paths.joined(separator: ", "))."
            }
        }
    }

    private let git: Git
    private let sizeLimit: Int

    public init(git: Git = Git(), sizeLimit: Int = 50_000_000) {
        self.git = git
        self.sizeLimit = sizeLimit
    }

    // MARK: Antes de salvar

    public func preview(_ project: URL) async throws -> Preview {
        let gitDir = try await git.run(["rev-parse", "--absolute-git-dir"], in: project)
        let top = try await git.run(["rev-parse", "--show-prefix"], in: project)
        // Prefixo não vazio: a pasta está dentro de outro repositório, não é o dela.
        guard gitDir.status == 0, top.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw Refusal.notRepository
        }
        let folder = URL(filePath: gitDir.stdout.trimmingCharacters(in: .whitespacesAndNewlines), directoryHint: .isDirectory)
        for (marker, operation) in [
            ("MERGE_HEAD", "merge"), ("rebase-merge", "rebase"), ("rebase-apply", "rebase"),
            ("CHERRY_PICK_HEAD", "cherry-pick"), ("REVERT_HEAD", "revert"),
        ] where FileManager.default.fileExists(atPath: folder.appending(path: marker).path(percentEncoded: false)) {
            throw Refusal.inProgress(operation)
        }

        let branch = try await git.run(["symbolic-ref", "--short", "-q", "HEAD"], in: project)
        guard branch.status == 0 else { throw Refusal.detachedHead }

        // Sem `check`: ele apararia o espaço que faz parte do primeiro estado.
        let status = try await git.run(["status", "--porcelain=v1", "-z", "--untracked-files=all"], in: project)
        guard status.status == 0 else { throw GitError(message: "git status falhou: \(status.stderr)") }

        let name = branch.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        let target = try await target(project, branch: name)
        let range = try await unsent(project, target)
        let count = try await git.run(["rev-list", "--count"] + range, in: project)

        var files = Self.paths(fromStatus: status.stdout).map { ChangedFile(path: $0, risk: risk(of: $0, in: project)) }
        // Um segredo apagado depois continua no histórico que vai ser enviado.
        for path in try await secretsInHistory(project, range: range) {
            files.removeAll { $0.path == path && $0.risk == nil }
            if !files.contains(where: { $0.path == path }) {
                files.append(ChangedFile(path: path, risk: "senha ou chave num commit ainda não enviado"))
            }
        }

        return Preview(
            branch: name,
            files: files,
            pendingCommits: Int(count.stdout.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0,
            hasRemote: target != nil,
            destination: target?.url)
    }

    /// Para onde a branch atual é enviada: o upstream dela ou o `origin`.
    private struct Target {
        let remote: String
        let ref: String
        let url: String
        let hasUpstream: Bool
    }

    private func target(_ project: URL, branch: String) async throws -> Target? {
        func config(_ key: String) async throws -> String? {
            let output = try await git.run(["config", "--get", key], in: project)
            let value = output.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            return output.status == 0 && !value.isEmpty ? value : nil
        }
        let remote = try await config("branch.\(branch).remote")
        let merge = try await config("branch.\(branch).merge")
        let name = remote ?? "origin"
        let url = try await git.run(["remote", "get-url", "--push", "--all", name], in: project)
        guard url.status == 0 else { return nil }
        guard !url.stdout.trimmingCharacters(in: .whitespacesAndNewlines).contains("\n") else {
            throw Refusal.severalDestinations
        }
        return Target(
            remote: name, ref: merge ?? "refs/heads/\(branch)",
            url: url.stdout.trimmingCharacters(in: .whitespacesAndNewlines), hasUpstream: remote != nil && merge != nil)
    }

    /// Os commits que o destino ainda não tem, pelo que o Mac sabe dele (sem usar a rede).
    private func unsent(_ project: URL, _ target: Target?) async throws -> [String] {
        guard let target else { return ["HEAD", "--not", "--remotes"] }
        let tracking = "refs/remotes/\(target.remote)/\(target.ref.replacingOccurrences(of: "refs/heads/", with: ""))"
        let known = try await git.run(["rev-parse", "--verify", "-q", tracking], in: project).status == 0
        return known ? ["HEAD", "--not", tracking] : ["HEAD"]
    }

    private func secretsInHistory(_ project: URL, range: [String]) async throws -> [String] {
        // Sem commit nenhum, não há histórico.
        guard try await git.run(["rev-parse", "--verify", "-q", "HEAD"], in: project).status == 0 else { return [] }
        let log = try await git.run(
            ["log", "--format=", "--name-only", "-z", "--no-renames", "--diff-filter=ACMT", "-m"] + range,
            in: project)
        guard log.status == 0 else { throw GitError(message: "git log falhou: \(log.stderr)") }
        let paths = log.stdout.split(separator: "\0").map { $0.trimmingCharacters(in: .newlines) }
        return Set(paths.filter(Self.looksSecret)).sorted()
    }

    static func looksSecret(_ path: String) -> Bool {
        let name = (path as NSString).lastPathComponent.lowercased()
        return name == ".env" || (name.hasPrefix(".env.") && name != ".env.example")
            || name.hasSuffix(".pem") || name.hasSuffix(".key") || name == "credentials.json" || name == ".npmrc"
    }

    static func paths(fromStatus output: String) -> [String] {
        var fields = output.split(separator: "\0").map(String.init).makeIterator()
        var paths: [String] = []
        while let field = fields.next() {
            guard field.count > 3 else { continue }
            paths.append(String(field.dropFirst(3)))
            // Renomeado ou copiado traz o nome antigo no campo seguinte.
            if field.prefix(2).contains(where: { $0 == "R" || $0 == "C" }) { _ = fields.next() }
        }
        return paths
    }

    private func risk(of path: String, in project: URL) -> String? {
        let secret = Self.looksSecret(path)
        // Apagar um segredo do repositório não precisa de confirmação.
        guard let size = try? project.appending(path: path).resourceValues(forKeys: [.fileSizeKey]).fileSize else {
            return nil
        }
        if secret { return "pode conter senha ou chave" }
        return size > sizeLimit ? "arquivo muito grande" : nil
    }

    // MARK: Salvar

    /// `approvedRisks` são os caminhos que o usuário viu e confirmou.
    /// `destination` é o endereço que o usuário viu; se mudou, nada é feito.
    public func save(
        _ project: URL, message: String, approvedRisks: Set<String> = [], destination: String? = nil, date: Date = .now
    ) async throws -> Result {
        // Relido agora: uma IA pode ter criado arquivos desde que a lista foi mostrada.
        let current = try await preview(project)
        if let destination, current.destination != destination { throw Refusal.destinationChanged }
        let unapproved = current.riskyPaths.subtracting(approvedRisks)
        guard unapproved.isEmpty else { throw Refusal.riskyFiles(unapproved.sorted()) }

        var commit = Commit.nothingToCommit
        let status = try await git.run(["status", "--porcelain"], in: project)
        if !status.stdout.isEmpty {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd HH:mm"
            let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
            let index = URL(filePath: try await git.check(["rev-parse", "--absolute-git-dir"], in: project))
                .appending(path: "index")
            let previous = try? Data(contentsOf: index)
            try await git.check(["add", "-A"], in: project)
            // Confere o que de fato vai no commit: uma IA pode ter criado um arquivo agora há pouco.
            let staged = try await git.run(
                ["diff", "--cached", "--name-only", "-z", "--no-renames", "--diff-filter=ACMT"], in: project)
            let late = staged.stdout.split(separator: "\0").map(String.init)
                .filter { !approvedRisks.contains($0) && risk(of: $0, in: project) != nil }
            if !late.isEmpty {
                if let previous { try previous.write(to: index) }
                throw Refusal.riskyFiles(late.sorted())
            }
            try await git.check(["commit", "-m", text.isEmpty ? "Salva sessão de \(formatter.string(from: date))" : text], in: project)
            commit = .committed(hash: try await git.check(["rev-parse", "--short", "HEAD"], in: project))
        }
        return Result(commit: commit, push: try await push(project, branch: current.branch, approvedRisks: approvedRisks))
    }

    /// Envia exatamente o commit conferido, para a branch dele e só para ela.
    private func push(_ project: URL, branch: String, approvedRisks: Set<String>) async throws -> Push {
        guard let target = try await target(project, branch: branch) else { return .noRemote }
        let head = try await git.check(["rev-parse", "HEAD"], in: project)
        if target.hasUpstream, try await git.check(["rev-list", "--count", "@{upstream}..\(head)"], in: project) == "0" {
            return .nothingToPush
        }
        // Pergunta ao destino o que ele tem; se não der para saber, confere o histórico inteiro.
        let remote = try await git.run(["ls-remote", target.url, target.ref], in: project)
        guard remote.status == 0 else { return .failed(Self.explain(remote)) }
        var range = [head]
        if let known = remote.stdout.split(whereSeparator: \.isWhitespace).first.map(String.init),
           try await git.run(["cat-file", "-e", "\(known)^{commit}"], in: project).status == 0 {
            range += ["--not", known]
        }
        let secrets = try await secretsInHistory(project, range: range).filter { !approvedRisks.contains($0) }
        guard secrets.isEmpty else { throw Refusal.riskyFiles(secrets) }

        let output = try await git.run(
            [
                // Anula configurações que enviariam outras branches ou reescreveriam o destino.
                "-c", "remote.\(target.remote).mirror=false", "push", "--no-follow-tags", target.remote,
                "\(head):\(target.ref)",
            ], in: project)
        guard output.status == 0 else { return .failed(Self.explain(output)) }
        if !target.hasUpstream {
            let name = target.ref.replacingOccurrences(of: "refs/heads/", with: "")
            _ = try await git.run(["branch", "--set-upstream-to=\(target.remote)/\(name)", branch], in: project)
        }
        return .pushed
    }

    static func explain(_ output: Command.Output) -> String {
        let detail = output.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = detail.lowercased()
        let reason = if output.status == SIGTERM || output.status == SIGKILL {
            "O GitHub demorou demais para responder."
        } else if ["authentication failed", "could not read username", "permission denied", "repository not found"]
            .contains(where: lower.contains) {
            "O GitHub recusou o acesso: confira o login e o endereço do repositório."
        } else if lower.contains("[rejected]") || lower.contains("fetch first") {
            "O GitHub tem commits que não estão no Mac. É preciso trazê-los (git pull) antes."
        } else if lower.contains("could not resolve host") || lower.contains("unable to access") {
            "Sem conexão com o GitHub."
        } else {
            "O envio falhou."
        }
        return detail.isEmpty ? reason : "\(reason)\n\(detail)"
    }

    /// Define o `origin` de um projeto que ainda não tem.
    public func setRemote(_ url: String, in project: URL) async throws {
        let url = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Projects.isValid(remote: url) else { throw ProjectError.invalidRemote }
        try await git.check(["remote", "add", "origin", url], in: project)
    }
}
