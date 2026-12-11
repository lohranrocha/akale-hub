import Foundation

public struct ProjectSummary: Identifiable, Hashable, Sendable {
    public let slug: String
    /// Primeiro título `# ` de `hub/contexto.md`; sem ele, o nome da pasta.
    public let name: String
    public let url: URL
    public let hasHub: Bool
    public let isGitRepo: Bool

    public var id: String { slug }
}

public enum ProjectError: Error, Equatable, LocalizedError {
    case invalidName, invalidSlug, invalidRemote, missingGitIdentity, alreadyExists

    public var errorDescription: String? {
        switch self {
        case .invalidName: "Dê um nome de até 100 caracteres, em uma linha."
        case .invalidSlug: "Nome de pasta inválido: use letras minúsculas, números e hífen."
        case .invalidRemote: "URL inválida: use https://, ssh:// ou git@servidor:caminho, sem senha."
        case .missingGitIdentity: "O git ainda não sabe quem você é: configure user.name e user.email."
        case .alreadyExists: "Já existe um projeto com esse nome de pasta."
        }
    }
}

public struct Projects: Sendable {
    private let root: URL
    private let git: Git

    public init(root: URL, git: Git = Git()) {
        self.root = root
        self.git = git
    }

    private var folder: URL { root.appending(path: "projetos", directoryHint: .isDirectory) }

    // MARK: Listar

    public func list() -> [ProjectSummary] {
        let files = FileManager.default
        let entries = (try? files.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
        return entries
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            .map(summary(at:))
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func summary(at url: URL) -> ProjectSummary {
        func exists(_ path: String) -> Bool {
            FileManager.default.fileExists(atPath: url.appending(path: path).path(percentEncoded: false))
        }
        let context = ProjectFiles.read("hub/contexto.md", in: url)
        let title = context?
            .split(whereSeparator: \.isNewline)
            .first { $0.hasPrefix("# ") }
            .map { $0.dropFirst(2).trimmingCharacters(in: .whitespaces) }
        return ProjectSummary(
            slug: url.lastPathComponent,
            name: title.flatMap { $0.isEmpty ? nil : $0 } ?? url.lastPathComponent,
            url: url,
            hasHub: ["hub/contexto.md", "hub/backlog.md", "hub/decisoes.md"].allSatisfy(exists),
            isGitRepo: exists(".git")
        )
    }

    /// `nil` se não for repositório ou se não houver branch atual.
    public func branch(of project: ProjectSummary) async -> String? {
        guard project.isGitRepo, let name = try? await git.check(["branch", "--show-current"], in: project.url) else {
            return nil
        }
        return name.isEmpty ? nil : name
    }

    // MARK: Validar

    private static let reservedSlugs: Set<String> = Set(
        ["con", "prn", "aux", "nul"] + (1...9).flatMap { ["com\($0)", "lpt\($0)"] })

    public static func isValid(slug: String) -> Bool {
        slug.wholeMatch(of: /[a-z0-9][a-z0-9-]{0,62}/) != nil && !reservedSlugs.contains(slug)
    }

    public static func slug(from name: String) -> String {
        let plain = name.folding(options: [.diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX")).lowercased()
        let words = plain.split { !("a"..."z" ~= $0 || "0"..."9" ~= $0) }
        let slug = String(words.joined(separator: "-").prefix(63))
        return slug.hasSuffix("-") ? String(slug.dropLast()) : slug
    }

    /// Sem senha nem token na URL: ela fica gravada em `.git/config`.
    public static func isValid(remote: String) -> Bool {
        remote.wholeMatch(of: /https:\/\/[^\s@\/-][^\s@\/]*\/\S+/) != nil
            || remote.wholeMatch(of: /ssh:\/\/([A-Za-z0-9._][A-Za-z0-9._-]*@)?[A-Za-z0-9][A-Za-z0-9._-]*(:\d+)?\/\S+/) != nil
            || remote.wholeMatch(of: /git@[A-Za-z0-9][A-Za-z0-9._-]*:[^\s-]\S*/) != nil
    }

    // MARK: Criar

    /// Monta tudo numa pasta temporária e só então dá o nome final.
    public func create(name: String, slug: String, remote: String?, date: Date = .now) async throws -> ProjectSummary {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, name.count <= 100, !name.contains(where: \.isNewline) else { throw ProjectError.invalidName }
        guard Self.isValid(slug: slug) else { throw ProjectError.invalidSlug }
        let remote = remote?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let remote, !remote.isEmpty, !Self.isValid(remote: remote) { throw ProjectError.invalidRemote }

        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let destination = folder.appending(path: slug, directoryHint: .isDirectory)
        guard !files.fileExists(atPath: destination.path(percentEncoded: false)) else { throw ProjectError.alreadyExists }

        for key in ["user.name", "user.email"] {
            let value = try await git.run(["config", key], in: folder)
            guard value.status == 0, !value.stdout.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw ProjectError.missingGitIdentity
            }
        }

        let temporary = folder.appending(path: ".criando-\(slug)-\(UUID().uuidString.prefix(8))", directoryHint: .isDirectory)
        do {
            try writeFiles(in: temporary, name: name, date: date)
            try await git.check(["init", "-b", "main"], in: temporary)
            try await git.check(["add", "-A"], in: temporary)
            try await git.check(["commit", "-m", "Cria projeto \(name)"], in: temporary)
            if let remote, !remote.isEmpty {
                try await git.check(["remote", "add", "origin", remote], in: temporary)
            }
            // RENAME_EXCL: nunca sobrescreve uma pasta que tenha surgido no meio.
            guard renamex_np(
                temporary.path(percentEncoded: false), destination.path(percentEncoded: false), UInt32(RENAME_EXCL)) == 0
            else {
                if errno == EEXIST { throw ProjectError.alreadyExists }
                throw CocoaError(.fileWriteUnknown)
            }
        } catch {
            try? files.removeItem(at: temporary)
            throw error
        }
        return summary(at: destination)
    }

    private func writeFiles(in project: URL, name: String, date: Date) throws {
        let files = FileManager.default
        try files.createDirectory(at: project.appending(path: "hub"), withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let today = formatter.string(from: date)

        func filled(_ template: String) throws -> String {
            try Templates.read(template, "md")
                .replacingOccurrences(of: "{{data}}", with: today)
                .replacingOccurrences(of: "{{nome}}", with: name)
        }
        func write(_ content: String, to path: String) throws {
            try Data(content.utf8).write(to: project.appending(path: path), options: .atomic)
        }

        let context = try filled("contexto")
        try write(context, to: "hub/contexto.md")
        try write(filled("backlog"), to: "hub/backlog.md")
        try write(filled("decisoes"), to: "hub/decisoes.md")
        for (file, content) in ContextFiles.generate(from: context) {
            try write(content, to: file)
        }
        try write(Templates.read("gitignore", "txt"), to: ".gitignore")
        try write(Templates.read("gitattributes", "txt"), to: ".gitattributes")
    }
}
