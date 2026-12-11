import Foundation
import StarHubCore
import Testing

private func task(_ title: String, owner: String = "", reason: String = "") -> BacklogTask {
    let table = "| ID | Tarefa | IA | Motivo | Aceite | Status |\n|-|-|-|-|-|-|\n| T1 | \(title) | \(owner) | \(reason) | passa | a fazer |\n"
    return Backlog.parse(table)[0]
}

private let context = """
    # P
    ## Roteamento
    | Tipo de tarefa | IA |
    | --- | --- |
    | Arquitetura, especificação, escrita | Claude |
    | Implementação de código, testes | Codex |
    | Pesquisa e documentos longos | Gemini (pelo `agy`) |
    ## Outra
    | A | B |
    |-|-|
    | pesquisa | Claude |
    """

@Test func aIADoCartaoVale() {
    let suggestion = Assignment.suggest(for: task("Pesquisar preços", owner: "Claude"), rules: Assignment.rules(from: context))
    #expect(suggestion.provider == .claude)
}

@Test(arguments: [
    ("Pesquisar bibliotecas", ProviderID.gemini), ("Implementar o login", .codex), ("Escrever a especificação", .claude),
])
func semIANoCartaoUsaATabela(title: String, expected: ProviderID) {
    let rules = Assignment.rules(from: context)
    #expect(rules.count == 3)
    #expect(Assignment.suggest(for: task(title), rules: rules).provider == expected)
}

@Test func semRegraNaoAdivinha() {
    #expect(Assignment.suggest(for: task("Pintar a sala"), rules: Assignment.rules(from: context)).provider == nil)
}

@Test func textoDaTarefaNaoLevaComandoDeTerminal() {
    let text = Assignment.briefing(for: task("Ver \u{1b}[201~rm -rf x\u{3}"))
    #expect(!text.unicodeScalars.contains { $0 == "\u{1b}" || $0 == "\r" || $0 == "\u{3}" })
    #expect(text.hasPrefix("Tarefa T1: Ver [201~rm -rf x"))
    #expect(text.contains("Pronto quando: passa"))
    // O Enter do terminal (retorno de carro) também sai.
    #expect(Assignment.safe("a\r\nb\u{7}") == "a\nb")
}

private func used(_ percent: Int) -> Usage {
    Usage(windows: [UsageWindow(label: "5 horas", usedPercent: percent, resetsAt: Date(timeIntervalSince1970: 0))])
}

@Test func revisoraNuncaEhAAutoraEPreferemAMaisFolgada() {
    let all = ProviderID.allCases
    let usage: [ProviderID: Usage] = [.claude: used(5), .codex: used(40), .gemini: used(10)]
    #expect(Assignment.reviewer(author: .claude, available: all, usage: usage) == .gemini)
    #expect(Assignment.reviewer(author: .gemini, available: all, usage: usage) == .claude)
    // Esgotada não serve.
    #expect(Assignment.reviewer(author: .claude, available: all, usage: [.gemini: used(100), .codex: used(90)]) == .codex)
    #expect(Assignment.reviewer(author: .claude, available: [.claude], usage: [:]) == nil)
}

@Test func pertoDoLimiteSugereOutra() {
    let usage: [ProviderID: Usage] = [.claude: used(95), .codex: used(40), .gemini: used(92)]
    #expect(Assignment.alternative(to: .claude, available: ProviderID.allCases, usage: usage) == .codex)
    #expect(Assignment.alternative(to: .codex, available: ProviderID.allCases, usage: usage) == nil)
    #expect(Assignment.alternative(to: .claude, available: [.claude, .gemini], usage: usage) == nil)
}
