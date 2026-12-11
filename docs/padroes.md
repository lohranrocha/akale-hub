# Padrões do Akale Hub

O Akale Hub reúne Claude Code, Codex e Antigravity CLI (`agy`, para os modelos Gemini) em torno de projetos. Ele roda as CLIs oficiais com o login das assinaturas de cada pessoa. O desenho está em `docs/arquitetura.md`.

## Regras que nunca mudam

1. **Sem API.** O app nunca usa chaves de API nem SDKs pagos por token das IAs. Uma chave que a pessoa já tenha no ambiente não é removida (é a forma de login que ela escolheu), mas o app avisa que ela cobra por uso. A integração é sempre pelas CLIs oficiais (`claude`, `codex`, `agy`), com o login que o usuário já fez. O Gemini CLI (`gemini`) não é usado.
2. **Nada vai para mais de uma IA por padrão.** Enviar a mesma tarefa para várias IAs só acontece na segunda opinião, com os critérios do documento.
3. **Segredos fora do repositório.** Senhas, tokens e logins das CLIs nunca são commitados nem copiados para backups. Use `.env` local e mantenha `.env` no `.gitignore`.
4. **Nada exposto na internet.** O app não abre porta de rede. Acesso remoto, se vier, precisa ser discutido antes.
5. **Os arquivos são a fonte da verdade.** Tudo o que importa de um projeto fica em Markdown dentro do repositório. Qualquer índice precisa poder ser reconstruído a partir dos arquivos.

## Stack

- App nativo de macOS em Swift 6, com SwiftUI (AppKit onde for preciso). Sem Electron nem interface web.
- Estrutura de pastas, terminal embutido e índice são definidos em `docs/arquitetura.md` (F1-19).
- Regras de negócio separadas da interface, com testes que rodam pela linha de comando.
- Novas dependências precisam de justificativa curta no commit e versão fixada. Prefira poucas e mantidas.

## Mac primeiro

- Nunca escreva caminhos fixos: use as APIs do sistema e a configuração `rootDir` (padrão `~/Akale Hub`).
- Processos são abertos com lista de argumentos, sem montar string de comando.
- A pasta raiz nunca pode ficar dentro de iCloud, OneDrive ou Google Drive. O app avisa se detectar isso.
- O visual segue os tokens de `Sources/Akale HubUI/Theme.swift` e as convenções do macOS (menus, atalhos, janelas).
- Windows e celular ficam fora da primeira versão.

## Projetos gerenciados pelo Akale Hub

Cada projeto vive em `<rootDir>/projetos/<nome>` e é um repositório git com:

- `hub/contexto.md`: fonte única de regras, objetivo e status.
- `hub/backlog.md`: tarefas com a IA recomendada.
- `hub/decisoes.md`: diário de decisões e resumos de sessão.
- `CLAUDE.md` (Claude Code) e `AGENTS.md` (Codex e `agy`): **gerados** a partir de `hub/contexto.md`, com o mesmo conteúdo. Não gere `GEMINI.md`: o `agy` lê `GEMINI.md` e `AGENTS.md` e duplicaria o contexto. Nunca edite à mão; o gerador sobrescreve. Coloque um cabeçalho avisando isso nos arquivos gerados.

## Como integrar uma CLI

Cada CLI é um **provedor** com a mesma interface:

- `detect()`: verifica se a CLI está instalada e retorna versão ou instrução de instalação.
- `openTerminal(projectDir)`: devolve o que o terminal embutido precisa para abrir a CLI na pasta do projeto.
- Chat via ACP fica para uma fase futura.
- Fixe as versões das CLIs e dos adaptadores que foram testadas, e documente no `README`. Atualizações são feitas de propósito, nunca automáticas.

Um provedor novo não pode exigir mudança na interface: se precisar, discuta antes.

O provedor do Gemini é o `agy`, sempre com um modelo Gemini fixado (`--model gemini-…`). O `agy` também oferece modelos Claude e GPT, mas eles nunca são usados por ele: Claude e GPT entram pelas próprias CLIs.

## Sessões e terminal

- Trocar de projeto ou de aba nunca mata o processo. O que acontece ao fechar o app é decidido na F1-19.
- Encerrar uma sessão é sempre uma ação explícita do usuário.

## Git

- Commits pequenos, mensagem em português, no imperativo (`Adiciona detecção do Antigravity CLI`).
- No aceite de cada fase, uma tag anotada (`fase-1`, `fase-2`…) enviada ao GitHub.
- O "Salvar sessão" dos projetos faz commit e push; nunca force push, nunca reescrever histórico.

## Qualidade

- Testes automatizados para as regras de negócio (geração dos arquivos de contexto, detecção de CLIs, caminhos).
- Compilação sem avisos antes de considerar uma tarefa pronta.
- Os testes rodam também no modo do app: `scripts/testar.sh` roda os dois. Já houve erro que só aparecia ali.
- O que puder ser verificado por teste é testado. Teste manual fica para aparência e cliques.
- Toda tarefa termina conferindo os critérios de aceite da fase correspondente no documento.

## Quando parar e perguntar

- Mudança que afeta segurança, autenticação ou exposição de rede.
- Qualquer coisa que exija API paga ou sair das CLIs oficiais.
- Decisão difícil de desfazer (banco, formato dos arquivos `hub/`, interface dos provedores).
- Conflito entre um pedido e estas regras.
