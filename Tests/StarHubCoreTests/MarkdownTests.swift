import StarHubCore
import Testing

@Test func separaOsBlocos() {
    let blocks = Markdown.parse("""
        <!-- gerado -->
        # Título

        Uma linha
        e a continuação.

        - item **forte**
          que continua
          - [x] feita
        2. segundo
        > citação
        > em duas
        ---
        ```
        # não é título
        ```
        | A | B |
        | --- | :-: |
        | 1 | x \\| y |
        """)

    #expect(blocks == [
        .heading(level: 1, text: "Título"),
        .paragraph("Uma linha e a continuação."),
        .item(.init(depth: 0, marker: .bullet, text: "item **forte** que continua")),
        .item(.init(depth: 1, marker: .task(done: true), text: "feita")),
        .item(.init(depth: 0, marker: .number("2."), text: "segundo")),
        .quote("citação em duas"),
        .rule,
        .code("# não é título"),
        .table(header: ["A", "B"], rows: [["1", "x | y"]]),
    ])
}

@Test func blocoDeCodigoSemFechoNaoTrava() {
    #expect(Markdown.parse("```\nabc") == [.code("abc")])
    #expect(Markdown.parse("<!-- sem fim") == [])
}
