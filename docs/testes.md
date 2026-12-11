# Testes do StarHub

`scripts/testar.sh` roda tudo nos dois modos de compilação. O do app (otimizado) já teve erro que o outro não mostrava.

| Testes opcionais | Comando |
| --- | --- |
| CLIs instaladas de verdade, sem enviar nada | `STARHUB_REAL=1 swift test --filter clisDeVerdade` |
| Enviar ao GitHub de verdade (**cria um commit**; use um repositório de teste) | `STARHUB_PUSH=<url> swift test --filter enviaAoGitHub` |
| Restaurar um projeto do GitHub (só leitura) | `STARHUB_RESTORE=<url> swift test --filter restauraDoGitHub` |
| Imagens das telas | `STARHUB_SNAPSHOTS=<pasta> swift test --filter imagensDasTelas` |

## O que cada funcionalidade tem

| Funcionalidade | Unitário | De ponta a ponta (app com CLIs falsas) |
| --- | --- | --- |
| Pasta raiz, `config.json`, aviso de nuvem | `ConfigTests` | config inválido |
| Criar, listar e abrir projetos | `ProjectsTests` | ciclo completo |
| Detecção das CLIs e ambiente | `ProvidersTests` | ciclo completo |
| Terminal, abas, tela dividida, limite | `ProcessTreeTests` | `AppModelTests`, ciclo completo |
| Continuar última conversa | `ProvidersTests` | `AppModelTests` |
| Contexto e `CLAUDE.md`/`AGENTS.md` | `ContextTests` | rascunho, conflito, ciclo completo |
| Quadro e Markdown | `BacklogTests`, `MarkdownTests` | quadro acompanha o arquivo |
| Salvar sessão | `SessionSaverTests`, `ReviewTests` | ciclo completo, restauração |
| Criar repositório no GitHub | `GitHubTests`, `ReviewTests` | com `gh` falso |
| Limites de uso | `UsageTests` | ciclo completo |
| Gerente: sugestão, tarefa, plano, segunda opinião | `AssignmentTests` | `AppModelTests` |
| Fechar fase e tag | `PhaseTests` | |
| Sair do app (⌘Q) | decisão em `SecurityTests` | |
| Arquivos que apontam para fora do projeto | `SecurityTests` | |

## Só dá para conferir à mão

O app é um pacote Swift sem projeto do Xcode, então não há teste que clique na tela. Ficam de fora:

- cliques, menus, atalhos e as janelas de diálogo (inclusive Salvar sessão e a confirmação de repositório público);
- fechar a janela e reabrir pelo Dock; o ⌘Q durante um envio;
- trocar a pasta pelos Ajustes;
- as notificações do macOS.

## Riscos conhecidos que ficam

- Segredos são reconhecidos por nomes e por formatos conhecidos de chave e token. Uma senha comum escrita num arquivo não é reconhecida.
- Uma IA em execução já tem acesso à pasta e ao terminal. Ela poderia trocar `hub/` por um atalho no instante da gravação, ou configurar um filtro no git do projeto, que rodaria no próximo status.
- Um processo que crie a própria sessão (daemon) escapa do encerramento.
