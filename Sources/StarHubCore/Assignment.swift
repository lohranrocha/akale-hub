import Foundation

/// A parte do gerente que não gasta cota: escolher a IA e escrever a tarefa.
public enum Assignment {
    public struct Rule: Equatable, Sendable {
        public let kind: String
        public let owner: String
    }

    public struct Suggestion: Equatable, Sendable {
        public let provider: ProviderID?
        public let reason: String
    }

    /// A tabela da seção "Roteamento" do `contexto.md`.
    public static func rules(from context: String) -> [Rule] {
        var inside = false
        var rules: [Rule] = []
        for block in Markdown.parse(context) {
            if case .heading(_, let text) = block { inside = text.lowercased().hasPrefix("roteamento") }
            if inside, case .table(_, let rows) = block {
                rules += rows.compactMap { $0.count >= 2 ? Rule(kind: $0[0], owner: $0[1]) : nil }
            }
        }
        return rules
    }

    /// A IA escrita no cartão vale; sem ela, a regra com mais palavras em comum com a tarefa.
    public static func suggest(for task: BacklogTask, rules: [Rule]) -> Suggestion {
        if let provider = task.provider {
            let why = task.reason.isEmpty ? "" : ": \(task.reason)"
            return Suggestion(provider: provider, reason: "Está no cartão\(why)")
        }
        let wanted = words(task.title + " " + task.reason)
        let scored = rules.compactMap { rule -> (Rule, ProviderID, Int)? in
            let text = rule.owner.lowercased()
            guard let provider = ProviderID.allCases.first(where: { text.contains($0.rawValue) }) else { return nil }
            let score = wanted.intersection(words(rule.kind)).count
            return score > 0 ? (rule, provider, score) : nil
        }
        guard let best = scored.max(by: { $0.2 < $1.2 }) else {
            return Suggestion(provider: nil, reason: "Nenhuma regra se aplica. Escolha a IA.")
        }
        return Suggestion(provider: best.1, reason: "Regra de roteamento: \(best.0.kind)")
    }

    private static func words(_ text: String) -> Set<String> {
        let plain = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR"))
        // O começo da palavra basta: "testes" e "testar", "pesquisa" e "pesquisar".
        return Set(plain.split { !$0.isLetter }.filter { $0.count >= 5 }.map { String($0.prefix(5)) })
    }

    /// O texto que a IA recebe. O resto do contexto ela lê dos arquivos do projeto.
    public static func briefing(for task: BacklogTask) -> String {
        var lines = ["Tarefa \(task.id): \(task.title)"]
        if !task.reason.isEmpty { lines.append("Motivo: \(task.reason)") }
        if !task.acceptance.isEmpty { lines.append("Pronto quando: \(task.acceptance)") }
        lines += [
            "",
            "Antes de começar, leia hub/contexto.md, hub/backlog.md e hub/decisoes.md.",
            "Não faça commit nem push: o Akale Hub faz isso ao salvar a sessão.",
            "Ao terminar, mude o status desta tarefa em hub/backlog.md para \"revisão\" e resuma o que mudou em até 5 linhas.",
        ]
        return safe(lines.joined(separator: "\n"))
    }

    /// Se a IA sugerida está esgotada ou com 90% das 5 horas, outra com folga.
    public static func alternative(
        to suggested: ProviderID, available: [ProviderID], usage: [ProviderID: Usage]
    ) -> ProviderID? {
        guard let own = usage[suggested], own.blockedUntil != nil || (own.fiveHour?.usedPercent ?? 0) >= 90 else { return nil }
        let other = reviewer(author: suggested, available: available, usage: usage)
        guard let other, (usage[other]?.fiveHour?.usedPercent ?? 50) < 90 else { return nil }
        return other
    }

    /// Quem revisa: nunca a autora; entre as que podem, a menos usada nas 5 horas.
    public static func reviewer(
        author: ProviderID?, available: [ProviderID], usage: [ProviderID: Usage]
    ) -> ProviderID? {
        available
            .filter { $0 != author && usage[$0]?.blockedUntil == nil }
            .min { (usage[$0]?.fiveHour?.usedPercent ?? 50) < (usage[$1]?.fiveHour?.usedPercent ?? 50) }
    }

    /// O pedido de segunda opinião.
    public static func review(of task: BacklogTask, author: ProviderID?) -> String {
        var lines = ["Segunda opinião sobre a tarefa \(task.id): \(task.title)"]
        if let author { lines.append("Quem fez: \(author.displayName).") }
        if !task.acceptance.isEmpty { lines.append("Pronto quando: \(task.acceptance)") }
        lines += [
            "",
            "Leia hub/contexto.md, hub/backlog.md e hub/decisoes.md. Depois veja o que mudou no projeto: "
                + "os arquivos alterados e ainda não commitados e os últimos commits.",
            "Procure erros, riscos de segurança, perda de dados e o que não cumpre o aceite. Estilo não interessa.",
            "Não altere nenhum arquivo, não faça commit e não escreva um plano de implementação.",
            "Responda com no máximo 8 problemas reais, do mais grave ao menor, cada um com o arquivo, como "
                + "provocar e a correção sugerida. Se estiver tudo certo, diga isso.",
        ]
        return safe(lines.joined(separator: "\n"))
    }

    /// Um projeto que ainda está com o texto de exemplo do modelo.
    public static func needsPlan(context: String) -> Bool {
        context.contains("_Em uma ou duas frases, o que este projeto quer alcançar._")
    }

    /// O roteiro do gerente para um projeto novo.
    public static let planningPrompt = """
        Você é o gerente deste projeto. Comece lendo a pasta hub/.

        Faça uma entrevista curta comigo, uma pergunta por vez, em linguagem simples: o objetivo; para quem é e \
        que problema resolve; o que precisa estar pronto na primeira versão; e as restrições.

        Depois das respostas:
        1. Preencha hub/contexto.md, mantendo os títulos das seções e a tabela de Roteamento.
        2. Escreva em hub/backlog.md as tarefas da primeira fase, na tabela que já existe (ID, Tarefa, IA, Motivo, \
        Aceite, Status "a fazer"), apagando a linha de exemplo. Em IA use Claude, Codex, Gemini ou Você.
        3. Registre em hub/decisoes.md, no topo, o que decidimos na conversa.

        Não edite CLAUDE.md nem AGENTS.md: o Akale Hub gera os dois. Não escreva código, não faça commit e não grave \
        senhas nem tokens em arquivo nenhum.
        """

    /// Sem caracteres de controle: o backlog pode ter vindo de fora, e uma sequência de escape
    /// no terminal poderia sair do texto colado e virar comando.
    public static func safe(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter {
            $0 == "\n" || $0 == "\t" || !($0.properties.generalCategory == .control)
        }))
    }
}
