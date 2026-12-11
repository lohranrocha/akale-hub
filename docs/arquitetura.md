# Arquitetura do Akale Hub (Fase 1, app para Mac)

Como o app para macOS é construído. Os nomes internos (`StarHubCore`, `StarHubUI`, variáveis `STARHUB_*`) são do nome antigo do projeto.

## Visão geral

```
Akale Hub.app (um processo, SwiftUI)
 ├─ Interface: projetos, abas e terminal dividido, Quadro, contexto, Salvar sessão
 └─ StarHubCore (sem interface, testável)
      ├─ arquivos  ─▶ <rootDir>/projetos/<slug>  (git + hub/)
      ├─ git       ─▶ /usr/bin/git ─▶ GitHub privado
      └─ sessões   ─▶ terminal (PTY) ─▶ claude · codex · agy
```

Não há servidor, porta de rede, login nem banco de dados.

## 1. Código

```
Package.swift
Sources/StarHubCore/   regras: config, projetos, contexto, git, provedores, ambiente
Sources/StarHub/       app: telas, janelas, menus, terminal
Tests/StarHubCoreTests/
scripts/montar-app.sh  compila, monta Akale Hub.app, assina para uso local
```

- **Pacote Swift, sem arquivo de projeto do Xcode.** Tudo é texto, compila e testa pela linha de comando (`swift build`, `swift test`), e o código pode ser lido no VS Code. O script monta o `.app` com ícone, `Info.plist` e os pacotes de recursos (`*.bundle`, onde ficam os modelos) em `Contents/Resources`, e abre o app montado para conferir.
- **macOS 26 ou mais novo** e Swift 6 com checagem estrita de concorrência.
- **Uma dependência:** [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) (MIT), o terminal, com versão exata fixada na F1-09 (hoje 1.99.6).
- **Sem sandbox da App Store:** o app precisa executar as CLIs e o git. Sem conta paga e sem distribuição. A assinatura usa um certificado local criado uma vez no Acesso às Chaves; assinatura avulsa (`-s -`) faria o macOS esquecer as permissões a cada compilação.
- Precisa do **Xcode** instalado (testado: só com as ferramentas de linha de comando, `@State` e os testes não compilam).
- **Concorrência:** estado da interface e das sessões no `@MainActor`; modelos e provedores `Sendable`; git e detecção rodam de forma assíncrona, sem `waitUntilExit()`.

## 2. Pastas e configuração

```
<rootDir>/                 padrão: ~/StarHub
  projetos/<slug>/         um repositório git por projeto
  config/config.json       versões e modelo fixados, limite de sessões, linhas de rolagem
```

- A pasta raiz é escolhida nos Ajustes do app (guardada nas preferências do macOS). A variável `STARHUB_ROOT` tem prioridade, para desenvolver numa raiz separada.
- **Pasta sincronizada:** o app resolve atalhos do caminho (`realpath`) e compara o texto com `~/Library/Mobile Documents`, `~/Library/CloudStorage`, `~/Dropbox`, `~/Desktop` e `~/Documents`, sem abrir essas pastas. Se bater, mostra um aviso fixo e não bloqueia.
- **Sem índice:** a lista de projetos é lida das pastas ao abrir e quando algo muda. Com dezenas de projetos, isso é instantâneo.
- `config.json` inválido: o app diz qual campo está errado e usa os padrões, sem sobrescrever o arquivo.

## 3. As três CLIs

```swift
protocol Provider {
    var id: ProviderID { get }                     // claude, codex, gemini (gemini abre o agy)
    func detect() async -> DetectResult            // instalada + versão, ausente + como instalar, ou erro
    func launch(in project: URL, resume: Bool) throws -> TerminalLaunch  // executável, argumentos, ambiente, pasta
}
```

- **Ambiente:** um app aberto pelo Dock não recebe o `PATH` do terminal. Ao iniciar, o app lê o ambiente do shell de login (`$SHELL -ilc`, sem entrada, saída de `env -0` entre marcadores, limite de 5 s). Se falhar, tenta `-lc` e depois os locais comuns (`~/.local/bin`, `/opt/homebrew/bin`, `/usr/local/bin`), e avisa. A pasta do projeto vale só para o processo da CLI, nunca muda a do app.
- **Chaves de API:** o app não usa nenhuma por conta própria e não esconde as que a pessoa tenha (exigência dos termos para um app distribuído; decisão de 2026-12-10). Quando há uma, avisa no topo da janela e na aba da IA, só pelo nome da variável. Saem do ambiente apenas as marcas de sessão do Claude Code e as variáveis `STARHUB_*`.
- **Versões:** atualização automática desligada (`DISABLE_AUTOUPDATER=1`, `AGY_CLI_DISABLE_AUTO_UPDATE=true`). Só versão mais antiga que a testada gera aviso (mais nova é o normal para quem acabou de instalar); nunca bloqueia.
- **Gemini:** sempre `agy --model gemini-…`; modelo que não comece com `gemini-` é recusado.
- **Codex sem servidor compartilhado:** sempre `--no-daemon`. Sem isso, o Codex deixa um processo em segundo plano, que sobrevive ao app e se atualiza sozinho (visto na F1-09).
- **Codex sem pergunta de atualização:** `-c check_for_update_on_startup=false`.
- **Retomar:** `claude --continue`, `codex resume --last`, `agy --continue`. Os três comandos existem nas versões testadas; se o `--continue` do `agy` retoma a conversa da pasta certa fica para a F1-09.

## 4. Sessões e terminal

- As sessões pertencem ao app, não à tela. Trocar de projeto ou de aba esconde o terminal sem matar o processo nem perder a rolagem.
- Uma sessão por projeto e CLI, até 6 no total (configurável).
- **Terminal comum** (pedido em 2026-12-10): uma aba com o shell do usuário na pasta do projeto, uma por projeto, com o mesmo ambiente das CLIs. Segue as mesmas regras de encerramento e conta no limite.
- **Fechar a janela não é sair:** como em outros apps de Mac, o Akale Hub continua no Dock e as IAs continuam. A janela é única.
- **Sair (⌘Q) para as IAs:** com sessões rodando, o app pede confirmação ("Sair e encerrar 2 IAs?").
- **Desligar o Mac ou encerrar a sessão do usuário:** encerra sem perguntar, para não travar o desligamento.
- **Encerrar:** `SIGHUP` na CLI e em todos os descendentes (anotados antes, porque alguns criam grupo próprio), espera de até 3 s, em paralelo para todas as sessões, e `SIGKILL` só no que ainda estiver vivo. O encerramento é nosso, não o `terminate()` do SwiftTerm. Fora do ⌘Q e do desligamento, sempre por ação explícita, com confirmação.
- Quem ficou na mesma sessão do terminal é encerrado também, mesmo depois que a CLI sai. Um processo que crie a própria sessão (daemon) escapa.
- A CLI só roda se a entrada na pasta do projeto der certo.
- **Se o app travar:** o terminal fecha e o sistema avisa as CLIs para sair. A F1-09 testa se sobra processo órfão.
- Cada terminal mantém o seu tamanho quando está escondido, para as telas das CLIs não quebrarem.
- CLI que sai sozinha: a sessão fica visível, com a última tela, e oferece "Continuar última conversa".
- Com sessão rodando, o app pede ao macOS para não ser pausado em segundo plano. O Mac ainda pode dormir normalmente.

## 5. Arquivos `hub/` dos projetos gerenciados

### 5.1 Estrutura de um projeto novo

```
<rootDir>/projetos/<slug>/
  hub/
    contexto.md      # fonte única: objetivo, regras, roteamento, status
    backlog.md       # tarefas com a IA recomendada
    decisoes.md      # diário de decisões e resumos de sessão
  CLAUDE.md          # gerado
  AGENTS.md          # gerado
  .gitignore         # .env, .env.*, !.env.example, *.pem, *.key, credentials.json, .build/, node_modules/, .DS_Store, Thumbs.db
  .gitattributes     # * text=auto eol=lf
```

**Regras do formato**

- Markdown puro, sem front matter e sem metadados escondidos (a única exceção é o cabeçalho dos gerados). Quem lê é gente e as CLIs; o Hub interpreta o mínimo.
- Na Fase 1 o Hub interpreta só uma coisa: o primeiro título `# ` de `contexto.md` é o nome de exibição do projeto. O resto é texto livre com convenções de títulos, que as fases seguintes poderão ler.
- O identificador do projeto é o nome da pasta (slug): minúsculas, números e hífen, até 63 caracteres, começando com letra ou número, sem nomes reservados do Windows (`con`, `prn`, `aux`, `nul`, `com1`…`com9`, `lpt1`…`lpt9`). Só minúsculas evita dois projetos que diferem só em maiúsculas, que no Mac e no Windows seriam a mesma pasta.
- Fim de linha gravado sempre como `\n`; leitura aceita `\r\n`. Codificação UTF-8 sem BOM.
- Os modelos ficam em `Sources/StarHubCore/Templates/` como arquivos `.md`. Na criação, `{{nome}}` vira o nome de exibição e `{{data}}` a data local em `AAAA-MM-DD`.

**Criação, passo a passo:** valida slug → confere identidade git (`user.name` e `user.email`) → cria `projetos/.criando-<slug>-<aleatório>/` → grava modelos e gerados → `git init -b main` → commit `Cria projeto <nome>` → configura `origin` se veio a URL do GitHub (só `https://`, `ssh://` ou `git@host:caminho`) → renomeia a pasta para `projetos/<slug>` sem sobrescrever (`RENAME_EXCL`). Se qualquer passo falhar, a pasta temporária é apagada e nada aparece na lista. A varredura ignora pastas que começam com ponto.

### 5.2 Modelo de `hub/contexto.md`

```markdown
# {{nome}}

## Objetivo
_Em uma ou duas frases, o que este projeto quer alcançar._

## Para quem e por quê
_Quem usa, que problema resolve hoje._

## Pronto da primeira versão
- [ ] _Critério que dá para conferir de fora_

## Regras e restrições
- **Segredos fora do repositório:** senhas, tokens e logins nunca são commitados. `.env` local, sempre no `.gitignore`.
- **Git:** commits pequenos, em português, no imperativo. Nunca force push nem reescrever histórico.
- `CLAUDE.md` e `AGENTS.md` são gerados a partir deste arquivo. Não edite à mão.

## Roteamento
| Tipo de tarefa | IA |
| --- | --- |
| Arquitetura, especificação, escrita, revisão de design | Claude |
| Implementação de código, testes, refatoração | Codex |
| Pesquisa, documentos longos, comparação de fontes | Gemini |
| Revisão e segunda opinião | Uma IA diferente da que executou |

## Status atual
Projeto criado em {{data}}. Nada feito ainda.

## Forma de trabalhar
Ao terminar uma tarefa, a IA resume o que mudou em até 5 linhas e aponta as decisões tomadas no caminho. Decisões difíceis de desfazer são consultadas antes.
```

### 5.3 Modelos de `hub/backlog.md` e `hub/decisoes.md`

```markdown
# Backlog de {{nome}}

Status possíveis: `a fazer`, `em andamento`, `bloqueada`, `revisão`, `feita`.

## Fase 1

| ID | Tarefa | IA | Motivo | Aceite | Status |
| --- | --- | --- | --- | --- | --- |
| F1-01 | _Primeira tarefa_ | _Claude, Codex, Gemini ou Você_ | _por que essa IA_ | _como saber que acabou_ | a fazer |
```

```markdown
# Diário de decisões de {{nome}}

Entradas novas sempre no topo. Dois tipos de entrada:

- Decisão: `## AAAA-MM-DD · <título>`, com Contexto, Opções, Decisão e Quem opinou.
- Resumo de sessão: `## AAAA-MM-DD · Sessão (<IA>) · <título>`, com O que mudou, Decisões e Próximos passos.

## {{data}} · Projeto criado no Akale Hub
- Contexto: projeto novo.
- Decisão: estrutura `hub/` padrão do Akale Hub.
- Quem opinou: o dono do projeto.
```

As colunas do backlog e o formato das entradas do diário são os mesmos já usados neste repositório, para que o próprio Akale Hub siga o padrão que impõe.

### 5.4 Arquivos gerados (`CLAUDE.md` e `AGENTS.md`)

Os dois têm o mesmo conteúdo. O `CLAUDE.md` é lido pelo Claude Code; o `AGENTS.md`, pelo Codex e pelo `agy`. Não há `GEMINI.md`: o `agy` lê `GEMINI.md` e `AGENTS.md` e deduplica por caminho, não por conteúdo, então o contexto entraria duas vezes (decidido em 2026-12-08).

```markdown
<!-- Gerado a partir de hub/contexto.md. Não edite à mão: o gerador do Akale Hub sobrescreve este arquivo. sha256:<hash do corpo> -->

> Leia também: `hub/backlog.md` (tarefas) e `hub/decisoes.md` (decisões).

<conteúdo de hub/contexto.md>
```

- O hash no cabeçalho é o sha256 do corpo: tudo depois do primeiro `\n`, com `\r\n` trocado por `\n` antes do cálculo (evita falso alarme com edição no Windows ou `core.autocrlf`). Antes de sobrescrever, o gerador recalcula: se o corpo não bate com o hash, alguém editou o arquivo à mão. Isso acontece de verdade: as CLIs têm comandos que acrescentam "memórias" em arquivos de instrução.
- Ao salvar o contexto, o app confere os gerados **antes** de gravar qualquer coisa. Se algum foi editado à mão, nada muda: o app mostra o conteúdo e o usuário escolhe copiar o trecho para o `contexto.md` ou sobrescrever.
- Gerado ausente ou sem cabeçalho: é recriado sem perguntar se não existia; se existia sem cabeçalho, conta como editado.
- O gerador é uma função pura, com testes. A escrita é atômica.
- Se uma CLI alterar o `contexto.md` depois que o app o leu (comparação pelo hash do conteúdo, na hora de salvar), salvar não sobrescreve: o app avisa, mantém o texto digitado e oferece recarregar. Se a gravação de um dos gerados falhar, o app diz qual.

### Limites de uso (F1-21)

O rodapé mostra o uso de cada assinatura, lido na abertura e a cada 5 minutos, sem gastar cota: `claude -p /usage` (só a resposta do comando local é aceita; sem salvar sessão e sem MCP), `agy usage` (só os modelos Gemini) e `account/rateLimits/read` do `codex app-server`, que é experimental e vive apenas durante a consulta. O rodapé mostra a janela de 5 horas (a escolha mais útil no dia a dia); a da semana aparece nos detalhes, e no rodapé só a partir de 90%. Esgotada qualquer uma, aparece o tempo até renovar.

## 6. Salvar sessão

- **O que é conferido é o que vai.** O commit é preparado num índice separado; os blobs dele, e os dos commits ainda não enviados, são examinados pelo nome e pelo conteúdo (formatos conhecidos de chave e token). A confirmação vale para aquele conteúdo. A branch só avança se estiver onde estava.
- **O envio vai para o endereço aprovado,** não para o apelido `origin`: o destino é fixado no começo, e uma regra do git que o reescreveria é recusada.
- **Uma operação de git por projeto de cada vez.** Salvar, fechar fase e criar repositório esperam a anterior; o índice só é trocado com a trava do git (`index.lock`), e o fechamento de fase publica apenas o commit do diário sobre o que o destino já tem.
- **Parar no meio não prende ninguém.** Criar repositório continua de onde parou se o `origin` já é o pedido, com a mesma visibilidade. Fechar fase reaproveita a sobra de uma tentativa e, se o envio falhar, pergunta ao destino antes de desfazer.
- **Nada do repositório roda sozinho:** os ganchos são desligados em todos os comandos do app, e um repositório com filtros locais não é salvo pelo app.
- Projeto sem repositório no GitHub: o app tem um formulário com as opções da página "novo repositório" (dono, nome, descrição, site, visibilidade, README, `.gitignore`, licença, issues e wiki) e cria tudo com o `gh`, sem abrir o navegador. Privado é o padrão; público exige confirmação. README, licença e `.gitignore` são criados na pasta do projeto, num commit só deles. O login é o do `gh`; o app não guarda token.
- Antes do commit, o app mostra os arquivos que vão entrar. Nomes com cara de segredo (`.env`, `*.pem`, `*.key`, `credentials.json`, `.npmrc`) e arquivos acima de 50 MB pedem confirmação separada.
- `git add -A` → commit com a mensagem digitada ou `Salva sessão de AAAA-MM-DD HH:mm` → `git push` (com `-u origin <branch>` na primeira vez). Sem nada para commitar, mas com commit pendente, faz só o push. Nunca `--force`.
- Git do sistema, com lista de argumentos e sem pedir senha na tela (`GIT_TERMINAL_PROMPT=0`), limite de 60 s. O app não guarda nem lê token.
- Antes de enviar, os commits que o destino ainda não tem são conferidos: um segredo commitado e apagado depois continua no histórico e pede confirmação.
- O envio é do commit conferido, para a branch atual e só ela (`<hash>:refs/heads/<branch>`), sem tags e com `mirror` desligado. O destino aparece antes de salvar.
- Commit e push aparecem separados. Se o push falhar, o commit fica no Mac e o próximo Salvar sessão tenta de novo.
- Recusa antes de começar se a pasta não for repositório, se houver merge, rebase, cherry-pick ou revert pela metade, ou se não houver branch atual (`HEAD` solto).

## 7. Interface

O visual segue os tokens de `Sources/StarHubUI/Theme.swift`.

- Janela única em três colunas: projetos e sessões; Quadro ou terminais (abas ou dois lado a lado); painel recolhível (e redimensionável) com contexto, backlog, decisões e git. Os três arquivos aparecem formatados, por um leitor de Markdown próprio e sem página web; o contexto tem o modo Editar (⌘E). Ajustes na janela padrão do macOS (⌘,).
- Barra superior e barra lateral são desenhadas pelo app, para seguir o protótipo (barra única, sessões dentro dos projetos). Menus, diálogos, formulários e atalhos são os do sistema. Só tema escuro na Fase 1. Ficaram de fora os números de linha no editor.
- Atalhos: ⌘N novo projeto, ⌘T nova sessão, ⌘1 a ⌘9 trocar de aba, ⌘D dividir, ⌘S salvar contexto, ⇧⌘S Salvar sessão, ⌥⌘I painel. Com o terminal em foco, ⌘C, ⌘V, ⌘A e ⌘K agem nele.
- Notificação do macOS quando uma CLI chama atenção (sino do terminal ou aviso da própria CLI; o SwiftTerm entrega os dois, e falta conferir na F1-17 o que cada CLI manda) com o app fora de foco.
- Quadro, backlog e decisões são só leitura e se atualizam quando os arquivos mudam (o app relê os arquivos do projeto aberto a cada 2 s, o que pega tanto gravação no lugar quanto troca de arquivo).

### Gerente, primeiro passo (F2-02)

No detalhe de um cartão do Quadro, o app sugere a IA (a do cartão; sem ela, a tabela "Roteamento" do `contexto.md`) e monta o texto da tarefa, que pode ser editado. Começar abre a CLI com esse texto como primeira mensagem, um argumento só (`claude "…"`, `codex "…"`, `agy --prompt-interactive "…"`). Se a sessão já roda, o texto é colado sem Enter. Caracteres de controle são removidos, e nenhum arquivo novo é criado.

### Plano de um projeto novo (F2-03)

Enquanto o `contexto.md` tem o texto de exemplo, o app oferece "Montar o plano com o gerente": abre a IA escolhida com um roteiro de entrevista, e ela preenche contexto, backlog e decisões. Quando o contexto muda por fora do app, aparece o aviso para atualizar `CLAUDE.md` e `AGENTS.md`; gerado editado à mão pede confirmação.

### Segunda opinião (F2-04)

Num cartão em revisão, o app sugere uma IA diferente da autora (a menos usada nas 5 horas, fora as esgotadas) e abre uma sessão nova em modo de leitura da própria CLI (`claude --permission-mode plan`, `codex --sandbox read-only`, `agy --mode plan`). Não dispara sozinha. O resultado fica no terminal.

### Fechar fase e cotas (F2-05)

"Fechar fase" no Quadro mostra as tarefas e os critérios em aberto, sugere a próxima tag `fase-N`, registra a entrada no diário, envia e cria a tag no remoto. Só funciona com a sessão já salva e enviada, e nunca sobrescreve uma tag. Ao mandar uma tarefa para uma IA com 90% das 5 horas ou esgotada, o app oferece outra com folga.

### Primeiros passos (F3-02)

Confere as ferramentas de linha de comando da Apple (sem chamar o git se faltarem), nome e e-mail no git (preenchíveis no app), o `gh` e o login (opcional) e as três CLIs. Abre sozinho uma vez se faltar o essencial; depois fica no menu Ajuda e na lista de projetos.

### Instalador (F3-06)

`scripts/empacotar.sh` gera `dist/AkaleHub-<versão>.dmg`, universal (Apple Silicon e Intel), com o atalho para Aplicativos e um Leia-me. Sem a conta paga da Apple não há notarização: na primeira vez, a pessoa libera o app nos Ajustes.

### Provedores (F3-08)

A pessoa conecta cada IA que quer usar (`config.json`, campo `connected`). Sem conexão, o app não consulta o limite, não oferece nas listas e não abre. A tela mostra o estado, o e-mail (escondido até clicar) e o plano, quando a CLI informa, e o uso de 5 horas e da semana. "Entrar na conta" roda o login da própria CLI num terminal (`claude auth login`, `codex login`, `agy`). Desconectar só tira do app.

### Excluir projeto

Pelo menu de contexto da barra lateral ou pelo "…" na lista. A janela mostra o que só existe no Mac (sem GitHub, versões não enviadas, arquivos não salvos) e as sessões que serão encerradas. A pasta vai para a Lixeira; o repositório no GitHub não é tocado. Só uma pasta de dentro de `projetos/` pode ser excluída.

## 8. Testes

- `StarHubCore`: pasta sincronizada, slug, criação de projeto, gerador e detecção de edição, leitura do backlog, montagem do ambiente, Salvar sessão contra um repositório local de teste.
- Interface e terminal: conferência manual, com as três CLIs.

## Decisões aprovadas

1. **Fechar a janela mantém as IAs; ⌘Q encerra, com confirmação.**
2. **Pacote Swift em texto, sem projeto do Xcode.** Mais simples para as IAs editarem; trocar depois é fácil.
3. **Sem banco de dados.**
4. **macOS 26 como mínimo.** Permite usar o visual atual do sistema; não roda em Macs antigos.
5. **SwiftTerm como terminal.** É a única biblioteca de fora.
