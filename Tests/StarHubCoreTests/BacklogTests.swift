import StarHubCore
import Testing

@Test func leTarefasStatusESecao() {
    let tasks = Backlog.parse("""
        # Backlog

        ## Fase 1

        | ID | Tarefa | IA | Motivo | Aceite | Status |
        | --- | --- | --- | --- | --- | --- |
        | F1-01 | Criar `a \\| b` | Claude + Você | porque sim | passa | feita |
        | F1-02 | Outra | Gemini | | | bloqueada (cota) |

        Texto no meio.

        ## Cotas

        | Status | Tarefa |
        |---|---|
        | Em revisão | Sem ID |
        | não sei | Ignorada |
        """)

    #expect(tasks.map(\.id) == ["F1-01", "F1-02", "3"])
    #expect(tasks.map(\.status) == [.done, .blocked, .review])
    #expect(tasks[0].title == "Criar `a | b`")
    #expect(tasks[0].provider == .claude)
    #expect(tasks[1].provider == .gemini)
    #expect(tasks.map(\.section) == ["Fase 1", "Fase 1", "Cotas"])
}

@Test func tabelaSemAsColunasNaoViraTarefa() {
    #expect(Backlog.parse("| Token | Valor |\n|---|---|\n| a | b |\n").isEmpty)
}
