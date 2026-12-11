# Como contribuir

Ideias, correções e traduções são bem-vindas. Pode escrever em português ou inglês.

## Antes de começar

- Para mudanças grandes (uma IA nova, outro sistema, acesso remoto), abra uma issue primeiro.
- Leia `docs/padroes.md`: sem API paga, nada exposto na internet, e nenhum segredo no repositório.

## Rodar

```bash
scripts/testar.sh               # todos os testes, nos dois modos de compilação
scripts/montar-app.sh --abrir   # monta e abre o app
```

Precisa de macOS 26 ou mais novo e do Xcode.

## Enviar

- Um assunto por pull request, com teste do que mudou.
- Compilação sem avisos e `scripts/testar.sh` passando.
- Não inclua chaves, tokens, e-mails nem caminhos do seu computador.

Ao contribuir, você concorda em publicar a sua parte sob a licença MIT do projeto.
