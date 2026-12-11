import Foundation

/// O que a página "novo repositório" do GitHub pergunta.
public struct RepositoryOptions: Equatable, Sendable {
    public var owner = ""
    public var name = ""
    public var description = ""
    public var homepage = ""
    public var isPublic = false
    public var addReadme = false
    /// Nome do modelo de `.gitignore` do GitHub, como "Swift".
    public var gitignore: String?
    /// Chave da licença, como "mit".
    public var license: String?
    public var issues = true
    public var wiki = true

    public init() {}
}

public struct License: Equatable, Sendable, Identifiable {
    public let key: String
    public let name: String
    public var id: String { key }

    public init(key: String, name: String) {
        self.key = key
        self.name = name
    }
}

/// As listas que o formulário oferece.
public struct GitHubCatalog: Equatable, Sendable {
    /// A conta do usuário primeiro, depois as organizações.
    public let owners: [String]
    public let gitignores: [String]
    public let licenses: [License]
}

/// O `gh`, a CLI oficial do GitHub, com o login que o usuário já fez nela.
public struct GitHub: Sendable {
    public struct Failure: Error, Equatable, LocalizedError {
        public let message: String
        public var errorDescription: String? { message }
    }

    private let environment: [String: String]

    public init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        var environment = environment
        // Sem perguntas: não há onde respondê-las.
        environment["GH_PROMPT_DISABLED"] = "1"
        self.environment = environment
    }

    @discardableResult
    private func run(_ arguments: [String]) async throws -> String {
        let executable = (environment["PATH"] ?? "").split(separator: ":")
            .map { ($0 as NSString).appendingPathComponent("gh") }
            .first { FileManager.default.isExecutableFile(atPath: $0) }
        guard let executable else {
            throw Failure(message: "O gh não está instalado. Rode `brew install gh` e depois `gh auth login`.")
        }
        let output = try await Command.run(
            URL(filePath: executable), arguments, environment: environment, timeout: .seconds(60))
        guard output.status == 0 else {
            throw Failure(message: "O GitHub recusou. \(output.stderr.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
        return output.stdout
    }

    private func lines(_ arguments: [String]) async throws -> [String] {
        try await run(arguments).split(whereSeparator: \.isNewline).map(String.init)
    }

    public func catalog() async throws -> GitHubCatalog {
        async let user = lines(["api", "user", "--jq", ".login"])
        async let organizations = lines(["api", "user/orgs", "--jq", ".[].login"])
        async let gitignores = lines(["api", "gitignore/templates", "--jq", ".[]"])
        async let licenses = lines(["api", "licenses", "--jq", #".[] | .key + "\t" + .name"#])
        return try await GitHubCatalog(
            owners: user + organizations,
            gitignores: gitignores,
            licenses: licenses.compactMap { line in
                let parts = line.split(separator: "\t").map(String.init)
                return parts.count == 2 ? License(key: parts[0], name: parts[1]) : nil
            })
    }

    static func problem(in options: RepositoryOptions) -> String? {
        if options.owner.wholeMatch(of: /[A-Za-z0-9][A-Za-z0-9-]*/) == nil { return "Escolha o dono do repositório." }
        if options.name.wholeMatch(of: /[A-Za-z0-9_.][A-Za-z0-9_.-]{0,99}/) == nil || [".", ".."].contains(options.name) {
            return "Nome inválido: use letras sem acento, números, ponto, hífen e sublinhado."
        }
        if !options.homepage.isEmpty, options.homepage.wholeMatch(of: /https?:\/\/\S+/) == nil {
            return "O site precisa começar com http:// ou https://."
        }
        if let key = options.license, key.wholeMatch(of: /[a-z0-9.-]+/) == nil { return "Licença inválida." }
        if let name = options.gitignore, name.wholeMatch(of: /[A-Za-z0-9+._-]+/) == nil { return "Modelo inválido." }
        return nil
    }

    /// Cria o repositório, liga o projeto a ele e acrescenta os arquivos pedidos. O envio fica com o Salvar sessão.
    public func createRepository(_ options: RepositoryOptions, for project: URL, author: String, git: Git) async throws {
        if let problem = Self.problem(in: options) { throw Failure(message: problem) }

        let gitignoreFile = project.appending(path: ".gitignore").path(percentEncoded: false)
        if options.gitignore != nil, FileManager.default.fileExists(atPath: gitignoreFile),
           ProjectFiles.read(".gitignore", in: project) == nil {
            throw Failure(message: "O .gitignore do projeto não pôde ser lido; ele não será substituído.")
        }

        // Os textos vêm antes: se a busca falhar, nada foi criado.
        var license: String?
        if let key = options.license {
            license = try await run(["api", "licenses/\(key)", "--jq", ".body"])
        }
        var ignored: String?
        if let name = options.gitignore {
            ignored = try await run(["api", "gitignore/templates/\(name)", "--jq", ".source"])
        }

        var arguments = [
            "repo", "create", "\(options.owner)/\(options.name)", options.isPublic ? "--public" : "--private",
            "--source=\(project.path(percentEncoded: false))", "--remote=origin",
        ]
        if !options.description.isEmpty { arguments.append("--description=\(options.description)") }
        if !options.homepage.isEmpty { arguments.append("--homepage=\(options.homepage)") }
        if !options.issues { arguments.append("--disable-issues") }
        if !options.wiki { arguments.append("--disable-wiki") }
        if try await isAlreadyCreated(options, for: project, git: git) {
            // Uma tentativa anterior parou depois de criar: só falta o que ficou.
        } else {
            try await run(arguments)
        }

        do {
            try await addFiles(options, license: license, gitignore: ignored, to: project, author: author, git: git)
        } catch {
            throw Failure(message: "O repositório foi criado, mas faltaram os arquivos iniciais. Clique em criar de novo. "
                + error.localizedDescription)
        }
    }

    /// O `origin` do projeto já é o repositório pedido, com a mesma visibilidade.
    private func isAlreadyCreated(_ options: RepositoryOptions, for project: URL, git: Git) async throws -> Bool {
        let origin = try await git.run(["remote", "get-url", "origin"], in: project)
        guard origin.status == 0 else { return false }
        var path = origin.stdout.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if path.hasSuffix(".git") { path.removeLast(4) }
        let wanted = "\(options.owner)/\(options.name)".lowercased()
        guard path == "https://github.com/\(wanted)" || path == "git@github.com:\(wanted)" else { return false }
        let visibility = try await run(
            ["repo", "view", "\(options.owner)/\(options.name)", "--json", "visibility", "--jq", ".visibility"])
        let isPublic = visibility.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == "PUBLIC"
        guard isPublic == options.isPublic else {
            throw Failure(message: "O repositório já existe com outra visibilidade. Ajuste no GitHub ou escolha a mesma.")
        }
        return true
    }

    /// Nunca troca um `README.md` ou `LICENSE` que já exista.
    private func addFiles(
        _ options: RepositoryOptions, license: String?, gitignore: String?, to project: URL, author: String, git: Git
    ) async throws {
        var added: [String] = []
        func create(_ path: String, _ content: String) throws {
            let url = project.appending(path: path)
            if FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) {
                // Escrito por uma tentativa anterior e ainda não commitado: entra agora.
                if ProjectFiles.read(path, in: project) == content { added.append(path) }
                return
            }
            try Data(content.utf8).write(to: url, options: .atomic)
            added.append(path)
        }

        if options.addReadme {
            let description = options.description.isEmpty ? "" : "\n\(options.description)\n"
            try create("README.md", "# \(options.name)\n\(description)")
        }
        if let license {
            let year = String(Calendar(identifier: .gregorian).component(.year, from: .now))
            try create("LICENSE", license
                .replacingOccurrences(of: "[year]", with: year)
                .replacingOccurrences(of: "[fullname]", with: author))
        }
        if let gitignore, let name = options.gitignore {
            // O .gitignore do modelo já protege os segredos; o do GitHub entra depois dele.
            let url = project.appending(path: ".gitignore")
            let current = ProjectFiles.read(".gitignore", in: project) ?? ""
            let marker = "# \(name) (modelo do GitHub)"
            if !current.contains(marker) {
                try Data("\(current)\n\(marker)\n\(gitignore)".utf8).write(to: url, options: .atomic)
            }
            added.append(".gitignore")
        }

        guard !added.isEmpty else { return }
        let pending = try await git.run(["status", "--porcelain", "--"] + added, in: project)
        guard !pending.stdout.isEmpty else { return }
        try await git.check(["add", "--"] + added, in: project)
        // Só estes arquivos: o resto do trabalho segue para o Salvar sessão.
        try await git.check(["commit", "-m", "Adiciona \(added.joined(separator: ", "))", "--"] + added, in: project)
    }
}
